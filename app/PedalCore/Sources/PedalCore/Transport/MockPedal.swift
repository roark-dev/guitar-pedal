import Foundation

/// A simulated pedal: the firmware's command handler as a pure value type.
///
/// `handle(line:)` returns the lines the pedal would send back (replies *and* the
/// events a command triggers), without terminators. No timers or I/O live here, so the
/// same code backs `MockTransport`, the conformance tests and the Python reference in
/// `tools/refcodec.py` (which mirrors this file).
public struct MockPedal: Equatable, Sendable {

    /// A custom effect stored in the simulated flash.
    public struct StoredGraph: Equatable, Sendable {
        public var name: String
        public var bytes: Data
        public var crc32: UInt32
        public var cost: Int
        public var params: [ParamInfo]
        public var usesTempo: Bool
    }

    public struct Upload: Equatable, Sendable {
        public var id: Int
        public var name: String
        public var declaredBytes: Int
        public var base64 = ""
    }

    public struct State: Equatable, Sendable {
        public var slots: [SlotState]
        public var bypass: Bool
        public var switchMode: FootswitchMode
        public var tempoMS: Int
        public var knobCount: Int
        public var map: [KnobMapping?]
        public var knobs: [Int]
        public var expression: Int?
        public var espRSSI: Int
        public var graphs: [Int: StoredGraph] = [:]
        public var upload: Upload?

        /// The vectors' fixture: Delay in A (on), B empty, four knobs mid-travel,
        /// default map applied.
        public static let fixture = State(
            slots: [SlotState(effectID: 1, isOn: true), SlotState()],
            bypass: false, switchMode: .bypassTap, tempoMS: 0, knobCount: 4,
            map: [KnobMapping(slot: .a, paramIndex: 0), KnobMapping(slot: .a, paramIndex: 1),
                  KnobMapping(slot: .a, paramIndex: 2), KnobMapping(slot: .a, paramIndex: 3)],
            knobs: [500, 300, 700, 250], expression: nil, espRSSI: -62
        )

        public init(slots: [SlotState], bypass: Bool, switchMode: FootswitchMode, tempoMS: Int,
                    knobCount: Int, map: [KnobMapping?], knobs: [Int], expression: Int?, espRSSI: Int) {
            self.slots = slots
            self.bypass = bypass
            self.switchMode = switchMode
            self.tempoMS = tempoMS
            self.knobCount = knobCount
            self.map = map
            self.knobs = knobs
            self.expression = expression
            self.espRSSI = espRSSI
        }
    }

    public struct Options: Equatable, Sendable {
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
    public var catalogue: PrimitiveCatalogue

    public init(effects: [EffectDefinition] = V1Effects.all,
                state: State = .fixture,
                options: Options = Options(),
                seed3Version: String = V1Effects.seed3Version,
                esp32Version: String = V1Effects.esp32Version,
                catalogue: PrimitiveCatalogue = .compiledIn) {
        self.effects = effects
        self.state = state
        self.options = options
        self.seed3Version = seed3Version
        self.esp32Version = esp32Version
        self.catalogue = catalogue
    }

    // MARK: Lookups

    public func summary(ofEffect id: Int) -> EffectSummary? {
        if let e = effects.first(where: { $0.id == id }) { return e.summary }
        if let g = state.graphs[id] {
            return EffectSummary(id: id, name: g.name, paramCount: g.params.count, usesTempo: g.usesTempo, isCustom: true)
        }
        return nil
    }

    public func params(ofEffect id: Int) -> [ParamInfo]? {
        if let e = effects.first(where: { $0.id == id }) { return e.params }
        if let g = state.graphs[id] { return g.params }
        return nil
    }

    private func effectExists(_ id: Int) -> Bool { summary(ofEffect: id) != nil }

    private func paramCount(in slot: Slot) -> Int {
        let id = state.slots[slot.rawValue].effectID
        guard id != PedalProtocol.noEffectID else { return 0 }
        return params(ofEffect: id)?.count ?? 0
    }

