import Foundation

/// Canned composer for simulator mode and tests: picks one of the example graphs by
/// keyword, and applies a few rule-based edits ("more wobble", "darker", "faster"…) to
/// the current graph so iteration and the parameter diff can be demonstrated offline.
///
/// Test hook: an instruction containing `#invalid` returns a graph with an unknown node
/// type on the first try (and a fixed one when `feedback` is non-empty), to exercise the
/// engine's validate-and-retry path.
public struct FakeBackend: ComposerBackend {
    public let name = "Canned answers (offline)"
    public var availabilityNote: String? { nil }
    /// Artificial thinking time so the UI's progress state is visible.
    public var delay: Duration

    public init(delay: Duration = .milliseconds(600)) {
        self.delay = delay
    }

    public func compose(_ request: ComposeRequest) async throws -> ComposeResult {
        try await Task.sleep(for: delay)
        let text = request.instruction.lowercased()

        if text.contains("#invalid") {
            if request.feedback.isEmpty {
                var g = GraphExamples.tremolo
                g.nodes[1].type = "lfo2"
                g.id = UUID()
                return ComposeResult(graph: g, explanation: "A tremolo using the lfo2 primitive.")
            }
            var g = GraphExamples.tremolo
            g.id = UUID()
            return ComposeResult(graph: g, explanation: "Fixed: a tremolo using the lfo primitive.")
        }

        if let current = request.currentGraph {
            let (edited, note) = Self.edit(current, instruction: text, catalogue: request.catalogue)
            return ComposeResult(graph: edited, explanation: note)
        }

        let (picked, why) = Self.pick(for: text)
        var g = picked
        g.id = UUID()
        g.created = EffectGraph.nowString()
        return ComposeResult(graph: g, explanation: why)
    }

    // MARK: Picking

    static func pick(for text: String) -> (EffectGraph, String) {
        if text.contains("trem") {
            return (GraphExamples.tremolo, "A classic tremolo: an LFO kept below unity (depth = D/2, offset = -D/2) modulates a gain stage. Rate follows tap tempo.")
        }
        if text.contains("phas") {
            return (GraphExamples.phaser, "A phaser: an LFO sweeps 4-8 allpass stages; Rate follows tap tempo, Regen adds feedback.")
        }
        if text.contains(" eq") || text.hasPrefix("eq") || text.contains("equal") || text.contains("tone control") || text.contains("3-band") || text.contains("three band") {
            return (GraphExamples.eq3, "A 3-band EQ: low shelf, mid peak, high shelf and a level. MidFreq is the fifth knob — map it to the expression pedal or knob 4.")
        }
        if text.contains("comp") || text.contains("squash") || text.contains("sustain") {
            return (GraphExamples.compressor, "A compressor: threshold, ratio, release and makeup on the knobs; Attack is the fifth knob, reachable through the map.")
        }
        if text.contains("boost") || text.contains("louder") || text.contains("clean gain") {
            return (GraphExamples.boost, "A clean boost: Gain in dB (the db curve feeds the gain node a linear amplitude) with a tilt tone control.")
        }
        if text.contains("expression") || (text.contains("wah") && !text.contains("auto")) {
            return (GraphExamples.wah, "A wah for your expression pedal: a resonant band-pass blended with the dry signal. On the Knobs screen map Sweep to the expression pedal (knob 5).")
        }
        if text.contains("wah") || text.contains("envelope") || text.contains("funk") {
            return (GraphExamples.autoWah, "An auto-wah: an envelope follower sweeps a band-pass filter as you pick harder.")
        }
        if text.contains("slap") || text.contains("delay") || text.contains("echo") {
            return (GraphExamples.slapback, "A slapback delay: one short repeat blended with the dry signal.")
        }
        return (GraphExamples.wobbleVerb, "WobbleVerb: a slow chorus feeding a dark hall reverb, blended with the dry signal.")
    }

    // MARK: Editing

