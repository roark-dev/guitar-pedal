import Foundation

// MARK: - Socket seam

/// What `TCPTransport` needs from a socket. Production uses `NWByteLink` (Network
/// framework); tests use an in-memory link wired to `FakePedalServer`, so framing,
/// reconnect and whole protocol exchanges are tested without touching the network.
public enum ByteLinkEvent: Equatable, Sendable {
    /// The peer accepted the connection.
    case ready
    case data(Data)
    /// Could not connect, or the link broke. `reason` is for humans.
    case failed(String)
    /// The peer closed the connection cleanly.
    case closed
}

public protocol ByteLink: AnyObject, Sendable {
    /// Start connecting; events arrive on any thread, possibly concurrently with calls.
    func start(_ handler: @escaping @Sendable (ByteLinkEvent) -> Void)
    /// `completion` gets an error text, or nil.
    func send(_ data: Data, completion: @escaping @Sendable (String?) -> Void)
    func cancel()
}

public typealias ByteLinkFactory = @Sendable (TCPTransport.Endpoint) -> any ByteLink

// MARK: - Transport

/// `Transport` over a plain TCP socket — the firmware's *virtual pedal*
/// (`firmware/seed3/virtual/virtual_pedal`, default 127.0.0.1:7331). Bytes on the socket
/// are exactly what the Seed3's UART exchanges with the bridge: the same newline-
/// terminated line protocol as over BLE, so `PedalSession` is unchanged. The peer is
/// treated as the pedal end to end; there is no mock behaviour here.
///
/// Differences from BLE that the session/UI should know: there is no ESP32 bridge, so
/// `ESP?` is not answered (`SessionOptions.expectsBridge = false`) and there is no RSSI;
/// a refused connection ("nothing listening") is reported as a disconnect with a reason
/// and the session's `ReconnectPolicy` retries with its usual back-off.
@MainActor
public final class TCPTransport: Transport {

    public struct Endpoint: Hashable, Sendable, CustomStringConvertible {
        public var host: String
        public var port: UInt16
        public init(host: String = TCPTransport.defaultHost, port: UInt16 = TCPTransport.defaultPort) {
            self.host = host
            self.port = port
        }
        public var description: String { "\(host):\(port)" }
        public var isLoopback: Bool { host == "127.0.0.1" || host == "localhost" || host == "::1" }
    }

    public struct Options: Sendable {
        /// Give up on a connection attempt after this long.
        public var connectTimeout: TimeInterval = 5
        public init() {}
    }

    nonisolated public static let defaultHost = "127.0.0.1"
    nonisolated public static let defaultPort: UInt16 = 7331

    nonisolated public let displayName: String
    nonisolated public var consoleTag: String { "TCP" }
    nonisolated public let events: AsyncStream<TransportEvent>
    public let endpoint: Endpoint

    private let options: Options
    private let makeLink: ByteLinkFactory
    private let channel = EventChannel()
    private var link: (any ByteLink)?
    private var state: ConnectionState = .disconnected(reason: nil)
    private var wantConnection = false
    private var connectTimeoutTask: Task<Void, Never>?
    /// Events from a link that was cancelled or replaced are ignored.
    private var generation = 0
    /// Set when the peer announced why it is about to close (virtual_pedal refuses a
    /// second client with one `ERR BUSY` line, then closes).
    private var pendingCloseReason: String?

    /// What the virtual pedal writes before closing a second client's connection.
    nonisolated public static let secondClientRefusal = "ERR BUSY another-client-is-connected"

    /// `linkFactory` defaults to Network.framework; tests pass an in-memory link.
    public init(endpoint: Endpoint = Endpoint(), options: Options = Options(), linkFactory: ByteLinkFactory? = nil) {
        self.endpoint = endpoint
        self.options = options
        self.displayName = "Virtual pedal (\(endpoint))"
        self.events = channel.stream
        if let linkFactory {
            self.makeLink = linkFactory
        } else {
            self.makeLink = { endpoint in Self.systemLink(for: endpoint) }
        }
    }

    public convenience init(host: String, port: UInt16, options: Options = Options()) {
        self.init(endpoint: Endpoint(host: host, port: port), options: options)
    }

    nonisolated static func systemLink(for endpoint: Endpoint) -> any ByteLink {
        #if canImport(Network)
        return NWByteLink(endpoint: endpoint)
        #else
        return UnavailableByteLink(reason: "TCP transport needs Network.framework on this platform")
        #endif
    }

    // MARK: Transport

    public func connect() {
        guard case .disconnected = state else { return }
        wantConnection = true
        setState(.connecting)
        generation += 1
        let gen = generation
        let l = makeLink(endpoint)
        link = l
        l.start { [weak self] event in
            Task { @MainActor [weak self] in self?.handle(event, generation: gen) }
        }
        armConnectTimeout(generation: gen)
    }