    /// Firmware default map (orchestrator decision): knobs 1–3 → slot A's first three
    /// params, knob 4 → slot B's first param if B is loaded, else A's fourth. On a
    /// 3-knob build knob 3 takes B's first param if B is loaded, else A's third.
    public func defaultMap() -> [KnobMapping?] {
        let na = paramCount(in: .a), nb = paramCount(in: .b)
        let n = state.knobCount
        return (0..<n).map { k in
            if k == n - 1 {
                if nb > 0 { return KnobMapping(slot: .b, paramIndex: 0) }
                return na > k ? KnobMapping(slot: .a, paramIndex: k) : nil
            }
            return na > k ? KnobMapping(slot: .a, paramIndex: k) : nil
        }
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
            var out = effects.map { "FXL \($0.id) \($0.name) \($0.params.count) \($0.usesTempo ? 1 : 0)" }
            for id in state.graphs.keys.sorted() {
                if let g = state.graphs[id] {
                    out.append("FXL \(id) \(g.name) \(g.params.count) \(g.usesTempo ? 1 : 0)")
                }
            }
            return out + ["END"]

        case "PARAMS":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG PARAMS needs <fxid>"] }
            guard let list = params(ofEffect: id) else { return ["ERR NOFX no effect \(id)"] }
            return list.map { "PRM \($0.index) \($0.name) \($0.unit)" } + ["END"]

        case "FX":
            guard args.count == 2, let id = Int(args[1]) else { return ["ERR BADARG FX needs <slot> <fxid>"] }
            guard let slot = Slot(token: args[0]) else { return ["ERR NOSLOT slot must be 0 or 1"] }
            guard id == PedalProtocol.noEffectID || effectExists(id) else { return ["ERR NOFX no effect \(id)"] }
            return ["OK FX \(slot.rawValue) \(id)"] + load(effectID: id, into: slot)

        case "FX?":
            guard args.isEmpty else { return ["ERR BADARG FX? takes no arguments"] }
            return ["FX \(state.slots[0].effectID) \(state.slots[1].effectID)"]

        case "ON":
            guard args.count == 2 else { return ["ERR BADARG ON needs <slot> <0/1>"] }
            guard let slot = Slot(token: args[0]) else { return ["ERR NOSLOT slot must be 0 or 1"] }
            guard let on = flag(args[1]) else { return ["ERR BADARG ON needs <slot> <0/1>"] }
            guard state.slots[slot.rawValue].effectID != PedalProtocol.noEffectID else {
                return ["ERR NOFX slot \(slot.rawValue) is empty"]
            }
            return ["OK ON \(slot.rawValue) \(on ? 1 : 0)"] + setOn(on, slot: slot)

        case "BYP":
            guard args.count == 1, let on = flag(args[0]) else { return ["ERR BADARG BYP needs <0/1>"] }
            guard state.switchMode != .ab else { return ["ERR BADARG bypass unavailable in AB mode"] }
            return ["OK BYP \(on ? 1 : 0)"] + setBypass(on)

        case "SWMODE":
            guard args.count == 1 else { return ["ERR BADARG SWMODE needs <mode>"] }
            guard let mode = FootswitchMode(rawValue: String(args[0])) else { return ["ERR BADARG unknown mode"] }
            return ["OK SWMODE \(mode.rawValue)"] + setSwitchMode(mode)

        case "SWMODE?":
            guard args.isEmpty else { return ["ERR BADARG SWMODE? takes no arguments"] }
            return ["SWMODE \(state.switchMode.rawValue)"]

        case "TEMPO":
            guard args.count == 1, let ms = Int(args[0]) else { return ["ERR BADARG TEMPO needs <ms>"] }
            guard PedalProtocol.tempoRange.contains(ms) else { return ["ERR BADARG tempo must be 100-2000 ms"] }
            return ["OK TEMPO \(ms)"] + tap(tempoMS: ms)

        case "MAP":
            // MAP <knob> <slot> <paramidx>  |  MAP <knob> -  (unassign, assumption 2)
            guard args.count == 2 || args.count == 3, let knob = Int(args[0]) else {
                return ["ERR BADARG MAP needs <knob> <slot> <paramidx>"]
            }
            guard knob >= 1, knob <= state.knobCount, knob <= state.map.count else {
                return ["ERR BADARG knob must be 1-\(state.knobCount)"]
            }
            if args.count == 2 {
                guard args[1] == "-" else { return ["ERR BADARG MAP needs <knob> <slot> <paramidx>"] }
                state.map[knob - 1] = nil
                return ["OK MAP \(knob) -", "EV MAP \(knob) -"]
            }
            guard let slot = Slot(token: args[1]) else { return ["ERR NOSLOT slot must be 0 or 1"] }
            guard let param = Int(args[2]), param >= 0 else { return ["ERR BADARG MAP needs <knob> <slot> <paramidx>"] }
            guard state.slots[slot.rawValue].effectID != PedalProtocol.noEffectID else {
                return ["ERR NOFX slot \(slot.rawValue) is empty"]
            }
            let count = paramCount(in: slot)
            guard param < count else { return ["ERR NOPARAM slot \(slot.rawValue) has \(count) params"] }
            let m = KnobMapping(slot: slot, paramIndex: param)
            state.map[knob - 1] = m
            return ["OK MAP \(knob) \(m.token)", "EV MAP \(knob) \(m.token)"]

        case "MAP?":
            guard args.isEmpty else { return ["ERR BADARG MAP? takes no arguments"] }
            return ["MAPS " + mapTokens()]

        case "STATE?":
            guard args.isEmpty else { return ["ERR BADARG STATE? takes no arguments"] }
            let a = state.slots[0], b = state.slots[1]
            return ["ST \(a.effectID) \(a.isOn ? 1 : 0) \(b.effectID) \(b.isOn ? 1 : 0) \(state.bypass ? 1 : 0) "
                    + "\(state.switchMode.rawValue) \(state.tempoMS) " + mapTokens()]

        case "KNOBS?":
            guard args.isEmpty else { return ["ERR BADARG KNOBS? takes no arguments"] }
            var values = state.knobs.prefix(state.knobCount).map { String($0) }
            if options.reportsExpression, let exp = state.expression { values.append(String(exp)) }
            return ["KN " + values.joined(separator: " ")]

        case "PRIMS":
            guard args.isEmpty else { return ["ERR BADARG PRIMS takes no arguments"] }
            return catalogue.primitives.flatMap { $0.wireLines() } + ["BUDGET \(catalogue.budget)", "END"]

        case "UPLOAD":
            if args.count == 1, args[0] == "ABORT" {
                state.upload = nil
                return ["OK ABORT"]
            }
            guard args.count == 3, let id = Int(args[0]), let bytes = Int(args[2]) else {
                return ["ERR BADARG UPLOAD needs <id> <name> <bytes>"]
            }
            guard PedalProtocol.customEffectIDs.contains(id) else { return ["ERR BADARG id must be 100-115"] }
            guard PedalProtocol.isValidName(args[1]) else { return ["ERR BADARG bad name"] }
            guard bytes > 0 else { return ["ERR BADARG bytes must be > 0"] }
            guard !state.slots.contains(where: { $0.effectID == id }) else {
                return ["ERR BUSY effect \(id) is loaded in a slot"]
            }
            state.upload = Upload(id: id, name: String(args[1]), declaredBytes: bytes)
            return ["OK UPLOAD \(id)"]

        case "DATA":
            guard args.count == 1, args[0].count <= PedalProtocol.uploadChunkChars else {
                return ["ERR BADARG DATA needs <base64 <= 48 chars>"]
            }
            guard var up = state.upload else { return ["ERR BADARG no upload in progress"] }
            up.base64 += args[0]
            state.upload = up
            let received = Data(base64Encoded: up.base64)?.count ?? (up.base64.count * 3 / 4)
            return ["OK DATA \(received)"]

        case "COMMIT":
            guard args.count == 1, let crc = UInt32(args[0], radix: 16) else { return ["ERR BADARG COMMIT needs <crc32 hex>"] }
            guard let up = state.upload else { return ["ERR BADARG no upload in progress"] }
            state.upload = nil
            return commit(up, expectedCRC: crc)

        case "DEL":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG DEL needs <id>"] }
            guard state.graphs[id] != nil else { return ["ERR NOFX no effect \(id)"] }
            guard !state.slots.contains(where: { $0.effectID == id }) else {
                return ["ERR BUSY effect \(id) is loaded in a slot"]
            }
            state.graphs[id] = nil
            return ["OK DEL \(id)"]

        case "GRAPH?":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG GRAPH? needs <id>"] }
            guard let g = state.graphs[id] else { return ["ERR NOFX no effect \(id)"] }
            return ["GRAPH \(id) \(g.bytes.count) \(CRC32.hex(g.crc32))"]

        default:
            return ["ERR BADCMD \(String(keyword.prefix(16)))"]
        }
    }

