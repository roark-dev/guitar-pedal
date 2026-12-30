import Foundation

/// Link state as seen by the session and the UI.
public enum ConnectionState: Equatable, Sendable {
    /// `reason` is nil for a clean, user-requested disconnect; otherwise a short
    /// human-readable explanation ("link lost", "connect timed out", "Bluetooth off"…).
    case disconnected(reason: String?)
    case connecting
    case connected

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .disconnected(nil): return "Disconnected"
        case .disconnected(let reason?): return "Disconnected — \(reason)"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        }
    }
}

/// Everything a transport can tell the session. Delivered on a single `AsyncStream`
/// so there is exactly one place where ordering matters.
public enum TransportEvent: Equatable, Sendable {
    case state(ConnectionState)
    /// Raw bytes as they arrived. Lines are *not* assembled here: BLE splits them at the
    /// MTU, so `PedalSession` runs a `LineAssembler` over this stream.
    case data(Data)
    /// Link quality from the radio (CoreBluetooth `readRSSI`). The mock fakes one.
    case rssi(Int)
    /// Non-fatal diagnostic the Console should show (a write that failed, a
    /// characteristic that was missing…). Fatal problems come as `.state(.disconnected)`.
    case diagnostic(String)
}

/// A byte pipe with connection state. Two implementations: `MockTransport` (simulated
/// pedal, runs anywhere) and `BLETransport` (CoreBluetooth, Apple platforms only).
///
/// Contract:
///  * `events` is a single-consumer stream that lives as long as the transport. The
///    session is the only consumer; UI observes the session, never the transport.
///  * `connect()` only *starts* connecting. The outcome arrives as `.state(...)` events.
///    Calling it while connected or connecting is a no-op.
///  * `disconnect()` is idempotent and always results in `.state(.disconnected(nil))`.
///  * `send` may be called only while connected; it throws otherwise. The transport is
///    responsible for chunking to its MTU; the caller guarantees `data` is one complete
///    line of at most 64 bytes.
public protocol Transport: AnyObject, Sendable {
    /// Shown in the UI, e.g. "Simulator" or "BTPedal-3F2A".
    var displayName: String { get }
    /// Two to four capitals stamped on Console lines: "BLE", "TCP", "DEMO".
    var consoleTag: String { get }
    var events: AsyncStream<TransportEvent> { get }

    func connect() async
    func disconnect() async
    func send(_ data: Data) async throws
}

public extension Transport {
    var consoleTag: String { "LINK" }
}

public enum TransportError: Error, Equatable, Sendable, LocalizedError {
    case notConnected
    case writeFailed(String)
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected: return "Not connected"
        case .writeFailed(let why): return "Write failed: \(why)"
        case .unavailable(let why): return why
        }
    }
}

/// Helper so transports can hand out a stream and keep its continuation, without each
/// one repeating the `AsyncStream.makeStream` dance.
public struct EventChannel: Sendable {
    public let stream: AsyncStream<TransportEvent>
    public let continuation: AsyncStream<TransportEvent>.Continuation

    public init(bufferingNewest limit: Int = 4096) {
        // Buffer generously: knob events can burst and the consumer may be mid-await.
        let (stream, continuation) = AsyncStream<TransportEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(limit)
        )
        self.stream = stream
        self.continuation = continuation
    }

    public func send(_ event: TransportEvent) {
        continuation.yield(event)
    }
}
