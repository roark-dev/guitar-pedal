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

    /// Wire token, e.g. `mod:ci` (control input), `out:ao` (audio output).
    public var token: String {
        "\(name):\(kind == .audio ? "a" : "c")\(direction == .input ? "i" : "o")"
    }

    public init?(token: Substring) {
        let parts = token.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return nil }
        switch parts[1] {
        case "ai": self.init(name: String(parts[0]), kind: .audio, direction: .input)
        case "ao": self.init(name: String(parts[0]), kind: .audio, direction: .output)
        case "ci": self.init(name: String(parts[0]), kind: .control, direction: .input)
        case "co": self.init(name: String(parts[0]), kind: .control, direction: .output)
        default: return nil
        }
    }
}

/// A parameter a primitive accepts in a node's `params` object.
public struct PrimParamSpec: Hashable, Sendable, Codable, Identifiable {
    public let name: String
    /// `-` for unitless, `enum` for a choice.
    public let unit: String
    public let min: Double?
    public let max: Double?
    /// Allowed strings when `unit == "enum"`.
    public let options: [String]?

    public var id: String { name }
    public var isEnum: Bool { unit == "enum" }

    public init(name: String, unit: String, min: Double? = nil, max: Double? = nil, options: [String]? = nil) {
        self.name = name
        self.unit = unit
        self.min = min
        self.max = max
        self.options = options
    }

    /// Wire token: `name:unit:min:max` or `name:enum:a|b|c`.
    public var token: String {
        if let options { return "\(name):enum:\(options.joined(separator: "|"))" }
        return "\(name):\(unit):\(Self.format(min ?? 0)):\(Self.format(max ?? 0))"
    }

    public init?(token: Substring) {
        let parts = token.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 3, !parts[0].isEmpty else { return nil }
        if parts[1] == "enum" {
            guard parts.count == 3 else { return nil }
            let opts = parts[2].split(separator: "|").map(String.init)
            guard !opts.isEmpty else { return nil }
            self.init(name: String(parts[0]), unit: "enum", options: opts)
            return
        }
        guard parts.count == 4, let lo = Double(parts[2]), let hi = Double(parts[3]) else { return nil }
        self.init(name: String(parts[0]), unit: String(parts[1]), min: lo, max: hi)
    }

    /// Shortest decimal text: `2000`, `0.98`, `0.05`.
    public static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e9 { return String(Int(v)) }
        var s = String(format: "%.4f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

/// One primitive as reported by `PRIMS` (or from the bundled draft catalogue).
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

    public func port(named name: String) -> PortSpec? { ports.first(where: { $0.name == name }) }
    public func param(named name: String) -> PrimParamSpec? { params.first(where: { $0.name == name }) }
    public var audioInputs: [PortSpec] { ports.filter { $0.kind == .audio && $0.direction == .input } }
    public var audioOutputs: [PortSpec] { ports.filter { $0.kind == .audio && $0.direction == .output } }

    /// Merge a continuation line's tokens (same type) into this primitive.
    public mutating func merge(_ other: PrimitiveSpec) {
        for p in other.ports where port(named: p.name) == nil { ports.append(p) }
        for p in other.params where param(named: p.name) == nil { params.append(p) }
    }

    /// Wire lines, each ≤ 64 bytes: a primitive spans several `PRIM <type> <cost> …`
    /// lines when its tokens do not fit one (see STATUS.md ambiguity 3).
    public func wireLines(maxBytes: Int = PedalProtocol.maxLineBytes) -> [String] {
        let head = "PRIM \(type) \(cost)"
        var lines: [String] = []
        var current = head
        for token in ports.map(\.token) + params.map(\.token) {
            if current.utf8.count + 1 + token.utf8.count + 1 > maxBytes, current != head {
                lines.append(current)
                current = head
            }
            current += " " + token
        }
        lines.append(current)
        return lines
    }
}

/// Everything the pedal can build graphs from, plus the per-slot budget.
public struct PrimitiveCatalogue: Hashable, Sendable, Codable {
    public var budget: Int
    public var primitives: [PrimitiveSpec]

    public init(budget: Int, primitives: [PrimitiveSpec]) {
        self.budget = budget
        self.primitives = primitives
    }

    public func primitive(_ type: String) -> PrimitiveSpec? {
        primitives.first(where: { $0.type == type })
    }

    public var types: [String] { primitives.map(\.type) }

    /// Build from `PRIM` lines, merging continuation lines by type, keeping first-seen order.
    public init(lines: [PrimitiveSpec], budget: Int) {
        var merged: [PrimitiveSpec] = []
        for line in lines {
            if let i = merged.firstIndex(where: { $0.type == line.type }) {
                merged[i].merge(line)
            } else {
                merged.append(line)
            }
        }
        self.init(budget: budget, primitives: merged)
    }

