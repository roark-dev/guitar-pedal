import Foundation

/// A port on a primitive: audio or control, input or output.
public struct PortSpec: Hashable, Sendable, Codable, Identifiable {
    public enum Kind: String, Codable, Sendable { case audio, control }
    public enum Direction: String, Codable, Sendable { case input = "in", output = "out" }

    public let name: String
    public let kind: Kind
    public let direction: Direction

    public var id: String { name }

    public init(name: String, kind: Kind, direction: Direction) {
        self.name = name
        self.kind = kind
        self.direction = direction
    }

    /// Wire form of a `PORT` line's tail: `<name> <a|c> <in|out>`.
    var wireTail: String { "\(name) \(kind == .audio ? "a" : "c") \(direction.rawValue)" }
}

/// A parameter a primitive accepts in a node's `params` object.
public struct PrimParamSpec: Hashable, Sendable, Codable, Identifiable {
    public let name: String
    /// `none`, `ms`, `Hz`, `dB`, … or `enum` (then `values` holds the labels).
    public let unit: String
    public let min: Double
    public let max: Double
    public let defaultValue: Double
    public let values: [String]?

    public var id: String { name }
    public var isEnum: Bool { unit == "enum" }

    public init(name: String, unit: String, min: Double, max: Double, defaultValue: Double, values: [String]? = nil) {
        self.name = name
        self.unit = unit
        self.min = min
        self.max = max
        self.defaultValue = defaultValue
        self.values = values
    }

    enum CodingKeys: String, CodingKey {
        case name, unit, min, max, values
        case defaultValue = "default"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "none"
        min = try c.decodeIfPresent(Double.self, forKey: .min) ?? 0
        max = try c.decodeIfPresent(Double.self, forKey: .max) ?? 1
        defaultValue = try c.decodeIfPresent(Double.self, forKey: .defaultValue) ?? min
        values = try c.decodeIfPresent([String].self, forKey: .values)
    }

    /// Shortest plain decimal text: `2000`, `0.98`, `0.707`, `-0.9` (mirrors the firmware).
    public static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e9 { return String(Int(v)) }
        var s = String(format: "%.4f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

/// One primitive as reported by `PRIMS` or by `primitives.json`.
public struct PrimitiveSpec: Hashable, Sendable, Codable, Identifiable {
    public let type: String
    public let cost: Int
    public var ports: [PortSpec]
    public var params: [PrimParamSpec]

    public var id: String { type }

    public init(type: String, cost: Int, ports: [PortSpec], params: [PrimParamSpec]) {
        self.type = type
        self.cost = cost
        self.ports = ports
        self.params = params
    }

    // primitives.json shape: {"type","cost","inputs":[{name,kind}],"output":{name,kind},"params":[…]}
    private struct PortJSON: Codable {
        let name: String
        let kind: PortSpec.Kind
    }

    enum CodingKeys: String, CodingKey { case type, cost, inputs, output, params }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        cost = try c.decode(Int.self, forKey: .cost)
        let inputs = try c.decodeIfPresent([PortJSON].self, forKey: .inputs) ?? []
        var ports = inputs.map { PortSpec(name: $0.name, kind: $0.kind, direction: .input) }
        if let out = try c.decodeIfPresent(PortJSON.self, forKey: .output) {
            ports.append(PortSpec(name: out.name, kind: out.kind, direction: .output))
        }
        self.ports = ports
        params = try c.decodeIfPresent([PrimParamSpec].self, forKey: .params) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(cost, forKey: .cost)
        try c.encode(ports.filter { $0.direction == .input }.map { PortJSON(name: $0.name, kind: $0.kind) }, forKey: .inputs)
        if let out = ports.first(where: { $0.direction == .output }) {
            try c.encode(PortJSON(name: out.name, kind: out.kind), forKey: .output)
        }
        try c.encode(params, forKey: .params)
    }

    public func port(named name: String) -> PortSpec? { ports.first(where: { $0.name == name }) }
    public func param(named name: String) -> PrimParamSpec? { params.first(where: { $0.name == name }) }
    public var audioInputs: [PortSpec] { ports.filter { $0.kind == .audio && $0.direction == .input } }
    public var audioOutputs: [PortSpec] { ports.filter { $0.kind == .audio && $0.direction == .output } }

    /// The `PRIMS` lines for this primitive (vectors.json form).
    public func wireLines() -> [String] {
        var out = ["PRIM \(type) \(cost) \(ports.count) \(params.count)"]
        for p in ports { out.append("PORT \(type) \(p.wireTail)") }
        for p in params {
            out.append("PPAR \(type) \(p.name) \(p.unit) \(PrimParamSpec.format(p.min)) \(PrimParamSpec.format(p.max)) \(PrimParamSpec.format(p.defaultValue))")
            if p.isEnum, let values = p.values, !values.isEmpty {
                out.append("PENUM \(type) \(p.name) \(values.joined(separator: ","))")
            }
        }
        return out
    }
}

/// Graph limits the firmware enforces (primitives.json `limits`).
public struct GraphLimits: Hashable, Sendable, Codable {
    public var maxNodes = 12
    public var maxConnections = 24
    public var maxParams = 6
    public var maxTargetsPerParam = 4
    public var maxFanIn = 6
    public var maxJSONBytes = 4096
    public var nodeIDMaxLen = 15
    public var nameMaxLen = 16

