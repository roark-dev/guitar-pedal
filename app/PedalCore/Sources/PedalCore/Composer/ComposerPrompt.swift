import Foundation

/// Prompt text for the on-device composer. Written for a *small* model: short rules, the
/// live catalogue in a compact table, three or four tiny worked examples, and the exact
/// shape of the answer. Nothing here is specific to one backend.
public enum ComposerPrompt {

    /// System instructions. `catalogue` is the pedal's live `PRIMS` answer.
    public static func instructions(catalogue: PrimitiveCatalogue) -> String {
        var s = """
        You design guitar effects for a small digital pedal by building a signal graph from the \
        pedal's primitives. Answer only with a graph in the required structure.

        RULES
        - Audio enters at "in" and leaves at "out". Mono. Connect every node you add; nothing may be left dangling.
        - A connection is from a source ("in" or "node.port" that is an output) to a destination ("out" or "node.port" that is an input).
        - Audio ports connect only to audio ports; control ports (lfo.out, env.out) connect only to control inputs (mod).
        - No loops. Feedback is a parameter of delay/moddelay, never a connection.
        - Limits: at most \(PedalProtocol.Graph.maxNodes) nodes, \(PedalProtocol.Graph.maxConnections) connections, \
        \(PedalProtocol.Graph.maxExposedParams) knobs; total node cost at most \(catalogue.budget).
        - Node ids: short, letters/digits/underscore, unique, never "in" or "out".
        - Node params must use the names and ranges below ("none" = unitless). Enum params take one of the listed words.
        - Only the primitives listed below exist. There is no pitch shifter.
        - Knobs (params) have name (1-16 chars, letters digits _ -), unit (ms, Hz, %, dB or none), min < max, \
        curve lin/log/exp (log needs min > 0), a default inside the range, and one or more targets naming a node and a \
        numeric node param. Use scale when the knob range differs from the node param range (percent → 0-1 uses scale 0.01). \
        A tempo section may only name a knob whose unit is ms or Hz.
        - The first knobs are the most musically important; the pedal has 4 physical knobs.
        - Name: 1-16 chars, letters digits _ -, no spaces. Keep graphs small: 2-5 nodes is typical.
        - When asked to change an existing graph, return the complete revised graph, keeping ids and knobs that still make sense.

        PRIMITIVES (type cost | audio ports | control ports | params name:unit:min:max or name:enum:choices)

        """
        for p in catalogue.primitives {
            let audio = p.ports.filter { $0.kind == .audio }.map { "\($0.name)(\($0.direction == .input ? "in" : "out"))" }
            let control = p.ports.filter { $0.kind == .control }.map { "\($0.name)(\($0.direction == .input ? "in" : "out"))" }
            let params = p.params.map { q -> String in
                if q.isEnum, let values = q.values { return "\(q.name):enum:\(values.joined(separator: "|"))" }
                return "\(q.name):\(q.unit):\(PrimParamSpec.format(q.min)):\(PrimParamSpec.format(q.max))"
            }
            s += "\(p.type) \(p.cost) | \(audio.joined(separator: " ")) | \(control.isEmpty ? "-" : control.joined(separator: " ")) | \(params.isEmpty ? "-" : params.joined(separator: " "))\n"
        }
        s += """

        RECIPES
        - tremolo: gain with lfo.out → gain.mod
        - chorus/flanger/vibrato: moddelay with lfo.out → moddelay.mod, mix2 to blend with dry
        - auto-wah: env (follower) with env.out → filter.mod, filter type bp
        - slapback/echo: delay into mix2.b, dry into mix2.a
        - overdrive/fuzz: shaper, then tone
        - reverb tail: reverb into mix2.b with dry into mix2.a

        """
        s += "EXAMPLES\n"
        for (ask, graph) in fewShot {
            s += "Request: \(ask)\nAnswer: \(compact(graph))\n\n"
        }
        return s
    }

    /// Four small worked examples (the spec's WobbleVerb plus three classics).
    public static let fewShot: [(String, EffectGraph)] = [
        ("a chorus into a dark hall reverb with rate, depth and mix knobs", GraphExamples.wobbleVerb),
        ("a simple tremolo", GraphExamples.tremolo),
        ("an auto-wah that follows my picking", GraphExamples.autoWah),
        ("a rockabilly slapback echo", GraphExamples.slapback),
    ]

    /// The per-turn prompt.
    public static func userPrompt(_ request: ComposeRequest) -> String {
        var s = ""
        let recent = request.history.suffix(6).filter { $0.role != .status }
        if !recent.isEmpty {
            s += "Conversation so far:\n"
            for m in recent {
                s += "\(m.role == .user ? "User" : "You"): \(m.text.prefix(200))\n"
            }
            s += "\n"
        }
        if let g = request.currentGraph {
            s += "Current graph (revise this, return the whole graph):\n\(compact(g))\n\n"
        }
        if !request.feedback.isEmpty {
            s += "Your previous answer was rejected by the pedal's validator:\n"
            for f in request.feedback.prefix(4) { s += "- \(f)\n" }
            s += "Fix these and answer again.\n\n"
        }
        s += "Request: \(request.instruction)"
        return s
    }

    /// Compact JSON of a graph without the app-only fields, for prompts.
    public static func compact(_ g: EffectGraph) -> String {
        guard let data = try? g.wireData() else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