    static func edit(_ graph: EffectGraph, instruction: String, catalogue: PrimitiveCatalogue) -> (EffectGraph, String) {
        var g = graph
        var notes: [String] = []

        func scale(_ type: String, _ param: String, by factor: Double, label: String) {
            for i in g.nodes.indices where g.nodes[i].type == type {
                guard let spec = catalogue.primitive(type)?.param(named: param) else { continue }
                let current = g.nodes[i].params[param]?.number ?? spec.defaultValue
                let next = min(max(current * factor, spec.min), spec.max)
                g.nodes[i].params[param] = .number((next * 100).rounded() / 100)
                notes.append(label)
            }
        }
        func shift(_ type: String, _ param: String, by delta: Double, label: String) {
            for i in g.nodes.indices where g.nodes[i].type == type {
                guard let spec = catalogue.primitive(type)?.param(named: param) else { continue }
                let current = g.nodes[i].params[param]?.number ?? spec.defaultValue
                let next = min(max(current + delta, spec.min), spec.max)
                g.nodes[i].params[param] = .number((next * 100).rounded() / 100)
                notes.append(label)
            }
        }

        let more = instruction.contains("more") || instruction.contains("deeper") || instruction.contains("stronger")
        let less = instruction.contains("less") || instruction.contains("subtle") || instruction.contains("gentler")

        if instruction.contains("wobble") || instruction.contains("depth") {
            scale("moddelay", "depth_ms", by: less ? 0.7 : 1.5, label: less ? "less modulation depth" : "more modulation depth")
        }
        if instruction.contains("faster") || instruction.contains("quicker") {
            scale("lfo", "rate_hz", by: 1.5, label: "faster LFO")
        }
        if instruction.contains("slower") {
            scale("lfo", "rate_hz", by: 1 / 1.5, label: "slower LFO")
        }
        if instruction.contains("darker") || instruction.contains("warmer") {
            shift("reverb", "damp", by: 0.2, label: "more damping on the reverb")
            scale("filter", "cutoff_hz", by: 0.7, label: "lower filter cutoff")
            scale("delay", "tone", by: 0.7, label: "darker repeats")
        }
        if instruction.contains("brighter") {
            shift("reverb", "damp", by: -0.2, label: "less damping on the reverb")
            scale("filter", "cutoff_hz", by: 1.4, label: "higher filter cutoff")
            scale("delay", "tone", by: 1.3, label: "brighter repeats")
        }
        if instruction.contains("wetter") || (more && instruction.contains("mix")) || instruction.contains("more effect") {
            shift("mix2", "mix", by: 0.15, label: "wetter mix")
        }
        if instruction.contains("drier") || (less && instruction.contains("mix")) {
            shift("mix2", "mix", by: -0.15, label: "drier mix")
        }
        if instruction.contains("longer") || instruction.contains("bigger") {
            shift("reverb", "size", by: 0.1, label: "bigger reverb")
            scale("delay", "time_ms", by: 1.3, label: "longer delay")
            shift("delay", "feedback", by: 0.1, label: "more repeats")
        }
        if instruction.contains("shorter") || instruction.contains("smaller") || instruction.contains("tighter") {
            shift("reverb", "size", by: -0.1, label: "smaller reverb")
            scale("delay", "time_ms", by: 0.75, label: "shorter delay")
        }
        if instruction.contains("square") || instruction.contains("choppy") {
            for i in g.nodes.indices where g.nodes[i].type == "lfo" {
                g.nodes[i].params["shape"] = .string("square")
                notes.append("square LFO")
            }
        }

        if notes.isEmpty {
            return (g, "I kept the graph as it is — I did not understand what to change. In simulator mode try: more wobble, darker, brighter, faster, slower, wetter, drier, longer, shorter, square.")
        }
        var unique: [String] = []
        for n in notes where !unique.contains(n) { unique.append(n) }
        return (g, "Changed: " + unique.joined(separator: ", ") + ".")
    }
}
