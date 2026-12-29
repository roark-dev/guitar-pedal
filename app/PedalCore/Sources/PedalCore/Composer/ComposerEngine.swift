import Foundation
import Observation

/// Chat state machine for the composer screen. Backend-agnostic: it asks the backend for
/// a graph, validates it against the live catalogue, retries with the validator's
/// feedback (twice at most), and only then shows a graph or an error. Everything the UI
/// needs — messages, the graph being iterated on, busy state — lives here.
@MainActor
@Observable
public final class ComposerEngine {

    public static let maxAttempts = 3  // first try + 2 retries

    public private(set) var messages: [ChatMessage] = []
    /// The graph the conversation is currently refining (last accepted proposal, or one
    /// opened from the Library).
    public private(set) var currentGraph: EffectGraph?
    public private(set) var isThinking = false
    public private(set) var statusLine: String?
    public private(set) var lastError: ComposerError?
    public private(set) var catalogue: PrimitiveCatalogue
    public private(set) var backend: any ComposerBackend

    @ObservationIgnored private var task: Task<Void, Never>?

    public init(backend: any ComposerBackend, catalogue: PrimitiveCatalogue = .bundled) {
        self.backend = backend
        self.catalogue = catalogue
        messages.append(ChatMessage(role: .status, text: Self.welcome(for: backend)))
    }

    static func welcome(for backend: any ComposerBackend) -> String {
        if let note = backend.availabilityNote {
            return "Composer backend: \(backend.name). \(note)"
        }
        return "Describe an effect (\"a slow chorus into a dark reverb\") or open a graph from the Library and ask for changes (\"more wobble\", \"darker tail\")."
    }

    public func setBackend(_ backend: any ComposerBackend) {
        self.backend = backend
        messages.append(ChatMessage(role: .status, text: Self.welcome(for: backend)))
    }

    public func setCatalogue(_ catalogue: PrimitiveCatalogue) {
        self.catalogue = catalogue
    }

    /// Start iterating on an existing graph (from the Library or after "Save").
    public func startEditing(_ graph: EffectGraph) {
        currentGraph = graph
        messages.append(ChatMessage(role: .status, text: "Editing \(graph.displayTitle). Tell me what to change."))
    }

    public func reset() {
        task?.cancel()
        isThinking = false
        statusLine = nil
        currentGraph = nil
        lastError = nil
        messages = [ChatMessage(role: .status, text: Self.welcome(for: backend))]
    }

    public func clearError() {
        lastError = nil
    }

    public func cancel() {
        task?.cancel()
    }

    /// Send the user's message. Returns when the turn is finished (the UI can also just
    /// observe `isThinking`).
    public func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isThinking else { return }
        if let note = backend.availabilityNote {
            lastError = .unavailable(note)
            return
        }
        messages.append(ChatMessage(role: .user, text: trimmed))
        isThinking = true
        lastError = nil
        defer {
            isThinking = false
            statusLine = nil
        }

        let history = messages.filter { $0.role != .status }.dropLast()
        var request = ComposeRequest(instruction: trimmed, history: Array(history),
                                     currentGraph: currentGraph, catalogue: catalogue)
        var lastProblems: [String] = []

        for attempt in 1...Self.maxAttempts {
            if Task.isCancelled { lastError = .cancelled; return }
            statusLine = attempt == 1 ? "Thinking…" : "Asking again (attempt \(attempt))…"
            let result: ComposeResult
            do {
                result = try await backend.compose(request)
            } catch is CancellationError {
                lastError = .cancelled
                return
            } catch let e as ComposerError {
                lastError = e
                messages.append(ChatMessage(role: .status, text: e.localizedDescription))
                return
            } catch {
                lastError = .modelFailed(error.localizedDescription)
                messages.append(ChatMessage(role: .status, text: "The model failed: \(error.localizedDescription)"))
                return
            }

            let report = GraphValidator.validate(result.graph, catalogue: catalogue)
            if report.isValid {
                var graph = result.graph
                if graph.created == nil { graph.created = EffectGraph.nowString() }
                if graph.title == nil || graph.title?.isEmpty == true { graph.title = graph.name }
                let diff = currentGraph.map { GraphDiff(from: $0, to: graph) }
                messages.append(ChatMessage(role: .assistant, text: result.explanation, graph: graph,
                                            diff: diff, warnings: report.warnings))
                currentGraph = graph
                return
            }

            lastProblems = report.errors.map(\.message)
            let friendly = Self.friendlyRetryNote(for: report.errors)
            messages.append(ChatMessage(role: .status, text: friendly))
            request.feedback = lastProblems
        }

        lastError = .invalidAfterRetries(lastProblems)
        messages.append(ChatMessage(role: .status, text: ComposerError.invalidAfterRetries(lastProblems).localizedDescription))
    }

    /// "the model proposed a node the pedal doesn't have, asking again"
    static func friendlyRetryNote(for errors: [GraphIssue]) -> String {
        guard let first = errors.first else { return "Asking again…" }
        let reason = first.reason
        let what: String
        if reason.hasPrefix("UNKNOWN_NODE") {
            what = "a node the pedal doesn't have (\(reason.dropFirst("UNKNOWN_NODE ".count)))"
        } else if reason.hasPrefix("UNKNOWN_PORT") {
            what = "a connection to a port that doesn't exist"
        } else if reason.hasPrefix("KIND_MISMATCH") {
            what = "an audio↔control connection"
        } else if reason == "CYCLE" {
            what = "a feedback loop"
        } else if reason.hasPrefix("BUDGET") {
            what = "a graph too heavy for one slot"
        } else if reason.hasPrefix("BAD_PARAM") {
            what = "a parameter out of range (\(first.message))"
        } else if reason == "TOO_MANY_NODES" {
            what = "too many nodes"
        } else {
            what = first.message
        }
        return "The model proposed \(what) — asking again."
    }

    /// Accept a graph saved from a message as the one being edited (after "Save").
    public func adopt(_ graph: EffectGraph) {
        currentGraph = graph
    }
}
