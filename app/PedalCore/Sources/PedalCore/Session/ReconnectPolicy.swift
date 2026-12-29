import Foundation

/// How the session reacts when the link drops *without* the user asking.
/// Exponential back-off: 1 s, 2 s, 4 s … capped at `maxDelay`.
public struct ReconnectPolicy: Codable, Hashable, Sendable {
    public var enabled: Bool
    /// 0 = keep trying until the user disconnects.
    public var maxAttempts: Int
    public var initialDelay: TimeInterval
    public var maxDelay: TimeInterval

    public init(enabled: Bool = true, maxAttempts: Int = 0, initialDelay: TimeInterval = 1, maxDelay: TimeInterval = 30) {
        self.enabled = enabled
        self.maxAttempts = maxAttempts
        self.initialDelay = initialDelay
        self.maxDelay = maxDelay
    }

    public static let `default` = ReconnectPolicy()
    public static let off = ReconnectPolicy(enabled: false)

    /// Delay before attempt number `attempt` (1-based).
    public func delay(forAttempt attempt: Int) -> TimeInterval {
        let exp = min(max(attempt - 1, 0), 16)
        return min(initialDelay * pow(2, Double(exp)), maxDelay)
    }

    public func allows(attempt: Int) -> Bool {
        enabled && (maxAttempts == 0 || attempt <= maxAttempts)
    }
}

/// Session-level tuning. Defaults are right for the real pedal; tests shrink them.
public struct SessionOptions: Sendable {
    /// Multiplier on each command's `defaultTimeout` (1.0 = spec defaults).
    public var timeoutScale: Double = 1.0
    /// After a timeout, wait this long before the next command so a late reply cannot
    /// be mistaken for the new command's answer.
    public var quietAfterTimeout: TimeInterval = 0.5
    /// PING retries during the handshake (the first packets after connect can be lost
    /// while notifications are still being enabled).
    public var pingAttempts = 3
    /// Poll `ESP?` for bridge RSSI this often while idle; 0 disables.
    public var espPollInterval: TimeInterval = 10
    /// Refuse to stay connected to a Seed3 with a different protocol major.
    public var enforceVersionCheck = true

    public init() {}

    public static var test: SessionOptions {
        var o = SessionOptions()
        o.timeoutScale = 0.25
        o.quietAfterTimeout = 0.02
        o.espPollInterval = 0
        return o
    }
}

public enum SessionError: Error, Equatable, Sendable, LocalizedError {
    case notConnected
    case timeout(Command)
    case pedalError(code: String, text: String)
    case transport(String)
    case incompatibleFirmware(found: String, needsMajor: Int)
    case command(CommandError)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .notConnected: return "Not connected to a pedal"
        case .timeout(let c): return "No reply to \(c.line)"
        case .pedalError(let code, let text): return text.isEmpty ? "Pedal says \(code)" : "Pedal says \(code): \(text)"
        case .transport(let why): return why
        case .incompatibleFirmware(let found, let major):
            return "Pedal firmware \(found) speaks a different protocol (app needs \(major).x)"
        case .command(let e): return e.errorDescription
        case .cancelled: return "Cancelled"
        }
    }
}

/// Progress of the post-connect handshake (PING → VER? → FXLIST → …).
public enum HandshakeStatus: Equatable, Sendable {
    case idle
    case running(step: String)
    /// Everything answered.
    case complete
    /// Connected, but some steps failed. Typical when only the ESP32 bridge is powered.
    case degraded(failedSteps: [String])
    case incompatible(String)

    public var isFinished: Bool {
        switch self {
        case .complete, .degraded, .incompatible: return true
        case .idle, .running: return false
        }
    }
}
