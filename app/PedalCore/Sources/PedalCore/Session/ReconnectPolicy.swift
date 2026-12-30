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
    /// The link goes through the ESP32 bridge (BLE): `ESP?` is answered and polled. A
    /// direct link to the Seed3 (the virtual pedal over TCP) has no bridge, so `ESP?`
    /// would only earn `ERR BADCMD`; skip it.
    public var expectsBridge = true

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
        case .pedalError(let code, let text): return PedalErrorText.explain(code: code, text: text)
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

/// Plain-language versions of the firmware's `ERR <CODE> <one-token-reason>` lines
/// (the exact texts are fixed by protocol/vectors.json). Unknown reasons fall back to
/// the raw line so nothing is hidden; the Console always has the original.
public enum PedalErrorText {
    public static func explain(code: String, text: String) -> String {
        let raw = text.isEmpty ? "Pedal says \(code)" : "Pedal says \(code): \(text)"
        switch (code, text) {
        case ("BUSY", "slot-switching"):
            return "The pedal is still switching that slot's effect — try again in a moment."
        case ("BUSY", "effect-loaded-in-a-slot"):
            return "That custom effect is loaded in a slot. Empty the slot (or load another effect) first."
        case ("NOFX", _):
            return "The pedal has no effect with that id. Refresh the effect list."
        case ("NOSLOT", _):
            return "Slot must be A or B."
        case ("NOPARAM", _):
            return "The effect in that slot has no such parameter. The knob keeps its previous assignment."
        case ("BADARG", "tempo-must-be-100-2000-ms"):
            return "Tempo must be between 100 and 2000 ms (30–600 BPM)."
        case ("BADARG", "bypass-forced-off-in-AB-mode"):
            return "Bypass is not available in A/B footswitch mode."
        case ("BADARG", "knob-must-be-1-to-4"):
            return "Knob number must be 1–4."
        case ("BADARG", "id-must-be-100-115"):
            return "Custom effect ids are 100–115 (115 is the scratch slot)."
        case ("BADARG", "crc-mismatch"):
            return "Upload failed: the pedal's checksum does not match. Try again."
        case ("BADARG", "length-mismatch"):
            return "Upload failed: the pedal received fewer bytes than announced. Try again."
        case ("BADARG", "more-data-than-declared"), ("BADARG", "chunk-longer-than-48"),
             ("BADARG", "bad-base64"), ("BADARG", "bad-crc32-hex"), ("BADARG", "bytes-must-be-2-4096"):
            return "Upload rejected by the pedal (\(text)). This is an app bug — please report it with the Console transcript."
        case ("BADARG", "no-upload-in-progress"):
            return "The pedal has no upload in progress (it may have timed out). Start again."
        case ("BADCMD", "line-too-long"):
            return "The pedal refused a line longer than 64 bytes."
        case ("BADCMD", _):
            return "The pedal does not know that command (firmware older than the app?)."
        case ("GRAPH", _):
            return "The pedal rejected the effect graph: \(GraphIssue.describe(reason: text))."
        default:
            return raw
        }
    }
}
