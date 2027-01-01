import Foundation

/// Small, known-good graphs. Used as few-shot examples for the on-device composer, as
/// the FakeBackend's canned answers, as Library seeds in simulator mode and as test
/// fixtures. Every one of them must validate against the bundled catalogue without
/// warnings (a unit test enforces that).
public enum GraphExamples {

    private static func n(_ v: Double) -> EffectGraph.ParamValue { .number(v) }
    private static func s(_ v: String) -> EffectGraph.ParamValue { .string(v) }

    /// The example from EFFECT_GRAPH.md / protocol/examples/wobbleverb.json: chorus into
    /// a dark hall. Same id, nodes, params and tempo as the official file.
    public static let wobbleVerb: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-7A8B-4C9D-A0E1-F2A3B4C5D6E7")!,
        name: "WobbleVerb",
        title: "Wobble Verb",
        notes: "Chorus into a dark hall",
        created: "2026-12-28T21:40:00Z",
        nodes: [
            EffectGraph.Node(id: "ch", type: "moddelay", params: ["base_ms": n(12), "depth_ms": n(4)]),
            EffectGraph.Node(id: "lfo", type: "lfo", params: ["rate_hz": n(0.8), "shape": s("sine")]),
            EffectGraph.Node(id: "rv", type: "reverb", params: ["size": n(0.8), "damp": n(0.6)]),
            EffectGraph.Node(id: "mix", type: "mix2", params: ["mix": n(0.4)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "ch.in"),
            EffectGraph.Connection(from: "lfo.out", to: "ch.mod"),
            EffectGraph.Connection(from: "ch.out", to: "rv.in"),
            EffectGraph.Connection(from: "in", to: "mix.a"),
            EffectGraph.Connection(from: "rv.out", to: "mix.b"),
            EffectGraph.Connection(from: "mix.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Rate", unit: "Hz", min: 0.1, max: 8, curve: .log, defaultValue: 0.8,
                                     targets: [EffectGraph.Target(node: "lfo", param: "rate_hz")]),
            EffectGraph.ExposedParam(name: "Depth", unit: "ms", min: 0, max: 10, curve: .lin, defaultValue: 4,
                                     targets: [EffectGraph.Target(node: "ch", param: "depth_ms")]),
            EffectGraph.ExposedParam(name: "Mix", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 40,
                                     targets: [EffectGraph.Target(node: "mix", param: "mix", scale: 0.01)]),
        ],
        tempo: EffectGraph.TempoBinding(param: "Rate", divisions: [1, 0.5, 0.25])
    )

    /// Classic amplitude tremolo, done the way EFFECT_GRAPH.md "Examples (v1.1)" shows:
    /// `gain` computes gain × (1 + mod), so the LFO must stay at or below zero —
    /// `depth = D/2`, `offset = −D/2`, both driven by the one Depth knob. At Depth 60 %
    /// the gain swings 0.4…1.0 and never above unity (the old form modulated above 1 and
    /// clipped at full depth).
    public static let tremolo: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000002")!,
        name: "Tremolo",
        title: "Tremolo",
        notes: "Gain modulated by an LFO kept below unity (depth = D/2, offset = -D/2)",
        created: "2026-12-31T09:00:00Z",
        nodes: [
            EffectGraph.Node(id: "lfo", type: "lfo", params: ["rate_hz": n(5), "shape": s("sine"), "depth": n(0.3), "offset": n(-0.3)]),
            EffectGraph.Node(id: "g", type: "gain", params: ["gain": n(1)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "g.in"),
            EffectGraph.Connection(from: "lfo.out", to: "g.mod"),
            EffectGraph.Connection(from: "g.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Rate", unit: "Hz", min: 0.5, max: 15, curve: .log, defaultValue: 5,
                                     targets: [EffectGraph.Target(node: "lfo", param: "rate_hz")]),
            EffectGraph.ExposedParam(name: "Depth", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 60,
                                     targets: [EffectGraph.Target(node: "lfo", param: "depth", scale: 0.005),
                                               EffectGraph.Target(node: "lfo", param: "offset", scale: -0.005)]),
        ],
        tempo: EffectGraph.TempoBinding(param: "Rate", divisions: [1, 2, 4])
    )

