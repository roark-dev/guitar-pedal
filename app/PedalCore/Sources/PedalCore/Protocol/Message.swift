import Foundation

// MARK: - Value types shared by the protocol and the model

/// One row of `FXLIST` (`FXL <id> <name> <nparams> <usesTempo>`).
public struct EffectSummary: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    public let name: String
    public let paramCount: Int
    public let usesTempo: Bool
    /// True for uploaded graphs. The spec's `FXL` grammar has no explicit field, so this
    /// is derived from the id range unless the firmware sends a fifth `0/1` token.
    public let isCustom: Bool
    /// The fifth `FXL` token if the firmware sent one (ambiguity 1); nil when derived.
    public let customFlag: Bool?

    public init(id: Int, name: String, paramCount: Int, usesTempo: Bool, isCustom: Bool? = nil) {
        self.id = id
        self.name = name
        self.paramCount = paramCount
        self.usesTempo = usesTempo
        self.customFlag = isCustom
        self.isCustom = isCustom ?? PedalProtocol.customEffectIDs.contains(id)
    }

    /// The `None` pseudo-effect (id 0).
    public var isNone: Bool { id == PedalProtocol.noEffectID }
}

/// One row of `PARAMS <fxid>` (`PRM <idx> <name> <unit>`).
public struct ParamInfo: Hashable, Sendable, Codable, Identifiable {
    public let index: Int
    public let name: String
    /// Unit token as sent by the firmware (`ms`, `pct`, `Hz`, `dB`, `-` …). The app never
    /// converts knob values into units — it does not know the ranges — so this is a hint.
    public let unit: String

    public var id: Int { index }

    public init(index: Int, name: String, unit: String) {
        self.index = index
        self.name = name
        self.unit = unit
    }
}

/// One `<board> <semver>` pair of a `VER` reply.
public struct VersionEntry: Hashable, Sendable, Codable {
    public let board: String
    public let semver: String

    public init(board: String, semver: String) {
        self.board = board
        self.semver = semver
    }
}

/// `ST <fxA> <onA> <fxB> <onB> <byp> <swmode> <tempo_ms> <m1> <m2> <m3> [<m4>]`.
public struct StateSnapshot: Hashable, Sendable {
    public let effectA: Int
    public let onA: Bool
    public let effectB: Int
    public let onB: Bool
    public let bypass: Bool
    public let switchMode: FootswitchMode
    public let tempoMS: Int
    /// Index 0 = knob 1; nil = unassigned.
    public let map: [KnobMapping?]

    public init(effectA: Int, onA: Bool, effectB: Int, onB: Bool, bypass: Bool,
                switchMode: FootswitchMode, tempoMS: Int, map: [KnobMapping?]) {
        self.effectA = effectA
        self.onA = onA
        self.effectB = effectB
        self.onB = onB
        self.bypass = bypass
        self.switchMode = switchMode
        self.tempoMS = tempoMS
        self.map = map
    }

    public func effect(in slot: Slot) -> Int { slot == .a ? effectA : effectB }
    public func isOn(_ slot: Slot) -> Bool { slot == .a ? onA : onB }
}

/// `GRAPH <id> <bytes> <crc32>` — what the pedal holds for a custom effect id.
public struct GraphInfo: Hashable, Sendable {
    public let id: Int
    public let bytes: Int
    /// Hex as sent (case preserved); compare with `crcMatches`.
    public let crc32: String

    public init(id: Int, bytes: Int, crc32: String) {
        self.id = id
        self.bytes = bytes
        self.crc32 = crc32
    }

    public func crcMatches(_ value: UInt32) -> Bool {
        UInt32(crc32, radix: 16) == value
    }
}

// MARK: - Lines from the pedal