    private func flag(_ s: Substring) -> Bool? {
        if s == "0" { return false }
        if s == "1" { return true }
        return nil
    }

    private func mapTokens() -> String {
        state.map.prefix(state.knobCount).map { KnobMapping.token(for: $0) }.joined(separator: " ")
    }

    // MARK: Upload commit

    private mutating func commit(_ up: Upload, expectedCRC: UInt32) -> [String] {
        guard let data = Data(base64Encoded: up.base64) else { return ["ERR GRAPH PARSE bad base64"] }
        guard data.count == up.declaredBytes else {
            return ["ERR GRAPH PARSE got \(data.count) bytes expected \(up.declaredBytes)"]
        }
        guard CRC32.checksum(data) == expectedCRC else { return ["ERR GRAPH PARSE crc mismatch"] }
        let graph: EffectGraph
        do {
            graph = try EffectGraph.decode(data)
        } catch {
            return ["ERR GRAPH PARSE"]
        }
        let report = GraphValidator.validate(graph, catalogue: catalogue)
        if let reason = report.firstErrorReason {
            return ["ERR GRAPH \(reason)"]
        }
        let params = graph.params.enumerated().map { i, p in
            ParamInfo(index: i, name: p.name, unit: Self.wireUnit(p.unit))
        }
        state.graphs[up.id] = StoredGraph(name: up.name, bytes: data, crc32: expectedCRC, cost: report.cost,
                                          params: params, usesTempo: graph.tempo != nil)
        return ["OK COMMIT \(up.id) \(report.cost)"]
    }

