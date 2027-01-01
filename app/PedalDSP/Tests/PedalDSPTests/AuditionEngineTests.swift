import XCTest
@testable import PedalDSP

/// The audition state machine against a fake audio backend and a fake clock. The real
/// DSP engine runs underneath (it is pure code), so knob labels and cost are the pedal's.
@MainActor
final class AuditionEngineTests: XCTestCase {

    private func make(permission: Bool = true, rate: Double = 48_000) -> (AuditionEngine, FakeAuditionAudio, FakeClock) {
        let backend = FakeAuditionAudio(sampleRate: rate)
        backend.permissionAnswer = permission
        let clock = FakeClock()
        let engine = AuditionEngine(backend: backend, clock: clock) {
            // A synthetic 0.1 s clip keeps the test independent of the bundled file.
            WAVFile(sampleRate: 48_000, channels: 1, samples: (0..<4800).map { Float(sin(Double($0) * 0.1)) * 0.5 })
        }
        return (engine, backend, clock)
    }

    private var delay: AuditionTarget { .builtin(1, name: "Delay") }
    private var reverb: AuditionTarget { .builtin(3, name: "Reverb") }
    private func wobbleVerb() throws -> AuditionTarget {
        .graph(json: try DSPSmokeTests.wobbleVerbJSON(), title: "Wobble Verb")
    }

    func testPlayStartsHardwareLoadsAndLabelsKnobs() async {
        let (e, backend, _) = make()
        XCTAssertEqual(e.state, .idle)
        await e.play(delay)
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(e.target, delay)
        XCTAssertTrue(e.isPlaying(delay))
        XCTAssertEqual(backend.startCount, 1)
        XCTAssertFalse(backend.lastWantsInput)
        XCTAssertEqual(e.knobs.map(\.label), ["Time", "Feedback", "Mix", "Tone"])
        XCTAssertTrue(e.knobs.allSatisfy(\.isAssigned))
        XCTAssertNil(e.cost, "built-ins have no graph cost")
        XCTAssertEqual(e.engineSampleRate, 48_000)
        XCTAssertGreaterThan(e.clipDuration, 0.09)
        // The clip is audible through the engine.
        XCTAssertGreaterThan(backend.pump(frames: 4000), 0.01)
        e.tick()
        XCTAssertGreaterThan(e.outputPeak, 0)
        XCTAssertGreaterThan(e.clipPosition, 0)
    }

    func testSwitchingTargetsDoesNotRestartHardware() async throws {
        let (e, backend, _) = make()
        await e.play(delay)
        backend.pump(frames: 2048)
        await e.play(reverb)
        XCTAssertEqual(backend.startCount, 1)
        XCTAssertEqual(e.target, reverb)
        XCTAssertEqual(e.knobs.map(\.label), ["Size", "Damp", "Mix", "PreDelay"])
        let wv = try wobbleVerb()
        backend.pump(frames: 2048)
        await e.play(wv)
        XCTAssertEqual(e.knobs.map(\.label), ["Rate", "Depth", "Mix", "—"])
        XCTAssertEqual(e.knobs[3].isAssigned, false)
        XCTAssertEqual(e.cost, AuditionCost(cost: 58, budget: 100))
        XCTAssertTrue(e.isPlaying(wv))
        XCTAssertFalse(e.isPlaying(delay))
    }

    func testKnobsShowDefaultsThenFollowTheUser() async throws {
        let (e, backend, _) = make()
        await e.play(try wobbleVerb())
        // Unprimed: the graph's own default (Rate 0.8 Hz ≈ 0.475 normalised).
        XCTAssertEqual(Double(e.knobs[0].value), 475, accuracy: 3)
        XCTAssertEqual(e.knobs[0].display, "0.8Hz")
        e.setKnob(0, value: 900)
        XCTAssertEqual(e.knobs[0].value, 900)
        XCTAssertNotEqual(e.knobs[0].display, "0.8Hz")
        // A primed knob keeps its position across loads (knob position = value).
        backend.pump(frames: 2048)
        await e.play(delay)
        XCTAssertEqual(e.knobs[0].value, 900)
        XCTAssertEqual(e.knobs[0].label, "Time")
        // Reset forgets positions and reloads the defaults.
        backend.pump(frames: 2048)
        await e.resetKnobs()
        XCTAssertNotEqual(e.knobs[0].value, 900)
        e.setKnob(9, value: 1)   // out of range: ignored
        e.setKnob(1, value: 5000)
        XCTAssertEqual(e.knobs[1].value, 1000)
    }

