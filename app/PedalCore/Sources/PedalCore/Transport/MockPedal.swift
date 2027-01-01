import Foundation

/// The simulated Seed3: the firmware's command handler as a pure value type, reproducing
/// `protocol/vectors.json` byte for byte (every ERR text included). No timers or I/O
/// live here, so the same code backs `MockTransport`, the conformance tests and the
/// Python mirror in `tools/refcodec.py`.
///
/// The ESP32 bridge is a separate type (`MockBridge`): the vectors' request section is
/// the UART side (so `ESP?` is unknown here and `VER` has no esp32 pair).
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
        public var data = Data()
    }

    /// Vectors' `factory_state`: Delay in A, nothing in B, both slots on, not bypassed,
    /// BYPASS_TAP, no tempo, knobs centred, default map.
    public struct State: Equatable, Sendable {
        public var slots: [SlotState] = [SlotState(effectID: 1, isOn: true), SlotState(effectID: 0, isOn: true)]
        public var bypass = false
        public var switchMode: FootswitchMode = .bypassTap
        public var tempoMS = 0
        public var knobs: [Int] = [500, 500, 500, 500]
        /// v1.1: expression pedal position; reported as 0 while nothing is plugged in.
        public var expression = 0
        public var expressionPlugged = false
        /// v1.1: knob 5's map. Never set by the default map; cleared by `FX`.
        public var expressionMap: KnobMapping?
        public var map: [KnobMapping?] = [KnobMapping(slot: .a, paramIndex: 0), KnobMapping(slot: .a, paramIndex: 1),
                                          KnobMapping(slot: .a, paramIndex: 2), KnobMapping(slot: .a, paramIndex: 3)]
        public var graphs: [Int: StoredGraph] = [:]
        public var upload: Upload?
        /// Slots whose last `FX` has not been "swapped by the audio thread" yet: a second
        /// `FX` to the same slot answers `ERR BUSY slot-switching` (vectors). Cleared by
        /// any other command, or by `settle()`.
        public var pendingSwap: Set<Int> = []

        public init() {}
    }

    public struct Options: Equatable, Sendable {
        /// Emulate a pedal that is *not there*: no command gets an answer. This is what
        /// testing against the bare ESP32 bridge looks like.
        public var seed3Absent = false
        /// Answer everything with `ERR BUSY` (for error-path tests).
        public var busy = false

        public init() {}
    }

    public var effects: [EffectDefinition]
    public var state: State
    public var options: Options
    public var seed3Version: String
    public var catalogue: PrimitiveCatalogue
    private var inbound = LineAssembler()

    public init(effects: [EffectDefinition] = V1Effects.all,
                state: State = State(),
                options: Options = Options(),
                seed3Version: String = V1Effects.seed3Version,
                catalogue: PrimitiveCatalogue = .bundled) {
        self.effects = effects
        self.state = state
        self.options = options
        self.seed3Version = seed3Version
        self.catalogue = catalogue
    }

    public static func == (a: MockPedal, b: MockPedal) -> Bool {
        a.effects == b.effects && a.state == b.state && a.options == b.options
            && a.seed3Version == b.seed3Version && a.catalogue == b.catalogue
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

    /// Firmware default map (vectors.json conventions): one slot loaded → knobs 1..4 =
    /// its params 0..3; both loaded → knobs 1..3 = A params 0..2, knob 4 = B param 0;
    /// missing params stay `-`.
    public func defaultMap() -> [KnobMapping?] {
        let na = paramCount(in: .a), nb = paramCount(in: .b)
        if na > 0 && nb > 0 {
            return (0..<3).map { na > $0 ? KnobMapping(slot: .a, paramIndex: $0) : nil } + [KnobMapping(slot: .b, paramIndex: 0)]
        }
        if na > 0 { return (0..<4).map { na > $0 ? KnobMapping(slot: .a, paramIndex: $0) : nil } }
        if nb > 0 { return (0..<4).map { nb > $0 ? KnobMapping(slot: .b, paramIndex: $0) : nil } }
        return [nil, nil, nil, nil]
    }

    // MARK: Byte stream entry (what the UART sees)

    /// Feed raw bytes; returns reply/event lines. Lines of 64+ characters are rejected
    /// whole with `ERR BADCMD line-too-long` (framing vectors).
    public mutating func feed(_ data: Data) -> [String] {
        var out: [String] = []
        for line in inbound.feed(data) {
            if line.utf8.count + 1 > PedalProtocol.maxLineBytes {
                out.append("ERR BADCMD line-too-long")
            } else {
                out += handle(line: line)
            }
        }
        return out
    }

    /// Time passes: the audio thread has swapped any pending effect.
    public mutating func settle() {
        state.pendingSwap.removeAll()
    }

    // MARK: Command handling

    /// Handle one line from the phone. Returns reply + event lines, in order.
    public mutating func handle(line rawLine: String) -> [String] {
        var line = Substring(rawLine)
        while let last = line.last, last.isNewline { line = line.dropLast() }
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true)
        guard let keyword = tokens.first else { return [] }
        let args = Array(tokens.dropFirst())

        if options.seed3Absent { return [] }
        if options.busy { return ["ERR BUSY try-again"] }
        if keyword != "FX" { state.pendingSwap.removeAll() }

        switch keyword {
        case "PING":
            return ["PONG"]

        case "VER?":
            return ["VER seed3 \(seed3Version)"]

        case "FXLIST":
            var out = effects.map { "FXL \($0.id) \($0.name) \($0.params.count) \($0.usesTempo ? 1 : 0)" }
            for id in state.graphs.keys.sorted() {
                if let g = state.graphs[id] {
                    out.append("FXL \(id) \(g.name) \(g.params.count) \(g.usesTempo ? 1 : 0)")
                }
            }
            return out + ["END"]

        case "PARAMS":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG expected-PARAMS-<fxid>"] }
            guard let list = params(ofEffect: id) else { return ["ERR NOFX no-such-effect"] }
            var out: [String] = []
            for p in list {
                let lo = PrimParamSpec.format(p.min ?? 0), hi = PrimParamSpec.format(p.max ?? 1)
                out.append("PRM \(p.index) \(p.name) \(p.unit) \(lo) \(hi) \(p.curve ?? "lin")")
                if p.curve == "enum", let values = p.values {
                    for (i, label) in values.enumerated() { out.append("PRV \(p.index) \(i) \(label)") }
                }
            }
            return out + ["END"]

        case "FX":
            guard args.count == 2, Int(args[0]) != nil, let id = Int(args[1]) else {
                return ["ERR BADARG expected-FX-<slot>-<fxid>"]
            }
            guard let slot = Slot(token: args[0]) else { return ["ERR NOSLOT slot-must-be-0-or-1"] }
            guard id == PedalProtocol.noEffectID || effectExists(id) else { return ["ERR NOFX no-such-effect"] }
            guard !state.pendingSwap.contains(slot.rawValue) else { return ["ERR BUSY slot-switching"] }
            state.pendingSwap.insert(slot.rawValue)
            return ["OK FX \(slot.rawValue) \(id)"] + load(effectID: id, into: slot)

        case "FX?":
            return ["FX \(state.slots[0].effectID) \(state.slots[1].effectID)"]

        case "ON":
            guard args.count == 2, Int(args[0]) != nil else { return ["ERR BADARG expected-ON-<slot>-<0/1>"] }
            guard let slot = Slot(token: args[0]) else { return ["ERR NOSLOT slot-must-be-0-or-1"] }
            guard let on = flag(args[1]) else { return ["ERR BADARG expected-ON-<slot>-<0/1>"] }
            return ["OK ON \(slot.rawValue) \(on ? 1 : 0)"] + setOn(on, slot: slot)

        case "BYP":
            guard args.count == 1, let on = flag(args[0]) else { return ["ERR BADARG expected-BYP-<0/1>"] }
            guard state.switchMode != .ab else { return ["ERR BADARG bypass-forced-off-in-AB-mode"] }
            return ["OK BYP \(on ? 1 : 0)"] + setBypass(on)

        case "SWMODE":
            guard args.count == 1, let mode = FootswitchMode(rawValue: String(args[0])) else {
                return ["ERR BADARG expected-SWMODE-BYPASS_TAP|AB"]
            }
            return ["OK SWMODE \(mode.rawValue)"] + setSwitchMode(mode)

        case "SWMODE?":
            return ["SWMODE \(state.switchMode.rawValue)"]

        case "TEMPO":
            guard args.count == 1, let ms = Int(args[0]), PedalProtocol.tempoRange.contains(ms) else {
                return ["ERR BADARG tempo-must-be-100-2000-ms"]
            }
            return ["OK TEMPO \(ms)"] + tap(tempoMS: ms)

        case "MAP":
            // Knob 5 is the expression pedal (v1.1): mapped like the pots, reported in
            // MAPS/ST only while assigned.
            if args.count == 2, args[1] == "-", let knob = Int(args[0]) {
                guard PedalProtocol.knobRange.contains(knob) else { return ["ERR BADARG knob-must-be-1-to-5"] }
                setMap(nil, knob: knob)
                return ["OK MAP \(knob) -", "EV MAP \(knob) -"]
            }
            guard args.count == 3, let knob = Int(args[0]), Int(args[1]) != nil, let param = Int(args[2]) else {
                return ["ERR BADARG expected-MAP-<knob>-<slot>-<paramidx>"]
            }
            guard PedalProtocol.knobRange.contains(knob) else { return ["ERR BADARG knob-must-be-1-to-5"] }
            guard let slot = Slot(token: args[1]) else { return ["ERR NOSLOT slot-must-be-0-or-1"] }
            guard param >= 0, param < paramCount(in: slot) else { return ["ERR NOPARAM no-such-param-in-slot"] }
            let m = KnobMapping(slot: slot, paramIndex: param)
            setMap(m, knob: knob)
            return ["OK MAP \(knob) \(m.token)", "EV MAP \(knob) \(m.token)"]

        case "EXP?":
            // v1.1: `EXP <plugged> <value> <map>`; the value is 0 while nothing is plugged.
            return ["EXP \(state.expressionPlugged ? 1 : 0) \(state.expressionPlugged ? state.expression : 0) \(KnobMapping.token(for: state.expressionMap))"]

        case "MAP?":
            return ["MAPS " + mapTokens()]

        case "STATE?":
            let a = state.slots[0], b = state.slots[1]
            return ["ST \(a.effectID) \(a.isOn ? 1 : 0) \(b.effectID) \(b.isOn ? 1 : 0) \(state.bypass ? 1 : 0) "
                    + "\(state.switchMode.rawValue) \(state.tempoMS) " + mapTokens()]

        case "KNOBS?":
            return ["KN " + state.knobs.map { String($0) }.joined(separator: " ") + " \(state.expressionPlugged ? state.expression : 0)"]

        case "PRIMS":
            return catalogue.wireLines()

        case "UPLOAD":
            if args.count == 1, args[0] == "ABORT" {
                state.upload = nil
                return ["OK ABORT"]
            }
            guard args.count == 3, let id = Int(args[0]), let bytes = Int(args[2]) else {
                return ["ERR BADARG expected-UPLOAD-<id>-<name>-<bytes>"]
            }
            guard PedalProtocol.customEffectIDs.contains(id) else { return ["ERR BADARG id-must-be-100-115"] }
            guard PedalProtocol.uploadBytesRange.contains(bytes) else { return ["ERR BADARG bytes-must-be-2-4096"] }
            guard !state.slots.contains(where: { $0.effectID == id }) else { return ["ERR BUSY effect-loaded-in-a-slot"] }
            // A new UPLOAD silently discards a partial one; the name is not validated.
            state.upload = Upload(id: id, name: String(args[1].prefix(PedalProtocol.nameMaxLength)), declaredBytes: bytes)
            return ["OK UPLOAD \(id)"]

        case "DATA":
            guard var up = state.upload else { return ["ERR BADARG no-upload-in-progress"] }
            guard args.count == 1, args[0].count <= PedalProtocol.uploadChunkChars else {
                return ["ERR BADARG chunk-longer-than-48"]
            }
            guard let chunk = Data(base64Encoded: String(args[0])) else {
                state.upload = nil
                return ["ERR BADARG bad-base64"]
            }
            guard up.data.count + chunk.count <= up.declaredBytes else { return ["ERR BADARG more-data-than-declared"] }
            up.data.append(chunk)
            state.upload = up
            return ["OK DATA \(up.data.count)"]

        case "COMMIT":
            guard let up = state.upload else { return ["ERR BADARG no-upload-in-progress"] }
            state.upload = nil
            guard args.count == 1, let crc = Self.parseCRC(args[0]) else { return ["ERR BADARG bad-crc32-hex"] }
            return commit(up, expectedCRC: crc)

        case "DEL":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG expected-DEL-<id>"] }
            guard state.graphs[id] != nil else { return ["ERR NOFX no-such-effect"] }
            guard !state.slots.contains(where: { $0.effectID == id }) else { return ["ERR BUSY effect-loaded-in-a-slot"] }
            state.graphs[id] = nil
            return ["OK DEL \(id)"]

        case "GRAPH?":
            guard args.count == 1, let id = Int(args[0]) else { return ["ERR BADARG expected-GRAPH?-<id>"] }
            guard let g = state.graphs[id] else { return ["ERR NOFX no-such-effect"] }
            return ["GRAPH \(id) \(g.bytes.count) \(CRC32.hex(g.crc32))"]

        default:
            return ["ERR BADCMD unknown-command"]
        }
    }

    private func flag(_ s: Substring) -> Bool? {
        if s == "0" { return false }
        if s == "1" { return true }
        return nil
    }

    /// One token per pot, plus the expression pedal's only while it is assigned (v1.1).
    private func mapTokens() -> String {
        var tokens = state.map.map { KnobMapping.token(for: $0) }
        if let e = state.expressionMap { tokens.append(e.token) }
        return tokens.joined(separator: " ")
    }

    private mutating func setMap(_ m: KnobMapping?, knob: Int) {
        if knob == PedalProtocol.expressionKnob {
            state.expressionMap = m
        } else if knob >= 1, knob <= state.map.count {
            state.map[knob - 1] = m
        }
    }

    static func parseCRC(_ token: Substring) -> UInt32? {
        var s = token
        if s.hasPrefix("0x") || s.hasPrefix("0X") { s = s.dropFirst(2) }
        guard (1...8).contains(s.count) else { return nil }
        return UInt32(s, radix: 16)
    }

    // MARK: Upload commit

    private mutating func commit(_ up: Upload, expectedCRC: UInt32) -> [String] {
        let data = up.data
        guard data.count == up.declaredBytes else { return ["ERR BADARG length-mismatch"] }
        guard CRC32.checksum(data) == expectedCRC else { return ["ERR BADARG crc-mismatch"] }
        let graph: EffectGraph
        do {
            graph = try EffectGraph.decode(data)
        } catch {
            return ["ERR GRAPH PARSE at-0"]
        }
        let report = GraphValidator.validate(graph, catalogue: catalogue, jsonBytes: data.count)
        if let reason = report.firstErrorReason {
            return ["ERR GRAPH \(reason)"]
        }
        let params = graph.params.enumerated().map { i, p in
            ParamInfo(index: i, name: p.name, unit: p.unit, min: p.min, max: p.max, curve: p.curve.rawValue, values: p.values)
        }
        state.graphs[up.id] = StoredGraph(name: up.name, bytes: data, crc32: expectedCRC, cost: report.cost,
                                          params: params, usesTempo: graph.tempo != nil)
        return ["OK COMMIT \(up.id) \(report.cost)"]
    }

    // MARK: On-pedal actions (footswitches, encoder, knobs) → events

    /// Load an effect into a slot (phone or encoder): `EV FX` then the whole default
    /// map as four `EV MAP`s. Slot on/off is untouched.
    @discardableResult
    public mutating func load(effectID id: Int, into slot: Slot) -> [String] {
        guard id == PedalProtocol.noEffectID || effectExists(id) else { return [] }
        state.slots[slot.rawValue].effectID = id
        state.map = defaultMap()
        var out = ["EV FX \(slot.rawValue) \(id)"]
        for (i, m) in state.map.enumerated() { out.append("EV MAP \(i + 1) \(KnobMapping.token(for: m))") }
        // v1.1: the default map never assigns the expression pedal; FX clears it and says
        // so only when it was assigned.
        if state.expressionMap != nil {
            state.expressionMap = nil
            out.append("EV MAP \(PedalProtocol.expressionKnob) -")
        }
        return out
    }

    /// Events only when the state actually changes (vectors: "no event").
    @discardableResult
    public mutating func setOn(_ on: Bool, slot: Slot) -> [String] {
        guard state.slots[slot.rawValue].isOn != on else { return [] }
        state.slots[slot.rawValue].isOn = on
        return ["EV ON \(slot.rawValue) \(on ? 1 : 0)"]
    }

    @discardableResult
    public mutating func toggleSlot(_ slot: Slot) -> [String] {
        setOn(!state.slots[slot.rawValue].isOn, slot: slot)
    }

    @discardableResult
    public mutating func setBypass(_ on: Bool) -> [String] {
        guard state.bypass != on else { return [] }
        state.bypass = on
        return ["EV BYP \(on ? 1 : 0)"]
    }

    /// Left footswitch in BYPASS_TAP mode; no-op in AB mode like the real pedal.
    @discardableResult
    public mutating func toggleBypass() -> [String] {
        guard state.switchMode != .ab else { return [] }
        return setBypass(!state.bypass)
    }

    /// `EV SWMODE` first, then `EV BYP 0` if AB mode had to force bypass off.
    @discardableResult
    public mutating func setSwitchMode(_ mode: FootswitchMode) -> [String] {
        var out: [String] = []
        if state.switchMode != mode {
            state.switchMode = mode
            out.append("EV SWMODE \(mode.rawValue)")
        }
        if mode == .ab { out += setBypass(false) }
        return out
    }

    @discardableResult
    public mutating func tap(tempoMS: Int) -> [String] {
        state.tempoMS = max(0, tempoMS)
        return ["EV TAP \(state.tempoMS)"]
    }

    /// Returns an `EV KNOB` only if the value actually changed (the firmware throttles
    /// and de-duplicates the same way). Knob 5 = the expression pedal, only while plugged.
    @discardableResult
    public mutating func turnKnob(_ knob: Int, to value: Int) -> [String] {
        let clamped = min(max(value, 0), 1000)
        if knob == PedalProtocol.expressionKnob {
            guard state.expressionPlugged, state.expression != clamped else { return [] }
            state.expression = clamped
            return ["EV KNOB \(knob) \(clamped)"]
        }
        guard knob >= 1, knob <= state.knobs.count else { return [] }
        guard state.knobs[knob - 1] != clamped else { return [] }
        state.knobs[knob - 1] = clamped
        return ["EV KNOB \(knob) \(clamped)"]
    }

    /// v1.1: plug an expression pedal in (at `value`) or pull it out. `EV EXP` on change;
    /// unplugged, the mapped parameter keeps its last value and KNOBS? reports 0.
    @discardableResult
    public mutating func plugExpression(_ plugged: Bool, value: Int? = nil) -> [String] {
        var out: [String] = []
        if let v = value { state.expression = min(max(v, 0), 1000) }
        if state.expressionPlugged != plugged {
            state.expressionPlugged = plugged
            out.append("EV EXP \(plugged ? 1 : 0)")
        }
        return out
    }
}

