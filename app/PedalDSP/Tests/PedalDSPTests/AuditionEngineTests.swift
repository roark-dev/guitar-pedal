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

    private struct AVFailure: LocalizedError {
        var errorDescription: String? { "no device" }
    }
}