    func testStopAndToggle() async {
        let (e, backend, _) = make()
        await e.toggle(delay)
        XCTAssertEqual(e.state, .playing)
        await e.toggle(delay)
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(backend.stopCount, 1)
        XCTAssertFalse(backend.isRunning)
        XCTAssertEqual(e.target, delay, "the last target stays known for the UI")
        await e.toggle(delay)
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(backend.startCount, 2)
    }

    func testLiveInputNeedsPermissionAndRestartsWithInput() async {
        let (e, backend, _) = make(permission: false)
        await e.play(delay)
        await e.setInput(.live)
        XCTAssertEqual(e.input, .clip, "denied → stays on the clip")
        XCTAssertEqual(e.permission, .denied)
        XCTAssertNotNil(e.notice)
        XCTAssertEqual(backend.permissionRequests, 1)
        XCTAssertEqual(backend.startCount, 1)

        let (e2, backend2, _) = make(permission: true)
        await e2.play(delay)
        await e2.setInput(.live)
        XCTAssertEqual(e2.input, .live)
        XCTAssertEqual(e2.permission, .granted)
        XCTAssertEqual(backend2.startCount, 2, "the hardware graph is rebuilt with the input device")
        XCTAssertTrue(backend2.lastWantsInput)
        // Live samples flow through the ring once primed.
        backend2.pushInput([Float](repeating: 0.3, count: 8192))
        backend2.pump(frames: 512)
        e2.tick()
        XCTAssertGreaterThan(e2.inputPeak, 0.25)
        await e2.setInput(.clip)
        XCTAssertEqual(backend2.startCount, 3)
        XCTAssertFalse(backend2.lastWantsInput)
        XCTAssertEqual(backend2.permissionRequests, 1, "permission is asked once")
    }

    func testPlayWithLivePreselectedFallsBackWhenDenied() async {
        let (e, backend, _) = make(permission: false)
        await e.play(delay)                        // clip
        await e.setInput(.live)                    // denied, stays clip
        e.stop()
        await e.play(reverb)
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(e.input, .clip)
        XCTAssertFalse(backend.lastWantsInput)
    }

    func testAutoStopUsesTheClock() async {
        let (e, backend, clock) = make()
        e.maxPlaySeconds = 60
        await e.play(delay)
        clock.advance(by: 30)
        e.tick()
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(e.elapsed, 30, accuracy: 0.001)
        clock.advance(by: 31)
        e.tick()
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(backend.stopCount, 1)
        XCTAssertEqual(e.notice, "Audition stopped after 1 min to save the battery. Press Play to continue.")
    }

    func testStartFailureIsReportedAndRecoverable() async {
        let (e, backend, _) = make()
        backend.failStart = AVFailure()
        await e.play(delay)
        guard case .failed(let why) = e.state else { return XCTFail("expected failed, got \(e.state)") }
        XCTAssertTrue(why.contains("no device"))
        backend.failStart = nil
        await e.play(delay)
        XCTAssertEqual(e.state, .playing)
    }

    func testConfigurationChangeRebuildsAtTheNewRate() async {
        let (e, backend, _) = make()
        await e.play(delay)
        XCTAssertEqual(e.engineSampleRate, 48_000)
        backend.simulateConfigurationChange(newSampleRate: 44_100)
        // The restart is asynchronous; give it a few turns of the main actor.
        for _ in 0..<50 where e.state != .playing || e.engineSampleRate != 44_100 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(e.engineSampleRate, 44_100)
        XCTAssertEqual(backend.startCount, 2)
        XCTAssertEqual(e.target, delay)
    }

