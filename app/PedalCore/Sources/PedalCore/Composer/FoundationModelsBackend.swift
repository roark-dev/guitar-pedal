// On-device composer using Apple's FoundationModels framework (iOS 26 / macOS 26).
//
// Compiles only where the SDK exists (Xcode 26+) and is used only where the OS and
// Apple Intelligence are available; everywhere else `ComposerBackends.preferred` falls
// back to `FakeBackend` with a clear message. If this file ever fails to compile against
// a newer SDK, add `BTPEDAL_NO_FM` to SWIFT_ACTIVE_COMPILATION_CONDITIONS (see
// SETUP-MAC.md) — the rest of the app does not depend on it.
#if canImport(FoundationModels) && !BTPEDAL_NO_FM
import Foundation
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
public final class FoundationModelsBackend: ComposerBackend, @unchecked Sendable {

    public let name = "On-device (Apple Intelligence)"

    public init() {}

    public var availabilityNote: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "This device cannot run Apple Intelligence, so the on-device composer is unavailable. Simulator answers are used instead."
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence in Settings to use the on-device composer."
            case .modelNotReady:
                return "The on-device model is still downloading; try again in a few minutes."
            @unknown default:
                return "The on-device model is unavailable right now."
            }
        }
    }

    public func compose(_ request: ComposeRequest) async throws -> ComposeResult {
        if let note = availabilityNote { throw ComposerError.unavailable(note) }
        let schema: GenerationSchema
        do {
            schema = try Self.makeSchema(catalogue: request.catalogue)
        } catch {
            throw ComposerError.modelFailed("could not build the graph schema: \(error.localizedDescription)")
        }
        let session = LanguageModelSession(instructions: ComposerPrompt.instructions(catalogue: request.catalogue))
        let prompt = ComposerPrompt.userPrompt(request)
        let json: String
        do {
            let response = try await session.respond(to: prompt, schema: schema)
            json = response.content.jsonString
        } catch {
            throw ComposerError.modelFailed(error.localizedDescription)
        }
        return try Self.decode(json)
    }

    // MARK: Schema (built from the live catalogue, so the node-type enum is exactly
    // what this pedal offers)

    static func makeSchema(catalogue: PrimitiveCatalogue) throws -> GenerationSchema {
        typealias S = DynamicGenerationSchema
        typealias P = DynamicGenerationSchema.Property

        let types = catalogue.types.isEmpty ? ["gain"] : catalogue.types
        let nodeType = S(name: "PrimitiveType", description: "A primitive the pedal provides", anyOf: types)

        let nodeParam = S(name: "NodeParam", description: "One node parameter: a number, or a choice word for enum params", properties: [
            P(name: "name", description: "parameter name from the catalogue", schema: S(type: String.self)),
            P(name: "value", description: "numeric value within the catalogue range", schema: S(type: Double.self), isOptional: true),
            P(name: "choice", description: "choice word for enum parameters such as shape or type", schema: S(type: String.self), isOptional: true),
        ])
        let node = S(name: "Node", description: "A processing node", properties: [
            P(name: "id", description: "short unique id: letters, digits, underscore; never in or out", schema: S(type: String.self)),
            P(name: "type", schema: S(referenceTo: "PrimitiveType")),
            P(name: "params", description: "parameters to set; omit ones that keep defaults", schema: S(arrayOf: S(referenceTo: "NodeParam"), minimumElements: 0, maximumElements: 6)),
        ])
        let connection = S(name: "Connection", description: "from a source (in or node.port output) to a destination (out or node.port input)", properties: [
            P(name: "from", schema: S(type: String.self)),
            P(name: "to", schema: S(type: String.self)),
        ])
        let target = S(name: "Target", description: "node parameter a knob drives", properties: [
            P(name: "node", schema: S(type: String.self)),
            P(name: "param", schema: S(type: String.self)),
            P(name: "scale", description: "multiply the knob value before applying", schema: S(type: Double.self), isOptional: true),
            P(name: "offset", description: "add after scaling", schema: S(type: Double.self), isOptional: true),
        ])
        let knob = S(name: "Knob", description: "A knob the player sees", properties: [
            P(name: "name", description: "1-16 chars, letters digits _ -", schema: S(type: String.self)),
            P(name: "unit", description: "Hz, ms, %, dB or -", schema: S(type: String.self)),
            P(name: "min", schema: S(type: Double.self)),
            P(name: "max", description: "greater than min", schema: S(type: Double.self)),
            P(name: "curve", schema: S(name: "Curve", anyOf: ["lin", "log", "exp"])),
            P(name: "default", description: "between min and max", schema: S(type: Double.self)),
            P(name: "targets", schema: S(arrayOf: S(referenceTo: "Target"), minimumElements: 1, maximumElements: 3)),
        ])
        let graph = S(name: "Graph", description: "A complete effect graph", properties: [
            P(name: "name", description: "1-16 chars, letters digits _ -, shown on the pedal", schema: S(type: String.self)),
            P(name: "explanation", description: "one sentence for the player about the sound", schema: S(type: String.self)),
            P(name: "nodes", schema: S(arrayOf: S(referenceTo: "Node"), minimumElements: 1, maximumElements: PedalProtocol.Graph.maxNodes)),
            P(name: "connections", schema: S(arrayOf: S(referenceTo: "Connection"), minimumElements: 1, maximumElements: PedalProtocol.Graph.maxConnections)),
            P(name: "params", schema: S(arrayOf: S(referenceTo: "Knob"), minimumElements: 0, maximumElements: PedalProtocol.Graph.maxExposedParams)),
        ])
        return try GenerationSchema(root: graph, dependencies: [nodeType, nodeParam, node, connection, target, knob])
    }

    // MARK: Decoding the model's JSON into an EffectGraph

    struct Generated: Decodable {
        struct NodeParam: Decodable { let name: String; let value: Double?; let choice: String? }
        struct Node: Decodable { let id: String; let type: String; let params: [NodeParam]? }
        struct Connection: Decodable { let from: String; let to: String }
        struct Target: Decodable { let node: String; let param: String; let scale: Double?; let offset: Double? }
        struct Knob: Decodable {
            let name: String
            let unit: String?
            let min: Double
            let max: Double
            let curve: String?
            let `default`: Double?
            let targets: [Target]?
        }
        let name: String
        let explanation: String?
        let nodes: [Node]
        let connections: [Connection]
        let params: [Knob]?
    }

    static func decode(_ json: String) throws -> ComposeResult {
        let g: Generated
        do {
            g = try JSONDecoder().decode(Generated.self, from: Data(json.utf8))
        } catch {
            throw ComposerError.modelFailed("the answer was not a graph (\(error.localizedDescription))")
        }
        let nodes = g.nodes.map { n -> EffectGraph.Node in
            var params: [String: EffectGraph.ParamValue] = [:]
            for p in n.params ?? [] {
                if let c = p.choice, !c.isEmpty { params[p.name] = .string(c) }
                else if let v = p.value { params[p.name] = .number(v) }
            }
            return EffectGraph.Node(id: n.id, type: n.type, params: params)
        }
        let connections = g.connections.map { EffectGraph.Connection(from: $0.from, to: $0.to) }
        let params = (g.params ?? []).map { k -> EffectGraph.ExposedParam in
            EffectGraph.ExposedParam(
                name: k.name,
                unit: (k.unit?.isEmpty == false) ? k.unit! : "-",
                min: k.min, max: k.max,
                curve: EffectGraph.Curve(rawValue: k.curve ?? "lin") ?? .lin,
                defaultValue: k.`default` ?? k.min,
                targets: (k.targets ?? []).map { EffectGraph.Target(node: $0.node, param: $0.param, scale: $0.scale, offset: $0.offset) }
            )
        }
        let name = Self.sanitizeName(g.name)
        let graph = EffectGraph(name: name, title: g.name, nodes: nodes, connections: connections, params: params)
        return ComposeResult(graph: graph, explanation: g.explanation ?? "Here is a graph for that.")
    }

    /// Models love spaces in names; the pedal does not. "Wobble Verb" → "WobbleVerb".
    static func sanitizeName(_ raw: String) -> String {
        var s = raw.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        if s.isEmpty { s = "Custom" }
        return String(s.prefix(PedalProtocol.nameMaxLength))
    }
}
#endif