    /// The draft catalogue derived from EFFECT_GRAPH.md's table (bundled as
    /// `Resources/primitives.json`; costs are the app's guesses until the firmware's
    /// `protocol/primitives.json` exists). Falls back to the compiled-in copy if the
    /// resource is missing.
    public static let bundled: PrimitiveCatalogue = {
        if let url = Bundle.module.url(forResource: "primitives", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let cat = try? JSONDecoder().decode(PrimitiveCatalogue.self, from: data) {
            return cat
        }
        return .compiledIn
    }()

    /// Same content as `primitives.json`, as code, so a broken resource never leaves the
    /// validator without a catalogue.
    public static let compiledIn: PrimitiveCatalogue = {
        func ai(_ n: String) -> PortSpec { PortSpec(name: n, kind: .audio, direction: .input) }
        func ao(_ n: String) -> PortSpec { PortSpec(name: n, kind: .audio, direction: .output) }
        func ci(_ n: String) -> PortSpec { PortSpec(name: n, kind: .control, direction: .input) }
        func co(_ n: String) -> PortSpec { PortSpec(name: n, kind: .control, direction: .output) }
        func num(_ n: String, _ unit: String, _ lo: Double, _ hi: Double) -> PrimParamSpec {
            PrimParamSpec(name: n, unit: unit, min: lo, max: hi)
        }
        func en(_ n: String, _ opts: [String]) -> PrimParamSpec { PrimParamSpec(name: n, unit: "enum", options: opts) }
        return PrimitiveCatalogue(budget: 60, primitives: [
            PrimitiveSpec(type: "gain", cost: 1, ports: [ai("in"), ao("out"), ci("mod")],
                          params: [num("gain", "-", 0, 4)]),
            PrimitiveSpec(type: "mix2", cost: 1, ports: [ai("a"), ai("b"), ao("out"), ci("mod")],
                          params: [num("mix", "-", 0, 1)]),
            PrimitiveSpec(type: "delay", cost: 6, ports: [ai("in"), ao("out"), ci("mod")],
                          params: [num("time_ms", "ms", 1, 2000), num("feedback", "-", 0, 0.98), num("tone", "-", 0, 1)]),
            PrimitiveSpec(type: "moddelay", cost: 8, ports: [ai("in"), ao("out"), ci("mod")],
                          params: [num("base_ms", "ms", 0.5, 50), num("depth_ms", "ms", 0, 20), num("feedback", "-", -0.9, 0.9)]),
            PrimitiveSpec(type: "lfo", cost: 1, ports: [co("out")],
                          params: [num("rate_hz", "Hz", 0.05, 20), en("shape", ["sine", "tri", "square", "saw", "ramp", "random"]), num("phase", "-", 0, 1)]),
            PrimitiveSpec(type: "env", cost: 2, ports: [ai("in"), co("out")],
                          params: [num("attack_ms", "ms", 0.1, 500), num("release_ms", "ms", 1, 2000), num("gain", "-", 0, 10)]),
            PrimitiveSpec(type: "filter", cost: 3, ports: [ai("in"), ao("out"), ci("mod")],
                          params: [en("type", ["lp", "hp", "bp", "notch"]), num("cutoff_hz", "Hz", 20, 20000), num("q", "-", 0.3, 10)]),
            PrimitiveSpec(type: "shaper", cost: 6, ports: [ai("in"), ao("out")],
                          params: [num("drive", "-", 1, 50), en("type", ["soft", "hard", "tube", "fold"]), num("bias", "-", -0.5, 0.5)]),
            PrimitiveSpec(type: "tone", cost: 2, ports: [ai("in"), ao("out")],
                          params: [num("bass", "dB", -12, 12), num("treble", "dB", -12, 12)]),
            PrimitiveSpec(type: "reverb", cost: 25, ports: [ai("in"), ao("out")],
                          params: [num("size", "-", 0, 1), num("damp", "-", 0, 1), num("predelay_ms", "ms", 0, 100)]),
            PrimitiveSpec(type: "bitcrush", cost: 2, ports: [ai("in"), ao("out")],
                          params: [num("bits", "-", 2, 16), num("rate_div", "-", 1, 64)]),
            PrimitiveSpec(type: "pitch", cost: 30, ports: [ai("in"), ao("out")],
                          params: [num("semitones", "st", -24, 24)]),
            PrimitiveSpec(type: "dcblock", cost: 1, ports: [ai("in"), ao("out")], params: []),
        ])
    }()
}
