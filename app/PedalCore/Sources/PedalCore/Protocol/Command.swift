import Foundation

/// A command the phone can send. `line` is the exact wire text (without `\n`);
/// `encoded()` validates arguments and the 64-byte limit before anything hits the air.
public enum Command: Hashable, Sendable {
    case ping
    /// `VER?`
    case version
    /// `FXLIST`
    case effectList
    /// `PARAMS <fxid>`
    case params(effectID: Int)
    /// `FX <slot> <fxid>` — load an effect into a slot; 0 empties it. The pedal re-applies
    /// its default knob map and reports it with four `EV MAP`s.
    case loadEffect(slot: Slot, id: Int)
    /// `FX?`
    case currentEffects
    /// `ON <slot> <0/1>`
    case setOn(slot: Slot, on: Bool)
    /// `BYP <0/1>` — refused by the pedal in `AB` mode.
    case setBypass(Bool)
    /// `SWMODE <mode>`
    case setSwitchMode(FootswitchMode)
    /// `SWMODE?`
    case switchModeQuery
    /// `TEMPO <ms>` (100–2000)
    case setTempo(ms: Int)
    /// `MAP <knob> <slot> <paramidx>`
    case map(knob: Int, slot: Slot, param: Int)
    /// `MAP <knob> -` — unassign (vectors.json convention).
    case unmap(knob: Int)
    /// `MAP?`
    case mapQuery
    /// `STATE?`
    case state
    /// `KNOBS?`
    case knobs
    /// `ESP?` — answered by the bridge, never forwarded to the Seed3.
    case esp
    /// v1.1: `EXP?` — the expression pedal's plugged state, position and map.
    case expression
    /// `PRIMS` — primitive catalogue for custom effects.
    case primitives
    /// `UPLOAD <id> <name> <bytes>`
    case uploadBegin(id: Int, name: String, bytes: Int)
    /// `DATA <base64 ≤ 48 chars>`
    case uploadData(String)
    /// `COMMIT <crc32 hex>`
    case uploadCommit(crc32: UInt32)
    /// `UPLOAD ABORT`
    case uploadAbort
    /// `DEL <id>`
    case deleteGraph(id: Int)
    /// `GRAPH? <id>`
    case graphQuery(id: Int)
    /// Anything typed into the Console that is not a known command. Sent verbatim;
    /// no reply is awaited (whatever comes back is shown in the Console and, if it is a
    /// recognisable state line, applied to the model).
    case raw(String)

    // MARK: Wire text

    public var line: String {
        switch self {
        case .ping: return "PING"
        case .version: return "VER?"
        case .effectList: return "FXLIST"
        case .params(let id): return "PARAMS \(id)"
        case .loadEffect(let slot, let id): return "FX \(slot.rawValue) \(id)"
        case .currentEffects: return "FX?"
        case .setOn(let slot, let on): return "ON \(slot.rawValue) \(on ? 1 : 0)"
        case .setBypass(let on): return "BYP \(on ? 1 : 0)"
        case .setSwitchMode(let mode): return "SWMODE \(mode.rawValue)"
        case .switchModeQuery: return "SWMODE?"
        case .setTempo(let ms): return "TEMPO \(ms)"
        case .map(let knob, let slot, let param): return "MAP \(knob) \(slot.rawValue) \(param)"
        case .unmap(let knob): return "MAP \(knob) -"
        case .mapQuery: return "MAP?"
        case .state: return "STATE?"
        case .knobs: return "KNOBS?"
        case .esp: return "ESP?"
        case .expression: return "EXP?"
        case .primitives: return "PRIMS"
        case .uploadBegin(let id, let name, let bytes): return "UPLOAD \(id) \(name) \(bytes)"
        case .uploadData(let chunk): return "DATA \(chunk)"
        case .uploadCommit(let crc): return "COMMIT " + CRC32.hex(crc)
        case .uploadAbort: return "UPLOAD ABORT"
        case .deleteGraph(let id): return "DEL \(id)"
        case .graphQuery(let id): return "GRAPH? \(id)"
        case .raw(let text): return text
        }
    }

