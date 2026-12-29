import Foundation

/// One finding of `GraphValidator`.
public struct GraphIssue: Hashable, Sendable, Identifiable {
    public enum Severity: String, Sendable { case error, warning }

    public let severity: Severity
    /// Where, e.g. `nodes[2].params.rate_hz` or `connections[3]`.
    public let path: String
    /// Human sentence for the UI.
    public let message: String
    /// The firmware's `ERR GRAPH` reason this corresponds to (`UNKNOWN_NODE lfo2`…),
    /// so the mock pedal and the app agree on wording.
    public let reason: String

    public var id: String { "\(severity.rawValue):\(path):\(message)" }

    public init(_ severity: Severity, path: String, message: String, reason: String) {
        self.severity = severity
        self.path = path
        self.message = message
        self.reason = reason
    }
}

public struct ValidationReport: Hashable, Sendable {
    public let issues: [GraphIssue]
    /// Sum of node costs (plus one `dcblock` per `shaper`, which the firmware inserts).
    public let cost: Int
    public let budget: Int?

    public var errors: [GraphIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [GraphIssue] { issues.filter { $0.severity == .warning } }
    public var isValid: Bool { errors.isEmpty }
    /// The reason text the pedal would send for the first error.
    public var firstErrorReason: String? { errors.first?.reason }

    public init(issues: [GraphIssue], cost: Int, budget: Int?) {
        self.issues = issues
        self.cost = cost
        self.budget = budget
    }
}

/// Checks a graph against the schema rules in EFFECT_GRAPH.md and a primitive
/// catalogue. Pure; used by the Library, the composer (before anything is shown) and the
/// simulated pedal (to produce realistic `ERR GRAPH` replies).
public enum GraphValidator {

