import Foundation
import XCTest
@testable import PedalCore

/// `TCPTransport` (the virtual-pedal link) against the in-process `FakePedalServer`:
/// framing across arbitrary chunks, connect refusal and reconnect, peer close, a full
/// session handshake without a bridge, and the official request vectors sent over the
/// transport. No socket is opened; the last test optionally uses a real loopback
/// listener and skips itself where that is not possible.
@MainActor
final class TCPTransportTests: XCTestCase {

    private var sessions: [PedalSession] = []

    override func tearDown() async throws {
        for s in sessions { s.shutdown() }
        sessions.removeAll()
    }

    private func makeSession(server: FakePedalServer, reconnect: ReconnectPolicy = .off,
                             expectsBridge: Bool = true,
                             endpoint: TCPTransport.Endpoint = TCPTransport.Endpoint()) -> (PedalSession, TCPTransport) {
        var options = SessionOptions.test
        options.expectsBridge = expectsBridge
        let transport = TCPTransport(endpoint: endpoint, linkFactory: server.linkFactory)
        let s = PedalSession(transport: transport, options: options, reconnectPolicy: reconnect)
        sessions.append(s)
        return (s, transport)
    }

    /// Collect the transport's events into arrays we can assert on.
    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _states: [ConnectionState] = []
        private var _lines: [String] = []
        private var _diagnostics: [String] = []
        private var assembler = LineAssembler()
        func take(_ e: TransportEvent) {
            lock.lock(); defer { lock.unlock() }
            switch e {
            case .state(let s): _states.append(s)
            case .data(let d): _lines += assembler.feed(d)
            case .diagnostic(let t): _diagnostics.append(t)
            case .rssi: break
            }
        }
        var states: [ConnectionState] { lock.lock(); defer { lock.unlock() }; return _states }
        var lines: [String] { lock.lock(); defer { lock.unlock() }; return _lines }
        var diagnostics: [String] { lock.lock(); defer { lock.unlock() }; return _diagnostics }
    }

    private func record(_ t: TCPTransport) -> Recorder {
        let r = Recorder()
        Task.detached { for await e in t.events { r.take(e) } }
        return r
    }

    private func wait(_ what: String, _ timeout: Duration = .seconds(5), _ cond: @escaping @MainActor () -> Bool) async throws {
        try await DemoScript.waitUntil(what, timeout, cond)
    }

    // MARK: Transport alone

    func testDisplayNameTagAndDefaults() {
        let t = TCPTransport()
        XCTAssertEqual(t.endpoint, TCPTransport.Endpoint(host: "127.0.0.1", port: 7331))
        XCTAssertEqual(t.displayName, "Virtual pedal (127.0.0.1:7331)")
        XCTAssertEqual(t.consoleTag, "TCP")
        XCTAssertTrue(t.endpoint.isLoopback)
        XCTAssertFalse(TCPTransport.Endpoint(host: "192.168.1.20", port: 7331).isLoopback)
    }

    func testConnectSendAndFramingAcrossChunks() async throws {
        let server = FakePedalServer(options: .init(chunking: .bytes(5)))
        let t = TCPTransport(linkFactory: server.linkFactory)
        let r = record(t)
        t.connect()
        try await wait("connected") { r.states.last == .connected }
        XCTAssertEqual(r.states, [.connecting, .connected])

        try t.send(Data("PING\n".utf8))
        try await wait("PONG") { r.lines == ["PONG"] }
        // Two lines in one write; multi-line reply cut into 5-byte pieces reassembles.
        try t.send(Data("VER?\nFXLIST\n".utf8))
        try await wait("FXL") { r.lines.last == "END" }
        XCTAssertEqual(r.lines[1], "VER seed3 \(V1Effects.seed3Version) esp32 \(V1Effects.esp32Version)",
                       "the virtual pedal includes the bridge, which appends its version")
        XCTAssertTrue(r.lines.contains("FXL 1 Delay 4 1"))
        XCTAssertEqual(server.received, ["PING", "VER?", "FXLIST"])

        t.disconnect()
        try await wait("disconnected") { r.states.last == .disconnected(reason: nil) }
        XCTAssertEqual(server.connectionCount, 0)
        XCTAssertThrowsError(try t.send(Data("PING\n".utf8))) { XCTAssertEqual($0 as? TransportError, .notConnected) }
        // Idempotent.
        t.disconnect()
        XCTAssertEqual(r.states.filter { $0 == .disconnected(reason: nil) }.count, 1)
    }

    func testRefusedConnectionSaysWhy() async throws {
        let server = FakePedalServer(options: .init(accept: false))
        let t = TCPTransport(endpoint: .init(host: "127.0.0.1", port: 7331), linkFactory: server.linkFactory)
        let r = record(t)
        t.connect()
        try await wait("refused") { r.states.count == 2 }
        XCTAssertEqual(r.states[0], .connecting)
        XCTAssertEqual(r.states[1], .disconnected(reason: "cannot reach 127.0.0.1:7331 — nothing is listening (is virtual_pedal running?)"))
        // The next connect is a fresh attempt once the server is up.
        server.options.accept = true
        t.connect()
        try await wait("connected") { r.states.last == .connected }
    }

    func testConnectTimeout() async throws {
        // A link that never answers.
        final class SilentLink: ByteLink, @unchecked Sendable {
            func start(_ handler: @escaping @Sendable (ByteLinkEvent) -> Void) {}
            func send(_ data: Data, completion: @escaping @Sendable (String?) -> Void) { completion(nil) }
            func cancel() {}
        }
        var options = TCPTransport.Options()
        options.connectTimeout = 0.1
        let t = TCPTransport(options: options, linkFactory: { _ in SilentLink() })
        let r = record(t)
        t.connect()
        try await wait("timeout") { r.states.count == 2 }
        XCTAssertEqual(r.states[1], .disconnected(reason: "connect to 127.0.0.1:7331 timed out"))
    }

    func testPeerCloseIsLinkLost() async throws {
        let server = FakePedalServer()
        let t = TCPTransport(linkFactory: server.linkFactory)
        let r = record(t)
        t.connect()
        try await wait("connected") { r.states.last == .connected }
        server.dropAllLinks()
        try await wait("closed") { r.states.count == 3 }
        XCTAssertEqual(r.states[2], .disconnected(reason: "connection closed by the pedal"))
    }

    func testSecondClientIsRefusedWithAReason() async throws {
        let server = FakePedalServer()
        let first = TCPTransport(linkFactory: server.linkFactory)
        let r1 = record(first)
        first.connect()
        try await wait("first connected") { r1.states.last == .connected }

        let second = TCPTransport(linkFactory: server.linkFactory)
        let r2 = record(second)
        second.connect()
        try await wait("second refused") { r2.states.count == 3 }
        XCTAssertEqual(r2.states[1], .connected, "the virtual pedal accepts, answers, closes")
        XCTAssertEqual(r2.lines, [TCPTransport.secondClientRefusal])
        XCTAssertEqual(r2.states[2], .disconnected(reason: "the virtual pedal already has a client (one at a time) — close the other one"))
        XCTAssertEqual(r1.states.last, .connected, "the first client is untouched")
        first.disconnect()
        try await wait("first gone") { server.connectionCount == 0 }
        second.connect()
        try await wait("second connected") { r2.states.last == .connected }
    }

    func testUnsolicitedEventsArrive() async throws {
        let server = FakePedalServer()
        let t = TCPTransport(linkFactory: server.linkFactory)
        let r = record(t)
        t.connect()
        try await wait("connected") { r.states.last == .connected }
        server.push("EV KNOB 2 640")
        server.push("EV TAP 500")
        try await wait("events") { r.lines.count == 2 }
        XCTAssertEqual(r.lines, ["EV KNOB 2 640", "EV TAP 500"])
    }

    // MARK: Through the session

    func testSessionHandshakeLikeTheVirtualPedal() async throws {
        let server = FakePedalServer(options: .init(chunking: .bytes(7)))
        let (s, _) = makeSession(server: server)
        s.connect()
        try await wait("handshake", .seconds(8)) { s.handshake.isFinished }
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertTrue(s.isConnected)
        XCTAssertEqual(s.model.effects.count, 10)
        XCTAssertEqual(s.model.slot(.a).effectID, 1)
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "A Tone"])
        XCTAssertEqual(s.model.seed3Version?.raw, V1Effects.seed3Version)
        XCTAssertEqual(s.model.esp32Version?.raw, V1Effects.esp32Version, "the virtual pedal's bridge answers ESP? and augments VER")
        XCTAssertEqual(s.model.espRSSI, -61)
        XCTAssertEqual(server.received.prefix(7), ["PING", "ESP?", "VER?", "FXLIST", "STATE?", "KNOBS?", "EXP?"])
        // Console lines carry the transport tag both ways.
        let tx = s.console.entries.first { $0.direction == .tx }
        let rx = s.console.entries.first { $0.direction == .rx }
        XCTAssertEqual(tx?.tag, "TCP")
        XCTAssertEqual(rx?.tag, "TCP")
        XCTAssertTrue(s.console.transcript.contains("[TCP] → PING"))
        XCTAssertTrue(s.console.transcript.contains("[TCP] ← PONG"))

        // Commands and events behave exactly as over BLE.
        await s.loadEffect(id: 3, into: .b)
        try await wait("B loaded") { s.model.slot(.b).effectID == 3 && !s.isRefreshing }
        XCTAssertEqual(s.model.knobs.map(\.label), ["A Time", "A Feedback", "A Mix", "B Size"])
        server.push("EV KNOB 1 123")
        try await wait("knob") { s.model.value(forKnob: 1) == 123 }
    }

    func testSessionHandshakeOnABareUARTLink() async throws {
        // A future direct Seed3 link (no bridge): ESP? is skipped, VER has no esp32 pair.
        let server = FakePedalServer(options: .init(bridge: false))
        let (s, _) = makeSession(server: server, expectsBridge: false)
        s.connect()
        try await wait("handshake", .seconds(8)) { s.handshake.isFinished }
        XCTAssertEqual(s.handshake, .complete)
        XCTAssertNil(s.model.esp32Version)
        XCTAssertFalse(server.received.contains("ESP?"))
        XCTAssertEqual(server.received.prefix(6), ["PING", "VER?", "FXLIST", "STATE?", "KNOBS?", "EXP?"])
    }

    /// v1.1 over the virtual-pedal link: plug an expression pedal in, MAP 5, sweep it,
    /// five-token MAP?/STATE?, FX clearing it and the saved map restoring it, unplug, EXP?.
    func testExpressionPedalOverTCP() async throws {
        let server = FakePedalServer(options: .init(chunking: .bytes(9)))
        let (s, _) = makeSession(server: server)
        s.connect()
        try await wait("handshake", .seconds(8)) { s.handshake == .complete }
        XCTAssertFalse(s.model.expressionPlugged)
        XCTAssertNil(s.model.expressionMap)
        XCTAssertEqual(s.model.knobsWithExpression.count, 4)

        server.act { $0.plugExpression(true, value: 350) }          // EV EXP 1
        try await wait("plugged") { s.model.expressionPlugged }
        XCTAssertEqual(s.model.knobsWithExpression.count, 5)
        XCTAssertEqual(s.model.expressionKnob.label, "Unassigned", "the default map never assigns knob 5")

        await s.mapKnob(PedalProtocol.expressionKnob, to: .a, param: 2)   // MAP 5 0 2
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 2))
        XCTAssertEqual(s.model.expressionKnob.label, "A Mix")
        XCTAssertTrue(server.received.contains("MAP 5 0 2"))

        for v in [100, 400, 900] { server.act { $0.turnKnob(PedalProtocol.expressionKnob, to: v) } }   // EV KNOB 5 …
        try await wait("sweep") { s.model.expression == 900 }
        XCTAssertEqual(s.model.knobValues.count, 4, "the sweep never grows the pot count")

        // Five-token replies: the model keeps four pots and the expression map.
        let st = try await s.send(.state)
        if case .state(let snap) = st { XCTAssertEqual(snap.map.count, 5) } else { XCTFail("\(st)") }
        XCTAssertEqual(s.model.knobCount, 4)
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 2))
        let kn = try await s.send(.knobs)
        XCTAssertEqual(kn, .knobs([500, 500, 500, 500, 900]))

        // FX clears knob 5 ("EV MAP 5 -"); the saved map for this pair puts it back.
        s.saveCurrentMapAsPreset()
        await s.loadEffect(id: PedalProtocol.noEffectID, into: .b)   // same pair "1-0", map reset
        try await wait("settled", .seconds(8)) { !s.isRefreshing && s.busyCommand == nil }
        XCTAssertTrue(s.console.entries.contains { $0.text == "EV MAP 5 -" })
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 2), "re-sent from the saved map")
        XCTAssertTrue(s.currentMapIsSaved)

        server.act { $0.plugExpression(false) }                    // EV EXP 0
        try await wait("unplugged") { !s.model.expressionPlugged }
        XCTAssertEqual(s.model.expression, 0)
        XCTAssertEqual(s.model.expressionMap, KnobMapping(slot: .a, paramIndex: 2), "still mapped while unplugged")
        XCTAssertEqual(s.model.knobsWithExpression.count, 5, "row stays while mapped")

        let exp = try await s.send(.expression)
        XCTAssertEqual(exp, .expression(plugged: false, value: 0, mapping: KnobMapping(slot: .a, paramIndex: 2)))
        await s.unmapKnob(PedalProtocol.expressionKnob)
        XCTAssertNil(s.model.expressionMap)
        XCTAssertEqual(s.model.knobsWithExpression.count, 4)
        XCTAssertTrue(s.console.transcript.contains("[TCP] ← EXP 0 0 0:2"))
    }

    func testSessionReconnectsWhenTheVirtualPedalRestarts() async throws {
        let server = FakePedalServer()
        let policy = ReconnectPolicy(enabled: true, maxAttempts: 5, initialDelay: 0.1, maxDelay: 0.2)
        let (s, _) = makeSession(server: server, reconnect: policy)
        s.connect()
        try await wait("handshake", .seconds(8)) { s.handshake == .complete }

        server.dropAllLinks()                       // virtual_pedal quit
        try await wait("lost") { !s.isConnected }
        XCTAssertEqual(s.connection, .disconnected(reason: "connection closed by the pedal"))
        XCTAssertNotNil(s.reconnectScheduledAt)
        server.options.accept = false               // …and is not back yet
        try await wait("retrying", .seconds(5)) { s.reconnectAttempt >= 2 }
        server.options.accept = true                // restarted
        try await wait("reconnected", .seconds(8)) { s.isConnected && s.handshake == .complete }
        XCTAssertEqual(s.reconnectAttempt, 0)
        XCTAssertEqual(s.model.effects.count, 10)
    }

    func testSessionGivesUpWhenNothingListens() async throws {
        let server = FakePedalServer(options: .init(accept: false))
        let policy = ReconnectPolicy(enabled: true, maxAttempts: 2, initialDelay: 0.02, maxDelay: 0.05)
        let (s, _) = makeSession(server: server, reconnect: policy)
        s.connect()
        try await wait("gave up", .seconds(8)) { s.lastError == .transport("Gave up after 2 reconnect attempts") }
        XCTAssertFalse(s.isConnected)
        XCTAssertTrue(s.console.entries.contains { $0.text.contains("nothing is listening") })
    }

    // MARK: Official vectors over the transport

    func testRequestVectorsOverTCP() async throws {
        let (v, _) = try VectorTests.loadVectors()
        let catalogue = try VectorTests.loadCatalogue()
        // Vectors describe the Seed3's UART replies, so talk to the pedal without the bridge.
        let server = FakePedalServer(options: .init(chunking: .bytes(3), bridge: false))
        let t = TCPTransport(linkFactory: server.linkFactory)
        let r = record(t)
        t.connect()
        try await wait("connected") { r.states.last == .connected }

        var checked = 0
        for req in v.requests where req.setup == nil && req.knobs == nil && req.exp == nil {
            // Fresh factory pedal per vector, like the firmware tests do.
            server.reset(pedal: VectorTests.factoryPedal(v, catalogue: catalogue))
            let before = r.lines.count
            let expected = req.out.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
                + (req.events ?? []).map { String($0.dropLast()) }
            try t.send(Data((req.in + "\n").utf8))
            try await wait("reply to \(req.name)") { r.lines.count >= before + expected.count }
            XCTAssertEqual(Array(r.lines[before...]), expected, "vector '\(req.name)' over TCP")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 10)
    }

    // MARK: Real loopback socket (skipped where a listener cannot be created)

    #if canImport(Network)
    func testLoopbackSocketRoundTrip() async throws {
        let listener = try LoopbackEchoPedal()
        guard let port = await listener.start() else {
            throw XCTSkip("could not bind a loopback listener in this environment")
        }
        defer { listener.stop() }
        let t = TCPTransport(endpoint: .init(host: "127.0.0.1", port: port))
        let r = record(t)
        t.connect()
        try await wait("connected", .seconds(5)) { r.states.last == .connected }
        try t.send(Data("PING\n".utf8))
        try t.send(Data("VER?\n".utf8))
        try await wait("replies", .seconds(5)) { r.lines.count >= 2 }
        XCTAssertEqual(r.lines[0], "PONG")
        XCTAssertTrue(r.lines[1].hasPrefix("VER seed3"))
        t.disconnect()
        try await wait("disconnected") { r.states.last == .disconnected(reason: nil) }
    }
    #endif
}