    /// Validates arguments and length, then returns the bytes to transmit (with `\n`).
    public func encoded() throws -> Data {
        switch self {
        case .params(let id), .loadEffect(_, let id):
            guard id >= 0 else { throw CommandError.invalidArgument("effect id must be >= 0") }
        case .setTempo(let ms):
            guard PedalProtocol.tempoRange.contains(ms) else {
                throw CommandError.invalidArgument("tempo must be \(PedalProtocol.tempoRange.lowerBound)-\(PedalProtocol.tempoRange.upperBound) ms")
            }
        case .map(let knob, _, let param):
            guard PedalProtocol.knobRange.contains(knob) else { throw CommandError.invalidArgument("knob must be 1-5 (5 = expression pedal)") }
            guard param >= 0 else { throw CommandError.invalidArgument("param index must be >= 0") }
        case .unmap(let knob):
            guard PedalProtocol.knobRange.contains(knob) else { throw CommandError.invalidArgument("knob must be 1-5 (5 = expression pedal)") }
        case .uploadBegin(let id, let name, let bytes):
            guard PedalProtocol.customEffectIDs.contains(id) else {
                throw CommandError.invalidArgument("custom effect id must be 100-115")
            }
            guard PedalProtocol.isValidName(name) else { throw CommandError.invalidArgument("name must be [A-Za-z0-9_-]{1,16}") }
            guard PedalProtocol.uploadBytesRange.contains(bytes) else {
                throw CommandError.invalidArgument("graph must be \(PedalProtocol.uploadBytesRange.lowerBound)-\(PedalProtocol.uploadBytesRange.upperBound) bytes")
            }
        case .uploadData(let chunk):
            guard !chunk.isEmpty, chunk.count <= PedalProtocol.uploadChunkChars else {
                throw CommandError.invalidArgument("DATA chunk must be 1-\(PedalProtocol.uploadChunkChars) chars")
            }
            guard chunk.utf8.allSatisfy(Self.isBase64Byte) else {
                throw CommandError.invalidArgument("DATA chunk must be base64")
            }
        case .deleteGraph(let id), .graphQuery(let id):
            guard PedalProtocol.customEffectIDs.contains(id) else {
                throw CommandError.invalidArgument("custom effect id must be 100-115")
            }
        case .raw(let text):
            guard !text.isEmpty else { throw CommandError.invalidArgument("empty line") }
            guard !text.contains("\n"), !text.contains("\r") else {
                throw CommandError.invalidArgument("raw line must not contain line breaks")
            }
            guard text.utf8.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) else {
                throw CommandError.invalidArgument("protocol is printable ASCII only")
            }
        default:
            break
        }
        let bytes = Data((line + "\n").utf8)
        guard bytes.count <= PedalProtocol.maxLineBytes else {
            throw CommandError.tooLong(bytes.count)
        }
        return bytes
    }

    private static func isBase64Byte(_ c: UInt8) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
            || c == 0x2B || c == 0x2F || c == 0x3D
    }

    // MARK: Reply matching

    /// What the session should wait for after sending this command.
    public var expectation: ReplyExpectation {
        switch self {
        case .ping: return .single(keywords: ["PONG"])
        case .version: return .single(keywords: ["VER"])
        case .effectList: return .multi(itemKeywords: ["FXL"])
        case .params: return .multi(itemKeywords: ["PRM", "PRV"])
        case .primitives: return .multi(itemKeywords: ["PRIM", "PORT", "PPAR", "PENUM", "BUDGET"])
        case .loadEffect, .setOn, .setBypass, .setSwitchMode, .setTempo, .map, .unmap,
             .uploadBegin, .uploadData, .uploadCommit, .uploadAbort, .deleteGraph:
            return .single(keywords: ["OK"])
        case .currentEffects: return .single(keywords: ["FX"])
        case .switchModeQuery: return .single(keywords: ["SWMODE"])
        case .mapQuery: return .single(keywords: ["MAPS"])
        case .state: return .single(keywords: ["ST"])
        case .knobs: return .single(keywords: ["KN"])
        case .esp: return .single(keywords: ["ESP"])
        case .expression: return .single(keywords: ["EXP"])
        case .graphQuery: return .single(keywords: ["GRAPH"])
        case .raw: return .none
        }
    }

    /// Multi-line replies get longer to arrive over a 115200 UART behind BLE; COMMIT
    /// makes the pedal parse, compile and write flash.
    public var defaultTimeout: TimeInterval {
        switch self {
        case .uploadCommit: return 6.0
        case .deleteGraph: return 4.0
        case .primitives: return 8.0   // ~80 lines
        default:
            switch expectation {
            case .multi: return 4.0
            case .single: return 2.0
            case .none: return 0
            }
        }
    }

    // MARK: Parsing typed text (Console send box, tests)

    /// Recognises the known command grammar so Console input such as `MAP 2 0 1` goes
    /// through normal reply matching. Anything else becomes `.raw`.
    public init(parsing text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = trimmed.split(separator: " ", omittingEmptySubsequences: true)
        func int(_ i: Int) -> Int? { i < t.count ? Int(t[i]) : nil }
        func slot(_ i: Int) -> Slot? { i < t.count ? Slot(token: t[i]) : nil }
        func flag(_ i: Int) -> Bool? {
            guard i < t.count else { return nil }
            if t[i] == "0" { return false }
            if t[i] == "1" { return true }
            return nil
        }
        let head: String = t.first.map { String($0) } ?? ""
        switch (head, t.count) {
        case ("PING", 1): self = .ping
        case ("VER?", 1): self = .version
        case ("FXLIST", 1): self = .effectList
        case ("PARAMS", 2):
            if let id = int(1) { self = .params(effectID: id) } else { self = .raw(trimmed) }
        case ("FX", 3):
            if let s = slot(1), let id = int(2) { self = .loadEffect(slot: s, id: id) } else { self = .raw(trimmed) }
        case ("FX?", 1): self = .currentEffects
        case ("ON", 3):
            if let s = slot(1), let on = flag(2) { self = .setOn(slot: s, on: on) } else { self = .raw(trimmed) }
        case ("BYP", 2):
            if let on = flag(1) { self = .setBypass(on) } else { self = .raw(trimmed) }
        case ("SWMODE", 2):
            if let m = FootswitchMode(rawValue: String(t[1])) { self = .setSwitchMode(m) } else { self = .raw(trimmed) }
        case ("SWMODE?", 1): self = .switchModeQuery
        case ("TEMPO", 2):
            if let ms = int(1) { self = .setTempo(ms: ms) } else { self = .raw(trimmed) }
        case ("MAP", 4):
            if let k = int(1), let s = slot(2), let p = int(3) { self = .map(knob: k, slot: s, param: p) } else { self = .raw(trimmed) }
        case ("MAP", 3):
            if let k = int(1), t[2] == "-" { self = .unmap(knob: k) } else { self = .raw(trimmed) }
        case ("MAP?", 1): self = .mapQuery
        case ("STATE?", 1): self = .state
        case ("KNOBS?", 1): self = .knobs
        case ("ESP?", 1): self = .esp
        case ("EXP?", 1): self = .expression
        case ("PRIMS", 1): self = .primitives
        case ("UPLOAD", 2):
            if t[1] == "ABORT" { self = .uploadAbort } else { self = .raw(trimmed) }
        case ("UPLOAD", 4):
            if let id = int(1), let bytes = int(3) { self = .uploadBegin(id: id, name: String(t[2]), bytes: bytes) } else { self = .raw(trimmed) }
        case ("DATA", 2): self = .uploadData(String(t[1]))
        case ("COMMIT", 2):
            if let crc = UInt32(t[1], radix: 16) { self = .uploadCommit(crc32: crc) } else { self = .raw(trimmed) }
        case ("DEL", 2):
            if let id = int(1) { self = .deleteGraph(id: id) } else { self = .raw(trimmed) }
        case ("GRAPH?", 2):
            if let id = int(1) { self = .graphQuery(id: id) } else { self = .raw(trimmed) }
        default: self = .raw(trimmed)
        }
    }
}

public enum ReplyExpectation: Hashable, Sendable {
    /// One line whose keyword is in `keywords`, or `ERR`.
    case single(keywords: Set<String>)
    /// Zero or more lines with a keyword in `itemKeywords`, terminated by `END`; or `ERR`.
    case multi(itemKeywords: Set<String>)
    /// Fire and forget.
    case none
}

public enum CommandError: Error, Equatable, Sendable, LocalizedError {
    case invalidArgument(String)
    case tooLong(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidArgument(let why): return "Invalid command: \(why)"
        case .tooLong(let n): return "Line is \(n) bytes; protocol maximum is \(PedalProtocol.maxLineBytes)"
        }
    }
}
