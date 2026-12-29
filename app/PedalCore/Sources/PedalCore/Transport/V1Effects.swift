import Foundation

/// An effect as the firmware would compile it: id, name, ordered parameters and whether
/// tap tempo drives it. Used by the simulated pedal and by the draft conformance vectors
/// (`vectors.draft.json` is generated from the same table by `tools/refcodec.py --emit`;
/// keep them in sync — a test compares the two).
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

/// The v1 built-in effect set. Names and units obey the protocol's name charset
/// (`[A-Za-z0-9_-]{1,16}`), which is why there is no `%` — the unit token is `pct`.
/// `-` means "no unit". Id 0 is `None` (an empty slot).
public enum V1Effects {
    public static let seed3Version = "1.0.0"
    public static let esp32Version = "0.1.0"

    private static func p(_ index: Int, _ name: String, _ unit: String) -> ParamInfo {
        ParamInfo(index: index, name: name, unit: unit)
    }

    public static let none = EffectDefinition(id: 0, name: "None", params: [])

    public static let delay = EffectDefinition(id: 1, name: "Delay", params: [
        p(0, "Time", "ms"), p(1, "Feedback", "pct"), p(2, "Mix", "pct"), p(3, "Tone", "pct"),
    ], usesTempo: true)

    public static let tremolo = EffectDefinition(id: 2, name: "Tremolo", params: [
        p(0, "Rate", "Hz"), p(1, "Depth", "pct"), p(2, "Shape", "pct"), p(3, "Volume", "dB"),
    ], usesTempo: true)

    public static let reverb = EffectDefinition(id: 3, name: "Reverb", params: [
        p(0, "Size", "pct"), p(1, "Decay", "s"), p(2, "Damping", "pct"), p(3, "Mix", "pct"), p(4, "PreDelay", "ms"),
    ])

    public static let overdrive = EffectDefinition(id: 4, name: "Overdrive", params: [
        p(0, "Drive", "pct"), p(1, "Tone", "pct"), p(2, "Level", "dB"), p(3, "Bass", "pct"),
    ])

    public static let chorus = EffectDefinition(id: 5, name: "Chorus", params: [
        p(0, "Rate", "Hz"), p(1, "Depth", "pct"), p(2, "Mix", "pct"), p(3, "Voices", "-"),
    ])

    public static let all: [EffectDefinition] = [none, delay, tremolo, reverb, overdrive, chorus]

    public static func effect(id: Int) -> EffectDefinition? {
        all.first(where: { $0.id == id })
    }
}
