import Foundation
@testable import PedalCore

/// An in-process stand-in for `firmware/seed3/virtual/virtual_pedal`: accepts
/// `TCPTransport` links (through `ByteLink`), feeds their bytes to the vectors-faithful
/// `MockPedal` — through the simulated ESP32 bridge by default, since the virtual pedal
/// includes the real bridge logic (`ESP?` answered, `VER` augmented) — and writes the
/// replies back whole or cut into arbitrary byte chunks so the client's line assembly is
/// exercised. Refuses a second client with the virtual pedal's exact line. No socket.
final class FakePedalServer: @unchecked Sendable {

    enum Chunking: Sendable {
        /// All reply lines of one request in one delivery.
        case whole
        /// Deliver the reply bytes in pieces of `n` bytes (lines split mid-way).
        case bytes(Int)
    }

    struct Options: Sendable {
        /// `false` = nothing is listening: links fail at once ("connection refused").
        var accept = true
        var chunking: Chunking = .whole
        /// Wall-clock delay before replies leave, like a real process answering.
        var replyDelay: TimeInterval = 0.005
        /// Route through the simulated ESP32 bridge (the virtual pedal does); `false`
        /// models a bare Seed3 UART.
        var bridge = true
        /// One client at a time, like BLE and the virtual pedal.
        var singleClient = true
    }

    static let secondClientRefusal = "ERR BUSY another-client-is-connected"

    private let lock = NSLock()
    private var pedal: MockPedal
    private var bridgeState = MockBridge(mtu: 128)
    private var _options: Options
    private var links: [FakeByteLink] = []
    private var _received: [String] = []
    private var inbound = LineAssembler()
    private let queue = DispatchQueue(label: "fake-pedal-server")

    init(pedal: MockPedal = MockPedal(), options: Options = Options()) {
        self.pedal = pedal
        self._options = options
    }

    var options: Options {
        get { lock.lock(); defer { lock.unlock() }; return _options }
        set { lock.lock(); _options = newValue; lock.unlock() }
    }

    /// Every line the "firmware" has received, in order.
    var received: [String] {
        lock.lock(); defer { lock.unlock() }
        return _received
    }

    var connectionCount: Int {
        lock.lock(); defer { lock.unlock() }
        return links.count
    }

    /// The factory for `TCPTransport(linkFactory:)`.
    var linkFactory: ByteLinkFactory {
        { [unowned self] _ in FakeByteLink(server: self) }
    }

    /// Replace the pedal state (fresh factory pedal between vector runs).
    func reset(pedal newPedal: MockPedal) {
        lock.lock()
        pedal = newPedal
        inbound = LineAssembler()
        bridgeState = MockBridge(mtu: 128)
        lock.unlock()
    }

    /// Simulate the virtual_pedal process quitting: every link sees a clean close.
    func dropAllLinks() {
        lock.lock()
        let victims = links
        links.removeAll()
        lock.unlock()
        for l in victims { l.deliver(.closed) }
    }

    /// Unsolicited line from the pedal (an `EV …` from a footswitch) to every link.
    func push(_ line: String) {
        lock.lock()
        let targets = links
        lock.unlock()
        for l in targets { l.deliver(.data(Data((line + "\n").utf8))) }
    }

    /// Something happens on the pedal itself (footswitch, knob, expression jack…): mutate
    /// the simulated Seed3 and send the events it produces, through the bridge.
    func act(_ action: (inout MockPedal) -> [String]) {
        lock.lock()
        let lines = action(&pedal)
        var out: [String] = []
        if _options.bridge {
            for l in lines { out += bridgeState.fromUART(l) }
        } else {
            out = lines
        }
        let targets = links
        lock.unlock()
        guard !out.isEmpty else { return }
        let data = Data(out.map { $0 + "\n" }.joined().utf8)
        for l in targets { l.deliver(.data(data)) }
    }

    // MARK: Link side

    enum Admission { case accepted, refused, busy }

    fileprivate func accept(_ link: FakeByteLink) -> Admission {
        lock.lock(); defer { lock.unlock() }
        guard _options.accept else { return .refused }
        if _options.singleClient, !links.isEmpty { return .busy }
        links.append(link)
        return .accepted
    }

    fileprivate func remove(_ link: FakeByteLink) {
        lock.lock()
        links.removeAll { $0 === link }
        lock.unlock()
    }

    fileprivate func receive(_ data: Data, from link: FakeByteLink) {
        lock.lock()
        for line in inbound.feed(data) { _received.append(line) }
        var replies: [String]
        if _options.bridge {
            let (toUART, toBLE) = bridgeState.fromBLE(data)
            replies = toBLE
            for line in toUART {
                let fromPedal = line.utf8.count + 1 > PedalProtocol.maxLineBytes
                    ? ["ERR BADCMD line-too-long"] : pedal.handle(line: line)
                for r in fromPedal { replies += bridgeState.fromUART(r) }
            }
        } else {
            replies = pedal.feed(data)
        }
        pedal.settle()
        let opts = _options
        lock.unlock()
        guard !replies.isEmpty else { return }
        let bytes = Data(replies.map { $0 + "\n" }.joined().utf8)
        let pieces: [Data]
        switch opts.chunking {
        case .whole:
            pieces = [bytes]
        case .bytes(let n):
            pieces = stride(from: 0, to: bytes.count, by: max(1, n)).map { bytes.subdata(in: $0..<min($0 + n, bytes.count)) }
        }
        queue.asyncAfter(deadline: .now() + opts.replyDelay) {
            for p in pieces { link.deliver(.data(p)) }
        }
    }
}

/// One accepted (or refused) connection.
final class FakeByteLink: ByteLink, @unchecked Sendable {
    private unowned let server: FakePedalServer
    private let lock = NSLock()
    private var handler: (@Sendable (ByteLinkEvent) -> Void)?
    private var cancelled = false

    init(server: FakePedalServer) {
        self.server = server
    }

    func start(_ handler: @escaping @Sendable (ByteLinkEvent) -> Void) {
        lock.lock()
        self.handler = handler
        lock.unlock()
        // Asynchronous like a real connect; refused when nothing listens.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.005) { [self] in
            switch server.accept(self) {
            case .accepted:
                deliver(.ready)
            case .refused:
                deliver(.failed("nothing is listening (is virtual_pedal running?)"))
            case .busy:
                // virtual_pedal: accepts, writes one ERR line, closes.
                deliver(.ready)
                deliver(.data(Data((FakePedalServer.secondClientRefusal + "\n").utf8)))
                deliver(.closed)
            }
        }
    }

    func send(_ data: Data, completion: @escaping @Sendable (String?) -> Void) {
        lock.lock()
        let dead = cancelled
        lock.unlock()
        guard !dead else {
            completion("link closed")
            return
        }
        server.receive(data, from: self)
        completion(nil)
    }

    func cancel() {
        lock.lock()
        cancelled = true
        handler = nil
        lock.unlock()
        server.remove(self)
    }

    fileprivate func deliver(_ event: ByteLinkEvent) {
        lock.lock()
        let h = handler
        let dead = cancelled
        lock.unlock()
        guard !dead, let h else { return }
        h(event)
    }
}
