import Foundation

/// A custom effect: a small signal graph of firmware primitives (EFFECT_GRAPH.md).
/// This is the on-disk format, the AI composer's output format and the upload format.
public struct EffectGraph: Codable, Hashable, Sendable, Identifiable {

    /// A node parameter value: numbers for ranges, strings for enum choices.
    public enum ParamValue: Hashable, Sendable, Codable, CustomStringConvertible {
        case number(Double)
        case string(String)

        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let d = try? c.decode(Double.self) { self = .number(d); return }
            if let s = try? c.decode(String.self) { self = .string(s); return }
            // Lenient: a model may write `true`; treat as 1/0 rather than reject the graph.
            if let b = try? c.decode(Bool.self) { self = .number(b ? 1 : 0); return }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "param value must be a number or a string")
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .number(let d): try c.encode(d)
            case .string(let s): try c.encode(s)
            }
        }

        public var number: Double? {
            if case .number(let d) = self { return d }
            return nil
        }

        public var string: String? {
            if case .string(let s) = self { return s }
            return nil
        }

        public var description: String {
            switch self {
            case .number(let d): return PrimParamSpec.format(d)
            case .string(let s): return s
            }
        }
    }

    public struct Node: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var type: String
        public var params: [String: ParamValue]

        public init(id: String, type: String, params: [String: ParamValue] = [:]) {
            self.id = id
            self.type = type
            self.params = params
        }

        enum CodingKeys: String, CodingKey { case id, type, params }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            type = try c.decode(String.self, forKey: .type)
            params = try c.decodeIfPresent([String: ParamValue].self, forKey: .params) ?? [:]
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(type, forKey: .type)
            // Always written (possibly empty) so the firmware never sees a missing key.
            try c.encode(params, forKey: .params)
        }
    }

    public struct Connection: Codable, Hashable, Sendable {
        /// `in`, or `node.port`.
        public var from: String
        /// `out`, or `node.port`.
        public var to: String

        public init(from: String, to: String) {
            self.from = from
            self.to = to
        }
    }

    /// `enum` is the firmware extension: the exposed param selects one of `values`.
    /// `db` (v1.1): displayed linearly in dB; node targets receive 10^(dB/20).
    public enum Curve: String, Codable, Hashable, Sendable, CaseIterable {
        case lin, log, exp, db
        case `enum`
    }

    public struct Target: Codable, Hashable, Sendable {
        public var node: String
        public var param: String
        public var scale: Double?
        public var offset: Double?

        public init(node: String, param: String, scale: Double? = nil, offset: Double? = nil) {
            self.node = node
            self.param = param
            self.scale = scale
            self.offset = offset
        }
    }

    /// A knob the user sees. Its order in `params` is the default knob map.
    public struct ExposedParam: Codable, Hashable, Sendable, Identifiable {
        public var name: String
        public var unit: String
        public var min: Double
        public var max: Double
        public var curve: Curve
        public var defaultValue: Double
        public var targets: [Target]
        /// Labels for `curve == .enum` (value = index).
        public var values: [String]?
        /// A curve word this app does not know (kept so the file round-trips and the
        /// validator can report it as the firmware would: `BAD_PARAM <name> curve`).
        public var unknownCurve: String?

        public var id: String { name }

        public init(name: String, unit: String, min: Double, max: Double, curve: Curve = .lin,
                    defaultValue: Double, targets: [Target], values: [String]? = nil) {
            self.name = name
            self.unit = unit
            self.min = min
            self.max = max
            self.curve = curve
            self.defaultValue = defaultValue
            self.targets = targets
            self.values = values
        }

        enum CodingKeys: String, CodingKey {
            case name, unit, min, max, curve, targets, values
            case defaultValue = "default"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "none"
            min = try c.decode(Double.self, forKey: .min)
            max = try c.decode(Double.self, forKey: .max)
            defaultValue = try c.decodeIfPresent(Double.self, forKey: .defaultValue) ?? min
            targets = try c.decodeIfPresent([Target].self, forKey: .targets) ?? []
            values = try c.decodeIfPresent([String].self, forKey: .values)
            // A `values` list makes an enum (EFFECT_GRAPH.md); an unknown curve word is
            // kept aside for the validator instead of failing the whole file.
            if let raw = try c.decodeIfPresent(String.self, forKey: .curve) {
                if let known = Curve(rawValue: raw) {
                    curve = known
                } else {
                    curve = .lin
                    unknownCurve = raw
                }
            } else {
                curve = (values?.isEmpty == false) ? .enum : .lin
            }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(unit, forKey: .unit)
            try c.encode(min, forKey: .min)
            try c.encode(max, forKey: .max)
            // `enum` is implied by `values` on the wire; unknown words round-trip as found.
            if let raw = unknownCurve {
                try c.encode(raw, forKey: .curve)
            } else if curve != .enum {
                try c.encode(curve, forKey: .curve)
            }
            try c.encode(defaultValue, forKey: .defaultValue)
            try c.encode(targets, forKey: .targets)
            try c.encodeIfPresent(values, forKey: .values)
        }
    }

    public struct TempoBinding: Codable, Hashable, Sendable {
        /// Name of the exposed param tap tempo drives (unit must be ms or Hz).
        public var param: String
        public var divisions: [Double]

        public init(param: String, divisions: [Double]) {
            self.param = param
            self.divisions = divisions
        }
    }

    public var schema: Int
    public var id: UUID
    /// ≤ 16 chars `[A-Za-z0-9_-]`, shown on the OLED.
    public var name: String
    public var title: String?
    public var notes: String?
    /// ISO-8601 text as written; kept as a string so a foreign file round-trips untouched.
    public var created: String?
    public var nodes: [Node]
    public var connections: [Connection]
    public var params: [ExposedParam]
    public var tempo: TempoBinding?

    public init(id: UUID = UUID(), name: String, title: String? = nil, notes: String? = nil,
                created: String? = EffectGraph.nowString(), nodes: [Node], connections: [Connection],
                params: [ExposedParam], tempo: TempoBinding? = nil) {
        self.schema = PedalProtocol.Graph.schema
        self.id = id
        self.name = name
        self.title = title
        self.notes = notes
        self.created = created
        self.nodes = nodes
        self.connections = connections
        self.params = params
        self.tempo = tempo
    }

    enum CodingKeys: String, CodingKey {
        case schema, id, name, title, notes, created, nodes, connections, params, tempo
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? PedalProtocol.Graph.schema
        // A model or a hand-written file may omit the id or write something that is not
        // a UUID; the app assigns one rather than refusing the whole graph.
        if let text = try c.decodeIfPresent(String.self, forKey: .id), let uuid = UUID(uuidString: text) {
            id = uuid
        } else {
            id = UUID()
        }
        name = try c.decode(String.self, forKey: .name)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        created = try c.decodeIfPresent(String.self, forKey: .created)
        nodes = try c.decodeIfPresent([Node].self, forKey: .nodes) ?? []
        connections = try c.decodeIfPresent([Connection].self, forKey: .connections) ?? []
        params = try c.decodeIfPresent([ExposedParam].self, forKey: .params) ?? []
        tempo = try c.decodeIfPresent(TempoBinding.self, forKey: .tempo)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schema, forKey: .schema)
        try c.encode(id.uuidString.lowercased(), forKey: .id)
        try c.encode(name, forKey: .name)
        // The wire form (what is uploaded to the pedal and CRC'd) carries only what the
        // firmware reads. title/notes/created are phone-side metadata; `created` in
        // particular would change the CRC of an otherwise identical graph.
        let wireForm = (encoder.userInfo[Self.wireFormUserInfoKey] as? Bool) == true
        if !wireForm {
            try c.encodeIfPresent(title, forKey: .title)
            try c.encodeIfPresent(notes, forKey: .notes)
            try c.encodeIfPresent(created, forKey: .created)
        }
        try c.encode(nodes, forKey: .nodes)
        try c.encode(connections, forKey: .connections)
        try c.encode(params, forKey: .params)
        try c.encodeIfPresent(tempo, forKey: .tempo)
    }

    // MARK: Convenience

    public var displayTitle: String { (title?.isEmpty == false) ? title! : name }

    public func node(_ id: String) -> Node? { nodes.first(where: { $0.id == id }) }

    public static func nowString(_ date: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    public var createdDate: Date? {
        guard let created else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: created) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: created)
    }

    // MARK: Encoding

    /// Pretty JSON for files and the share sheet.
    public static func fileEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    public static func decoder() -> JSONDecoder { JSONDecoder() }

    public func fileData() throws -> Data {
        try Self.fileEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> EffectGraph {
        try decoder().decode(EffectGraph.self, from: data)
    }

    /// What goes to the pedal: the complete graph as compact JSON (sorted keys, no
    /// whitespace). `UPLOAD … <bytes>` and the CRC are computed over exactly these bytes;
    /// `GRAPH?` lets the app compare them later.
    /// Set to `true` in an encoder's `userInfo` to get the wire form (no title/notes/created).
    public static let wireFormUserInfoKey = CodingUserInfoKey(rawValue: "PedalCore.EffectGraph.wireForm")!

    public func wireData() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        e.userInfo[Self.wireFormUserInfoKey] = true
        return try e.encode(self)
    }

    public func wireCRC32() throws -> UInt32 {
        CRC32.checksum(try wireData())
    }
}

