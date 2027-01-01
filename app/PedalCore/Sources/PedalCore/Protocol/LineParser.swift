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
///
/// Mirrored line by line by `tools/refcodec.py`, which is run against the official
/// vectors; keep the two in step.
public enum LineParser {

    public static func parse(_ rawLine: String) -> Message {
        // The assembler already strips "\r\n", but the parser is also used directly on
        // strings from tests, the Console send box and vectors.
        // NB: "\r\n" is ONE Character in Swift (a grapheme cluster), so compare with
        // `isNewline`, never with "\r"/"\n" literals (found by the first Mac build).
        var line = Substring(rawLine)
        while let last = line.last, last.isNewline { line = line.dropLast() }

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
            // `VER seed3 <semver>` from the Seed3, `… esp32 <semver>` appended by the bridge.
            // Accept any number of (board, semver) pairs in any order, including none.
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
            // `FXL <id> <name> <nparams> <usesTempo>` (+ tolerated 5th token: custom flag).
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
            // `PRM <idx> <name> <unit> [<min> <max> <curve>]`
            guard args.count == 3 || args.count == 6 else { return bad("PRM needs <idx> <name> <unit> [<min> <max> <curve>]") }
            guard let idx = Int(args[0]), idx >= 0 else { return bad("PRM idx must be a non-negative integer") }
            guard PedalProtocol.isValidName(args[1]) else { return bad("PRM name invalid") }
            guard isUnit(args[2]) else { return bad("PRM unit invalid") }
            var info = ParamInfo(index: idx, name: String(args[1]), unit: String(args[2]))
            if args.count == 6 {
                guard let lo = Double(args[3]), let hi = Double(args[4]) else { return bad("PRM min/max must be numbers") }
                guard PedalProtocol.curves.contains(String(args[5])) else { return bad("PRM curve unknown") }
                info.min = lo
                info.max = hi
                info.curve = String(args[5])
            }
            return .reply(.paramItem(info))

        case "PRV":
            guard args.count == 3, let idx = Int(args[0]), idx >= 0, let v = Int(args[1]), v >= 0 else {
                return bad("PRV needs <idx> <i> <label>")
            }
            return .reply(.paramValue(index: idx, value: v, label: String(args[2])))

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
            // One token per pot (3 or 4) plus, since v1.1, the expression pedal's token
            // while it is assigned.
            guard (3...5).contains(args.count) else { return bad("MAPS needs 3 to 5 entries") }
            guard let map = parseMap(args) else { return bad("MAPS entries must be slot:param or -") }
            return .reply(.maps(map))

        case "ST":
            guard (10...12).contains(args.count) else {
                return bad("ST needs <fxA> <onA> <fxB> <onB> <byp> <swmode> <tempo_ms> <m1> <m2> <m3> [<m4>] [<m5>]")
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

        case "EXP":
            // v1.1: `EXP <plugged 0/1> <value 0..1000> <slot:param|->`
            guard args.count == 3 else { return bad("EXP needs <plugged> <value> <map>") }
            guard let plugged = parseFlag(args[0]) else { return bad("EXP plugged must be 0 or 1") }
            guard let value = Int(args[1]), value >= 0 else { return bad("EXP value must be a non-negative integer") }
            guard let mapping = KnobMapping.parse(args[2]) else { return bad("EXP map must be slot:param or -") }
            return .reply(.expression(plugged: plugged, value: value, mapping: mapping))

        case "PRIM":
            guard args.count == 4, PedalProtocol.isValidName(args[0]),
                  let cost = Int(args[1]), cost >= 0, let np = Int(args[2]), np >= 0, let npar = Int(args[3]), npar >= 0 else {
                return bad("PRIM needs <type> <cost> <nports> <nparams>")
            }
            return .reply(.prim(type: String(args[0]), cost: cost, portCount: np, paramCount: npar))

        case "PORT":
            guard args.count == 4, PedalProtocol.isValidName(args[0]), !args[1].isEmpty else {
                return bad("PORT needs <type> <name> <a|c> <in|out>")
            }
            let kind: PortSpec.Kind
            switch args[2] {
            case "a": kind = .audio
            case "c": kind = .control
            default: return bad("PORT kind must be a or c")
            }
            guard let dir = PortSpec.Direction(rawValue: String(args[3])) else { return bad("PORT direction must be in or out") }
            return .reply(.port(type: String(args[0]), port: PortSpec(name: String(args[1]), kind: kind, direction: dir)))

        case "PPAR":
            guard args.count == 6, PedalProtocol.isValidName(args[0]), !args[1].isEmpty, isUnit(args[2]) else {
                return bad("PPAR needs <type> <name> <unit> <min> <max> <default>")
            }
            guard let lo = Double(args[3]), let hi = Double(args[4]), let d = Double(args[5]) else {
                return bad("PPAR min/max/default must be numbers")
            }
            return .reply(.primParam(type: String(args[0]),
                                     param: PrimParamSpec(name: String(args[1]), unit: String(args[2]), min: lo, max: hi, defaultValue: d)))

        case "PENUM":
            guard args.count == 3, PedalProtocol.isValidName(args[0]), !args[1].isEmpty else {
                return bad("PENUM needs <type> <name> <v1,v2,…>")
            }
            let values = args[2].split(separator: ",").map { String($0) }
            guard !values.isEmpty else { return bad("PENUM needs at least one value") }
            return .reply(.primEnum(type: String(args[0]), name: String(args[1]), values: values))

        case "BUDGET":
            guard args.count == 1, let units = Int(args[0]), units >= 0 else { return bad("BUDGET needs <units>") }
            return .reply(.budget(units))

        case "GRAPH":
            guard args.count == 3 else { return bad("GRAPH needs <id> <bytes> <crc32>") }
            guard let id = Int(args[0]), id >= 0, let bytes = Int(args[1]), bytes >= 0 else {
                return bad("GRAPH id/bytes must be non-negative integers")
            }
            let info = GraphInfo(id: id, bytes: bytes, crc32: String(args[2]))
            guard info.crcValue != nil else { return bad("GRAPH crc32 must be hex") }
            return .reply(.graphInfo(info))

        case "ERR":
            guard let code = args.first else { return bad("ERR needs <code>") }
            // The firmware sends one hyphenated token; join defensively anyway.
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
            guard PedalProtocol.knobRange.contains(knob) else { return bad("EV MAP knob must be 1-5") }
            guard let mapping = KnobMapping.parse(rest[1]) else { return bad("EV MAP mapping must be slot:param or -") }
            return .event(.mapChanged(knob: knob, mapping: mapping))

        case "TAP":
            guard rest.count == 1, let ms = Int(rest[0]), ms >= 0 else { return bad("EV TAP needs <tempo_ms>") }
            return .event(.tap(tempoMS: ms))

        case "KNOB":
            guard rest.count == 2, let knob = Int(rest[0]), let value = Int(rest[1]) else {
                return bad("EV KNOB needs <knob> <value>")
            }
            guard PedalProtocol.knobRange.contains(knob) else { return bad("EV KNOB knob must be 1-5") }
            guard value >= 0 else { return bad("EV KNOB value must be non-negative") }
            return .event(.knob(knob: knob, value: value))

        case "LINK":
            guard rest.count == 1, let up = parseFlag(rest[0]) else { return bad("EV LINK needs 0 or 1") }
            return .event(.link(up))

        case "EXP":
            // v1.1: an expression pedal was plugged in (1) or pulled out (0).
            guard rest.count == 1, let plugged = parseFlag(rest[0]) else { return bad("EV EXP needs 0 or 1") }
            return .event(.expressionPlugged(plugged))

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

    /// Units are short printable tokens: `%`, `none`, `ms`, `Hz`, `dB` are all normal.
    static func isUnit(_ s: Substring) -> Bool {
        !s.isEmpty && s.utf8.count <= 8 && s.utf8.allSatisfy { $0 > 0x20 && $0 < 0x7F }
    }
}
