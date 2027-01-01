import Foundation

/// One finding of `GraphValidator`.
public struct GraphIssue: Hashable, Sendable, Identifiable {
    public enum Severity: String, Sendable { case error, warning }

    public let severity: Severity
    /// Where, e.g. `nodes[2].params.rate_hz` or `connections[3]`.
    public let path: String
    /// Human sentence for the UI.
    public let message: String
    /// The firmware's `ERR GRAPH` reason this corresponds to (`UNKNOWN_NODE warp`,
    /// `BUDGET 110 100`…), so the simulated pedal and the app agree on wording.
    public let reason: String

    public var id: String { "\(severity.rawValue):\(path):\(message)" }

    public init(_ severity: Severity, path: String, message: String, reason: String) {
        self.severity = severity
        self.path = path
        self.message = message
        self.reason = reason
    }

    /// Plain words for a firmware `ERR GRAPH <reason>` text (used when the pedal rejects
    /// a graph the app's own validator let through, e.g. after a firmware update).
    public static func describe(reason: String) -> String {
        let parts = reason.split(separator: " ").map(String.init)
        guard let head = parts.first else { return reason }
        let rest = parts.dropFirst().joined(separator: " ")
        switch head {
        case "PARSE": return "the JSON could not be parsed (\(rest))"
        case "SCHEMA": return "schema problem: \(rest)"
        case "TOO_MANY_NODES": return "too many nodes"
        case "TOO_MANY_CONNECTIONS": return "too many connections"
        case "TOO_MANY_PARAMS": return "too many exposed parameters"
        case "UNKNOWN_NODE": return "unknown primitive type “\(rest)”"
        case "UNKNOWN_PORT": return "unknown port \(rest)"
        case "KIND_MISMATCH": return "audio and control ports mixed (\(rest))"
        case "BAD_PARAM": return "bad parameter \(rest)"
        case "FAN_IN": return "too many connections into one input (\(rest))"
        case "CYCLE": return "the signal path loops back on itself"
        case "BUDGET":
            let n = parts.dropFirst()
            return n.count == 2 ? "DSP cost \(n.first!) exceeds the budget of \(n.last!)" : "over the DSP budget"
        default: return reason
        }
    }
}

public struct ValidationReport: Hashable, Sendable {
    public let issues: [GraphIssue]
    /// Sum of node costs.
    public let cost: Int
    public let budget: Int

    public var errors: [GraphIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [GraphIssue] { issues.filter { $0.severity == .warning } }
    public var isValid: Bool { errors.isEmpty }
    /// The reason text the pedal would send for the first error.
    public var firstErrorReason: String? { errors.first?.reason }

    public init(issues: [GraphIssue], cost: Int, budget: Int) {
        self.issues = issues
        self.cost = cost
        self.budget = budget
    }
}

/// Checks a graph against the schema rules in EFFECT_GRAPH.md, the catalogue's limits
/// and the firmware's reasons (vectors.json). Pure; used by the Library, the composer
/// (before anything is shown) and the simulated pedal (to produce the same `ERR GRAPH`
/// lines as the firmware). Mirrored by `validate_graph` in tools/refcodec.py.
public enum GraphValidator {

