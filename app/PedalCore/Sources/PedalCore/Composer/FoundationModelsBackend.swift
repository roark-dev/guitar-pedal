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

    /// Live availability, mapped onto the app's state enum.
    public static func state() -> OnDeviceModelState {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return .deviceNotEligible
            case .appleIntelligenceNotEnabled: return .appleIntelligenceOff
            case .modelNotReady: return .modelDownloading
            @unknown default: return .unknown(String(describing: reason))
            }
        }
    }

    public var availabilityNote: String? {
        let s = Self.state()
        return s.isAvailable ? nil : s.reason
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
            P(name: "curve", description: "db shows dB and feeds the node 10^(dB/20)", schema: S(name: "Curve", anyOf: ["lin", "log", "exp", "db"])),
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

/// The user's composer preference (Settings → AI composer). Stored as its raw value in
/// settings.json under `composerBackend`; the legacy value "fake" reads as `.canned`.
public enum ComposerPreference: String, CaseIterable, Sendable, Codable {
    /// On-device model when available, canned answers otherwise.
    case auto
    /// On-device model only; composing explains the reason instead of falling back.
    case onDevice
    /// Offline canned answers, by choice.
    case canned

    public init(stored: String) {
        switch stored {
        case "onDevice", "on-device": self = .onDevice
        case "canned", "fake": self = .canned
        default: self = .auto
        }
    }

    public var title: String {
        switch self {
        case .auto: return "Auto"
        case .onDevice: return "On-device"
        case .canned: return "Canned"
        }
    }
}

/// Why the on-device model can or cannot be used right now. Mirrors
/// `SystemLanguageModel.default.availability` plus the two reasons Apple's enum cannot
/// express (not compiled in, OS too old), so the UI never has to hide the reason.
public enum OnDeviceModelState: Equatable, Sendable {
    case available
    case notCompiledIn
    case osTooOld
    case appleIntelligenceOff
    case modelDownloading
    case deviceNotEligible
    case unknown(String)

    public var isAvailable: Bool { self == .available }

    /// One plain sentence.
    public var reason: String {
        switch self {
        case .available:
            return "Apple's on-device model is ready. Nothing leaves this device."
        case .notCompiledIn:
            return "This build was compiled without the on-device model (BTPEDAL_NO_FM), so only canned answers exist."
        case .osTooOld:
            return "The on-device model needs iOS 26 / macOS 26. This device runs an older system."
        case .appleIntelligenceOff:
            return "Apple Intelligence is turned off. Turn it on in \(Self.settingsPath), then come back — the download can take a while."
        case .modelDownloading:
            return "Apple Intelligence is on but the model is still downloading (or not ready yet). Keep the device on power and Wi-Fi and check again in a few minutes."
        case .deviceNotEligible:
            return "This device cannot run Apple Intelligence (it needs an Apple Silicon Mac, or an iPhone 15 Pro or newer)."
        case .unknown(let text):
            return "The on-device model is unavailable: \(text)."
        }
    }

    /// Short label for pickers and banners.
    public var shortReason: String {
        switch self {
        case .available: return "ready"
        case .notCompiledIn: return "not in this build"
        case .osTooOld: return "needs iOS 26 / macOS 26"
        case .appleIntelligenceOff: return "Apple Intelligence is off"
        case .modelDownloading: return "model downloading"
        case .deviceNotEligible: return "device not eligible"
        case .unknown: return "unavailable"
        }
    }

    public static var settingsPath: String {
        #if os(macOS)
        return "System Settings → Apple Intelligence & Siri"
        #else
        return "Settings → Apple Intelligence & Siri"
        #endif
    }
}

/// What the app is composing with right now, and why. Built by `ComposerBackends.resolve`.
public struct ComposerStatus: Equatable, Sendable {
    public let preference: ComposerPreference
    public let onDevice: OnDeviceModelState
    /// Name of the backend actually in use.
    public let activeName: String
    public let usingOnDevice: Bool
    public let usingCanned: Bool

    /// One line for the composer header: "On-device (Apple Intelligence)" or
    /// "Canned answers — Apple Intelligence is off".
    public var headline: String {
        if usingOnDevice { return activeName }
        if usingCanned {
            return preference == .canned ? "Canned answers (your choice)" : "Canned answers — \(onDevice.shortReason)"
        }
        return "Composer unavailable — \(onDevice.shortReason)"
    }

    /// The full explanation for Settings.
    public var detail: String {
        switch (preference, onDevice.isAvailable) {
        case (.canned, true):
            return "You chose canned answers. \(onDevice.reason) Pick Auto or On-device to use it."
        case (.canned, false):
            return "You chose canned answers. \(onDevice.reason)"
        case (_, true):
            return onDevice.reason
        case (.auto, false):
            return "Falling back to canned answers (a few fixed recipes, no language model). \(onDevice.reason)"
        case (.onDevice, false):
            return "Composing is disabled until the model is available. \(onDevice.reason) Pick Auto to use canned answers meanwhile."
        }
    }
}

/// Picks the composer backend for this device and the user's preference. The on-device
/// model is preferred whenever it is available, regardless of transport (simulator or
/// Bluetooth); the reason for any fallback is always reported through `ComposerStatus`.
public enum ComposerBackends {

    /// Availability of Apple's on-device model right now (cheap; safe to call often —
    /// it changes when the user turns Apple Intelligence on or the download finishes).
    public static func onDeviceState() -> OnDeviceModelState {
        #if canImport(FoundationModels) && !BTPEDAL_NO_FM
        if #available(iOS 26.0, macOS 26.0, *) {
            return FoundationModelsBackend.state()
        }
        return .osTooOld
        #else
        return .notCompiledIn
        #endif
    }

    public static func resolve(_ preference: ComposerPreference) -> (backend: any ComposerBackend, status: ComposerStatus) {
        let state = onDeviceState()
        func status(_ name: String, onDevice: Bool, canned: Bool) -> ComposerStatus {
            ComposerStatus(preference: preference, onDevice: state, activeName: name, usingOnDevice: onDevice, usingCanned: canned)
        }
        switch preference {
        case .canned:
            let b = FakeBackend()
            return (b, status(b.name, onDevice: false, canned: true))
        case .auto, .onDevice:
            #if canImport(FoundationModels) && !BTPEDAL_NO_FM
            if #available(iOS 26.0, macOS 26.0, *), state.isAvailable {
                let b = FoundationModelsBackend()
                return (b, status(b.name, onDevice: true, canned: false))
            }
            #endif
            if preference == .auto {
                let b = FakeBackend()
                return (b, status(b.name, onDevice: false, canned: true))
            }
            let b = UnavailableBackend(note: state.reason)
            return (b, status(b.name, onDevice: false, canned: false))
        }
    }

    /// Backwards-compatible entry point (older call sites passed a string and a
    /// transport flag). The transport no longer matters.
    public static func preferred(_ preference: String, simulatorMode: Bool = false) -> any ComposerBackend {
        resolve(ComposerPreference(stored: preference)).backend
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
