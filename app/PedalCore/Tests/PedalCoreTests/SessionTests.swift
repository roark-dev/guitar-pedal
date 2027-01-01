import Foundation
import XCTest
@testable import PedalCore

/// End-to-end through `PedalSession` + `MockTransport` (bridge + Seed3): handshake,
/// serialisation of commands, timeouts, events, map presets, reconnection, uploads and
/// the scripted demo.
@MainActor
final class SessionTests: XCTestCase {

    private var sessions: [PedalSession] = []

    override func tearDown() async throws {
        for s in sessions { s.shutdown() }
        sessions.removeAll()
    }

    private func makeSession(
        configure: (inout MockTransport.Options) -> Void = { _ in },
        session: (inout SessionOptions) -> Void = { _ in },
        reconnect: ReconnectPolicy = .off
    ) -> (PedalSession, MockTransport) {
        var mockOptions = MockTransport.Options.test
        configure(&mockOptions)
        var sessionOptions = SessionOptions.test
        session(&sessionOptions)
        let mock = MockTransport(options: mockOptions)
        let s = PedalSession(transport: mock, options: sessionOptions, reconnectPolicy: reconnect)
        sessions.append(s)
        return (s, mock)
    }

    private func connectAndHandshake(_ s: PedalSession, timeout: Duration = .seconds(8)) async throws {
        s.connect()
        try await DemoScript.waitUntil("handshake", timeout) { s.handshake.isFinished }
    }

    private func settle(_ s: PedalSession) async throws {
        try await DemoScript.waitUntil("idle", .seconds(5)) { !s.isRefreshing && s.busyCommand == nil }
    }

    // MARK: Handshake