    /// Envelope follower sweeping a band-pass filter.
    public static let autoWah: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000003")!,
        name: "AutoWah",
        title: "Auto Wah",
        notes: "Envelope follower sweeps a band-pass filter",
        created: "2026-12-28T21:42:00Z",
        nodes: [
            EffectGraph.Node(id: "env", type: "env", params: ["attack_ms": n(5), "release_ms": n(120), "gain": n(4)]),
            EffectGraph.Node(id: "flt", type: "filter", params: ["type": s("bp"), "cutoff_hz": n(400), "q": n(3), "mod_oct": n(3)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "env.in"),
            EffectGraph.Connection(from: "in", to: "flt.in"),
            EffectGraph.Connection(from: "env.out", to: "flt.mod"),
            EffectGraph.Connection(from: "flt.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Sens", unit: "none", min: 0.5, max: 10, curve: .lin, defaultValue: 4,
                                     targets: [EffectGraph.Target(node: "env", param: "gain")]),
            EffectGraph.ExposedParam(name: "Freq", unit: "Hz", min: 100, max: 2000, curve: .log, defaultValue: 400,
                                     targets: [EffectGraph.Target(node: "flt", param: "cutoff_hz")]),
            EffectGraph.ExposedParam(name: "Q", unit: "none", min: 0.5, max: 8, curve: .lin, defaultValue: 3,
                                     targets: [EffectGraph.Target(node: "flt", param: "q")]),
        ]
    )

    /// Short single-repeat delay.
    public static let slapback: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000004")!,
        name: "Slapback",
        title: "Slapback Delay",
        notes: "One quick repeat, rockabilly style",
        created: "2026-12-28T21:43:00Z",
        nodes: [
            EffectGraph.Node(id: "dl", type: "delay", params: ["time_ms": n(110), "feedback": n(0.15), "tone": n(0.6)]),
            EffectGraph.Node(id: "mix", type: "mix2", params: ["mix": n(0.35)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "dl.in"),
            EffectGraph.Connection(from: "in", to: "mix.a"),
            EffectGraph.Connection(from: "dl.out", to: "mix.b"),
            EffectGraph.Connection(from: "mix.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Time", unit: "ms", min: 50, max: 300, curve: .lin, defaultValue: 110,
                                     targets: [EffectGraph.Target(node: "dl", param: "time_ms")]),
            EffectGraph.ExposedParam(name: "Repeats", unit: "none", min: 0, max: 0.6, curve: .lin, defaultValue: 0.15,
                                     targets: [EffectGraph.Target(node: "dl", param: "feedback")]),
            EffectGraph.ExposedParam(name: "Mix", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 35,
                                     targets: [EffectGraph.Target(node: "mix", param: "mix", scale: 0.01)]),
        ],
        tempo: EffectGraph.TempoBinding(param: "Time", divisions: [0.25, 0.125])
    )

    // MARK: v1.1 examples (EFFECT_GRAPH.md "Examples (v1.1)" and the new built-ins)

    /// The built-in Phaser (id 6) as a graph: LFO → phaser.mod; Stages is an enum whose
    /// index 0/1/2 becomes 4/6/8 through scale 2 + offset 4. Cost 17.
    public static let phaser: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000005")!,
        name: "Phaser",
        title: "Phaser",
        notes: "Swept allpass stages with tap tempo",
        created: "2026-12-31T09:01:00Z",
        nodes: [
            EffectGraph.Node(id: "lfo", type: "lfo", params: ["rate_hz": n(0.5), "shape": s("sine")]),
            EffectGraph.Node(id: "ph", type: "phaser", params: ["stages": n(4), "centre_hz": n(800), "depth_oct": n(1.5),
                                                                  "feedback": n(0.3), "mix": n(0.5)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "ph.in"),
            EffectGraph.Connection(from: "lfo.out", to: "ph.mod"),
            EffectGraph.Connection(from: "ph.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Rate", unit: "Hz", min: 0.1, max: 8, curve: .log, defaultValue: 0.5,
                                     targets: [EffectGraph.Target(node: "lfo", param: "rate_hz")]),
            EffectGraph.ExposedParam(name: "Depth", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 50,
                                     targets: [EffectGraph.Target(node: "ph", param: "depth_oct", scale: 0.03)]),
            EffectGraph.ExposedParam(name: "Regen", unit: "%", min: 0, max: 90, curve: .lin, defaultValue: 30,
                                     targets: [EffectGraph.Target(node: "ph", param: "feedback", scale: 0.01)]),
            EffectGraph.ExposedParam(name: "Stages", unit: "none", min: 0, max: 2, curve: .enum, defaultValue: 0,
                                     targets: [EffectGraph.Target(node: "ph", param: "stages", scale: 2, offset: 4)],
                                     values: ["4", "6", "8"]),
        ],
        tempo: EffectGraph.TempoBinding(param: "Rate", divisions: [1, 2, 4])
    )

