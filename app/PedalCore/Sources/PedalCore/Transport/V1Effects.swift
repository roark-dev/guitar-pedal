import Foundation

/// An effect as the firmware compiles it: id, name, ordered parameters (with the ranges
/// and curves `PRM` reports) and whether tap tempo drives it.
public struct EffectDefinition: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    public let name: String
    public let params: [ParamInfo]
    public let usesTempo: Bool

    public init(id: Int, name: String, params: [ParamInfo], usesTempo: Bool = false) {
        self.id = id
        self.name = name
        self.params = params
        self.usesTempo = usesTempo
    }

    public var summary: EffectSummary {
        EffectSummary(id: id, name: name, paramCount: params.count, usesTempo: usesTempo, isCustom: false)
    }
}

/// The built-in effect set of the factory firmware, as `protocol/primitives.json`
/// (`builtin_effects`) and `protocol/vectors.json` (PARAMS replies) describe it. The
/// simulated pedal answers from this table; a test checks it against the bundled JSON.
public enum V1Effects {
    /// Versions the vectors were generated with.
    public static let seed3Version = "0.1.0"
    public static let esp32Version = "0.1.0"

    private static func p(_ index: Int, _ name: String, _ unit: String, _ min: Double, _ max: Double,
                          _ curve: String, _ values: [String]? = nil) -> ParamInfo {
        ParamInfo(index: index, name: name, unit: unit, min: min, max: max, curve: curve, values: values)
    }

    public static let none = EffectDefinition(id: 0, name: "None", params: [])

    public static let delay = EffectDefinition(id: 1, name: "Delay", params: [
        p(0, "Time", "ms", 20, 2000, "log"),
        p(1, "Feedback", "%", 0, 95, "lin"),
        p(2, "Mix", "%", 0, 100, "lin"),
        p(3, "Tone", "%", 0, 100, "lin"),
    ], usesTempo: true)

    public static let tremolo = EffectDefinition(id: 2, name: "Tremolo", params: [
        p(0, "Rate", "Hz", 0.5, 15, "log"),
        p(1, "Depth", "%", 0, 100, "lin"),
        p(2, "Shape", "none", 0, 2, "enum", ["Sine", "Tri", "Square"]),
        p(3, "Level", "%", 0, 200, "lin"),
    ], usesTempo: true)

    public static let reverb = EffectDefinition(id: 3, name: "Reverb", params: [
        p(0, "Size", "%", 0, 100, "lin"),
        p(1, "Damp", "%", 0, 100, "lin"),
        p(2, "Mix", "%", 0, 100, "lin"),
        p(3, "PreDelay", "ms", 0, 100, "lin"),
    ])

    public static let overdrive = EffectDefinition(id: 4, name: "Overdrive", params: [
        p(0, "Drive", "%", 0, 100, "exp"),
        p(1, "Tone", "Hz", 700, 8000, "log"),
        p(2, "Level", "%", 0, 100, "lin"),
        p(3, "Shape", "none", 0, 2, "enum", ["Soft", "Hard", "Tube"]),
    ])

    public static let chorus = EffectDefinition(id: 5, name: "Chorus", params: [
        p(0, "Rate", "Hz", 0.1, 5, "log"),
        p(1, "Depth", "ms", 0, 8, "lin"),
        p(2, "Mix", "%", 0, 100, "lin"),
        p(3, "Feedback", "%", 0, 80, "lin"),
    ], usesTempo: true)

    // v1.1 built-ins (vectors.json "params of Phaser/EQ/Comp/Boost"). EQ and Comp expose
    // a fifth parameter that only MAP (knob 4 or the expression pedal) can reach.
    public static let phaser = EffectDefinition(id: 6, name: "Phaser", params: [
        p(0, "Rate", "Hz", 0.1, 8, "log"),
        p(1, "Depth", "%", 0, 100, "lin"),
        p(2, "Regen", "%", 0, 90, "lin"),
        p(3, "Stages", "none", 0, 2, "enum", ["4", "6", "8"]),
    ], usesTempo: true)

    public static let eq = EffectDefinition(id: 7, name: "EQ", params: [
        p(0, "Low", "dB", -15, 15, "lin"),
        p(1, "Mid", "dB", -15, 15, "lin"),
        p(2, "High", "dB", -15, 15, "lin"),
        p(3, "Level", "%", 0, 200, "lin"),
        p(4, "MidFreq", "Hz", 200, 3000, "log"),
    ])

    public static let comp = EffectDefinition(id: 8, name: "Comp", params: [
        p(0, "Threshold", "dB", -60, 0, "lin"),
        p(1, "Ratio", "none", 1, 20, "log"),
        p(2, "Release", "ms", 10, 1000, "log"),
        p(3, "Makeup", "dB", 0, 24, "lin"),
        p(4, "Attack", "ms", 0.1, 100, "log"),
    ])

    public static let boost = EffectDefinition(id: 9, name: "Boost", params: [
        p(0, "Gain", "dB", 0, 20, "db"),
        p(1, "Tilt", "%", -100, 100, "lin"),
        p(2, "Level", "%", 0, 100, "lin"),
    ])

    public static let all: [EffectDefinition] = [none, delay, tremolo, reverb, overdrive, chorus, phaser, eq, comp, boost]

    public static func effect(id: Int) -> EffectDefinition? {
        all.first(where: { $0.id == id })
    }
}