    func testCostWithoutAudio() throws {
        switch AuditionEngine.cost(of: try DSPSmokeTests.wobbleVerbJSON()) {
        case .success(let c):
            XCTAssertEqual(c.cost, 58)
            XCTAssertTrue(c.fits)
        case .failure(let e):
            XCTFail("\(e)")
        }
        if case .failure(let e) = AuditionEngine.cost(of: Data("{}".utf8)) {
            guard case .graph = e else { return XCTFail("\(e)") }
        } else {
            XCTFail("an empty object is not a graph")
        }
    }

    func testLoadRefusalLeavesPreviousTargetPlaying() async throws {
        let (e, backend, _) = make()
        await e.play(delay)
        backend.pump(frames: 2048)
        let bad = AuditionTarget.graph(json: Data(#"{"nodes":[{"id":"x","type":"warp"}]}"#.utf8), title: "Bad")
        await e.play(bad)
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(e.target, delay, "a refused load keeps the previous effect")
        XCTAssertTrue(e.notice?.contains("GRAPH") ?? false, e.notice ?? "nil")
    }

    // MARK: Dry / Effect, Loop / Play once / A/B (synthetic clip: 4800 frames + 24000 gap)

    private let clipFrames = 4800
    private let gapFrames = 24_000

    func testDryEffectToggleKeepsPlayingAndIsClickFreeBypass() async {
        let (e, backend, _) = make()
        await e.play(reverb)
        XCTAssertFalse(e.bypassed)
        XCTAssertEqual(e.phase, .loop)
        e.setDry(true)
        XCTAssertTrue(e.bypassed)
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(backend.startCount, 1, "toggling never restarts the hardware")
        // After the pedal's 5 ms fade the output is the input again.
        backend.pump(frames: 1024)
        _ = e.tickAndPeaks()
        backend.pump(frames: 1024)
        let (pin, pout) = e.tickAndPeaks()
        XCTAssertEqual(pin, pout, accuracy: 0.002)
        e.setDry(false)
        XCTAssertFalse(e.bypassed)
        XCTAssertEqual(e.state, .playing)
    }

    func testLoopInsertsHalfASecondOfSilenceAtTheWrap() async {
        let (e, backend, _) = make()
        await e.play(delay)
        XCTAssertEqual(e.clipGapSeconds, 0.5)
        backend.pump(frames: clipFrames - 100)
        e.tick()
        XCTAssertEqual(e.clipPosition, Double(clipFrames - 100) / 48_000, accuracy: 1e-6)
        XCTAssertGreaterThan(e.inputPeak, 0.4, "the clip itself is audible")
        backend.pump(frames: 100)               // clip ends
        e.tick()
        backend.pump(frames: gapFrames - 200)   // inside the gap: silence goes into the engine
        e.tick()
        XCTAssertEqual(e.inputPeak, 0, accuracy: 1e-6)
        XCTAssertEqual(e.clipPosition, Double(clipFrames) / 48_000, accuracy: 1e-6, "position parks at the clip end during the gap")
        XCTAssertEqual(e.phase, .loop)
        backend.pump(frames: 200 + 100)         // wraps, clip restarts
        e.tick()
        XCTAssertEqual(e.clipPosition, 100.0 / 48_000, accuracy: 1e-6)
        XCTAssertGreaterThan(e.inputPeak, 0.4)
        XCTAssertEqual(e.state, .playing)
    }

    func testPlayOnceStopsAfterClipAndTail() async {
        let (e, backend, clock) = make()
        e.tailSeconds = 2
        await e.play(delay, program: .once)
        XCTAssertEqual(e.clipMode, .once)
        XCTAssertEqual(e.program, .once)
        XCTAssertEqual(e.phase, .single)
        backend.pump(frames: clipFrames + 100)  // just into the gap
        e.tick()
        XCTAssertEqual(e.phase, .tail)
        XCTAssertEqual(e.state, .playing, "the effect's tail still rings")
        backend.pump(frames: gapFrames)         // would have wrapped in Loop mode…
        e.tick()
        XCTAssertEqual(e.clipPosition, Double(clipFrames) / 48_000, accuracy: 1e-6, "…but the input is silence now, nothing restarts")
        clock.advance(by: 1.9)
        e.tick()
        XCTAssertEqual(e.state, .playing)
        clock.advance(by: 0.2)
        e.tick()
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(e.phase, .none)
        XCTAssertNil(e.notice)
        XCTAssertEqual(backend.stopCount, 1)
        // Play again (default program = the chosen clip mode) restarts from the beginning.
        await e.play(delay)
        XCTAssertEqual(e.program, .once)
        XCTAssertEqual(e.phase, .single)
        XCTAssertEqual(e.clipPosition, 0)
    }

    func testABPlaysDryThenSilenceThenEffectThenStops() async {
        let (e, backend, clock) = make()
        await e.playAB(delay)
        XCTAssertEqual(e.program, .abDryThenEffect)
        XCTAssertEqual(e.phase, .dryPass)
        XCTAssertTrue(e.bypassed, "pass 1 is dry")
        XCTAssertEqual(e.clipMode, .loop, "A/B is one-shot; the Play button keeps its mode")
        backend.pump(frames: clipFrames + 50)   // dry pass done, 50 frames into the gap
        e.tick()
        XCTAssertEqual(e.phase, .effectPass)
        XCTAssertFalse(e.bypassed, "the crossfade to the effect happens in the silence")
        XCTAssertEqual(e.state, .playing)
        backend.pump(frames: gapFrames)         // through the gap and 50 frames into pass 2
        e.tick()
        XCTAssertEqual(e.clipPosition, 50.0 / 48_000, accuracy: 1e-6)
        XCTAssertEqual(e.phase, .effectPass)
        backend.pump(frames: clipFrames)        // pass 2 done → tail
        e.tick()
        XCTAssertEqual(e.phase, .tail)
        XCTAssertFalse(e.bypassed, "ends on Effect")
        clock.advance(by: e.tailSeconds + 0.1)
        e.tick()
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(e.program, .loop, "back to the Play button's mode")
        XCTAssertEqual(e.phase, .none)
        XCTAssertEqual(backend.startCount, 1)
    }

    func testSequencesRewindAndLoopSwitchesWithoutRestart() async {
        let (e, backend, clock) = make()
        await e.play(delay)                     // loop
        backend.pump(frames: 2000)
        await e.play(reverb)                    // loop → loop: no restart, no rewind
        XCTAssertEqual(backend.startCount, 1)
        e.tick()
        XCTAssertEqual(e.clipPosition, 2000.0 / 48_000, accuracy: 1e-6)
        await e.playAB(reverb)                  // needs the clip from the start → brief restart
        XCTAssertEqual(backend.startCount, 2)
        e.tick()
        XCTAssertEqual(e.clipPosition, 0)
        XCTAssertEqual(e.phase, .dryPass)
        // A Loop play while A/B runs cancels the sequence and keeps playing.
        backend.pump(frames: 100)
        await e.play(delay)
        XCTAssertEqual(e.program, .loop)
        XCTAssertEqual(e.phase, .loop)
        XCTAssertEqual(backend.startCount, 2, "loop never restarts")
        XCTAssertEqual(e.state, .playing)
        XCTAssertFalse(e.bypassed, "a cancelled A/B restores the Dry/Effect toggle (was Effect)")
        // …and restores Dry when that was the setting before the A/B.
        e.setDry(true)
        await e.playAB(delay)
        XCTAssertTrue(e.bypassed, "dry pass")
        e.stop()
        XCTAssertTrue(e.bypassed, "still Dry after cancelling")
        // A completed A/B ends on Effect regardless of what was set before.
        await e.playAB(delay)
        backend.pump(frames: clipFrames + 50)
        e.tick()
        XCTAssertEqual(e.phase, .effectPass)
        backend.pump(frames: gapFrames + clipFrames)
        e.tick()
        XCTAssertEqual(e.phase, .tail)
        clock.advance(by: e.tailSeconds + 0.1)
        e.tick()
        XCTAssertEqual(e.state, .idle)
        XCTAssertFalse(e.bypassed, "a finished A/B leaves the sound on Effect")
    }

    func testClipModeChangeAppliesAtTheNextBoundary() async {
        let (e, backend, clock) = make()
        await e.play(delay)
        XCTAssertEqual(e.phase, .loop)
        e.setClipMode(.once)                    // nothing interrupted…
        XCTAssertEqual(e.state, .playing)
        XCTAssertEqual(e.phase, .single)
        backend.pump(frames: clipFrames + 10)   // …but this pass is the last one
        e.tick()
        XCTAssertEqual(e.phase, .tail)
        clock.advance(by: e.tailSeconds + 0.1)
        e.tick()
        XCTAssertEqual(e.state, .idle)
        e.setClipMode(.abDryThenEffect)         // not a clip mode; ignored
        XCTAssertEqual(e.clipMode, .once)
    }

    func testLiveInputHasNoClipProgram() async {
        let (e, _, _) = make(permission: true)
        await e.play(delay, program: .once)
        await e.setInput(.live)
        XCTAssertEqual(e.phase, .none, "programs are for the demo clip")
        e.setDry(true)
        XCTAssertTrue(e.bypassed)
        await e.setInput(.clip)
        XCTAssertEqual(e.phase, .single, "back on the clip, the chosen mode resumes")
    }

    // MARK: Expression pedal (local, v1.1)

    func testLocalExpressionPedalSweepsAParameter() async throws {
        let (e, backend, _) = make()
        await e.play(try wobbleVerb())
        XCTAssertFalse(e.expressionPlugged)
        XCTAssertNil(e.expressionParam)
        XCTAssertEqual(e.availableParams.map(\.name), ["Rate", "Depth", "Mix"])
        e.setExpressionParam(2)                       // Mix
        XCTAssertEqual(e.expressionParamName, "Mix")
        e.setExpression(1000)                         // toe down: plugs in and applies
        XCTAssertTrue(e.expressionPlugged)
        XCTAssertEqual(e.expressionDisplay, "100%")
        e.setExpression(0)
        XCTAssertEqual(e.expressionDisplay, "0%")
        e.setExpressionPlugged(false)
        XCTAssertEqual(e.expressionDisplay, "", "unplugged: nothing to show")
        backend.pump(frames: 1024)
        XCTAssertEqual(e.state, .playing)
        // Switching targets keeps the chosen index when the new effect has it (like a
        // saved MAP 5), and drops it when it does not.
        e.setExpressionPlugged(true)
        await e.play(delay)                           // 4 params: index 2 = Mix
        XCTAssertEqual(e.expressionParamName, "Mix")
        backend.pump(frames: 2048)
        await e.play(.builtin(9, name: "Boost"))      // 3 params: index 2 = Level
        XCTAssertEqual(e.expressionParamName, "Level")
        e.setExpressionParam(nil)
        XCTAssertNil(e.expressionParam)
        XCTAssertEqual(e.expressionDisplay, "")
        // EQ's fifth param is offered and reachable.
        backend.pump(frames: 2048)
        await e.play(.builtin(7, name: "EQ"))
        XCTAssertEqual(e.availableParams.count, 5)
        e.setExpressionParam(4)
        XCTAssertEqual(e.expressionParamName, "MidFreq")
        XCTAssertEqual(e.knobs.map(\.label), ["Low", "Mid", "High", "Level"], "pots keep the default map")
    }

    private struct AVFailure: LocalizedError {
        var errorDescription: String? { "no device" }
    }
}

private extension AuditionEngine {
    /// Tick and return the (input, output) peaks since the previous tick.
    func tickAndPeaks() -> (Float, Float) {
        tick()
        return (inputPeak, outputPeak)
    }
}