    public init() {}

    enum CodingKeys: String, CodingKey {
        case maxNodes = "max_nodes", maxConnections = "max_connections", maxParams = "max_params"
        case maxTargetsPerParam = "max_targets_per_param", maxFanIn = "max_fan_in", maxJSONBytes = "max_json_bytes"
        case nodeIDMaxLen = "node_id_max_len", nameMaxLen = "name_max_len"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GraphLimits()
        maxNodes = try c.decodeIfPresent(Int.self, forKey: .maxNodes) ?? d.maxNodes
        maxConnections = try c.decodeIfPresent(Int.self, forKey: .maxConnections) ?? d.maxConnections
        maxParams = try c.decodeIfPresent(Int.self, forKey: .maxParams) ?? d.maxParams
        maxTargetsPerParam = try c.decodeIfPresent(Int.self, forKey: .maxTargetsPerParam) ?? d.maxTargetsPerParam
        maxFanIn = try c.decodeIfPresent(Int.self, forKey: .maxFanIn) ?? d.maxFanIn
        maxJSONBytes = try c.decodeIfPresent(Int.self, forKey: .maxJSONBytes) ?? d.maxJSONBytes
        nodeIDMaxLen = try c.decodeIfPresent(Int.self, forKey: .nodeIDMaxLen) ?? d.nodeIDMaxLen
        nameMaxLen = try c.decodeIfPresent(Int.self, forKey: .nameMaxLen) ?? d.nameMaxLen
    }
}

/// A built-in effect as described by primitives.json (used by the simulated pedal).
public struct BuiltinEffectSpec: Hashable, Sendable, Codable {
    public struct Param: Hashable, Sendable, Codable {
        public let name: String
        public let unit: String
        public let min: Double
        public let max: Double
        public let values: [String]?

        public init(name: String, unit: String, min: Double, max: Double, values: [String]? = nil) {
            self.name = name
            self.unit = unit
            self.min = min
            self.max = max
            self.values = values
        }
    }

    public let id: Int
    public let name: String
    public let usesTempo: Bool
    public let cost: Int
    public let params: [Param]

    public init(id: Int, name: String, usesTempo: Bool, cost: Int, params: [Param]) {
        self.id = id
        self.name = name
        self.usesTempo = usesTempo
        self.cost = cost
        self.params = params
    }

    enum CodingKeys: String, CodingKey { case id, name, usesTempo, cost, params }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        usesTempo = try c.decodeIfPresent(Bool.self, forKey: .usesTempo) ?? false
        cost = try c.decodeIfPresent(Int.self, forKey: .cost) ?? 0
        params = try c.decodeIfPresent([Param].self, forKey: .params) ?? []
    }
}

