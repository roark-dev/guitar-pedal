import Foundation

/// One effect slot as the app sees it. `isOn` is independent of whether an effect is
/// loaded (the factory state has an empty slot B that is "on").
public struct SlotState: Hashable, Sendable {
    /// 0 = empty (`None`).
    public var effectID: Int = PedalProtocol.noEffectID
    public var isOn = true

    public init(effectID: Int = PedalProtocol.noEffectID, isOn: Bool = true) {
        self.effectID = effectID
        self.isOn = isOn
    }

    public var isEmpty: Bool { effectID == PedalProtocol.noEffectID }
}

/// What the UI shows for one physical knob.
public struct KnobReadout: Hashable, Sendable, Identifiable {
    /// 1-based physical knob number.
    public let number: Int
    public let mapping: KnobMapping?
    /// The parameter this knob drives, when its list has been fetched.
    public let param: ParamInfo?
    /// 0…1000 as reported by the pedal.
    public let value: Int

    public init(number: Int, mapping: KnobMapping?, param: ParamInfo?, value: Int) {
        self.number = number
        self.mapping = mapping
        self.param = param
        self.value = value
    }

    public var id: Int { number }
    public var isAssigned: Bool { mapping != nil }
    public var paramName: String? { param?.name }
    public var unit: String? { param?.hasUnit == true ? param?.unit : nil }
    public var fraction: Double { Double(value) / 1000.0 }
    /// "51%" — percent of travel, always available.
    public var percentText: String { "\(Int((fraction * 100).rounded()))%" }
    /// "350 ms" / "Square" when the firmware sent a range; otherwise the percent.
    public var valueText: String { param?.displayValue(forKnob: value) ?? percentText }
    /// "A Time", "B Mix", "Unassigned" — or "A ?3" when the param list is not loaded yet.
    public var label: String {
        guard let mapping else { return "Unassigned" }
        return "\(mapping.slot.letter) \(param?.name ?? "?\(mapping.paramIndex)")"
    }
}

/// The pedal as the app understands it. A pure value: every change comes from
/// `apply(_:)`, which makes the state machine unit-testable without any transport.
///
/// The app never *sets* a parameter value (PROTOCOL.md: values come only from the
/// physical knobs), so there is deliberately no API here to write a knob value.
public struct PedalModel: Equatable, Sendable {

    // MARK: Catalogue (from FXLIST / PARAMS / PRIMS)

    public var effects: [EffectSummary] = []
    /// Parameters per effect id, filled lazily by `PARAMS <fxid>`.
    public var paramsByEffect: [Int: [ParamInfo]] = [:]
    /// Primitive catalogue from `PRIMS`; nil until asked (the bundled copy is used then).
    public var primitives: PrimitiveCatalogue?

    // MARK: Live state

    /// Index by `Slot.rawValue`.
    public var slots: [SlotState] = [SlotState(), SlotState()]
    public var bypass = false
    public var switchMode: FootswitchMode = .bypassTap
    /// 0 = no tempo set.
    public var tempoMS = 0
    /// 4 on Ben's build; taken from the number of `MAPS` entries so 3 still works.
    public var knobCount: Int = PedalProtocol.defaultKnobCount
    /// Index 0 = knob 1. nil = unassigned.
    public var knobMap: [KnobMapping?] = Array(repeating: nil, count: PedalProtocol.defaultKnobCount)
    /// Index 0 = knob 1. 0…1000.
    public var knobValues: [Int] = Array(repeating: 0, count: PedalProtocol.defaultKnobCount)
    /// Expression pedal 0…1000 (`KN` carries it after the knob values).
    public var expression: Int?

    // MARK: Versions / link

    public var versions: [VersionEntry] = []
    public var espVersion: String?
    /// RSSI as reported by `ESP?` (dBm, negative).
    public var espRSSI: Int?

    /// True once a `STATE?` snapshot has been applied — before that the UI shows
    /// placeholders instead of pretending the knobs are at zero.
    public var hasSnapshot = false

    public init() {}

    // MARK: Derived

    public func slot(_ s: Slot) -> SlotState { slots[s.rawValue] }