    /// Three-band EQ like the built-in (id 7): low shelf → mid peak → high shelf → level.
    /// MidFreq is the fifth knob — reachable through MAP (knob 4 or the expression pedal).
    public static let eq3: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000006")!,
        name: "EQ3",
        title: "3-band EQ",
        notes: "Low shelf 120 Hz, mid peak, high shelf 3 kHz, output level",
        created: "2026-12-31T09:02:00Z",
        nodes: [
            EffectGraph.Node(id: "lo", type: "shelf", params: ["type": s("low"), "freq_hz": n(120), "gain_db": n(0)]),
            EffectGraph.Node(id: "mid", type: "peq", params: ["freq_hz": n(800), "q": n(1), "gain_db": n(0)]),
            EffectGraph.Node(id: "hi", type: "shelf", params: ["type": s("high"), "freq_hz": n(3000), "gain_db": n(0)]),
            EffectGraph.Node(id: "lv", type: "gain", params: ["gain": n(1)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "lo.in"),
            EffectGraph.Connection(from: "lo.out", to: "mid.in"),
            EffectGraph.Connection(from: "mid.out", to: "hi.in"),
            EffectGraph.Connection(from: "hi.out", to: "lv.in"),
            EffectGraph.Connection(from: "lv.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Low", unit: "dB", min: -15, max: 15, curve: .lin, defaultValue: 0,
                                     targets: [EffectGraph.Target(node: "lo", param: "gain_db")]),
            EffectGraph.ExposedParam(name: "Mid", unit: "dB", min: -15, max: 15, curve: .lin, defaultValue: 0,
                                     targets: [EffectGraph.Target(node: "mid", param: "gain_db")]),
            EffectGraph.ExposedParam(name: "High", unit: "dB", min: -15, max: 15, curve: .lin, defaultValue: 0,
                                     targets: [EffectGraph.Target(node: "hi", param: "gain_db")]),
            EffectGraph.ExposedParam(name: "Level", unit: "%", min: 0, max: 200, curve: .lin, defaultValue: 100,
                                     targets: [EffectGraph.Target(node: "lv", param: "gain", scale: 0.01)]),
            EffectGraph.ExposedParam(name: "MidFreq", unit: "Hz", min: 200, max: 3000, curve: .log, defaultValue: 800,
                                     targets: [EffectGraph.Target(node: "mid", param: "freq_hz")]),
        ]
    )

    /// One `comp` node like the built-in (id 8); Attack is the fifth knob.
    public static let compressor: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000007")!,
        name: "Comp",
        title: "Compressor",
        notes: "Feed-forward peak compressor with makeup gain",
        created: "2026-12-31T09:03:00Z",
        nodes: [
            EffectGraph.Node(id: "c", type: "comp", params: ["threshold_db": n(-20), "ratio": n(4), "attack_ms": n(10),
                                                               "release_ms": n(100), "makeup_db": n(0)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "c.in"),
            EffectGraph.Connection(from: "c.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Threshold", unit: "dB", min: -60, max: 0, curve: .lin, defaultValue: -20,
                                     targets: [EffectGraph.Target(node: "c", param: "threshold_db")]),
            EffectGraph.ExposedParam(name: "Ratio", unit: "none", min: 1, max: 20, curve: .log, defaultValue: 4,
                                     targets: [EffectGraph.Target(node: "c", param: "ratio")]),
            EffectGraph.ExposedParam(name: "Release", unit: "ms", min: 10, max: 1000, curve: .log, defaultValue: 100,
                                     targets: [EffectGraph.Target(node: "c", param: "release_ms")]),
            EffectGraph.ExposedParam(name: "Makeup", unit: "dB", min: 0, max: 24, curve: .lin, defaultValue: 0,
                                     targets: [EffectGraph.Target(node: "c", param: "makeup_db")]),
            EffectGraph.ExposedParam(name: "Attack", unit: "ms", min: 0.1, max: 100, curve: .log, defaultValue: 10,
                                     targets: [EffectGraph.Target(node: "c", param: "attack_ms")]),
        ]
    )

