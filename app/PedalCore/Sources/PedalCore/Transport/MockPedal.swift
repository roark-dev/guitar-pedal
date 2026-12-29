import Foundation

/// A simulated pedal: the firmware's command handler as a pure value type.
///
/// `handle(line:)` returns the lines the pedal would send back (replies *and* the
/// events a command triggers), without terminators. No timers or I/O live here, so the
/// same code backs `MockTransport`, the conformance tests and the Python reference in
/// `tools/refcodec.py` (which mirrors this file line by line).
public struct MockPedal: Equatable, Sendable {

    public struct State: Equatable, Sendable {
        public var effectID: Int
        public var bypass: Bool
        public var tempoMS: Int
        public var knobCount: Int
        public var map: [Int]
        public var knobs: [Int]
        public var expression: Int?
        public var espRSSI: Int

        /// The vectors' fixture state: Delay loaded, default map, knobs mid-travel.
        public static let fixture = State(
            effectID: 1, bypass: false, tempoMS: 0, knobCount: 3,
            map: [0, 1, 2], knobs: [500, 300, 700], expression: nil, espRSSI: -62
        )

        public init(effectID: Int, bypass: Bool, tempoMS: Int, knobCount: Int, map: [Int],
                    knobs: [Int], expression: Int?, espRSSI: Int) {
            self.effectID = effectID
            self.bypass = bypass
            self.tempoMS = tempoMS
            self.knobCount = knobCount
            self.map = map
            self.knobs = knobs
            self.expression = expression
            self.espRSSI = espRSSI
        }
    }

    public struct Options: Equatable, Sendable {
        /// Whether loading an effect also emits one `EV MAP` per knob for the reset map.
        /// PROTOCOL.md does not say; the app copes either way (it re-queries `MAP?`).
        public var emitsMapEventsOnLoad = false
        /// Append the expression value to `KN` replies.
        public var reportsExpression = false
        /// Answer everything (except `ESP?`, which the bridge answers) with `ERR BUSY`.
        public var busy = false
        /// Emulate a pedal that is *not there*: Seed3 commands get no answer at all,
        /// only `ESP?` works. This is exactly what testing against the bare ESP32 looks like.
        public var seed3Absent = false

        public init() {}
    }

    public var effects: [EffectDefinition]
    public var state: State
    public var options: Options
    public var seed3Version: String
    public var esp32Version: String

    public init(effects: [EffectDefinition] = V1Effects.all,
                state: State = .fixture,
                options: Options = Options(),
                seed3Version: String = V1Effects.seed3Version,
                esp32Version: String = V1Effects.esp32Version) {
        self.effects = effects
        self.state = state
        self.options = options
        self.seed3Version = seed3Version
        self.esp32Version = esp32Version
    }

    public var currentEffect: EffectDefinition? {
        effects.first(where: { $0.id == state.effectID })
    }

    // MARK: Command handling

    /// Handle one line from the phone. Returns reply + event lines, in order.
    public mutating func handle(line rawLine: String) -> [String] {
        var line = Substring(rawLine)
        while let last = line.last, last == "\n" || last == "\r" { line = line.dropLast() }
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true)
        guard let keyword = tokens.first else { return [] }
        let args = Array(tokens.dropFirst())

        // The bridge answers ESP? itself, before anything reaches the Seed3.
        if keyword == "ESP?" {
            guard args.isEmpty else { return ["ERR BADARG ESP? takes no arguments"] }
            return ["ESP \(esp32Version) \(state.espRSSI)"]
        }
        if options.seed3Absent { return [] }
        if options.busy { return ["ERR BUSY try again"] }