#if canImport(Network)
import Network

/// A real TCP listener on an ephemeral loopback port answering with `MockPedal`, to
/// prove `NWByteLink` end to end.
final class LoopbackEchoPedal: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "loopback-pedal")
    private let lock = NSLock()
    private var pedal = MockPedal()
    private var connections: [NWConnection] = []

    init() throws {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        listener = try NWListener(using: params, on: .any)
    }

    func start() async -> UInt16? {
        await withCheckedContinuation { (cont: CheckedContinuation<UInt16?, Never>) in
            let done = Locked(false)
            listener.newConnectionHandler = { [weak self] c in self?.serve(c) }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, !done.value else { return }
                switch state {
                case .ready:
                    done.value = true
                    cont.resume(returning: self.listener.port?.rawValue)
                case .failed, .cancelled:
                    done.value = true
                    cont.resume(returning: nil)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
        lock.lock()
        let cs = connections
        connections.removeAll()
        lock.unlock()
        cs.forEach { $0.cancel() }
    }

    private func serve(_ c: NWConnection) {
        lock.lock()
        connections.append(c)
        lock.unlock()
        c.start(queue: queue)
        receive(c)
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.lock.lock()
                let replies = self.pedal.feed(data)
                self.pedal.settle()
                self.lock.unlock()
                if !replies.isEmpty {
                    c.send(content: Data(replies.map { $0 + "\n" }.joined().utf8), completion: .contentProcessed { _ in })
                }
            }
            if error == nil, !complete { self.receive(c) }
        }
    }

    private final class Locked<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var v: T
        init(_ v: T) { self.v = v }
        var value: T {
            get { lock.lock(); defer { lock.unlock() }; return v }
            set { lock.lock(); v = newValue; lock.unlock() }
        }
    }
}
#endif
