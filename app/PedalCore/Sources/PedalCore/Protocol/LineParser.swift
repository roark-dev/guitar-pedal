import Foundation

/// Parses one complete line (no terminator) into a `Message`. Pure function; never throws.
///
/// Policy, chosen so firmware bugs surface in the Console instead of crashing or being
/// silently swallowed:
///  * **Structure is strict**: wrong arity, non-integer where an integer is required, an
///    invalid name, or a knob number outside 1–4 make the line `.malformed`.
///  * **Ranges are lenient**: a knob value of 1001 still parses; the model clamps.
///  * **Unknown keywords are preserved** (`ReplyLine.unknown` / `Event.unknown`).
///  * Keywords are case-sensitive, as the spec says — `pong` is unknown, not PONG.
public enum LineParser {

    public static func parse(_ rawLine: String) -> Message {
        // The assembler already strips "\r\n", but the parser is also used directly on
        // strings from tests, the Console send box and vectors.
        var line = Substring(rawLine)
        while let last = line.last, last == "\r" || last == "\n" { line = line.dropLast() }

        // "Tokens separated by single spaces" — we tolerate runs of spaces on input.
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true)
        guard let keyword = tokens.first else {
            return .malformed(line: rawLine, reason: "empty line")
        }
        let args = Array(tokens.dropFirst())