    /// The built-in Boost (id 9): a dB knob through the `db` curve drives a linear gain;
    /// Tilt drives both tone bands with opposite signs. Cost 7.
    public static let boost: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000008")!,
        name: "Boost",
        title: "Boost",
        notes: "Clean gain in dB with a tilt tone control",
        created: "2026-12-31T09:04:00Z",
        nodes: [
            EffectGraph.Node(id: "g", type: "gain", params: ["gain": n(1)]),
            EffectGraph.Node(id: "tn", type: "tone", params: ["bass": n(0), "treble": n(0)]),
            EffectGraph.Node(id: "lv", type: "gain", params: ["gain": n(1)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "g.in"),
            EffectGraph.Connection(from: "g.out", to: "tn.in"),
            EffectGraph.Connection(from: "tn.out", to: "lv.in"),
            EffectGraph.Connection(from: "lv.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Gain", unit: "dB", min: 0, max: 20, curve: .db, defaultValue: 6,
                                     targets: [EffectGraph.Target(node: "g", param: "gain")]),
            EffectGraph.ExposedParam(name: "Tilt", unit: "%", min: -100, max: 100, curve: .lin, defaultValue: 0,
                                     targets: [EffectGraph.Target(node: "tn", param: "bass", scale: -0.06),
                                               EffectGraph.Target(node: "tn", param: "treble", scale: 0.06)]),
            EffectGraph.ExposedParam(name: "Level", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 100,
                                     targets: [EffectGraph.Target(node: "lv", param: "gain", scale: 0.01)]),
        ]
    )

    /// A wah for the expression pedal: a resonant band-pass whose Sweep knob is meant to
    /// be mapped to knob 5 (`MAP 5 <slot> 0`) — the graph itself cannot name a knob, the
    /// Knobs screen does that. Sweep is deliberately the first param so it also lands on
    /// knob 1 by default.
    public static let wah: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000009")!,
        name: "Wah",
        title: "Expression Wah",
        notes: "Map Sweep to the expression pedal (knob 5) on the Knobs screen",
        created: "2026-12-31T09:05:00Z",
        nodes: [
            EffectGraph.Node(id: "flt", type: "filter", params: ["type": s("bp"), "cutoff_hz": n(600), "q": n(4), "mod_oct": n(0)]),
            EffectGraph.Node(id: "mix", type: "mix2", params: ["mix": n(0.8)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "flt.in"),
            EffectGraph.Connection(from: "in", to: "mix.a"),
            EffectGraph.Connection(from: "flt.out", to: "mix.b"),
            EffectGraph.Connection(from: "mix.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Sweep", unit: "Hz", min: 300, max: 2500, curve: .log, defaultValue: 600,
                                     targets: [EffectGraph.Target(node: "flt", param: "cutoff_hz")]),
            EffectGraph.ExposedParam(name: "Q", unit: "none", min: 1, max: 10, curve: .lin, defaultValue: 4,
                                     targets: [EffectGraph.Target(node: "flt", param: "q")]),
            EffectGraph.ExposedParam(name: "Mix", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 80,
                                     targets: [EffectGraph.Target(node: "mix", param: "mix", scale: 0.01)]),
        ]
    )

    /// Name of the exposed param a wah-style graph wants on the expression pedal, when
    /// the graph says so in its notes (`Map <Name> to the expression pedal`).
    public static func expressionParamName(of graph: EffectGraph) -> String? {
        guard let notes = graph.notes, let r = notes.range(of: "Map ") else { return nil }
        let rest = notes[r.upperBound...]
        guard let end = rest.firstIndex(of: " ") else { return nil }
        let name = String(rest[..<end])
        return graph.params.contains(where: { $0.name == name }) ? name : nil
    }

    public static let all: [EffectGraph] = [wobbleVerb, tremolo, autoWah, slapback, phaser, eq3, compressor, boost, wah]
}
