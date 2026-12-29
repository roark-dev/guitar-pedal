import Foundation
import XCTest
@testable import PedalCore

/// End-to-end through `PedalSession` + `MockTransport`: handshake, serialisation of
/// commands, timeouts, events, reconnection and the scripted demo.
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

    // MARK: Handshake

    func testHandshakeFillsTheModel() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertTrue(s.isConnected)
        XCTAssertEqual(s.model.effects.map(\.name), ["Bypass", "Delay", "Tremolo", "Reverb", "Overdrive", "Chorus"])
        XCTAssertEqual(s.model.currentEffectID, 1)
        XCTAssertEqual(s.model.currentEffectName, "Delay")
        XCTAssertEqual(s.model.paramsByEffect[1]?.map(\.name), ["Time", "Feedback", "Mix", "Tone"])
        XCTAssertEqual(s.model.knobMap, [0, 1, 2])
        XCTAssertEqual(s.model.knobValues, [500, 300, 700])
        XCTAssertEqual(s.model.seed3Version?.raw, "1.0.0")
        XCTAssertEqual(s.model.esp32Version?.raw, "0.1.0")
        XCTAssertEqual(s.model.espRSSI, -62)
        XCTAssertEqual(s.linkRSSI, -58)
        XCTAssertTrue(s.model.hasSnapshot)
        XCTAssertEqual(s.model.knobs[1].paramName, "Feedback")
        let tx = s.console.entries.filter { $0.direction == .tx }.map(\.text)
        XCTAssertEqual(tx.first, "PING")
        XCTAssertTrue(tx.contains("FXLIST"))
        XCTAssertTrue(s.console.entries.contains { $0.direction == .rx && $0.text == "PONG" })
        XCTAssertNil(s.lastError)
    }

    func testTinyMTUStillAssembles() async throws {
        let (s, _) = makeSession { $0.mtu = 7 }
        try await connectAndHandshake(s)
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertEqual(s.model.effects.count, 6)
        XCTAssertEqual(s.model.paramsByEffect[1]?.count, 4)
    }

    func testBridgeOnlyIsDegradedNotBroken() async throws {
        let (s, _) = makeSession { $0.pedal.options.seed3Absent = true }
        try await connectAndHandshake(s, timeout: .seconds(15))
        XCTAssertEqual(s.handshake, .degraded(failedSteps: ["PING"]))
        XCTAssertTrue(s.isConnected, "bridge-only must stay connected so the Console works")
        XCTAssertEqual(s.model.espVersion, "0.1.0")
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
        // No reconnect loop after a refusal.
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

    func testLoadEffectRefreshesParamsAndMap() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)
        await s.loadEffect(id: 3)
        try await DemoScript.waitUntil("Reverb params", .seconds(5)) {
            s.model.currentEffectID == 3 && s.model.paramsByEffect[3] != nil && !s.isRefreshing
        }
        XCTAssertEqual(s.model.currentEffectName, "Reverb")
        XCTAssertEqual(s.model.knobMap, [0, 1, 2])
        XCTAssertEqual(s.model.knobs.map(\.paramName), ["Size", "Decay", "Damping"])
        let pedal = await mock.pedalState
        XCTAssertEqual(pedal.effectID, 3)
    }

    func testMapKnobAndPedalError() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        await s.mapKnob(2, toParam: 3)
        XCTAssertEqual(s.model.knobMap, [0, 3, 2])
        XCTAssertEqual(s.model.knobs[1].paramName, "Tone")
        XCTAssertNil(s.lastError)

        await s.mapKnob(2, toParam: 9)
        XCTAssertEqual(s.model.knobMap, [0, 3, 2], "a refused MAP must not change the model")
        guard case .some(.pedalError(let code, _)) = s.lastError else {
            return XCTFail("expected pedal error, got \(String(describing: s.lastError))")
        }
        XCTAssertEqual(code, "NOPARAM")

        await s.mapKnob(9, toParam: 0)
        guard case .some(.command) = s.lastError else {
            return XCTFail("knob 9 must be refused locally")
        }
    }

    func testResetMapReloadsEffect() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
        await s.mapKnob(1, toParam: 3)
        XCTAssertEqual(s.model.knobMap[0], 3)
        await s.resetMapToDefault()
        try await DemoScript.waitUntil("map back to default", .seconds(5)) { s.model.knobMap == [0, 1, 2] }
    }

    func testBusyPedalSurfacesAsPedalError() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)
        await mock.simulate(.setBusy(true))
        do {
            try await s.send(.ping)
            XCTFail("expected BUSY")
        } catch let e as SessionError {
            XCTAssertEqual(e, .pedalError(code: "BUSY", text: "try again"))
        }
    }

    func testCommandsAreSerialised() async throws {
        let (s, _) = makeSession()
        try await connectAndHandshake(s)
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
            s.console.entries.contains { $0.direction == .rx && $0.text == "ERR BADCMD HELLO" }
        }
        XCTAssertNil(s.lastError, "an unknown line is a Console experiment, not an app error")
        // A known command typed into the Console goes through normal matching.
        await s.sendRaw("MAP 3 0")
        XCTAssertEqual(s.model.knobMap[2], 0)
    }

    // MARK: Events

    func testEventsUpdateModel() async throws {
        let (s, mock) = makeSession()
        try await connectAndHandshake(s)

        await mock.simulate(.toggleBypass)
        try await DemoScript.waitUntil("bypass", .seconds(5)) { s.model.bypass }

        await mock.simulate(.tap(tempoMS: 600))
        try await DemoScript.waitUntil("tempo", .seconds(5)) { s.model.tempoMS == 600 }
        XCTAssertEqual(s.model.tempoBPM.map { Int($0.rounded()) }, 100)

        await mock.simulate(.turnKnob(2, to: 901))
        try await DemoScript.waitUntil("knob", .seconds(5)) { s.model.value(forKnob: 2) == 901 }

        // Effect changed on the pedal itself: the app must fetch params and map by itself.
        await mock.simulate(.loadEffectOnPedal(id: 5))
        try await DemoScript.waitUntil("Chorus", .seconds(5)) {
            s.model.currentEffectID == 5 && s.model.paramsByEffect[5] != nil && !s.isRefreshing
        }
        XCTAssertEqual(s.model.currentEffectName, "Chorus")
        XCTAssertEqual(s.model.knobs.map(\.paramName), ["Rate", "Depth", "Mix"])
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
        XCTAssertEqual(s.model.effects.count, 6)
    }

    func testReconnectGivesUp() async throws {
        let policy = ReconnectPolicy(enabled: true, maxAttempts: 2, initialDelay: 0.02, maxDelay: 0.05)
        let (s, mock) = makeSession(configure: { $0.failConnect = "no radio" }, reconnect: policy)
        s.connect()
        try await DemoScript.waitUntil("gave up", .seconds(8)) {
            s.lastError == .transport("Gave up after 2 reconnect attempts")
        }
        XCTAssertFalse(s.isConnected)
        _ = mock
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

    // MARK: Demo

    func testScriptedDemoRuns() async throws {
        let (s, mock) = makeSession()
        var narration: [String] = []
        try await DemoScript.run(session: s, mock: mock, stepTimeout: .seconds(8)) { narration.append($0) }
        XCTAssertGreaterThanOrEqual(narration.count, 8)
        XCTAssertEqual(s.model.currentEffectName, "Delay")
        XCTAssertEqual(s.model.knobs[1].paramName, "Feedback")
        XCTAssertEqual(s.model.value(forKnob: 2), 800)
        XCTAssertEqual(s.model.tempoMS, 500)
    }
}
