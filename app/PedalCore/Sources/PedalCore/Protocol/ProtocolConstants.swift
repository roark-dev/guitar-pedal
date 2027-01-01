import Foundation

/// Constants lifted verbatim from `protocol/PROTOCOL.md` (v1 revised) and
/// `protocol/EFFECT_GRAPH.md`. Nothing else in the app spells a UUID or a limit.
public enum PedalProtocol {
    /// Protocol major version this app speaks. The app refuses to pair with a Seed3
    /// whose major is *newer* than this (PROTOCOL.md "Versioning"); pre-1.0 firmware
    /// (0.x, what the vectors ship as) is accepted because the protocol is still v1.
    public static let supportedMajor = 1

    public static func isCompatible(seed3Major: Int) -> Bool {
        seed3Major <= supportedMajor
    }

    /// Curves a parameter range can declare (`PRM`, `PPAR`, exposed params). v1.1 adds
    /// `db` (displayed linearly in dB; the node target receives 10^(dB/20)). Unknown
    /// curves are shown as `lin`.
    public static let curves: Set<String> = ["lin", "log", "exp", "enum", "db"]

    /// `UPLOAD … <bytes>` accepted range (vectors.json: `bytes-must-be-2-4096`).
    public static let uploadBytesRange = 2...4096

    /// Max line length *including* the trailing `\n` (PROTOCOL.md "Framing").
    public static let maxLineBytes = 64

    /// Knob/param values are fixed-point 0.0–1.0 with three decimals.
    public static let valueRange = 0...1000

    /// Knob numbers on the wire: pots 1–4 (Ben's build has four; the protocol allows
    /// three) and, since v1.1, the expression pedal as knob 5. The model takes the pot
    /// count from `KNOBS?` (values before the expression value), so three still works.
    public static let knobRange = 1...5
    public static let defaultKnobCount = 4
    public static let minKnobCount = 3
    /// v1.1: the expression pedal's knob number (`MAP 5`, `EV KNOB 5`, `EV MAP 5`).
    public static let expressionKnob = 5

    /// `TEMPO <ms>` accepted range.
    public static let tempoRange = 100...2000

    /// Effect id meaning "nothing in this slot".
    public static let noEffectID = 0

    /// Custom (uploaded) effects live at these ids; 115 is the composer's scratch id.
    public static let customEffectIDs = 100...115
    public static let scratchEffectID = 115

    /// Names are `[A-Za-z0-9_-]{1,16}`, no spaces.
    public static let nameMaxLength = 16

    /// Unassigned knob token in `MAPS`, `ST`, `EV MAP`.
    public static let unassignedToken = "-"

    /// `DATA <base64>` payload limit (EFFECT_GRAPH.md).
    public static let uploadChunkChars = 48

    /// Graph limits (EFFECT_GRAPH.md "Limits").
    public enum Graph {
        public static let schema = 1
        public static let maxNodes = 12
        public static let maxConnections = 24
        public static let maxExposedParams = 6
        public static let maxDelayMS = 2000.0
    }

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
        case noSlot = "NOSLOT"
        case busy = "BUSY"
        /// Upload rejected; the text carries the reason (EFFECT_GRAPH.md).
        case graph = "GRAPH"
    }
}

/// The two effect slots, in series A → B. Wire values 0 and 1.
public enum Slot: Int, Codable, Hashable, Sendable, CaseIterable, Identifiable, CustomStringConvertible {
    case a = 0
    case b = 1

    public var id: Int { rawValue }
    public var letter: String { self == .a ? "A" : "B" }
    public var description: String { "Slot \(letter)" }
    public var other: Slot { self == .a ? .b : .a }

    /// Parse a wire slot token (`0`/`1`).
    public init?(token: Substring) {
        guard let v = Int(token), let s = Slot(rawValue: v) else { return nil }
        self = s
    }
}

/// Footswitch behaviour (`SWMODE`). Raw values are the wire words.
public enum FootswitchMode: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case bypassTap = "BYPASS_TAP"
    case ab = "AB"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bypassTap: return "Bypass + Tap"
        case .ab: return "A / B"
        }
    }

    /// One line per mode, shown next to the Settings picker.
    public var explanation: String {
        switch self {
        case .bypassTap:
            return "Left switch toggles bypass; right switch taps tempo (hold 1 s to toggle slot B)."
        case .ab:
            return "Left switch toggles slot A, right switch toggles slot B. Bypass is off; tempo comes from the app."
        }
    }
}

/// `slot:param` — one physical knob's assignment. `nil` in the model means unassigned (`-`).
public struct KnobMapping: Hashable, Sendable, Codable, CustomStringConvertible {
    public let slot: Slot
    public let paramIndex: Int

    public init(slot: Slot, paramIndex: Int) {
        self.slot = slot
        self.paramIndex = paramIndex
    }

    /// Wire form, e.g. `1:2`.
    public var token: String { "\(slot.rawValue):\(paramIndex)" }
    public var description: String { token }

    /// Parses `slot:param`. Returns `.some(nil)` for `-`, `nil` for garbage.
    public static func parse(_ token: Substring) -> KnobMapping?? {
        if token == "-" { return .some(nil) }
        let parts = token.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let slot = Slot(token: parts[0]),
              let idx = Int(parts[1]), idx >= 0 else { return nil }
        return .some(KnobMapping(slot: slot, paramIndex: idx))
    }

    public static func token(for mapping: KnobMapping?) -> String {
        mapping?.token ?? PedalProtocol.unassignedToken
    }
}
