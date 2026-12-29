import Foundation

/// What the UI shows for one physical knob.
public struct KnobReadout: Hashable, Sendable, Identifiable {
    /// 1-based physical knob number.
    public let number: Int
    /// Parameter index this knob drives, or `-1`.
    public let paramIndex: Int
    /// Parameter name, or nil when unassigned / unknown.
    public let paramName: String?
    public let unit: String?
    /// 0…1000 as reported by the pedal.
    public let value: Int

    public var id: Int { number }
    public var isAssigned: Bool { paramIndex >= 0 }
    public var fraction: Double { Double(value) / 1000.0 }
    /// "51%" — the app does not know the parameter's real range, so percent of travel
    /// is the honest display (see README "Why no real units").
    public var percentText: String { "\(Int((fraction * 100).rounded()))%" }
    public var label: String { paramName ?? "Unassigned" }
}

/// The pedal as the app understands it. A pure value: every change comes from
/// `apply(_:)`, which makes the state machine unit-testable without any transport.
///
/// The app never *sets* a parameter value (PROTOCOL.md: values come only from the
/// physical knobs), so there is deliberately no API here to write a knob value.
public struct PedalModel: Equatable, Sendable {

    // MARK: Catalogue (from FXLIST / PARAMS)

    public var effects: [EffectSummary] = []
    /// Parameters per effect id, filled lazily by `PARAMS <fxid>`.
    public var paramsByEffect: [Int: [ParamInfo]] = [:]

    // MARK: Live state

    public var currentEffectID: Int?
    /// Name as reported by `FX?`; falls back to the FXLIST entry.
    public var reportedEffectName: String?
    /// 3 or 4. Derived from the number of entries in `MAPS` (the only unambiguous
    /// source — see the KN discussion in STATUS.md).
    public var knobCount: Int = PedalProtocol.defaultKnobCount
    /// Index 0 = knob 1. `-1` = unassigned.
    public var knobMap: [Int] = Array(repeating: PedalProtocol.unassigned, count: PedalProtocol.defaultKnobCount)
    /// Index 0 = knob 1. 0…1000.
    public var knobValues: [Int] = Array(repeating: 0, count: PedalProtocol.defaultKnobCount)
    /// Expression pedal 0…1000 if the firmware reports one.
    public var expression: Int?
    public var bypass = false
    /// 0 = no tempo set.
    public var tempoMS = 0

    // MARK: Versions / link

    public var versions: [VersionEntry] = []
    public var espVersion: String?
    /// RSSI as reported by `ESP?` (dBm, negative). The session may also have a radio
    /// RSSI from CoreBluetooth; the UI prefers whichever is fresher.
    public var espRSSI: Int?

    /// True once a `STATE?` snapshot has been applied — before that the UI shows
    /// placeholders instead of pretending the knobs are at zero.
    public var hasSnapshot = false

    public init() {}

    // MARK: Derived

    public var currentEffect: EffectSummary? {
        guard let id = currentEffectID else { return nil }
        if let known = effects.first(where: { $0.id == id }) { return known }
        if let name = reportedEffectName {
            return EffectSummary(id: id, name: name, paramCount: paramsByEffect[id]?.count ?? 0)
        }
        return nil
    }

    public var currentEffectName: String {
        currentEffect?.name ?? reportedEffectName ?? "—"
    }

    public var currentParams: [ParamInfo] {
        guard let id = currentEffectID else { return [] }
        return paramsByEffect[id] ?? []
    }

    /// Parameter a 1-based knob currently drives, if any.
    public func param(forKnob knob: Int) -> ParamInfo? {
        guard knob >= 1, knob <= knobMap.count else { return nil }
        let idx = knobMap[knob - 1]
        guard idx >= 0 else { return nil }
        return currentParams.first(where: { $0.index == idx })
    }

    public func value(forKnob knob: Int) -> Int {
        guard knob >= 1, knob <= knobValues.count else { return 0 }
        return knobValues[knob - 1]
    }

    public var knobs: [KnobReadout] {
        (1...knobCount).map { k in
            let p = param(forKnob: k)
            return KnobReadout(
                number: k,
                paramIndex: k <= knobMap.count ? knobMap[k - 1] : PedalProtocol.unassigned,
                paramName: p?.name,
                unit: p?.unit,
                value: value(forKnob: k)
            )
        }
    }

