import Foundation

/// Parses one complete line (no terminator) into a `Message`. Pure function; never throws.
///
/// Policy, chosen so firmware bugs surface in the Console instead of crashing or being
/// silently swallowed:
///  * **Structure is strict**: wrong arity, non-integer where an integer is required, an
///    invalid name, a knob number outside 1–4 or a slot outside 0–1 make the line
///    `.malformed`.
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
            // `FXL <id> <name> <nparams> <usesTempo>` (+ optional `<custom>` — ambiguity 1).
            guard args.count == 4 || args.count == 5 else { return bad("FXL needs <id> <name> <nparams> <usesTempo>") }
            guard let id = Int(args[0]), id >= 0 else { return bad("FXL id must be a non-negative integer") }
            guard PedalProtocol.isValidName(args[1]) else { return bad("FXL name invalid") }
            guard let n = Int(args[2]), n >= 0 else { return bad("FXL nparams must be a non-negative integer") }
            guard let tempo = parseFlag(args[3]) else { return bad("FXL usesTempo must be 0 or 1") }
            var custom: Bool?
            if args.count == 5 {
                guard let c = parseFlag(args[4]) else { return bad("FXL custom must be 0 or 1") }
                custom = c
            }
            return .reply(.effectListItem(EffectSummary(id: id, name: String(args[1]), paramCount: n,
                                                        usesTempo: tempo, isCustom: custom)))

        case "PRM":
            // Spec: `PRM <idx> <name> <unit>`. A missing unit is tolerated (unit = "")
            // because a parameter row is still useful without it.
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
            return .reply(.ok(args: args.map { String($0) }))

        case "FX":
            guard args.count == 2 else { return bad("FX needs <fxA> <fxB>") }
            guard let a = Int(args[0]), a >= 0, let b = Int(args[1]), b >= 0 else {
                return bad("FX ids must be non-negative integers")
            }
            return .reply(.currentEffects(a: a, b: b))

        case "MAPS":
            guard (3...4).contains(args.count) else { return bad("MAPS needs 3 or 4 entries") }
            guard let map = parseMap(args) else { return bad("MAPS entries must be slot:param or -") }
            return .reply(.maps(map))

        case "ST":
            // ST <fxA> <onA> <fxB> <onB> <byp> <swmode> <tempo_ms> <m1> <m2> <m3> [<m4>]
            guard args.count == 10 || args.count == 11 else {
                return bad("ST needs <fxA> <onA> <fxB> <onB> <byp> <swmode> <tempo_ms> <m1> <m2> <m3> [<m4>]")
            }
            guard let fxA = Int(args[0]), fxA >= 0, let fxB = Int(args[2]), fxB >= 0 else {
                return bad("ST effect ids must be non-negative integers")
            }
            guard let onA = parseFlag(args[1]), let onB = parseFlag(args[3]), let byp = parseFlag(args[4]) else {
                return bad("ST flags must be 0 or 1")
            }
            guard let mode = FootswitchMode(rawValue: String(args[5])) else { return bad("ST unknown swmode") }
            guard let tempo = Int(args[6]), tempo >= 0 else { return bad("ST tempo_ms must be a non-negative integer") }
            guard let map = parseMap(Array(args[7...])) else { return bad("ST map entries must be slot:param or -") }
            return .reply(.state(StateSnapshot(effectA: fxA, onA: onA, effectB: fxB, onB: onB, bypass: byp,
                                               switchMode: mode, tempoMS: tempo, map: map)))

        case "KN":
            guard (3...5).contains(args.count) else { return bad("KN needs 3 to 5 values") }
            var values: [Int] = []
            for a in args {
                guard let v = Int(a), v >= 0 else { return bad("KN values must be non-negative integers") }
                values.append(v)
            }
            return .reply(.knobs(values))

        case "SWMODE":
            guard args.count == 1 else { return bad("SWMODE needs <mode>") }
            guard let mode = FootswitchMode(rawValue: String(args[0])) else { return bad("SWMODE unknown mode") }
            return .reply(.switchMode(mode))

        case "ESP":
            guard args.count == 2 else { return bad("ESP needs <semver> <rssi>") }
            guard let rssi = Int(args[1]) else { return bad("ESP rssi must be an integer") }
            return .reply(.esp(version: String(args[0]), rssi: rssi))

        case "PRIM":
            // PRIM <type> <cost> <port tokens…> <param tokens…>; may continue on more lines.
            guard args.count >= 2 else { return bad("PRIM needs <type> <cost>") }
            guard PedalProtocol.isValidName(args[0]) else { return bad("PRIM type invalid") }
            guard let cost = Int(args[1]), cost >= 0 else { return bad("PRIM cost must be a non-negative integer") }
            var ports: [PortSpec] = []
            var params: [PrimParamSpec] = []
            for token in args.dropFirst(2) {
                if let port = PortSpec(token: token) {
                    ports.append(port)
                } else if let param = PrimParamSpec(token: token) {
                    params.append(param)
                } else {
                    return bad("PRIM token '\(token)' is neither a port nor a param")
                }
            }
            return .reply(.primitive(PrimitiveSpec(type: String(args[0]), cost: cost, ports: ports, params: params)))

        case "BUDGET":
            guard args.count == 1, let units = Int(args[0]), units >= 0 else { return bad("BUDGET needs <units>") }
            return .reply(.budget(units))

        case "GRAPH":
            guard args.count == 3 else { return bad("GRAPH needs <id> <bytes> <crc32>") }
            guard let id = Int(args[0]), id >= 0, let bytes = Int(args[1]), bytes >= 0 else {
                return bad("GRAPH id/bytes must be non-negative integers")
            }
            guard UInt32(args[2], radix: 16) != nil else { return bad("GRAPH crc32 must be hex") }
            return .reply(.graphInfo(GraphInfo(id: id, bytes: bytes, crc32: String(args[2]))))

        case "ERR":
            guard let code = args.first else { return bad("ERR needs <code>") }
            // Text is "the rest of the line"; joining with single spaces matches how the
            // firmware is told to format it.
            let text = args.dropFirst().joined(separator: " ")
            return .reply(.error(code: String(code), text: text))

        default:
            return .reply(.unknown(keyword: String(keyword), args: args.map { String($0) }))
        }
    }

    // MARK: Events

    private static func parseEvent(args: [Substring], rawLine: String) -> Message {
        func bad(_ reason: String) -> Message { .malformed(line: rawLine, reason: reason) }
        guard let kind = args.first else { return bad("EV needs a kind") }
        let rest = Array(args.dropFirst())

        switch kind {
        case "FX":
            guard rest.count == 2, let slot = Slot(token: rest[0]), let id = Int(rest[1]), id >= 0 else {
                return bad("EV FX needs <slot> <fxid>")
            }
            return .event(.effectChanged(slot: slot, id: id))

        case "ON":
            guard rest.count == 2, let slot = Slot(token: rest[0]), let on = parseFlag(rest[1]) else {
                return bad("EV ON needs <slot> <0/1>")
            }
            return .event(.slotOn(slot: slot, on: on))

        case "BYP":
            guard rest.count == 1, let on = parseFlag(rest[0]) else { return bad("EV BYP needs 0 or 1") }
            return .event(.bypass(on))

        case "SWMODE":
            guard rest.count == 1, let mode = FootswitchMode(rawValue: String(rest[0])) else {
                return bad("EV SWMODE needs a known mode")
            }
            return .event(.switchModeChanged(mode))

        case "MAP":
            guard rest.count == 2, let knob = Int(rest[0]) else { return bad("EV MAP needs <knob> <slot>:<paramidx>") }
            guard PedalProtocol.knobRange.contains(knob) else { return bad("EV MAP knob must be 1-4") }
            guard let mapping = KnobMapping.parse(rest[1]) else { return bad("EV MAP mapping must be slot:param or -") }
            return .event(.mapChanged(knob: knob, mapping: mapping))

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
            return .event(.unknown(kind: String(kind), args: rest.map { String($0) }))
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

    private static func parseMap(_ parts: [Substring]) -> [KnobMapping?]? {
        var out: [KnobMapping?] = []
        for p in parts {
            guard let m = KnobMapping.parse(p) else { return nil }
            out.append(m)
        }
        return out
    }
}