    func testHandshakeFillsTheModel() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertTrue(s.isConnected)
        XCTAssertEqual(s.model.effects.map(\.name), ["None", "Delay", "Tremolo", "Reverb", "Overdrive", "Chorus", "Phaser", "EQ", "Comp", "Boost"])
        XCTAssertEqual(s.model.slot(.a), SlotState(effectID: 1, isOn: true))
        XCTAssertEqual(s.model.slot(.b), SlotState(effectID: 0, isOn: true))
        XCTAssertEqual(s.model.effectName(in: .a), "Delay")
        XCTAssertEqual(s.model.effectName(in: .b), "None")
        XCTAssertEqual(s.model.paramsByEffect[1]?.map(\.name), ["Time", "Feedback", "Mix", "Tone"])
        XCTAssertEqual(s.model.paramsByEffect[1]?[0].rangeText, "20–2000 ms")
        XCTAssertEqual(s.model.knobCount, 4)
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "A Tone"])
        XCTAssertEqual(s.model.knobValues, [500, 500, 500, 500])
        XCTAssertEqual(s.model.expression, 0)
        XCTAssertEqual(s.model.switchMode, .bypassTap)
        XCTAssertFalse(s.model.bypass)
        XCTAssertEqual(s.model.seed3Version?.raw, "0.1.0")
        XCTAssertEqual(s.model.esp32Version?.raw, "0.1.0", "bridge appends its version to VER")
        XCTAssertEqual(s.model.espRSSI, -58)
        XCTAssertEqual(s.linkRSSI, -58)
        XCTAssertTrue(s.model.hasSnapshot)
        let tx = s.console.entries.filter { $0.direction == .tx }.map(\.text)
        XCTAssertEqual(tx.first, "PING")
        XCTAssertTrue(tx.contains("FXLIST"))
        XCTAssertTrue(tx.contains("STATE?"))
        XCTAssertTrue(s.console.entries.contains { $0.direction == .rx && $0.text == "PONG" })
        XCTAssertNil(s.lastError)
    }

    func testTinyMTUStillAssembles() async throws {
        let (s, _) = makeSession { $0.mtu = 10 }
        try await connectAndHandshake(s)
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertEqual(s.model.effects.count, 10)
        XCTAssertEqual(s.model.paramsByEffect[1]?.count, 4)
    }

    func testBridgeOnlyIsDegradedNotBroken() async throws {
        let (s, _) = makeSession { $0.pedal.options.seed3Absent = true }
        try await connectAndHandshake(s, timeout: .seconds(15))
        XCTAssertEqual(s.handshake, .degraded(failedSteps: ["PING"]))
        XCTAssertTrue(s.isConnected, "bridge-only must stay connected so the Console works")
        XCTAssertEqual(s.model.espVersion, "0.1.0", "ESP? is answered by the bridge")
        XCTAssertTrue(s.model.effects.isEmpty)
        do {
            try await s.send(.ping)
            XCTFail("expected timeout")
        } catch let e as SessionError {
            XCTAssertEqual(e, .timeout(.ping))
        }
    }

    func testIncompatibleFirmwareIsRefused() async throws {
        let (s, _) = makeSession { $0.pedal.seed3Version = "2.0.0" }
        s.connect()
        try await DemoScript.waitUntil("refusal", .seconds(8)) {
            if case .incompatible = s.handshake { return true }
            return false
        }
        try await DemoScript.waitUntil("disconnect", .seconds(5)) { !s.isConnected }
        XCTAssertEqual(s.handshake, .incompatible("2.0.0"))
        XCTAssertEqual(s.lastError, .incompatibleFirmware(found: "2.0.0", needsMajor: 1))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(s.reconnectScheduledAt)
    }

    func testVersionCheckCanBeDisabled() async throws {
        let (s, _) = makeSession(configure: { $0.pedal.seed3Version = "2.0.0" },
                                 session: { $0.enforceVersionCheck = false })
        try await connectAndHandshake(s)
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertTrue(s.isConnected)
    }

    // MARK: Commands

    func testLoadEffectIntoSlotRefreshesParamsAndMap() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)
        await s.loadEffect(id: 3, into: .b)
        try await DemoScript.waitUntil("Reverb params", .seconds(5)) {
            s.model.slot(.b).effectID == 3 && s.model.paramsByEffect[3] != nil && !s.isRefreshing
        }
        XCTAssertEqual(s.model.effectName(in: .b), "Reverb")
        XCTAssertTrue(s.model.slot(.b).isOn, "factory slots are on; loading does not change that")
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "B Size"])
        let pedal = await mock.pedalState
        XCTAssertEqual(pedal.slots[1].effectID, 3)

        await s.loadEffect(id: 0, into: .a)
        try await DemoScript.waitUntil("A emptied", .seconds(5)) { s.model.slot(.a).isEmpty && !s.isRefreshing }
        XCTAssertEqual(s.model.knobs.map(\.label), ["B Size", "B Damp", "B Mix", "B PreDelay"], "one slot loaded → all four knobs")
    }

    func testMapKnobAndPedalError() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        await s.mapKnob(2, to: .a, param: 3)
        XCTAssertEqual(s.model.mapping(forKnob: 2), KnobMapping(slot: .a, paramIndex: 3))
        XCTAssertEqual(s.model.knobs[1].label, "A Tone")
        XCTAssertNil(s.lastError)

        await s.mapKnob(2, to: .a, param: 9)
        XCTAssertEqual(s.model.mapping(forKnob: 2), KnobMapping(slot: .a, paramIndex: 3), "a refused MAP must not change the model")
        guard case .some(.pedalError(let code, let text)) = s.lastError else {
            return XCTFail("expected pedal error, got \(String(describing: s.lastError))")
        }
        XCTAssertEqual(code, "NOPARAM")
        XCTAssertEqual(text, "no-such-param-in-slot")

        await s.mapKnob(1, to: .b, param: 0)
        guard case .some(.pedalError("NOPARAM", _)) = s.lastError else {
            return XCTFail("mapping into an empty slot is NOPARAM on this firmware")
        }

        await s.unmapKnob(2)
        XCTAssertNil(s.model.mapping(forKnob: 2))

        await s.mapKnob(9, to: .a, param: 0)
        guard case .some(.command) = s.lastError else {
            return XCTFail("knob 9 must be refused locally")
        }
    }

    func testSlotOnBypassModeAndTempo() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        await s.setSlot(.a, on: false)
        XCTAssertFalse(s.model.slot(.a).isOn)
        await s.setBypass(true)
        XCTAssertTrue(s.model.bypass)
        await s.setSwitchMode(.ab)
        XCTAssertEqual(s.model.switchMode, .ab)
        XCTAssertFalse(s.model.bypass, "AB forces bypass off")
        await s.setBypass(true)
        guard case .some(.pedalError("BADARG", _)) = s.lastError else {
            return XCTFail("BYP must be refused in AB mode")
        }
        XCTAssertFalse(s.model.bypass)
        await s.setSwitchMode(.bypassTap)
        await s.setTempo(ms: 600)
        XCTAssertEqual(s.model.tempoMS, 600)
        XCTAssertEqual(s.model.tempoBPM.map { Int($0.rounded()) }, 100)
        await s.setTempo(ms: 50)
        guard case .some(.command) = s.lastError else {
            return XCTFail("out-of-range tempo is refused locally")
        }
    }

    func testResetMapReloadsEffects() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        await s.mapKnob(1, to: .a, param: 3)
        XCTAssertEqual(s.model.mapping(forKnob: 1), KnobMapping(slot: .a, paramIndex: 3))
        await s.resetMapToDefault()
        try await DemoScript.waitUntil("map back to default", .seconds(5)) {
            s.model.mapping(forKnob: 1) == KnobMapping(slot: .a, paramIndex: 0) && !s.isRefreshing
        }
    }

    func testMapPresetIsReappliedAfterEffectChange() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        // Load Reverb into B, then customise: knob 4 → B Mix, knob 3 unassigned.
        await s.loadEffect(id: 3, into: .b)
        try await settle(s)
        await s.mapKnob(4, to: .b, param: 2)
        await s.unmapKnob(3)
        s.saveCurrentMapAsPreset()
        XCTAssertEqual(s.currentPresetKey, "1-3")
        XCTAssertTrue(s.currentMapIsSaved)
        // The pedal resets the map on every FX; the session must put ours back.
        await s.loadEffect(id: 3, into: .b)
        try await settle(s)
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "Unassigned", "B Mix"])
        XCTAssertTrue(s.currentMapIsSaved)
        // A different pair has no preset: the firmware default stays.
        await s.loadEffect(id: 2, into: .a)
        try await settle(s)
        XCTAssertNil(s.currentPreset)
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Rate", "A Depth", "A Shape", "B Size"])
        s.forgetCurrentPreset()
        XCTAssertFalse(s.currentMapIsSaved)
    }

    func testPresetPersistenceHookAndTokens() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        var persisted: [[String: [String]]] = []
        s.onKnobMapPresetsChanged = { persisted.append(PedalSession.presetTokens($0)) }
        await s.unmapKnob(2)
        s.saveCurrentMapAsPreset()
        XCTAssertEqual(persisted.last?["1-0"], ["0:0", "-", "0:2", "0:3", "-"], "pots, then the expression pedal (v1.1)")
        s.forgetCurrentPreset()
        XCTAssertEqual(persisted.last?["1-0"], nil)
        XCTAssertEqual(persisted.count, 2)

        // settings.json → session and back, with a malformed token degrading to "unassigned".
        let fromDisk = PedalSession.presets(fromTokens: ["1-3": ["0:0", "1:2", "garbage", "-"]])
        XCTAssertEqual(fromDisk["1-3"]?.map { KnobMapping.token(for: $0) }, ["0:0", "1:2", "-", "-"])
        XCTAssertEqual(PedalSession.presetTokens(fromDisk)["1-3"], ["0:0", "1:2", "-", "-"])
    }

    /// v1.1 through the simulator: plug → map knob 5 → FX clears it → saved map restores
    /// it; the EXP? handshake step; unplug keeps the map.
    func testExpressionPedalMapAndPreset() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)
        XCTAssertTrue(s.console.entries.contains { $0.text == "EXP?" }, "the handshake asks EXP? (ignored by v1 firmware)")
        XCTAssertFalse(s.model.expressionPlugged)

        await mock.simulate(.plugExpression(true, value: 350))
        try await DemoScript.waitUntil("plugged", .seconds(5)) { s.model.expressionPlugged }
        await mock.simulate(.moveExpression(to: 640))
        try await DemoScript.waitUntil("moved", .seconds(5)) { s.model.expression == 640 }

        await s.mapKnob(5, to: .a, param: 3)
        XCTAssertEqual(s.model.expressionKnob.label, "A Tone")
        await s.mapKnob(5, to: .a, param: 9)
        guard case .some(.pedalError("NOPARAM", _)) = s.lastError else { return XCTFail("\(String(describing: s.lastError))") }
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 3), "a refused MAP 5 changes nothing")
        await s.mapKnob(6, to: .a, param: 0)
        guard case .some(.command) = s.lastError else { return XCTFail("knob 6 must be refused locally") }

        s.saveCurrentMapAsPreset()
        XCTAssertEqual(s.knobMapPresets["1-0"]?.count, 5)
        await s.loadEffect(id: 2, into: .a)                 // different pair: no preset → knob 5 stays clear
        try await settle(s)
        XCTAssertNil(s.model.expressionMap)
        XCTAssertTrue(s.console.entries.contains { $0.text == "EV MAP 5 -" })
        await s.loadEffect(id: 1, into: .a)                 // back to the saved pair
        try await settle(s)
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 3))
        XCTAssertTrue(s.currentMapIsSaved)

        await mock.simulate(.plugExpression(false, value: nil))
        try await DemoScript.waitUntil("unplugged", .seconds(5)) { !s.model.expressionPlugged }
        XCTAssertEqual(s.model.expression, 0)
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 3))
    }

    func testBuiltins6To9AndFifthParams() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        XCTAssertEqual(s.model.effects.map(\.id), Array(0...9))
        await s.loadEffect(id: 7, into: .a)                 // EQ: five params, knobs take 0-3
        try await settle(s)
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Low", "A Mid", "A High", "A Level"])
        XCTAssertEqual(s.model.params(in: .a).map(\.name), ["Low", "Mid", "High", "Level", "MidFreq"])
        await s.mapKnob(4, to: .a, param: 4)                // the fifth param through MAP
        XCTAssertEqual(s.model.knobs[3].label, "A MidFreq")
        XCTAssertEqual(s.model.knobs[3].param?.curve, "log")
        await s.loadEffect(id: 9, into: .b)                 // Boost: 3 params, db curve
        try await settle(s)
        XCTAssertEqual(s.model.params(in: .b).first?.curve, "db")
        XCTAssertEqual(s.model.params(in: .b).first?.displayValue(forKnob: 500), "10.0 dB")
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Low", "A Mid", "A High", "B Gain"])
    }

    func testBusyPedalSurfacesAsPedalError() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)
        await mock.simulate(.setBusy(true))
        do {
            try await s.send(.ping)
            XCTFail("expected BUSY")
        } catch let e as SessionError {
            XCTAssertEqual(e, .pedalError(code: "BUSY", text: "try-again"))
        }
    }

    func testCommandsAreSerialised() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        try await settle(s)
        s.clearConsole()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<6 {
                group.addTask { @MainActor in
                    _ = try await s.send(.ping)
                }
            }
            try await group.waitForAll()
        }
        let wire = s.console.entries.filter { $0.direction != .note }.map { "\($0.direction.rawValue)\($0.text)" }
        XCTAssertEqual(wire, Array(repeating: ["→PING", "←PONG"], count: 6).flatMap { $0 },
                       "every PING must be answered before the next one is sent")
    }

    func testSendWhileDisconnectedThrows() async {
        let (s, _) = makeSession()
        do {
            try await s.send(.ping)
            XCTFail("expected notConnected")
        } catch let e as SessionError {
            XCTAssertEqual(e, .notConnected)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testRawSendIsLoggedAndHarmless() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        await s.sendRaw("HELLO")
        try await DemoScript.waitUntil("ERR BADCMD", .seconds(5)) {
            s.console.entries.contains { $0.direction == .rx && $0.text == "ERR BADCMD unknown-command" }
        }
        XCTAssertNil(s.lastError, "an unknown line is a Console experiment, not an app error")
        await s.sendRaw("MAP 3 0 0")
        XCTAssertEqual(s.model.mapping(forKnob: 3), KnobMapping(slot: .a, paramIndex: 0))
    }

    // MARK: Events

    func testEventsUpdateModel() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)

        await mock.simulate(.toggleBypass)
        try await DemoScript.waitUntil("bypass", .seconds(5)) { s.model.bypass }

        await mock.simulate(.tap(tempoMS: 600))
        try await DemoScript.waitUntil("tempo", .seconds(5)) { s.model.tempoMS == 600 }

        await mock.simulate(.turnKnob(4, to: 901))
        try await DemoScript.waitUntil("knob", .seconds(5)) { s.model.value(forKnob: 4) == 901 }

        // Effect changed on the pedal itself: the app must fetch params and map by itself.
        await mock.simulate(.loadEffectOnPedal(slot: .b, id: 5))
        try await DemoScript.waitUntil("Chorus", .seconds(5)) {
            s.model.slot(.b).effectID == 5 && s.model.paramsByEffect[5] != nil && !s.isRefreshing
        }
        XCTAssertEqual(s.model.effectName(in: .b), "Chorus")
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "B Rate"])

        await mock.simulate(.setSwitchMode(.ab))
        try await DemoScript.waitUntil("AB", .seconds(5)) { s.model.switchMode == .ab && !s.model.bypass }
        await mock.simulate(.toggleSlot(.a))
        try await DemoScript.waitUntil("A off", .seconds(5)) { !s.model.slot(.a).isOn }
    }

    func testKnobDriftProducesEvents() async throws {
        let (s, _) = makeSession { $0.knobDrift = true }
        try await connectAndHandshake(s)
        let before = s.model.knobValues
        try await DemoScript.waitUntil("drift", .seconds(5)) { s.model.knobValues != before }
        XCTAssertTrue(s.console.entries.contains { $0.text.hasPrefix("EV KNOB") })
    }

    // MARK: Reconnect

    func testReconnectsAfterLinkLoss() async throws {
        let policy = ReconnectPolicy(enabled: true, maxAttempts: 5, initialDelay: 0.15, maxDelay: 0.3)
        let (s, mock) = makeSession(reconnect: policy)
        try await connectAndHandshake(s)

        await mock.simulate(.dropLink)
        try await DemoScript.waitUntil("drop", .seconds(5)) { !s.isConnected }
        XCTAssertEqual(s.lastError, .transport("simulated link loss"))
        XCTAssertEqual(s.reconnectAttempt, 1)

        try await DemoScript.waitUntil("reconnected", .seconds(8)) { s.isConnected && s.handshake == .complete }
        XCTAssertEqual(s.reconnectAttempt, 0)
        XCTAssertNil(s.reconnectScheduledAt)
        XCTAssertEqual(s.model.effects.count, 10)
    }

    func testReconnectGivesUp() async throws {
        let policy = ReconnectPolicy(enabled: true, maxAttempts: 2, initialDelay: 0.02, maxDelay: 0.05)
        let (s, _) = makeSession(configure: { $0.failConnect = "no radio" }, reconnect: policy)
        s.connect()
        try await DemoScript.waitUntil("gave up", .seconds(8)) {
            s.lastError == .transport("Gave up after 2 reconnect attempts")
        }
        XCTAssertFalse(s.isConnected)
    }

    func testUserDisconnectDoesNotReconnect() async throws {
        let (s, _) = makeSession(reconnect: ReconnectPolicy(enabled: true, maxAttempts: 0, initialDelay: 0.02, maxDelay: 0.05))
        try await connectAndHandshake(s)
        s.disconnect()
        try await DemoScript.waitUntil("disconnected", .seconds(5)) { !s.isConnected }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(s.isConnected)
        XCTAssertNil(s.reconnectScheduledAt)
        XCTAssertEqual(s.handshake, .idle)
        XCTAssertEqual(s.connection, .disconnected(reason: nil))
    }

    // MARK: Custom effects

    func testPrimitivesComeFromThePedal() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        let cat = await s.loadPrimitives()
        XCTAssertEqual(cat.primitives, PrimitiveCatalogue.bundled.primitives)
        XCTAssertEqual(cat.budget, PrimitiveCatalogue.bundled.budget)
        XCTAssertEqual(s.model.primitives?.primitives, cat.primitives)
        XCTAssertTrue(s.console.entries.contains { $0.direction == .tx && $0.text == "PRIMS" })
    }

    func testUploadTryAndKeepGraph() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)
        var progress: [UploadProgress] = []
        let cost = try await s.uploadGraph(GraphExamples.wobbleVerb, id: 100) { progress.append($0) }
        XCTAssertEqual(cost, 58)
        XCTAssertEqual(progress.first?.stage, .preparing)
        XCTAssertEqual(progress.last?.stage, .done(cost: 58))
        XCTAssertTrue(progress.contains { if case .sending = $0.stage { return true } else { return false } })
        XCTAssertTrue(s.model.effects.contains { $0.id == 100 && $0.name == "WobbleVerb" && $0.isCustom && $0.usesTempo })
        let pedal = await mock.pedalState
        XCTAssertEqual(pedal.graphs[100]?.cost, 58)

        try await s.tryGraphOnPedal(GraphExamples.slapback, in: .b)
        try await DemoScript.waitUntil("scratch in B", .seconds(5)) {
            s.model.slot(.b).effectID == PedalProtocol.scratchEffectID && s.model.paramsByEffect[115] != nil && !s.isRefreshing
        }
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "B Time"])
        XCTAssertEqual(s.model.paramsByEffect[115]?.map(\.unit), ["ms", "none", "%"])

        // Trying again while scratch plays in B: the session empties B first, then reloads.
        try await s.tryGraphOnPedal(GraphExamples.autoWah, in: .b)
        try await DemoScript.waitUntil("autowah in B", .seconds(5)) {
            s.model.paramsByEffect[115]?.map(\.name) == ["Sens", "Freq", "Q"] && !s.isRefreshing
        }

        try await s.deleteGraphOnPedal(id: 100)
        XCTAssertFalse(s.model.effects.contains { $0.id == 100 })
    }

    func testUploadRefusalsAreReported() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        var bad = GraphExamples.wobbleVerb
        bad.nodes[1].type = "warp"
        do {
            try await s.uploadGraph(bad, id: 101)
            XCTFail("invalid graph must not be uploaded")
        } catch GraphUploadError.invalidGraph(let problems) {
            XCTAssertFalse(problems.isEmpty)
        }
        XCTAssertFalse(s.console.entries.contains { $0.direction == .tx && $0.text.hasPrefix("UPLOAD 101") },
                       "local validation must stop the upload before any bytes are sent")

        // The pedal refuses an id that is playing.
        try await s.uploadGraph(GraphExamples.tremolo, id: 102)
        await s.loadEffect(id: 102, into: .b)
        try await settle(s)
        do {
            try await s.uploadGraph(GraphExamples.tremolo, id: 102)
            XCTFail("upload to a playing id must be refused")
        } catch GraphUploadError.rejected(let stage, _) {
            XCTAssertEqual(stage, "UPLOAD")
        }
    }

    // MARK: Demo

    func testScriptedDemoRuns() async throws {
        let (s, mock) = makeSession()
        var narration: [String] = []
        try await DemoScript.run(session: s, mock: mock, stepTimeout: .seconds(8)) { narration.append($0) }
        XCTAssertGreaterThanOrEqual(narration.count, 10)
        XCTAssertEqual(s.model.effectName(in: .a), "Delay")
        XCTAssertEqual(s.model.effectName(in: .b), "Reverb")
        XCTAssertEqual(s.model.knobs[1].label, "A Feedback")
        XCTAssertEqual(s.model.value(forKnob: 2), 800)
        XCTAssertEqual(s.model.tempoMS, 500)
        XCTAssertEqual(s.model.switchMode, .bypassTap)
        // v1.1 step: expression pedal was plugged, mapped, swept, unmapped and unplugged.
        XCTAssertTrue(narration.contains { $0.contains("expression pedal") })
        XCTAssertFalse(s.model.expressionPlugged)
        XCTAssertNil(s.model.expressionMap)
        XCTAssertEqual(s.model.expression, 0, "KNOBS?/model report 0 while unplugged")
    }
}