    public func effect(in s: Slot) -> EffectSummary? {
        let id = slot(s).effectID
        guard id != PedalProtocol.noEffectID else { return nil }
        return effects.first(where: { $0.id == id })
            ?? EffectSummary(id: id, name: "Effect \(id)", paramCount: paramsByEffect[id]?.count ?? 0, usesTempo: false)
    }

    public func effectName(in s: Slot) -> String { effect(in: s)?.name ?? "None" }

    public func params(in s: Slot) -> [ParamInfo] {
        let id = slot(s).effectID
        guard id != PedalProtocol.noEffectID else { return [] }
        return paramsByEffect[id] ?? []
    }

    public func param(for mapping: KnobMapping) -> ParamInfo? {
        params(in: mapping.slot).first(where: { $0.index == mapping.paramIndex })
    }

    public func mapping(forKnob knob: Int) -> KnobMapping? {
        guard knob >= 1, knob <= knobMap.count else { return nil }
        return knobMap[knob - 1]
    }

    public func value(forKnob knob: Int) -> Int {
        guard knob >= 1, knob <= knobValues.count else { return 0 }
        return knobValues[knob - 1]
    }

    public var knobs: [KnobReadout] {
        (1...knobCount).map { k in
            let m = mapping(forKnob: k)
            return KnobReadout(number: k, mapping: m, param: m.flatMap(param(for:)), value: value(forKnob: k))
        }
    }

    /// Effects the user can pick for a slot, `None` first.
    public var selectableEffects: [EffectSummary] {
        let none = EffectSummary(id: PedalProtocol.noEffectID, name: "None", paramCount: 0, usesTempo: false, isCustom: false)
        let rest = effects.filter { !$0.isNone }
        return [none] + rest
    }

    /// Any slot runs an effect that follows tap tempo.
    public var tempoIsRelevant: Bool {
        Slot.allCases.contains { effect(in: $0)?.usesTempo == true }
    }

    public var tempoBPM: Double? {
        tempoMS > 0 ? 60_000.0 / Double(tempoMS) : nil
    }

    /// Effect ids that currently sit in a slot (uploads to these are refused).
    public var effectIDsInUse: Set<Int> { Set(slots.map(\.effectID)).subtracting([PedalProtocol.noEffectID]) }

    public var seed3Version: Semver? { version(for: "seed3") }
    public var esp32Version: Semver? { version(for: "esp32") ?? espVersion.flatMap(Semver.init) }

    public func version(for board: String) -> Semver? {
        versions.first(where: { $0.board == board }).flatMap { Semver($0.semver) }
    }

    /// nil = unknown (no VER yet); false = refuse to pair (firmware newer than the app).
    public var isProtocolCompatible: Bool? {
        guard let v = seed3Version else { return nil }
        return PedalProtocol.isCompatible(seed3Major: v.major)
    }

    // MARK: Apply — events

    public mutating func apply(_ event: Event) {
        switch event {
        case .effectChanged(let slot, let id):
            slots[slot.rawValue].effectID = id
        case .slotOn(let slot, let on):
            slots[slot.rawValue].isOn = on
        case .bypass(let on):
            bypass = on
        case .switchModeChanged(let mode):
            setSwitchMode(mode)
        case .mapChanged(let knob, let mapping):
            ensureKnobCount(atLeast: knob)
            knobMap[knob - 1] = mapping
        case .tap(let ms):
            tempoMS = ms
        case .knob(let knob, let value):
            ensureKnobCount(atLeast: knob)
            knobValues[knob - 1] = Self.clampValue(value)
        case .link, .unknown:
            break
        }
    }

    // MARK: Apply — replies to our own commands

    public mutating func apply(_ reply: Reply, for command: Command) {
        switch reply {
        case .pong, .error, .unknown, .graphInfo:
            break
        case .version(let entries):
            versions = entries
        case .effectList(let list):
            effects = list
        case .params(let list):
            if case .params(let id) = command {
                paramsByEffect[id] = list.sorted { $0.index < $1.index }
            }
        case .primitives(let catalogue):
            primitives = catalogue
        case .ok(let args):
            applyOK(args: args, for: command)
        case .currentEffects(let a, let b):
            slots[Slot.a.rawValue].effectID = a
            slots[Slot.b.rawValue].effectID = b
        case .maps(let map):
            applyMaps(map)
        case .state(let s):
            applyState(s)
        case .knobs(let values):
            applyKnobs(values)
        case .switchMode(let mode):
            setSwitchMode(mode)
        case .esp(let version, let rssi):
            espVersion = version
            espRSSI = rssi
        }
    }