        switch keyword {
        case "PING":
            guard args.isEmpty else { return ["ERR BADARG PING takes no arguments"] }
            return ["PONG"]

        case "VER?":
            guard args.isEmpty else { return ["ERR BADARG VER? takes no arguments"] }
            // Seed3 says `VER seed3 x`; the bridge appends ` esp32 y` before forwarding.
            return ["VER seed3 \(seed3Version) esp32 \(esp32Version)"]

        case "FXLIST":
            guard args.isEmpty else { return ["ERR BADARG FXLIST takes no arguments"] }
            return effects.map { "FXL \($0.id) \($0.name) \($0.params.count)" } + ["END"]

        case "PARAMS":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG PARAMS needs <fxid>"] }
            guard let fx = effects.first(where: { $0.id == id }) else { return ["ERR NOFX no effect \(id)"] }
            return fx.params.map { "PRM \($0.index) \($0.name) \($0.unit)" } + ["END"]

        case "FX":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG FX needs <fxid>"] }
            guard effects.contains(where: { $0.id == id }) else { return ["ERR NOFX no effect \(id)"] }
            return ["OK FX \(id)"] + load(effectID: id)

        case "FX?":
            guard args.isEmpty else { return ["ERR BADARG FX? takes no arguments"] }
            return ["FX \(state.effectID) \(currentEffect?.name ?? "Unknown")"]

        case "MAP":
            guard args.count == 2, let knob = Int(args[0]), let param = Int(args[1]) else {
                return ["ERR BADARG MAP needs <knob> <paramidx>"]
            }
            guard knob >= 1, knob <= state.knobCount, knob <= state.map.count else {
                return ["ERR BADARG knob must be 1-\(state.knobCount)"]
            }
            let count = currentEffect?.params.count ?? 0
            guard param == PedalProtocol.unassigned || (param >= 0 && param < count) else {
                return ["ERR NOPARAM effect has \(count) params"]
            }
            state.map[knob - 1] = param
            return ["OK MAP \(knob) \(param)", "EV MAP \(knob) \(param)"]

        case "MAP?":
            guard args.isEmpty else { return ["ERR BADARG MAP? takes no arguments"] }
            return ["MAPS " + state.map.map(String.init).joined(separator: " ")]

        case "STATE?":
            guard args.isEmpty else { return ["ERR BADARG STATE? takes no arguments"] }
            // ST carries exactly three map entries per spec, even on a 4-knob build.
            let three = state.map.prefix(3).map(String.init).joined(separator: " ")
            return ["ST \(state.effectID) \(state.bypass ? 1 : 0) \(state.tempoMS) \(three)"]

        case "KNOBS?":
            guard args.isEmpty else { return ["ERR BADARG KNOBS? takes no arguments"] }
            var values = state.knobs.prefix(state.knobCount).map(String.init)
            if options.reportsExpression, let exp = state.expression { values.append(String(exp)) }
            return ["KN " + values.joined(separator: " ")]

        default:
            return ["ERR BADCMD \(String(keyword.prefix(16)))"]
        }
    }

    // MARK: On-pedal actions (footswitches, encoder, knobs) → events

    /// Load an effect from the pedal side (encoder) or as the tail of `FX <id>`.
    /// Resets the knob map to the effect's default.
    @discardableResult
    public mutating func load(effectID id: Int) -> [String] {
        guard let fx = effects.first(where: { $0.id == id }) else { return [] }
        state.effectID = id
        state.map = fx.defaultMap(knobCount: state.knobCount)
        var out = ["EV FX \(id)"]
        if options.emitsMapEventsOnLoad {
            for (i, p) in state.map.enumerated() { out.append("EV MAP \(i + 1) \(p)") }
        }
        return out
    }

    @discardableResult
    public mutating func toggleBypass() -> [String] {
        state.bypass.toggle()
        return ["EV BYPASS \(state.bypass ? 1 : 0)"]
    }

    @discardableResult
    public mutating func tap(tempoMS: Int) -> [String] {
        state.tempoMS = max(0, tempoMS)
        return ["EV TAP \(state.tempoMS)"]
    }

    /// Returns an `EV KNOB` only if the value actually changed (the firmware throttles
    /// and de-duplicates the same way).
    @discardableResult
    public mutating func turnKnob(_ knob: Int, to value: Int) -> [String] {
        guard knob >= 1, knob <= state.knobCount, knob <= state.knobs.count else { return [] }
        let clamped = min(max(value, 0), 1000)
        guard state.knobs[knob - 1] != clamped else { return [] }
        state.knobs[knob - 1] = clamped
        return ["EV KNOB \(knob) \(clamped)"]
    }
}