// MARK: - Parameter diff (composer iteration)

/// A human-readable difference between two graphs, for the chat's "what changed" card.
public struct GraphDiff: Hashable, Sendable {
    public struct Change: Hashable, Sendable, Identifiable {
        public let path: String
        public let before: String?
        public let after: String?
        public var id: String { "\(path)|\(before ?? "")|\(after ?? "")" }

        public var summary: String {
            switch (before, after) {
            case (nil, let a?): return "\(path): added \(a)"
            case (let b?, nil): return "\(path): removed (was \(b))"
            case (let b?, let a?): return "\(path): \(b) → \(a)"
            case (nil, nil): return path
            }
        }
    }

    public let changes: [Change]
    public var isEmpty: Bool { changes.isEmpty }

    public init(from old: EffectGraph, to new: EffectGraph) {
        var out: [Change] = []
        let oldNodes = Dictionary(old.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newNodes = Dictionary(new.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in Set(oldNodes.keys).union(newNodes.keys).sorted() {
            switch (oldNodes[id], newNodes[id]) {
            case (nil, let n?):
                out.append(Change(path: "node \(id)", before: nil, after: n.type))
            case (let o?, nil):
                out.append(Change(path: "node \(id)", before: o.type, after: nil))
            case (let o?, let n?):
                if o.type != n.type { out.append(Change(path: "node \(id).type", before: o.type, after: n.type)) }
                for key in Set(o.params.keys).union(n.params.keys).sorted() {
                    let b = o.params[key]?.description
                    let a = n.params[key]?.description
                    if b != a { out.append(Change(path: "\(id).\(key)", before: b, after: a)) }
                }
            case (nil, nil):
                break
            }
        }
        let oldC = Set(old.connections.map { "\($0.from) → \($0.to)" })
        let newC = Set(new.connections.map { "\($0.from) → \($0.to)" })
        for c in oldC.subtracting(newC).sorted() { out.append(Change(path: "connection", before: c, after: nil)) }
        for c in newC.subtracting(oldC).sorted() { out.append(Change(path: "connection", before: nil, after: c)) }
        let oldP = Dictionary(old.params.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let newP = Dictionary(new.params.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for name in Set(oldP.keys).union(newP.keys).sorted() {
            switch (oldP[name], newP[name]) {
            case (nil, let p?):
                out.append(Change(path: "knob \(name)", before: nil, after: Self.describe(p)))
            case (let p?, nil):
                out.append(Change(path: "knob \(name)", before: Self.describe(p), after: nil))
            case (let o?, let n?):
                if Self.describe(o) != Self.describe(n) {
                    out.append(Change(path: "knob \(name)", before: Self.describe(o), after: Self.describe(n)))
                }
            case (nil, nil):
                break
            }
        }
        changes = out
    }

    private static func describe(_ p: EffectGraph.ExposedParam) -> String {
        "\(PrimParamSpec.format(p.min))–\(PrimParamSpec.format(p.max)) \(p.unit) \(p.curve.rawValue) default \(PrimParamSpec.format(p.defaultValue))"
    }
}