/// Everything the pedal can build graphs from, plus the per-slot budget and limits.
/// Source of truth order: the pedal's `PRIMS` answer, then the bundled `primitives.json`.
public struct PrimitiveCatalogue: Hashable, Sendable, Codable {
    public var budget: Int
    public var limits: GraphLimits
    public var primitives: [PrimitiveSpec]
    /// Only present when loaded from primitives.json (PRIMS does not carry it).
    public var builtinEffects: [BuiltinEffectSpec]

    public init(budget: Int, limits: GraphLimits = GraphLimits(), primitives: [PrimitiveSpec],
                builtinEffects: [BuiltinEffectSpec] = []) {
        self.budget = budget
        self.limits = limits
        self.primitives = primitives
        self.builtinEffects = builtinEffects
    }

    enum CodingKeys: String, CodingKey {
        case budget, limits, primitives
        case builtinEffects = "builtin_effects"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        budget = try c.decode(Int.self, forKey: .budget)
        limits = try c.decodeIfPresent(GraphLimits.self, forKey: .limits) ?? GraphLimits()
        primitives = try c.decode([PrimitiveSpec].self, forKey: .primitives)
        builtinEffects = try c.decodeIfPresent([BuiltinEffectSpec].self, forKey: .builtinEffects) ?? []
    }

    public func primitive(_ type: String) -> PrimitiveSpec? {
        primitives.first(where: { $0.type == type })
    }

    public var types: [String] { primitives.map(\.type) }

    /// Full `PRIMS` reply (without terminators).
    public func wireLines() -> [String] {
        primitives.flatMap { $0.wireLines() } + ["BUDGET \(budget)", "END"]
    }