    public var tempoBPM: Double? {
        tempoMS > 0 ? 60_000.0 / Double(tempoMS) : nil
    }

    public var seed3Version: Semver? { version(for: "seed3") }
    public var esp32Version: Semver? { version(for: "esp32") ?? espVersion.flatMap(Semver.init) }

    public func version(for board: String) -> Semver? {
        versions.first(where: { $0.board == board }).flatMap { Semver($0.semver) }
    }

    /// nil = unknown (no VER yet); false = refuse to pair.
    public var isProtocolCompatible: Bool? {
        guard let v = seed3Version else { return nil }
        return v.major == PedalProtocol.supportedMajor
    }

    // MARK: Apply — events

    public mutating func apply(_ event: Event) {
        switch event {
        case .effectChanged(let id):
            if id != currentEffectID { reportedEffectName = nil }
            currentEffectID = id
        case .mapChanged(let knob, let param):
            ensureKnobCount(atLeast: knob)
            knobMap[knob - 1] = param
        case .bypass(let on):
            bypass = on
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
        case .pong, .error, .unknown:
            break
        case .version(let entries):
            versions = entries
        case .effectList(let list):
            effects = list
        case .params(let list):
            if case .params(let id) = command {
                paramsByEffect[id] = list.sorted { $0.index < $1.index }
            }
        case .ok(let args):
            applyOK(args: args, for: command)
        case .currentEffect(let id, let name):
            currentEffectID = id
            reportedEffectName = name
        case .maps(let map):
            applyMaps(map)
        case .state(let s):
            applyState(s)
        case .knobs(let values):
            applyKnobs(values)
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
        case .currentEffect(let id, let name):
            currentEffectID = id
            reportedEffectName = name
        case .maps(let map): applyMaps(map)
        case .state(let s): applyState(s)
        case .knobs(let values): applyKnobs(values)
        case .esp(let version, let rssi):
            espVersion = version
            espRSSI = rssi
        case .pong, .effectListItem, .paramItem, .end, .ok, .error, .unknown:
            break
        }
    }

    // MARK: Private

    private mutating func applyOK(args: [String], for command: Command) {
        switch command {
        case .loadEffect(let requested):
            // `OK FX <fxid>` echoes the id; trust the echo if it parses, else what we sent.
            let id = (args.count >= 2 && args[0] == "FX") ? (Int(args[1]) ?? requested) : requested
            if id != currentEffectID { reportedEffectName = nil }
            currentEffectID = id
        case .map(let knob, let param):
            ensureKnobCount(atLeast: knob)
            knobMap[knob - 1] = param
        default:
            break
        }
    }

    private mutating func applyMaps(_ map: [Int]) {
        // MAPS has one entry per fitted knob; that defines knobCount.
        knobCount = max(PedalProtocol.defaultKnobCount, min(map.count, PedalProtocol.knobRange.upperBound))
        knobMap = Array(map.prefix(knobCount))
        while knobMap.count < knobCount { knobMap.append(PedalProtocol.unassigned) }
        while knobValues.count < knobCount { knobValues.append(0) }
    }

    private mutating func applyState(_ s: StateSnapshot) {
        if s.effectID != currentEffectID { reportedEffectName = nil }
        currentEffectID = s.effectID
        bypass = s.bypass
        tempoMS = s.tempoMS
        // ST carries three map entries by spec. Do not shrink a 4-knob map because of it.
        for (i, p) in s.map.prefix(PedalProtocol.knobRange.upperBound).enumerated() {
            ensureKnobCount(atLeast: i + 1)
            knobMap[i] = p
        }
        hasSnapshot = true
    }

    private mutating func applyKnobs(_ values: [Int]) {
        // Interpretation rule (documented in STATUS.md): the first `knobCount` values
        // are knobs; one extra value is the expression pedal; five values always mean
        // four knobs plus expression.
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
        while knobMap.count < target { knobMap.append(PedalProtocol.unassigned) }
        while knobValues.count < target { knobValues.append(0) }
    }

    static func clampValue(_ v: Int) -> Int {
        min(max(v, PedalProtocol.valueRange.lowerBound), PedalProtocol.valueRange.upperBound)
    }
}
