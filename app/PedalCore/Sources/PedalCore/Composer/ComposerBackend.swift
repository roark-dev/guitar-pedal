import Foundation

/// One turn of the composer chat.
public struct ChatMessage: Identifiable, Hashable, Sendable {
    public enum Role: String, Sendable { case user, assistant, status }

    public let id: UUID
    public let role: Role
    public var text: String
    /// A validated graph proposed in this turn (assistant only).
    public var graph: EffectGraph?
    /// What changed versus the graph the user was iterating on.
    public var diff: GraphDiff?
    public var warnings: [GraphIssue]
    public let date: Date

    public init(role: Role, text: String, graph: EffectGraph? = nil, diff: GraphDiff? = nil,
                warnings: [GraphIssue] = [], date: Date = Date()) {
        self.id = UUID()
        self.role = role
        self.text = text
        self.graph = graph
        self.diff = diff
        self.warnings = warnings
        self.date = date
    }
}

/// What a backend is asked to do.
public struct ComposeRequest: Sendable {
    /// The user's latest message.
    public var instruction: String
    /// Earlier user/assistant text (no graphs), oldest first, for context.
    public var history: [ChatMessage]
    /// The graph being iterated on, if any. Edits must return a full revised graph.
    public var currentGraph: EffectGraph?
    public var catalogue: PrimitiveCatalogue
    /// Validation problems from the previous attempt, when retrying.
    public var feedback: [String]

    public init(instruction: String, history: [ChatMessage] = [], currentGraph: EffectGraph? = nil,
                catalogue: PrimitiveCatalogue, feedback: [String] = []) {
        self.instruction = instruction
        self.history = history
        self.currentGraph = currentGraph
        self.catalogue = catalogue
        self.feedback = feedback
    }
}

public struct ComposeResult: Sendable {
    public var graph: EffectGraph
    public var explanation: String

    public init(graph: EffectGraph, explanation: String) {
        self.graph = graph
        self.explanation = explanation
    }
}

public enum ComposerError: Error, LocalizedError, Equatable, Sendable {
    case unavailable(String)
    case modelFailed(String)
    case invalidAfterRetries([String])
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .unavailable(let why): return why
        case .modelFailed(let why): return "The model could not answer: \(why)"
        case .invalidAfterRetries(let problems):
            return "The model kept proposing something the pedal cannot run: " + problems.prefix(3).joined(separator: "; ")
        case .cancelled: return "Cancelled"
        }
    }
}

/// A source of graphs. Two implementations ship: `FakeBackend` (simulator/tests) and
/// `FoundationModelsBackend` (on-device, iOS/macOS 26). An API-based backend can be
/// added behind the same protocol later; nothing in the UI knows the difference.
public protocol ComposerBackend: Sendable {
    /// Shown in Settings and above the chat.
    var name: String { get }
    /// nil when usable; otherwise a sentence for the user (e.g. "Apple Intelligence is
    /// not enabled on this device").
    var availabilityNote: String? { get }
    func compose(_ request: ComposeRequest) async throws -> ComposeResult
}
