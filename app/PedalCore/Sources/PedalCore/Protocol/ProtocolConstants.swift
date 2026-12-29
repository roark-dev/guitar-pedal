import Foundation

/// Constants lifted verbatim from `protocol/PROTOCOL.md` (v1). Nothing in the app
/// should spell a UUID or a limit anywhere else.
public enum PedalProtocol {
    /// Protocol major version this app speaks. The app refuses to pair across a
    /// major mismatch of the Seed3 firmware (PROTOCOL.md "Versioning").
    public static let supportedMajor = 1

    /// Max line length *including* the trailing `\n` (PROTOCOL.md "Framing").
    public static let maxLineBytes = 64

    /// Knob/param values are fixed-point 0.0–1.0 with three decimals.
    public static let valueRange = 0...1000

    /// Physical knobs 1–3, optionally 4.
    public static let knobRange = 1...4
    public static let defaultKnobCount = 3

    /// `-1` means "unassigned" in `MAPS` / `ST`.
    public static let unassigned = -1

    /// Names are `[A-Za-z0-9_-]{1,16}`, no spaces.
    public static let nameMaxLength = 16

    public static func isValidName(_ s: Substring) -> Bool {
        guard !s.isEmpty, s.utf8.count <= nameMaxLength else { return false }
        return s.utf8.allSatisfy { c in
            (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
                || c == 0x5F || c == 0x2D
        }
    }

    public static func isValidName(_ s: String) -> Bool { isValidName(Substring(s)) }

    /// Nordic UART Service, as advertised by the ESP32-C3 bridge.
    public enum NUS {
        public static let service = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
        /// Phone writes here (Write / Write Without Response).
        public static let rx = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
        /// Phone subscribes here (Notify).
        public static let tx = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"
        /// Advertised name prefix; suffix is last 4 hex of the MAC.
        public static let namePrefix = "BTPedal-"
        /// MTU the bridge requests; we never assume it was granted.
        public static let requestedMTU = 128
    }

    /// Error codes the pedal may send in `ERR <code> <text>`.
    public enum ErrorCode: String, Sendable, CaseIterable {
        case badCommand = "BADCMD"
        case badArgument = "BADARG"
        case noEffect = "NOFX"
        case noParam = "NOPARAM"
        case busy = "BUSY"
    }
}