// MARK: - Choosing a backend

/// Picks the composer backend for this device and the user's setting.
public enum ComposerBackends {
    /// `preference`: "auto" (on-device when possible) or "fake".
    public static func preferred(_ preference: String, simulatorMode: Bool) -> any ComposerBackend {
        if preference == "fake" { return FakeBackend() }
        #if canImport(FoundationModels) && !BTPEDAL_NO_FM
        if #available(iOS 26.0, macOS 26.0, *) {
            let onDevice = FoundationModelsBackend()
            if onDevice.availabilityNote == nil { return onDevice }
            // Not available: in simulator mode fall back silently, otherwise surface why.
            return simulatorMode ? FakeBackend() : UnavailableBackend(note: onDevice.availabilityNote ?? "On-device model unavailable.")
        }
        #endif
        return simulatorMode
            ? FakeBackend()
            : UnavailableBackend(note: "The on-device composer needs iOS 26 / macOS 26 with Apple Intelligence. Simulator mode uses canned answers.")
    }

    /// True when this build can ever offer the on-device model.
    public static var onDeviceCompiledIn: Bool {
        #if canImport(FoundationModels) && !BTPEDAL_NO_FM
        return true
        #else
        return false
        #endif
    }
}

/// A backend that only explains why composing is not possible here.
public struct UnavailableBackend: ComposerBackend {
    public let name = "Unavailable"
    public let note: String

    public init(note: String) {
        self.note = note
    }

    public var availabilityNote: String? { note }

    public func compose(_ request: ComposeRequest) async throws -> ComposeResult {
        throw ComposerError.unavailable(note)
    }
}