    /// Reply lines that arrive with no command pending (Console raw sends, or a reply
    /// that outlived its timeout). Only self-describing state lines are applied.
    public mutating func apply(unsolicited line: ReplyLine) {
        switch line {
        case .version(let entries): versions = entries
        case .currentEffects(let a, let b):
            slots[Slot.a.rawValue].effectID = a
            slots[Slot.b.rawValue].effectID = b
        case .maps(let map): applyMaps(map)
        case .state(let s): applyState(s)
        case .knobs(let values): applyKnobs(values)
        case .switchMode(let mode): setSwitchMode(mode)
        case .esp(let version, let rssi):
            espVersion = version
            espRSSI = rssi
        default:
            break
        }
    }

    // MARK: Private

    private mutating func setSwitchMode(_ mode: FootswitchMode) {
        switchMode = mode
        // PROTOCOL.md: "In AB mode global bypass is forced off."
        if mode == .ab { bypass = false }
    }

    private mutating func applyOK(args: [String], for command: Command) {
        switch command {
        case .loadEffect(let slot, let requested):
            // `OK FX <slot> <fxid>` echoes both; trust the echo if it parses.
            var id = requested
            if args.count >= 3, args[0] == "FX", let echoed = Int(args[2]) { id = echoed }
            slots[slot.rawValue].effectID = id
        case .setOn(let slot, let on):
            slots[slot.rawValue].isOn = on
        case .setBypass(let on):
            bypass = on
        case .setSwitchMode(let mode):
            setSwitchMode(mode)
        case .setTempo(let ms):
            tempoMS = ms
        case .map(let knob, let slot, let param):
            ensureKnobCount(atLeast: knob)
            knobMap[knob - 1] = KnobMapping(slot: slot, paramIndex: param)
        case .unmap(let knob):
            ensureKnobCount(atLeast: knob)
            knobMap[knob - 1] = nil
        default:
            break
        }
    }

    private mutating func applyMaps(_ map: [KnobMapping?]) {
        // MAPS has one entry per fitted knob; that defines knobCount.
        knobCount = max(PedalProtocol.minKnobCount, min(map.count, PedalProtocol.knobRange.upperBound))
        knobMap = Array(map.prefix(knobCount))
        while knobMap.count < knobCount { knobMap.append(nil) }
        while knobValues.count < knobCount { knobValues.append(0) }
    }

    private mutating func applyState(_ s: StateSnapshot) {
        slots[Slot.a.rawValue] = SlotState(effectID: s.effectA, isOn: s.onA)
        slots[Slot.b.rawValue] = SlotState(effectID: s.effectB, isOn: s.onB)
        bypass = s.bypass
        setSwitchMode(s.switchMode)
        tempoMS = s.tempoMS
        applyMaps(s.map)
        hasSnapshot = true
    }

    private mutating func applyKnobs(_ values: [Int]) {
        // The firmware sends the knob values then the expression value (five numbers on
        // a four-knob build). With fewer values than knobs, the rest are left alone.
        var vals = values
        if vals.count == 5 { ensureKnobCount(atLeast: 4) }
        let n = min(knobCount, vals.count)
        for i in 0..<n { knobValues[i] = Self.clampValue(vals[i]) }
        vals.removeFirst(n)
        expression = vals.first.map(Self.clampValue)
        hasSnapshot = true
    }

    private mutating func ensureKnobCount(atLeast n: Int) {
        let target = min(max(n, knobCount), PedalProtocol.knobRange.upperBound)
        guard target > knobCount || knobMap.count < target || knobValues.count < target else { return }
        knobCount = target
        while knobMap.count < target { knobMap.append(nil) }
        while knobValues.count < target { knobValues.append(0) }
    }

    static func clampValue(_ v: Int) -> Int {
        min(max(v, PedalProtocol.valueRange.lowerBound), PedalProtocol.valueRange.upperBound)
    }
}