/// A single reply line (pedal → phone, solicited). Multi-line replies arrive as several
/// of these; `ReplyCollector` turns them into one `Reply`.
public enum ReplyLine: Equatable, Sendable {
    case pong
    case version([VersionEntry])
    case effectListItem(EffectSummary)
    case paramItem(ParamInfo)
    case end
    /// `OK` plus whatever the pedal echoed, e.g. `OK FX 0 2` → `["FX", "0", "2"]`.
    case ok(args: [String])
    /// `FX <fxA> <fxB>` — answer to `FX?`.
    case currentEffects(a: Int, b: Int)
    /// `MAPS <m1> <m2> <m3> [<m4>]`.
    case maps([KnobMapping?])
    case state(StateSnapshot)
    /// `KN <v1> <v2> <v3> [<v4>] [<exp>]` — raw values; the model decides which, if
    /// any, trailing value is the expression pedal (see PedalModel.apply).
    case knobs([Int])
    /// `SWMODE <mode>` — answer to `SWMODE?`.
    case switchMode(FootswitchMode)
    /// `ESP <semver> <rssi>` — answered by the bridge itself.
    case esp(version: String, rssi: Int)
    /// `PRIM <type> <cost> <tokens…>` — one (possibly partial) primitive description.
    case primitive(PrimitiveSpec)
    /// `BUDGET <units>` — per-slot cost budget, part of the `PRIMS` reply.
    case budget(Int)
    /// `GRAPH <id> <bytes> <crc32>`.
    case graphInfo(GraphInfo)
    /// `ERR <code> <text>`; `code` is kept as a string so unknown codes survive.
    case error(code: String, text: String)
    /// A well-formed line whose keyword this app does not know. Kept (not dropped) so
    /// the Console shows it and future firmware additions do not look like corruption.
    case unknown(keyword: String, args: [String])

    /// First token of the line, used by `ReplyExpectation` matching.
    public var keyword: String {
        switch self {
        case .pong: return "PONG"
        case .version: return "VER"
        case .effectListItem: return "FXL"
        case .paramItem: return "PRM"
        case .end: return "END"
        case .ok: return "OK"
        case .currentEffects: return "FX"
        case .maps: return "MAPS"
        case .state: return "ST"
        case .knobs: return "KN"
        case .switchMode: return "SWMODE"
        case .esp: return "ESP"
        case .primitive: return "PRIM"
        case .budget: return "BUDGET"
        case .graphInfo: return "GRAPH"
        case .error: return "ERR"
        case .unknown(let keyword, _): return keyword
        }
    }
}

/// Unsolicited `EV …` line.
public enum Event: Equatable, Sendable {
    case effectChanged(slot: Slot, id: Int)
    case slotOn(slot: Slot, on: Bool)
    case bypass(Bool)
    case switchModeChanged(FootswitchMode)
    case mapChanged(knob: Int, mapping: KnobMapping?)
    case tap(tempoMS: Int)
    case knob(knob: Int, value: Int)
    /// UART-only per spec (bridge → Seed3); parsed anyway in case it is ever forwarded.
    case link(Bool)
    case unknown(kind: String, args: [String])
}

/// Result of parsing one complete line.
public enum Message: Equatable, Sendable {
    case reply(ReplyLine)
    case event(Event)
    /// Structurally broken line of a known keyword (wrong arity, non-numeric field…),
    /// or an empty/garbage line. Never thrown — the Console shows it and the session
    /// carries on.
    case malformed(line: String, reason: String)
}

// MARK: - Assembled replies (one per command)

/// The complete answer to one command. Built by `ReplyCollector` from `ReplyLine`s.
public enum Reply: Equatable, Sendable {
    case pong
    case version([VersionEntry])
    case effectList([EffectSummary])
    case params([ParamInfo])
    case ok(args: [String])
    case currentEffects(a: Int, b: Int)
    case maps([KnobMapping?])
    case state(StateSnapshot)
    case knobs([Int])
    case switchMode(FootswitchMode)
    case esp(version: String, rssi: Int)
    case primitives(PrimitiveCatalogue)
    case graphInfo(GraphInfo)
    case error(code: String, text: String)
    /// A single-line reply with a keyword the app does not know (future firmware).
    case unknown(keyword: String, args: [String])

    public var isError: Bool {
        if case .error = self { return true }
        return false
    }

    public var errorText: String? {
        if case .error(let code, let text) = self {
            return text.isEmpty ? code : "\(code): \(text)"
        }
        return nil
    }
}

// MARK: - Semver helper

/// Minimal semver reader: enough to compare majors for the pairing check. Tolerates
/// `v1.2.3`, `1.2`, `1.0.0-beta.1`; refuses anything that does not start with digits.
public struct Semver: Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let raw: String

    public init?(_ text: String) {
        var s = Substring(text)
        if s.hasPrefix("v") || s.hasPrefix("V") { s = s.dropFirst() }
        // Cut pre-release / build metadata.
        if let dash = s.firstIndex(where: { $0 == "-" || $0 == "+" }) { s = s[..<dash] }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard let first = parts.first, let major = Int(first), major >= 0 else { return nil }
        self.major = major
        self.minor = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        self.patch = parts.count > 2 ? (Int(parts[2]) ?? 0) : 0
        self.raw = text
    }

    public var description: String { raw }
}
