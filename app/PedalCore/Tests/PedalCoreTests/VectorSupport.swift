import Foundation
import XCTest
@testable import PedalCore

// MARK: - Minimal JSON value for structural comparison

/// Order-insensitive JSON tree so expected `parsed` objects from the vectors file can be
/// compared with what the Swift parser produced, without a dictionary-of-Any dance.
indirect enum JSONValue: Equatable, Decodable, CustomStringConvertible {
    case null
    case int(Int)
    case double(Double)
    case bool(Bool)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        // Ints before Bool: the vectors use 0/1 for booleans on purpose (C++-friendly).
        if let i = try? c.decode(Int.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "unsupported JSON value")
    }

    var description: String {
        switch self {
        case .null: return "null"
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return String(b)
        case .string(let s): return "\"\(s)\""
        case .array(let a): return "[" + a.map(\.description).joined(separator: ",") + "]"
        case .object(let o):
            return "{" + o.keys.sorted().map { "\"\($0)\":\(o[$0]!.description)" }.joined(separator: ",") + "}"
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var intValue: Int? {
        if case .int(let i) = self { return i }
        return nil
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var isTrue: Bool {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        default: return false
        }
    }
}

// MARK: - Vectors file schema (every section optional, so a partial official file loads)

struct VectorsFile: Decodable {
    struct Fixture: Decodable {
        struct Effect: Decodable {
            let id: Int
            let name: String
            let params: [Param]
        }
        struct Param: Decodable {
            let index: Int
            let name: String
            let unit: String
        }
        struct InitialState: Decodable {
            let effect: Int
            let bypass: Int
            let tempo_ms: Int
            let map: [Int]
            let knobs: [Int]
        }
        let versions: [String: String]
        let esp_rssi: Int?
        let effects: [Effect]
        let initial_state: InitialState
    }
    struct Exchange: Decodable {
        let id: String
        let tx: String
        let rx: [String]
        let parsed: [JSONValue]?
        let note: String?
    }
    struct Line: Decodable {
        let id: String
        let line: String
        let parsed: JSONValue?
    }
    struct Framing: Decodable {
        let id: String
        let packets: [String]
        let lines: [String]
        let overlong_count: Int?
    }
    struct CommandVector: Decodable {
        let id: String
        let command: JSONValue
        let line: String?
        let invalid: Bool?
    }

    let fixture: Fixture?
    let exchanges: [Exchange]?
    let events: [Line]?
    let lines: [Line]?
    let invalid: [Line]?
    let framing: [Framing]?
    let commands: [CommandVector]?
}

enum VectorFiles {
    /// The draft bundled with the test target. Always present.
    static func draft() throws -> VectorsFile {
        guard let url = Bundle.module.url(forResource: "vectors.draft", withExtension: "json") else {
            throw XCTSkip("vectors.draft.json missing from test bundle")
        }
        return try JSONDecoder().decode(VectorsFile.self, from: Data(contentsOf: url))
    }

    /// `protocol/vectors.json` from the repository, located relative to this source file,
    /// or from `$PEDAL_VECTORS`. nil if it does not exist.
    static func officialURL() -> URL? {
        if let env = ProcessInfo.processInfo.environment["PEDAL_VECTORS"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        // …/bt-pedal/app/PedalCore/Tests/PedalCoreTests/VectorSupport.swift → …/bt-pedal
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        url.appendPathComponent("protocol/vectors.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

// MARK: - Message → vectors `parsed` representation

extension Message {
    var vectorJSON: JSONValue {
        func o(_ pairs: [String: JSONValue]) -> JSONValue { .object(pairs) }
        func strings(_ a: [String]) -> JSONValue { .array(a.map(JSONValue.string)) }
        func ints(_ a: [Int]) -> JSONValue { .array(a.map(JSONValue.int)) }

        switch self {
        case .malformed:
            return o(["kind": .string("malformed")])

        case .event(let e):
            switch e {
            case .effectChanged(let id): return o(["kind": .string("ev_fx"), "id": .int(id)])
            case .mapChanged(let k, let p): return o(["kind": .string("ev_map"), "knob": .int(k), "param": .int(p)])
            case .bypass(let on): return o(["kind": .string("ev_bypass"), "on": .int(on ? 1 : 0)])
            case .tap(let ms): return o(["kind": .string("ev_tap"), "tempo_ms": .int(ms)])
            case .knob(let k, let v): return o(["kind": .string("ev_knob"), "knob": .int(k), "value": .int(v)])
            case .link(let up): return o(["kind": .string("ev_link"), "up": .int(up ? 1 : 0)])
            case .unknown(let kind, let args): return o(["kind": .string("ev_unknown"), "event": .string(kind), "args": strings(args)])
            }

        case .reply(let r):
            switch r {
            case .pong: return o(["kind": .string("pong")])
            case .version(let boards):
                return o(["kind": .string("ver"),
                          "boards": .array(boards.map { o(["board": .string($0.board), "semver": .string($0.semver)]) })])
            case .effectListItem(let e):
                return o(["kind": .string("fxl"), "id": .int(e.id), "name": .string(e.name), "nparams": .int(e.paramCount)])
            case .paramItem(let p):
                return o(["kind": .string("prm"), "idx": .int(p.index), "name": .string(p.name), "unit": .string(p.unit)])
            case .end: return o(["kind": .string("end")])
            case .ok(let args): return o(["kind": .string("ok"), "args": strings(args)])
            case .currentEffect(let id, let name): return o(["kind": .string("fx"), "id": .int(id), "name": .string(name)])
            case .maps(let m): return o(["kind": .string("maps"), "map": ints(m)])
            case .state(let s):
                return o(["kind": .string("st"), "fx": .int(s.effectID), "bypass": .int(s.bypass ? 1 : 0),
                          "tempo_ms": .int(s.tempoMS), "map": ints(s.map)])
            case .knobs(let v): return o(["kind": .string("kn"), "values": ints(v)])
            case .esp(let v, let rssi): return o(["kind": .string("esp"), "semver": .string(v), "rssi": .int(rssi)])
            case .error(let code, let text): return o(["kind": .string("err"), "code": .string(code), "text": .string(text)])
            case .unknown(let kw, let args): return o(["kind": .string("unknown"), "keyword": .string(kw), "args": strings(args)])
            }
        }
    }
}

// MARK: - Fixture → MockPedal

extension MockPedal {
    init(fixture f: VectorsFile.Fixture) {
        let effects = f.effects.map { e in
            EffectDefinition(id: e.id, name: e.name,
                             params: e.params.map { ParamInfo(index: $0.index, name: $0.name, unit: $0.unit) })
        }
        let s = f.initial_state
        let state = MockPedal.State(effectID: s.effect, bypass: s.bypass != 0, tempoMS: s.tempo_ms,
                                    knobCount: s.map.count, map: s.map, knobs: s.knobs,
                                    expression: nil, espRSSI: f.esp_rssi ?? -62)
        self.init(effects: effects, state: state, options: MockPedal.Options(),
                  seed3Version: f.versions["seed3"] ?? "0.0.0",
                  esp32Version: f.versions["esp32"] ?? "0.0.0")
    }
}

// MARK: - Command from vectors JSON

extension Command {
    /// nil if the JSON names a kind this app does not know.
    init?(vector json: JSONValue) {
        guard let kind = json["kind"]?.stringValue else { return nil }
        switch kind {
        case "ping": self = .ping
        case "ver": self = .version
        case "fxlist": self = .effectList
        case "params": guard let fx = json["fx"]?.intValue else { return nil }; self = .params(effectID: fx)
        case "fx": guard let fx = json["fx"]?.intValue else { return nil }; self = .loadEffect(id: fx)
        case "fxq": self = .currentEffect
        case "map":
            guard let k = json["knob"]?.intValue, let p = json["param"]?.intValue else { return nil }
            self = .map(knob: k, param: p)
        case "mapq": self = .mapQuery
        case "state": self = .state
        case "knobs": self = .knobs
        case "esp": self = .esp
        case "raw": guard let t = json["text"]?.stringValue else { return nil }; self = .raw(t)
        default: return nil
        }
    }
}

/// ERR texts are free-form; when comparing against someone else's vectors, match the
/// code only.
func normalizingErrorText(_ line: String) -> String {
    let parts = line.split(separator: " ", omittingEmptySubsequences: true)
    if parts.first == "ERR", parts.count >= 2 {
        return "ERR \(parts[1])\n"
    }
    return line
}