    public static func validate(_ g: EffectGraph, catalogue: PrimitiveCatalogue, jsonBytes: Int? = nil) -> ValidationReport {
        let lim = catalogue.limits
        var issues: [GraphIssue] = []
        func err(_ path: String, _ message: String, _ reason: String) {
            issues.append(GraphIssue(.error, path: path, message: message, reason: reason))
        }
        func warn(_ path: String, _ message: String) {
            issues.append(GraphIssue(.warning, path: path, message: message, reason: "WARNING"))
        }

        // MARK: Header
        if g.schema != PedalProtocol.Graph.schema {
            err("schema", "Schema \(g.schema) is not supported (expected \(PedalProtocol.Graph.schema)).", "SCHEMA schema")
        }
        if !PedalProtocol.isValidName(g.name) {
            err("name", "Name must be 1–16 characters of A–Z, a–z, 0–9, _ or - (no spaces).", "SCHEMA name")
        }
        let bytes = jsonBytes ?? ((try? g.wireData())?.count ?? 0)
        if bytes > lim.maxJSONBytes {
            err("size", "The graph is \(bytes) bytes; the pedal accepts at most \(lim.maxJSONBytes).", "SCHEMA too-big")
        }

        // MARK: Nodes
        if g.nodes.isEmpty {
            err("nodes", "A graph needs at least one node.", "SCHEMA nodes")
        }
        if g.nodes.count > lim.maxNodes {
            err("nodes", "Too many nodes (\(g.nodes.count); the pedal allows \(lim.maxNodes)).", "TOO_MANY_NODES")
        }
        var seenIDs = Set<String>()
        var specsByNode: [String: PrimitiveSpec] = [:]
        var cost = 0
        for (i, node) in g.nodes.enumerated() {
            let path = "nodes[\(i)]"
            if !Self.isValidNodeID(node.id, maxLength: lim.nodeIDMaxLen) {
                err("\(path).id", "Node id '\(node.id)' must be 1–\(lim.nodeIDMaxLen) letters, digits or _ and not 'in' or 'out'.", "SCHEMA node-id \(node.id)")
            }
            if !seenIDs.insert(node.id).inserted {
                err("\(path).id", "Duplicate node id '\(node.id)'.", "SCHEMA duplicate-node \(node.id)")
            }
            guard let spec = catalogue.primitive(node.type) else {
                err("\(path).type", "The pedal has no '\(node.type)' primitive.", "UNKNOWN_NODE \(node.type)")
                continue
            }
            specsByNode[node.id] = spec
            cost += spec.cost
            for (key, value) in node.params.sorted(by: { $0.key < $1.key }) {
                let ppath = "\(path).params.\(key)"
                guard let pspec = spec.param(named: key) else {
                    err(ppath, "'\(node.type)' has no parameter '\(key)'.", "BAD_PARAM \(node.id).\(key)")
                    continue
                }
                if pspec.isEnum {
                    guard let s = value.string, pspec.values?.contains(s) == true else {
                        err(ppath, "'\(key)' must be one of \(pspec.values?.joined(separator: ", ") ?? "").", "BAD_PARAM \(node.id).\(key)")
                        continue
                    }
                } else {
                    guard let d = value.number, d.isFinite, d >= pspec.min, d <= pspec.max else {
                        err(ppath, "'\(key)' = \(value) is outside \(PrimParamSpec.format(pspec.min))–\(PrimParamSpec.format(pspec.max)).", "BAD_PARAM \(node.id).\(key)")
                        continue
                    }
                }
            }
        }

        // MARK: Connections
        if g.connections.count > lim.maxConnections {
            err("connections", "Too many connections (\(g.connections.count); the pedal allows \(lim.maxConnections)).", "SCHEMA connections")
        }
        struct Endpoint {
            let node: String?   // nil for in/out
            let port: PortSpec
        }
        func resolve(_ text: String, isSource: Bool, path: String) -> Endpoint? {
            if text == "in" {
                guard isSource else {
                    err(path, "'in' is the slot input; it cannot be a destination.", "UNKNOWN_PORT in")
                    return nil
                }
                return Endpoint(node: nil, port: PortSpec(name: "in", kind: .audio, direction: .output))
            }
            if text == "out" {
                guard !isSource else {
                    err(path, "'out' is the slot output; it cannot be a source.", "UNKNOWN_PORT out")
                    return nil
                }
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
            let wantedDirection: PortSpec.Direction = isSource ? .output : .input
            guard let port = spec.port(named: portName), port.direction == wantedDirection else {
                err(path, "'\(spec.type)' has no \(isSource ? "output" : "input") port '\(portName)'.", "UNKNOWN_PORT \(text)")
                return nil
            }
            return Endpoint(node: nodeID, port: port)
        }

        var edges: [String: Set<String>] = [:]      // node → nodes it feeds
        var fedInputs: [String: Int] = [:]          // "node.port" → number of sources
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
            fedInputs[c.to, default: 0] += 1
            if fedInputs[c.to] == lim.maxFanIn + 1 {
                err(path, "More than \(lim.maxFanIn) sources feed '\(c.to)'.", "SCHEMA fan-in \(c.to)")
            }
            if dst.node == nil { outConnected = true }
            if src.node == nil { inUsed = true }
        }
        if !outConnected { warn("connections", "Nothing is connected to 'out' — the effect would be silent.") }
        if !inUsed { warn("connections", "'in' is not used; the effect ignores the guitar signal.") }

        // Audio inputs with no source are silent — a mistake nearly every time.
        for node in g.nodes {
            guard let spec = specsByNode[node.id] else { continue }
            for port in spec.audioInputs where fedInputs["\(node.id).\(port.name)"] == nil {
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
        if g.params.count > lim.maxParams {
            err("params", "Too many knobs (\(g.params.count); at most \(lim.maxParams)).", "SCHEMA params")
        }
        var paramsByName: [String: EffectGraph.ExposedParam] = [:]
        for (i, p) in g.params.enumerated() {
            let path = "params[\(i)]"
            if !PedalProtocol.isValidName(p.name) {
                err("\(path).name", "Knob name '\(p.name)' must be 1–16 characters of A–Z, a–z, 0–9, _ or -.", "SCHEMA param-name \(p.name)")
            }
            if paramsByName[p.name] != nil {
                err("\(path).name", "Duplicate knob name '\(p.name)'.", "SCHEMA duplicate-param \(p.name)")
            }
            paramsByName[p.name] = p
            if p.unit.utf8.count > 8 { err("\(path).unit", "Unit '\(p.unit)' is too long.", "SCHEMA param-unit \(p.name)") }
            if let raw = p.unknownCurve {
                err("\(path).curve", "Curve '\(raw)' is not one of lin, log, exp, db (or a values list).", "BAD_PARAM \(p.name) curve")
            }
            if p.curve == .enum, p.values?.isEmpty != false {
                err("\(path).values", "An enum knob needs a 'values' list.", "SCHEMA param-values \(p.name)")
            }
            if !(p.min < p.max) { err("\(path).min", "min must be less than max.", "SCHEMA param-range \(p.name)") }
            if p.curve == .log, p.min <= 0 { err("\(path).curve", "A log curve needs min > 0.", "SCHEMA param-log \(p.name)") }
            if !(p.defaultValue >= p.min && p.defaultValue <= p.max) {
                err("\(path).default", "default \(PrimParamSpec.format(p.defaultValue)) is outside \(PrimParamSpec.format(p.min))–\(PrimParamSpec.format(p.max)).", "SCHEMA param-default \(p.name)")
            }
            if p.targets.isEmpty { warn(path, "Knob '\(p.name)' controls nothing.") }
            if p.targets.count > lim.maxTargetsPerParam {
                err("\(path).targets", "Knob '\(p.name)' drives more than \(lim.maxTargetsPerParam) parameters.", "SCHEMA param-targets \(p.name)")
            }
            for (j, t) in p.targets.enumerated() {
                let tpath = "\(path).targets[\(j)]"
                guard seenIDs.contains(t.node) else {
                    err(tpath, "Knob '\(p.name)' targets unknown node '\(t.node)'.", "BAD_PARAM \(t.node).\(t.param)")
                    continue
                }
                guard let spec = specsByNode[t.node] else { continue }
                guard let pspec = spec.param(named: t.param), !pspec.isEnum else {
                    err(tpath, "'\(spec.type)' has no knob-controllable parameter '\(t.param)'.", "BAD_PARAM \(t.node).\(t.param)")
                    continue
                }
                if let s = t.scale, !s.isFinite { err(tpath, "scale must be a number.", "SCHEMA param-scale \(p.name)") }
                if let o = t.offset, !o.isFinite { err(tpath, "offset must be a number.", "SCHEMA param-offset \(p.name)") }
            }
        }

        // MARK: Tempo (firmware: the bound param must be ms or Hz)
        if let tempo = g.tempo {
            if let bound = paramsByName[tempo.param] {
                if bound.unit != "ms" && bound.unit != "Hz" {
                    err("tempo.param", "Tap tempo can only drive a knob in ms or Hz ('\(tempo.param)' is \(bound.unit)).", "SCHEMA tempo-unit")
                }
            } else {
                err("tempo.param", "Tempo refers to unknown knob '\(tempo.param)'.", "SCHEMA tempo-param")
            }
            if tempo.divisions.isEmpty || tempo.divisions.contains(where: { !($0 > 0) }) {
                err("tempo.divisions", "Tempo divisions must be positive numbers.", "SCHEMA tempo-divisions")
            }
        }

        // MARK: Budget
        if cost > catalogue.budget {
            err("nodes", "Too heavy for one slot: cost \(cost) of \(catalogue.budget).", "BUDGET \(cost) \(catalogue.budget)")
        }

        return ValidationReport(issues: issues, cost: cost, budget: catalogue.budget)
    }

    public static func isValidNodeID(_ s: String, maxLength: Int = 15) -> Bool {
        guard !s.isEmpty, s.utf8.count <= maxLength, s != "in", s != "out" else { return false }
        return s.utf8.allSatisfy { c in
            (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
        }
    }
}
