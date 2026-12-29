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

    /// Classic amplitude tremolo: gain modulated by an LFO.
    public static let tremolo: EffectGraph = EffectGraph(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000002")!,
        name: "Trem",
        title: "Tremolo",
        notes: "Gain modulated by a triangle LFO",
        created: "2026-12-28T21:41:00Z",
        nodes: [
            EffectGraph.Node(id: "g", type: "gain", params: ["gain": n(1)]),
            EffectGraph.Node(id: "lfo", type: "lfo", params: ["rate_hz": n(5), "shape": s("tri"), "depth": n(0.8)]),
        ],
        connections: [
            EffectGraph.Connection(from: "in", to: "g.in"),
            EffectGraph.Connection(from: "lfo.out", to: "g.mod"),
            EffectGraph.Connection(from: "g.out", to: "out"),
        ],
        params: [
            EffectGraph.ExposedParam(name: "Rate", unit: "Hz", min: 0.5, max: 15, curve: .log, defaultValue: 5,
                                     targets: [EffectGraph.Target(node: "lfo", param: "rate_hz")]),
            EffectGraph.ExposedParam(name: "Depth", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 80,
                                     targets: [EffectGraph.Target(node: "lfo", param: "depth", scale: 0.01)]),
            EffectGraph.ExposedParam(name: "Level", unit: "none", min: 0.2, max: 2, curve: .lin, defaultValue: 1,
                                     targets: [EffectGraph.Target(node: "g", param: "gain")]),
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

    public static let all: [EffectGraph] = [wobbleVerb, tremolo, autoWah, slapback]
}