    public func disconnect() {
        wantConnection = false
        tearDown(reason: nil)
    }

    public func send(_ data: Data) throws {
        guard state.isConnected, let link else { throw TransportError.notConnected }
        let gen = generation
        link.send(data) { [weak self] error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation else { return }
                self.channel.send(.diagnostic("write failed: \(error)"))
            }
        }
    }

    // MARK: Link events (main actor)

    private func handle(_ event: ByteLinkEvent, generation gen: Int) {
        guard gen == generation else { return }
        switch event {
        case .ready:
            guard state.isConnecting else { return }
            connectTimeoutTask?.cancel()
            connectTimeoutTask = nil
            setState(.connected)
        case .data(let d):
            guard !d.isEmpty else { return }
            if String(decoding: d, as: UTF8.self).contains(Self.secondClientRefusal) {
                pendingCloseReason = "the virtual pedal already has a client (one at a time) — close the other one"
            }
            channel.send(.data(d))
        case .failed(let why):
            let reason = state.isConnecting ? "cannot reach \(endpoint) — \(why)" : why
            tearDown(reason: reason)
        case .closed:
            tearDown(reason: wantConnection ? (pendingCloseReason ?? "connection closed by the pedal") : nil)
        }
    }

    private func armConnectTimeout(generation gen: Int) {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = Task { [weak self, timeout = options.connectTimeout] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, let self, gen == self.generation, self.state.isConnecting else { return }
            self.tearDown(reason: "connect to \(self.endpoint) timed out")
        }
    }

    /// Common exit path: drop the link, report the final state once.
    private func tearDown(reason: String?) {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        generation += 1          // anything the old link still says is stale
        link?.cancel()
        link = nil
        if case .disconnected = state { return }
        setState(.disconnected(reason: reason))
    }

    private func setState(_ s: ConnectionState) {
        state = s
        if s.isConnecting { pendingCloseReason = nil }
        channel.send(.state(s))
    }
}

/// Stand-in where Network.framework does not exist (Linux CI builds of the package).
final class UnavailableByteLink: ByteLink, @unchecked Sendable {
    let reason: String
    init(reason: String) { self.reason = reason }
    func start(_ handler: @escaping @Sendable (ByteLinkEvent) -> Void) { handler(.failed(reason)) }
    func send(_ data: Data, completion: @escaping @Sendable (String?) -> Void) { completion(reason) }
    func cancel() {}
}

// MARK: - Network.framework link

#if canImport(Network)
import Network

/// One `NWConnection`. A `.waiting` state (typically "connection refused" when nothing
/// listens on the port) is reported as a failure and the connection cancelled, so the
/// session's reconnect policy — not Network.framework's silent retry — owns the retry
/// cadence and the user sees why.
final class NWByteLink: ByteLink, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "btpedal.tcp")

    init(endpoint: TCPTransport.Endpoint) {
        let params = NWParameters.tcp
        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true            // one line per write, no Nagle delay on replies
            tcp.connectionTimeout = 5
        }
        let port = NWEndpoint.Port(rawValue: endpoint.port) ?? NWEndpoint.Port(rawValue: TCPTransport.defaultPort)!
        connection = NWConnection(host: NWEndpoint.Host(endpoint.host), port: port, using: params)
    }

    func start(_ handler: @escaping @Sendable (ByteLinkEvent) -> Void) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                handler(.ready)
                self?.receiveLoop(handler)
            case .waiting(let error):
                handler(.failed(Self.describe(error)))
                self?.connection.cancel()
            case .failed(let error):
                handler(.failed(Self.describe(error)))
            case .cancelled:
                handler(.closed)
            case .setup, .preparing:
                break
            @unknown default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func receiveLoop(_ handler: @escaping @Sendable (ByteLinkEvent) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            if let data, !data.isEmpty { handler(.data(data)) }
            if let error {
                handler(.failed(Self.describe(error)))
                return
            }
            if isComplete {
                handler(.closed)
                return
            }
            self?.receiveLoop(handler)
        }
    }

    func send(_ data: Data, completion: @escaping @Sendable (String?) -> Void) {
        connection.send(content: data, completion: .contentProcessed { error in
            completion(error.map(Self.describe))
        })
    }

    func cancel() {
        connection.stateUpdateHandler = nil
        connection.cancel()
    }

    static func describe(_ error: NWError) -> String {
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: return "nothing is listening (is virtual_pedal running?)"
            case .ETIMEDOUT: return "timed out"
            case .EHOSTUNREACH, .ENETUNREACH: return "host unreachable"
            case .ECONNRESET: return "connection reset"
            default: return String(cString: strerror(code.rawValue))
            }
        case .dns: return "name lookup failed"
        case .tls: return "TLS error"
        @unknown default: return error.localizedDescription
        }
    }
}
#endif
