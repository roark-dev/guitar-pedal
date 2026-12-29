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
    /// `FX <fxid>` — load an effect; the pedal resets the knob map to that effect's default.
    case loadEffect(id: Int)
    /// `FX?`
    case currentEffect
    /// `MAP <knob> <paramidx>`
    case map(knob: Int, param: Int)
    /// `MAP?`
    case mapQuery
    /// `STATE?`
    case state
    /// `KNOBS?`
    case knobs
    /// `ESP?` — answered by the bridge, never forwarded to the Seed3.
    case esp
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
        case .loadEffect(let id): return "FX \(id)"
        case .currentEffect: return "FX?"
        case .map(let knob, let param): return "MAP \(knob) \(param)"
        case .mapQuery: return "MAP?"
        case .state: return "STATE?"
        case .knobs: return "KNOBS?"
        case .esp: return "ESP?"
        case .raw(let text): return text
        }
    }

    /// Validates arguments and length, then returns the bytes to transmit (with `\n`).
    public func encoded() throws -> Data {
        switch self {
        case .params(let id), .loadEffect(let id):
            guard id >= 0 else { throw CommandError.invalidArgument("effect id must be >= 0") }
        case .map(let knob, let param):
            guard PedalProtocol.knobRange.contains(knob) else {
                throw CommandError.invalidArgument("knob must be 1-4")
            }
            // -1 is how the pedal *reports* "unassigned"; whether `MAP k -1` is accepted
            // to clear a knob is not in the spec, so we allow it on the wire and let the
            // pedal answer ERR if it disagrees (see STATUS.md ambiguities).
            guard param >= PedalProtocol.unassigned else {
                throw CommandError.invalidArgument("param index must be >= -1")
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

    // MARK: Reply matching

    /// What the session should wait for after sending this command.
    public var expectation: ReplyExpectation {
        switch self {
        case .ping: return .single(keywords: ["PONG"])
        case .version: return .single(keywords: ["VER"])
        case .effectList: return .multi(itemKeyword: "FXL")
        case .params: return .multi(itemKeyword: "PRM")
        case .loadEffect, .map: return .single(keywords: ["OK"])
        case .currentEffect: return .single(keywords: ["FX"])
        case .mapQuery: return .single(keywords: ["MAPS"])
        case .state: return .single(keywords: ["ST"])
        case .knobs: return .single(keywords: ["KN"])
        case .esp: return .single(keywords: ["ESP"])
        case .raw: return .none
        }
    }

    /// Multi-line replies get longer to arrive over a 115200 UART behind BLE.
    public var defaultTimeout: TimeInterval {
        switch expectation {
        case .multi: return 4.0
        case .single: return 2.0
        case .none: return 0
        }
    }

    // MARK: Parsing typed text (Console send box, tests)

    /// Recognises the known command grammar so Console input such as `MAP 2 1` goes
    /// through normal reply matching. Anything else becomes `.raw`.
    public init(parsing text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = trimmed.split(separator: " ", omittingEmptySubsequences: true)
        func int(_ i: Int) -> Int? { i < t.count ? Int(t[i]) : nil }
        let head: String = t.first.map { String($0) } ?? ""
        switch (head, t.count) {
        case ("PING", 1): self = .ping
        case ("VER?", 1): self = .version
        case ("FXLIST", 1): self = .effectList
        case ("PARAMS", 2): if let id = int(1) { self = .params(effectID: id) } else { self = .raw(trimmed) }
        case ("FX", 2): if let id = int(1) { self = .loadEffect(id: id) } else { self = .raw(trimmed) }
        case ("FX?", 1): self = .currentEffect
        case ("MAP", 3):
            if let k = int(1), let p = int(2) { self = .map(knob: k, param: p) } else { self = .raw(trimmed) }
        case ("MAP?", 1): self = .mapQuery
        case ("STATE?", 1): self = .state
        case ("KNOBS?", 1): self = .knobs
        case ("ESP?", 1): self = .esp
        default: self = .raw(trimmed)
        }
    }
}

public enum ReplyExpectation: Hashable, Sendable {
    /// One line whose keyword is in `keywords`, or `ERR`.
    case single(keywords: Set<String>)
    /// Zero or more lines with `itemKeyword`, terminated by `END`; or `ERR`.
    case multi(itemKeyword: String)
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