    /// `PRM` units must obey the name charset; `%` becomes `pct`, anything else odd `-`.
    static func wireUnit(_ unit: String) -> String {
        if unit == "%" { return "pct" }
        return PedalProtocol.isValidName(unit) ? unit : "-"
    }

    // MARK: On-pedal actions (footswitches, encoder, knobs) → events

    /// Load an effect into a slot (phone or encoder). Re-applies the default map and
    /// reports every knob, as PROTOCOL.md promises ("reports it with EV MAP").
    @discardableResult
    public mutating func load(effectID id: Int, into slot: Slot) -> [String] {
        guard id == PedalProtocol.noEffectID || effectExists(id) else { return [] }
        var out = ["EV FX \(slot.rawValue) \(id)"]
        state.slots[slot.rawValue].effectID = id
        let wasOn = state.slots[slot.rawValue].isOn
        let nowOn = id != PedalProtocol.noEffectID
        state.slots[slot.rawValue].isOn = nowOn
        if wasOn != nowOn { out.append("EV ON \(slot.rawValue) \(nowOn ? 1 : 0)") }
        state.map = defaultMap()
        for (i, m) in state.map.enumerated() { out.append("EV MAP \(i + 1) \(KnobMapping.token(for: m))") }
        return out
    }

    @discardableResult
    public mutating func setOn(_ on: Bool, slot: Slot) -> [String] {
        state.slots[slot.rawValue].isOn = on
        return ["EV ON \(slot.rawValue) \(on ? 1 : 0)"]
    }

    @discardableResult
    public mutating func toggleSlot(_ slot: Slot) -> [String] {
        setOn(!state.slots[slot.rawValue].isOn, slot: slot)
    }

    @discardableResult
    public mutating func setBypass(_ on: Bool) -> [String] {
        state.bypass = on
        return ["EV BYP \(on ? 1 : 0)"]
    }

    @discardableResult
    public mutating func toggleBypass() -> [String] {
        guard state.switchMode != .ab else { return [] }
        return setBypass(!state.bypass)
    }

    @discardableResult
    public mutating func setSwitchMode(_ mode: FootswitchMode) -> [String] {
        state.switchMode = mode
        var out: [String] = []
        if mode == .ab, state.bypass { out += setBypass(false) }
        out.append("EV SWMODE \(mode.rawValue)")
        return out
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