        if keyword == "EV" {
            return parseEvent(args: args, rawLine: rawLine)
        }
        return parseReply(keyword: keyword, args: args, rawLine: rawLine)
    }

    // MARK: Replies

    private static func parseReply(keyword: Substring, args: [Substring], rawLine: String) -> Message {
        func bad(_ reason: String) -> Message { .malformed(line: rawLine, reason: reason) }

        switch keyword {
        case "PONG":
            guard args.isEmpty else { return bad("PONG takes no arguments") }
            return .reply(.pong)

        case "VER":
            // `VER seed3 <semver> esp32 <semver>`; the bridge appends its pair, so accept
            // any number of (board, semver) pairs in any order — and zero pairs, which is
            // what a bare Seed3 reply looks like if the bridge ever stops appending.
            guard args.count % 2 == 0 else { return bad("VER needs <board> <semver> pairs") }
            var entries: [VersionEntry] = []
            var i = 0
            while i < args.count {
                guard PedalProtocol.isValidName(args[i]) else { return bad("VER board name invalid") }
                entries.append(VersionEntry(board: String(args[i]), semver: String(args[i + 1])))
                i += 2
            }
            return .reply(.version(entries))

        case "FXL":
            guard args.count == 3 else { return bad("FXL needs <id> <name> <nparams>") }
            guard let id = Int(args[0]), id >= 0 else { return bad("FXL id must be a non-negative integer") }
            guard PedalProtocol.isValidName(args[1]) else { return bad("FXL name invalid") }
            guard let n = Int(args[2]), n >= 0 else { return bad("FXL nparams must be a non-negative integer") }
            return .reply(.effectListItem(EffectSummary(id: id, name: String(args[1]), paramCount: n)))

        case "PRM":
            // Spec: `PRM <idx> <name> <unit>`. A missing unit is tolerated (unit = "")
            // because a parameter row is still useful without it; see STATUS.md.
            guard args.count == 2 || args.count == 3 else { return bad("PRM needs <idx> <name> <unit>") }
            guard let idx = Int(args[0]), idx >= 0 else { return bad("PRM idx must be a non-negative integer") }
            guard PedalProtocol.isValidName(args[1]) else { return bad("PRM name invalid") }
            let unit = args.count == 3 ? String(args[2]) : ""
            if args.count == 3, !PedalProtocol.isValidName(args[2]) { return bad("PRM unit invalid") }
            return .reply(.paramItem(ParamInfo(index: idx, name: String(args[1]), unit: unit)))

        case "END":
            guard args.isEmpty else { return bad("END takes no arguments") }
            return .reply(.end)

        case "OK":
            return .reply(.ok(args: args.map(String.init)))

        case "FX":
            guard args.count == 2 else { return bad("FX needs <fxid> <name>") }
            guard let id = Int(args[0]), id >= 0 else { return bad("FX id must be a non-negative integer") }
            guard PedalProtocol.isValidName(args[1]) else { return bad("FX name invalid") }
            return .reply(.currentEffect(id: id, name: String(args[1])))

        case "MAPS":
            guard (3...4).contains(args.count) else { return bad("MAPS needs 3 or 4 entries") }
            guard let map = parseMap(args) else { return bad("MAPS entries must be integers >= -1") }
            return .reply(.maps(map))

        case "ST":
            guard args.count >= 6, args.count <= 7 else { return bad("ST needs <fxid> <bypass> <tempo_ms> <p1> <p2> <p3>") }
            guard let fx = Int(args[0]), fx >= 0 else { return bad("ST fxid must be a non-negative integer") }
            guard let bypass = parseFlag(args[1]) else { return bad("ST bypass must be 0 or 1") }
            guard let tempo = Int(args[2]), tempo >= 0 else { return bad("ST tempo_ms must be a non-negative integer") }
            guard let map = parseMap(Array(args[3...])) else { return bad("ST map entries must be integers >= -1") }
            return .reply(.state(StateSnapshot(effectID: fx, bypass: bypass, tempoMS: tempo, map: map)))

        case "KN":
            guard (3...5).contains(args.count) else { return bad("KN needs 3 to 5 values") }
            var values: [Int] = []
            for a in args {
                guard let v = Int(a), v >= 0 else { return bad("KN values must be non-negative integers") }
                values.append(v)
            }
            return .reply(.knobs(values))

        case "ESP":
            guard args.count == 2 else { return bad("ESP needs <semver> <rssi>") }
            guard let rssi = Int(args[1]) else { return bad("ESP rssi must be an integer") }
            return .reply(.esp(version: String(args[0]), rssi: rssi))

        case "ERR":
            guard let code = args.first else { return bad("ERR needs <code>") }
            // Text is "the rest of the line"; joining with single spaces matches how the
            // firmware is told to format it.
            let text = args.dropFirst().joined(separator: " ")
            return .reply(.error(code: String(code), text: text))

        default:
            return .reply(.unknown(keyword: String(keyword), args: args.map(String.init)))
        }
    }

    // MARK: Events

    private static func parseEvent(args: [Substring], rawLine: String) -> Message {
        func bad(_ reason: String) -> Message { .malformed(line: rawLine, reason: reason) }
        guard let kind = args.first else { return bad("EV needs a kind") }
        let rest = Array(args.dropFirst())

        switch kind {
        case "FX":
            guard rest.count == 1, let id = Int(rest[0]), id >= 0 else { return bad("EV FX needs <fxid>") }
            return .event(.effectChanged(id: id))

        case "MAP":
            guard rest.count == 2, let knob = Int(rest[0]), let param = Int(rest[1]) else {
                return bad("EV MAP needs <knob> <paramidx>")
            }
            guard PedalProtocol.knobRange.contains(knob) else { return bad("EV MAP knob must be 1-4") }
            guard param >= PedalProtocol.unassigned else { return bad("EV MAP paramidx must be >= -1") }
            return .event(.mapChanged(knob: knob, param: param))

        case "BYPASS":
            guard rest.count == 1, let on = parseFlag(rest[0]) else { return bad("EV BYPASS needs 0 or 1") }
            return .event(.bypass(on))

        case "TAP":
            guard rest.count == 1, let ms = Int(rest[0]), ms >= 0 else { return bad("EV TAP needs <tempo_ms>") }
            return .event(.tap(tempoMS: ms))

        case "KNOB":
            guard rest.count == 2, let knob = Int(rest[0]), let value = Int(rest[1]) else {
                return bad("EV KNOB needs <knob> <value>")
            }
            guard PedalProtocol.knobRange.contains(knob) else { return bad("EV KNOB knob must be 1-4") }
            guard value >= 0 else { return bad("EV KNOB value must be non-negative") }
            return .event(.knob(knob: knob, value: value))

        case "LINK":
            guard rest.count == 1, let up = parseFlag(rest[0]) else { return bad("EV LINK needs 0 or 1") }
            return .event(.link(up))

        default:
            return .event(.unknown(kind: String(kind), args: rest.map(String.init)))
        }
    }

    // MARK: Helpers

    private static func parseFlag(_ s: Substring) -> Bool? {
        switch s {
        case "0": return false
        case "1": return true
        default: return nil
        }
    }

    private static func parseMap(_ parts: [Substring]) -> [Int]? {
        var out: [Int] = []
        for p in parts {
            guard let v = Int(p), v >= PedalProtocol.unassigned else { return nil }
            out.append(v)
        }
        return out
    }
}