    public static func validate(_ g: EffectGraph, catalogue: PrimitiveCatalogue) -> ValidationReport {
        var issues: [GraphIssue] = []
        func err(_ path: String, _ message: String, _ reason: String) {
            issues.append(GraphIssue(.error, path: path, message: message, reason: reason))
        }
        func warn(_ path: String, _ message: String) {
            issues.append(GraphIssue(.warning, path: path, message: message, reason: "WARNING"))
        }

        // MARK: Header
        if g.schema != PedalProtocol.Graph.schema {
            err("schema", "Schema \(g.schema) is not supported (expected \(PedalProtocol.Graph.schema)).", "SCHEMA")
        }
        if !PedalProtocol.isValidName(g.name) {
            err("name", "Name must be 1–16 characters of A–Z, a–z, 0–9, _ or - (no spaces).", "SCHEMA")
        }

        // MARK: Nodes
        if g.nodes.isEmpty {
            err("nodes", "A graph needs at least one node.", "SCHEMA")
        }
        if g.nodes.count > PedalProtocol.Graph.maxNodes {
            err("nodes", "Too many nodes (\(g.nodes.count); the pedal allows \(PedalProtocol.Graph.maxNodes)).", "TOO_MANY_NODES")
        }
        var seenIDs = Set<String>()
        var specsByNode: [String: PrimitiveSpec] = [:]
        var cost = 0
        for (i, node) in g.nodes.enumerated() {
            let path = "nodes[\(i)]"
            if !Self.isValidNodeID(node.id) {
                err("\(path).id", "Node id '\(node.id)' must be 1–12 letters, digits or _ and not 'in' or 'out'.", "SCHEMA")
            }
            if !seenIDs.insert(node.id).inserted {
                err("\(path).id", "Duplicate node id '\(node.id)'.", "SCHEMA")
            }
            guard let spec = catalogue.primitive(node.type) else {
                err("\(path).type", "The pedal has no '\(node.type)' primitive.", "UNKNOWN_NODE \(node.type)")
                continue
            }
            specsByNode[node.id] = spec
            cost += spec.cost
            if node.type == "shaper", let dc = catalogue.primitive("dcblock") { cost += dc.cost }
            for (key, value) in node.params.sorted(by: { $0.key < $1.key }) {
                let ppath = "\(path).params.\(key)"
                guard let pspec = spec.param(named: key) else {
                    err(ppath, "'\(node.type)' has no parameter '\(key)'.", "BAD_PARAM \(node.id).\(key)")
                    continue
                }
                if pspec.isEnum {
                    guard let s = value.string, pspec.options?.contains(s) == true else {
                        err(ppath, "'\(key)' must be one of \(pspec.options?.joined(separator: ", ") ?? "").", "BAD_PARAM \(node.id).\(key)")
                        continue
                    }
                } else {
                    guard let d = value.number, d.isFinite else {
                        err(ppath, "'\(key)' must be a number.", "BAD_PARAM \(node.id).\(key)")
                        continue
                    }
                    if let lo = pspec.min, d < lo { err(ppath, "'\(key)' = \(value) is below the minimum \(PrimParamSpec.format(lo)).", "BAD_PARAM \(node.id).\(key)") }
                    if let hi = pspec.max, d > hi { err(ppath, "'\(key)' = \(value) is above the maximum \(PrimParamSpec.format(hi)).", "BAD_PARAM \(node.id).\(key)") }
                }
            }
        }

        // MARK: Connections
        if g.connections.count > PedalProtocol.Graph.maxConnections {
            err("connections", "Too many connections (\(g.connections.count); the pedal allows \(PedalProtocol.Graph.maxConnections)).", "SCHEMA")
        }
        struct Endpoint {
            let node: String?   // nil for in/out
            let port: PortSpec
        }
        func resolve(_ text: String, isSource: Bool, path: String) -> Endpoint? {
            if text == "in" {
                guard isSource else { err(path, "'in' is the slot input; it cannot be a destination.", "UNKNOWN_PORT in"); return nil }
                return Endpoint(node: nil, port: PortSpec(name: "in", kind: .audio, direction: .output))
            }
            if text == "out" {
                guard !isSource else { err(path, "'out' is the slot output; it cannot be a source.", "UNKNOWN_PORT out"); return nil }
                return Endpoint(node: nil, port: PortSpec(name: "out", kind: .audio, direction: .input))
            }
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 2 else {
                err(path, "'\(text)' must be 'in', 'out' or 'node.port'.", "UNKNOWN_PORT \(text)")
                return nil
            }
            let nodeID = String(parts[0]), portName = String(parts[1])
            guard seenIDs.contains(nodeID) else {
                err(path, "Unknown node '\(nodeID)' in '\(text)'.", "UNKNOWN_PORT \(text)")
                return nil
            }
            guard let spec = specsByNode[nodeID] else { return nil } // already reported as UNKNOWN_NODE
            guard let port = spec.port(named: portName) else {
                err(path, "'\(spec.type)' has no port '\(portName)'.", "UNKNOWN_PORT \(text)")
                return nil
            }
            let wantedDirection: PortSpec.Direction = isSource ? .output : .input
            guard port.direction == wantedDirection else {
                err(path, "'\(text)' is an \(port.direction == .input ? "input" : "output"); it cannot be a \(isSource ? "source" : "destination").", "UNKNOWN_PORT \(text)")
                return nil
            }
            return Endpoint(node: nodeID, port: port)
        }

        var edges: [String: Set<String>] = [:]      // node → nodes it feeds
        var fedInputs = Set<String>()               // "node.port" that have a source
        var outConnected = false
        var inUsed = false
        var seenPairs = Set<String>()
        for (i, c) in g.connections.enumerated() {
            let path = "connections[\(i)]"
            if !seenPairs.insert("\(c.from)>\(c.to)").inserted {
                warn(path, "Duplicate connection \(c.from) → \(c.to).")
            }
            guard let src = resolve(c.from, isSource: true, path: path),
                  let dst = resolve(c.to, isSource: false, path: path) else { continue }
            if src.port.kind != dst.port.kind {
                err(path, "Cannot connect \(src.port.kind.rawValue) '\(c.from)' to \(dst.port.kind.rawValue) '\(c.to)'.", "KIND_MISMATCH \(c.from) \(c.to)")
                continue
            }
            if let s = src.node, let d = dst.node { edges[s, default: []].insert(d) }
            if dst.node == nil { outConnected = true } else { fedInputs.insert(c.to) }
            if src.node == nil { inUsed = true }
        }
        if !outConnected, !g.connections.isEmpty || !g.nodes.isEmpty {
            err("connections", "Nothing is connected to 'out' — the effect would be silent.", "SCHEMA")
        }
        if !inUsed { warn("connections", "'in' is not used; the effect ignores the guitar signal.") }

        // Audio inputs with no source are silent — a mistake nearly every time.
        for node in g.nodes {
            guard let spec = specsByNode[node.id] else { continue }
            for port in spec.audioInputs where !fedInputs.contains("\(node.id).\(port.name)") {
                warn("nodes.\(node.id)", "Audio input '\(node.id).\(port.name)' has no source.")
            }
        }

        // MARK: Cycles (DFS, three colours)
        var colour: [String: Int] = [:]
        var cyclic = false
        func visit(_ n: String) {
            if cyclic { return }
            switch colour[n] ?? 0 {
            case 1: cyclic = true; return
            case 2: return
            default: break
            }
            colour[n] = 1
            for m in edges[n] ?? [] { visit(m) }
            colour[n] = 2
        }
        for node in g.nodes where (colour[node.id] ?? 0) == 0 { visit(node.id) }
        if cyclic {
            err("connections", "The graph has a feedback loop. Use a delay node's 'feedback' parameter instead.", "CYCLE")
        }

        // MARK: Exposed params
        if g.params.count > PedalProtocol.Graph.maxExposedParams {
            err("params", "Too many knobs (\(g.params.count); at most \(PedalProtocol.Graph.maxExposedParams)).", "SCHEMA")
        }
        var seenParamNames = Set<String>()
        for (i, p) in g.params.enumerated() {
            let path = "params[\(i)]"
            if !PedalProtocol.isValidName(p.name) {
                err("\(path).name", "Knob name '\(p.name)' must be 1–16 characters of A–Z, a–z, 0–9, _ or -.", "SCHEMA")
            }
            if !seenParamNames.insert(p.name).inserted {
                err("\(path).name", "Duplicate knob name '\(p.name)'.", "SCHEMA")
            }
            if p.unit.utf8.count > 8 { err("\(path).unit", "Unit '\(p.unit)' is too long.", "SCHEMA") }
            if !(p.min < p.max) { err("\(path).min", "min must be less than max.", "SCHEMA") }
            if p.curve == .log, p.min <= 0 { err("\(path).curve", "A log curve needs min > 0.", "SCHEMA") }
            if !(p.defaultValue >= p.min && p.defaultValue <= p.max) {
                err("\(path).default", "default \(PrimParamSpec.format(p.defaultValue)) is outside \(PrimParamSpec.format(p.min))–\(PrimParamSpec.format(p.max)).", "SCHEMA")
            }
            if p.targets.isEmpty { warn(path, "Knob '\(p.name)' controls nothing.") }
            for (j, t) in p.targets.enumerated() {
                let tpath = "\(path).targets[\(j)]"
                guard seenIDs.contains(t.node) else {
                    err(tpath, "Knob '\(p.name)' targets unknown node '\(t.node)'.", "BAD_PARAM \(t.node).\(t.param)")
                    continue
                }
                guard let spec = specsByNode[t.node] else { continue }
                guard let pspec = spec.param(named: t.param) else {
                    err(tpath, "'\(spec.type)' has no parameter '\(t.param)'.", "BAD_PARAM \(t.node).\(t.param)")
                    continue
                }
                if pspec.isEnum {
                    err(tpath, "A knob cannot drive the choice parameter '\(t.param)'.", "BAD_PARAM \(t.node).\(t.param)")
                }
                if let s = t.scale, !s.isFinite { err(tpath, "scale must be a number.", "SCHEMA") }
                if let o = t.offset, !o.isFinite { err(tpath, "offset must be a number.", "SCHEMA") }
            }
        }

        // MARK: Tempo
        if let tempo = g.tempo {
            if !seenParamNames.contains(tempo.param) {
                err("tempo.param", "Tempo refers to unknown knob '\(tempo.param)'.", "SCHEMA")
            }
            if tempo.divisions.isEmpty || tempo.divisions.contains(where: { !($0 > 0) }) {
                err("tempo.divisions", "Tempo divisions must be positive numbers.", "SCHEMA")
            }
        }

        // MARK: Budget
        if cost > catalogue.budget {
            err("nodes", "Too heavy for one slot: cost \(cost) of \(catalogue.budget).", "BUDGET \(cost) \(catalogue.budget)")
        }

        return ValidationReport(issues: issues, cost: cost, budget: catalogue.budget)
    }

    public static func isValidNodeID(_ s: String) -> Bool {
        guard !s.isEmpty, s.utf8.count <= 12, s != "in", s != "out" else { return false }
        return s.utf8.allSatisfy { c in
            (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
        }
    }
}
