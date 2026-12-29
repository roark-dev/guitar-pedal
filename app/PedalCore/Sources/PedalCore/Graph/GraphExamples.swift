import Foundation

/// Small, known-good graphs. Used as few-shot examples for the on-device composer, as
/// the FakeBackend's canned answers, as Library seeds in simulator mode and as test
/// fixtures. Every one of them must validate against `PrimitiveCatalogue.compiledIn`
/// (a unit test enforces that).
public enum GraphExamples {
    typealias G = EffectGraph

    private static func n(_ v: Double) -> G.ParamValue { .number(v) }
    private static func s(_ v: String) -> G.ParamValue { .string(v) }

    /// The example from EFFECT_GRAPH.md: chorus into a dark hall.
    public static let wobbleVerb: EffectGraph = G(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000001")!,
        name: "WobbleVerb",
        title: "Wobble Verb",
        notes: "Chorus into a dark hall",
        created: "2026-12-28T21:40:00Z",
        nodes: [
            G.Node(id: "ch", type: "moddelay", params: ["base_ms": n(12), "depth_ms": n(4)]),
            G.Node(id: "lfo", type: "lfo", params: ["rate_hz": n(0.8), "shape": s("sine")]),
            G.Node(id: "rv", type: "reverb", params: ["size": n(0.8), "damp": n(0.6)]),
            G.Node(id: "mix", type: "mix2", params: ["mix": n(0.4)]),
        ],
        connections: [
            G.Connection(from: "in", to: "ch.in"),
            G.Connection(from: "lfo.out", to: "ch.mod"),
            G.Connection(from: "ch.out", to: "rv.in"),
            G.Connection(from: "in", to: "mix.a"),
            G.Connection(from: "rv.out", to: "mix.b"),
            G.Connection(from: "mix.out", to: "out"),
        ],
        params: [
            G.ExposedParam(name: "Rate", unit: "Hz", min: 0.1, max: 8, curve: .log, defaultValue: 0.8,
                           targets: [G.Target(node: "lfo", param: "rate_hz")]),
            G.ExposedParam(name: "Depth", unit: "ms", min: 0, max: 10, curve: .lin, defaultValue: 4,
                           targets: [G.Target(node: "ch", param: "depth_ms")]),
            G.ExposedParam(name: "Mix", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 40,
                           targets: [G.Target(node: "mix", param: "mix", scale: 0.01)]),
        ],
        tempo: G.TempoBinding(param: "Rate", divisions: [1, 0.5, 0.25])
    )

    /// Classic amplitude tremolo: gain modulated by an LFO.
    public static let tremolo: EffectGraph = G(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000002")!,
        name: "Trem",
        title: "Tremolo",
        notes: "Gain modulated by a triangle LFO",
        created: "2026-12-28T21:41:00Z",
        nodes: [
            G.Node(id: "g", type: "gain", params: ["gain": n(1)]),
            G.Node(id: "lfo", type: "lfo", params: ["rate_hz": n(5), "shape": s("tri")]),
        ],
        connections: [
            G.Connection(from: "in", to: "g.in"),
            G.Connection(from: "lfo.out", to: "g.mod"),
            G.Connection(from: "g.out", to: "out"),
        ],
        params: [
            G.ExposedParam(name: "Rate", unit: "Hz", min: 0.5, max: 15, curve: .log, defaultValue: 5,
                           targets: [G.Target(node: "lfo", param: "rate_hz")]),
            G.ExposedParam(name: "Level", unit: "-", min: 0.2, max: 2, curve: .lin, defaultValue: 1,
                           targets: [G.Target(node: "g", param: "gain")]),
        ],
        tempo: G.TempoBinding(param: "Rate", divisions: [1, 2, 4])
    )

    /// Envelope follower sweeping a band-pass filter.
    public static let autoWah: EffectGraph = G(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000003")!,
        name: "AutoWah",
        title: "Auto Wah",
        notes: "Envelope follower sweeps a band-pass filter",
        created: "2026-12-28T21:42:00Z",
        nodes: [
            G.Node(id: "env", type: "env", params: ["attack_ms": n(5), "release_ms": n(120), "gain": n(4)]),
            G.Node(id: "flt", type: "filter", params: ["type": s("bp"), "cutoff_hz": n(400), "q": n(3)]),
        ],
        connections: [
            G.Connection(from: "in", to: "env.in"),
            G.Connection(from: "in", to: "flt.in"),
            G.Connection(from: "env.out", to: "flt.mod"),
            G.Connection(from: "flt.out", to: "out"),
        ],
        params: [
            G.ExposedParam(name: "Sens", unit: "-", min: 0.5, max: 10, curve: .lin, defaultValue: 4,
                           targets: [G.Target(node: "env", param: "gain")]),
            G.ExposedParam(name: "Freq", unit: "Hz", min: 100, max: 2000, curve: .log, defaultValue: 400,
                           targets: [G.Target(node: "flt", param: "cutoff_hz")]),
            G.ExposedParam(name: "Q", unit: "-", min: 0.5, max: 8, curve: .lin, defaultValue: 3,
                           targets: [G.Target(node: "flt", param: "q")]),
        ]
    )

    /// Short single-repeat delay.
    public static let slapback: EffectGraph = G(
        id: UUID(uuidString: "6F1C2D3E-0000-4000-8000-000000000004")!,
        name: "Slapback",
        title: "Slapback Delay",
        notes: "One quick repeat, rockabilly style",
        created: "2026-12-28T21:43:00Z",
        nodes: [
            G.Node(id: "dl", type: "delay", params: ["time_ms": n(110), "feedback": n(0.15), "tone": n(0.6)]),
            G.Node(id: "mix", type: "mix2", params: ["mix": n(0.35)]),
        ],
        connections: [
            G.Connection(from: "in", to: "dl.in"),
            G.Connection(from: "in", to: "mix.a"),
            G.Connection(from: "dl.out", to: "mix.b"),
            G.Connection(from: "mix.out", to: "out"),
        ],
        params: [
            G.ExposedParam(name: "Time", unit: "ms", min: 50, max: 300, curve: .lin, defaultValue: 110,
                           targets: [G.Target(node: "dl", param: "time_ms")]),
            G.ExposedParam(name: "Repeats", unit: "-", min: 0, max: 0.6, curve: .lin, defaultValue: 0.15,
                           targets: [G.Target(node: "dl", param: "feedback")]),
            G.ExposedParam(name: "Mix", unit: "%", min: 0, max: 100, curve: .lin, defaultValue: 35,
                           targets: [G.Target(node: "mix", param: "mix", scale: 0.01)]),
        ],
        tempo: G.TempoBinding(param: "Time", divisions: [0.25, 0.125])
    )

    public static let all: [EffectGraph] = [wobbleVerb, tremolo, autoWah, slapback]
}