    /// The catalogue shipped in the app bundle: a copy of `protocol/primitives.json`
    /// (refresh with `make sync-protocol`). Falls back to the compiled-in copy if the
    /// resource is missing, so the validator always has something.
    public static let bundled: PrimitiveCatalogue = {
        if let url = Bundle.module.url(forResource: "primitives", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let cat = try? JSONDecoder().decode(PrimitiveCatalogue.self, from: data) {
            return cat
        }
        return .compiledIn
    }()

    /// Same content as primitives.json (v1.1, 2026-12-31), as code.
    public static let compiledIn: PrimitiveCatalogue = {
        func ai(_ n: String) -> PortSpec { PortSpec(name: n, kind: .audio, direction: .input) }
        func ao(_ n: String) -> PortSpec { PortSpec(name: n, kind: .audio, direction: .output) }
        func ci(_ n: String) -> PortSpec { PortSpec(name: n, kind: .control, direction: .input) }
        func co(_ n: String) -> PortSpec { PortSpec(name: n, kind: .control, direction: .output) }
        func num(_ n: String, _ unit: String, _ lo: Double, _ hi: Double, _ d: Double) -> PrimParamSpec {
            PrimParamSpec(name: n, unit: unit, min: lo, max: hi, defaultValue: d)
        }
        func en(_ n: String, _ opts: [String], _ d: Double = 0) -> PrimParamSpec {
            PrimParamSpec(name: n, unit: "enum", min: 0, max: Double(opts.count - 1), defaultValue: d, values: opts)
        }
        return PrimitiveCatalogue(budget: 100, primitives: [
            PrimitiveSpec(type: "gain", cost: 2, ports: [ai("in"), ci("mod"), ao("out")],
                          params: [num("gain", "none", 0, 10, 1)]),
            PrimitiveSpec(type: "mix2", cost: 2, ports: [ai("a"), ai("b"), ci("mod"), ao("out")],
                          params: [num("mix", "none", 0, 1, 0.5)]),
            PrimitiveSpec(type: "delay", cost: 20, ports: [ai("in"), ci("mod"), ao("out")],
                          params: [num("time_ms", "ms", 1, 2000, 350), num("feedback", "none", 0, 0.98, 0.3),
                                   num("tone", "none", 0, 1, 0.7), num("mod_depth_ms", "ms", 0, 50, 5)]),
            PrimitiveSpec(type: "moddelay", cost: 10, ports: [ai("in"), ci("mod"), ao("out")],
                          params: [num("base_ms", "ms", 0.5, 50, 7), num("depth_ms", "ms", 0, 20, 3),
                                   num("feedback", "none", -0.9, 0.9, 0)]),
            PrimitiveSpec(type: "lfo", cost: 1, ports: [co("out")],
                          params: [num("rate_hz", "Hz", 0.05, 20, 1), en("shape", ["sine", "tri", "square", "saw", "ramp", "random"]),
                                   num("phase", "none", 0, 1, 0), num("depth", "none", 0, 1, 1), num("offset", "none", -1, 1, 0)]),
            PrimitiveSpec(type: "env", cost: 2, ports: [ai("in"), co("out")],
                          params: [num("attack_ms", "ms", 1, 500, 10), num("release_ms", "ms", 5, 2000, 200), num("gain", "none", 0, 20, 4)]),
            PrimitiveSpec(type: "filter", cost: 4, ports: [ai("in"), ci("mod"), ao("out")],
                          params: [en("type", ["lp", "hp", "bp", "notch", "allpass"]), num("cutoff_hz", "Hz", 20, 20000, 1000),
                                   num("q", "none", 0.3, 10, 0.707), num("mod_oct", "none", 0, 8, 2)]),
            PrimitiveSpec(type: "shaper", cost: 6, ports: [ai("in"), ao("out")],
                          params: [num("drive", "none", 1, 50, 5), en("type", ["soft", "hard", "tube", "fold"]), num("bias", "none", -0.5, 0.5, 0)]),
            PrimitiveSpec(type: "tone", cost: 3, ports: [ai("in"), ao("out")],
                          params: [num("bass", "dB", -12, 12, 0), num("treble", "dB", -12, 12, 0)]),
            PrimitiveSpec(type: "reverb", cost: 45, ports: [ai("in"), ao("out")],
                          params: [num("size", "none", 0, 1, 0.5), num("damp", "none", 0, 1, 0.4), num("predelay_ms", "ms", 0, 100, 0)]),
            PrimitiveSpec(type: "bitcrush", cost: 2, ports: [ai("in"), ao("out")],
                          params: [num("bits", "none", 2, 16, 8), num("rate_div", "none", 1, 64, 1)]),
            PrimitiveSpec(type: "dcblock", cost: 1, ports: [ai("in"), ao("out")], params: []),
            // v1.1
            PrimitiveSpec(type: "phaser", cost: 16, ports: [ai("in"), ci("mod"), ao("out")],
                          params: [num("stages", "none", 4, 8, 4), num("centre_hz", "Hz", 100, 5000, 800),
                                   num("depth_oct", "none", 0, 4, 1.5), num("feedback", "none", -0.9, 0.9, 0.3),
                                   num("mix", "none", 0, 1, 0.5)]),
            PrimitiveSpec(type: "peq", cost: 3, ports: [ai("in"), ao("out")],
                          params: [num("freq_hz", "Hz", 20, 20000, 800), num("q", "none", 0.3, 10, 1), num("gain_db", "dB", -15, 15, 0)]),
            PrimitiveSpec(type: "shelf", cost: 3, ports: [ai("in"), ao("out")],
                          params: [en("type", ["low", "high"]), num("freq_hz", "Hz", 20, 20000, 200), num("gain_db", "dB", -15, 15, 0)]),
            PrimitiveSpec(type: "comp", cost: 4, ports: [ai("in"), ao("out")],
                          params: [num("threshold_db", "dB", -60, 0, -20), num("ratio", "none", 1, 20, 4), num("attack_ms", "ms", 0.1, 100, 10),
                                   num("release_ms", "ms", 10, 1000, 100), num("makeup_db", "dB", 0, 24, 0)]),
            PrimitiveSpec(type: "gate", cost: 3, ports: [ai("in"), ao("out")],
                          params: [num("threshold_db", "dB", -80, -20, -50), num("attack_ms", "ms", 0.1, 50, 1),
                                   num("release_ms", "ms", 10, 1000, 100), num("range_db", "dB", -80, 0, -60)]),
        ])
    }()
}