/// The simulated ESP32-C3 bridge: answers `ESP?` itself, appends its version to `VER`,
/// forwards everything else, and chunks notifications to the MTU (vectors.json `bridge`).
public struct MockBridge: Sendable {
    public var esp32Version: String
    public var rssi: Int
    public var connected: Bool
    /// ATT MTU; payload per notification is `mtu - 3`.
    public var mtu: Int
    private var bleInbound = LineAssembler()

    public init(esp32Version: String = V1Effects.esp32Version, rssi: Int = -61, connected: Bool = true, mtu: Int = 23) {
        self.esp32Version = esp32Version
        self.rssi = rssi
        self.connected = connected
        self.mtu = mtu
    }

    /// Bytes from the phone. Returns lines to forward to the UART and lines to answer
    /// on BLE directly (only `ESP?`). Over-long lines are forwarded raw — the Seed3
    /// rejects them.
    public mutating func fromBLE(_ data: Data) -> (toUART: [String], toBLE: [String]) {
        var toUART: [String] = []
        var toBLE: [String] = []
        for line in bleInbound.feed(data) {
            if line.trimmingCharacters(in: .whitespaces) == "ESP?" {
                toBLE.append("ESP \(esp32Version) \(rssi)")
            } else {
                toUART.append(line)
            }
        }
        return (toUART, toBLE)
    }

    /// A line from the Seed3 (no terminator) → lines to notify on BLE.
    public func fromUART(_ line: String) -> [String] {
        guard connected else { return [] }
        if line.hasPrefix("VER "), !(" " + line + " ").contains(" esp32 ") {
            return ["\(line) esp32 \(esp32Version)"]
        }
        return [line]
    }

    /// Split notification text into MTU-3 byte packets.
    public func packets(for text: String) -> [Data] {
        let bytes = Data(text.utf8)
        let n = max(1, mtu - 3)
        var out: [Data] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + n, bytes.count)
            out.append(bytes.subdata(in: offset..<end))
            offset = end
        }
        return out
    }
}
