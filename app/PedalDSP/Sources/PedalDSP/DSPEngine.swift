import CPedalDSP
import Foundation

/// Errors from the firmware's host DSP library (`btp_dsp.h` return codes).
public enum DSPError: Error, Equatable, LocalizedError, Sendable {
    /// Slot / knob / id / parameter out of range.
    case argument
    /// A previous load on that slot has not been picked up by the audio thread yet.
    case busy
    /// The graph failed the pedal's validation; the text is what the pedal would send
    /// after `ERR ` (e.g. `GRAPH UNKNOWN_NODE warp`).
    case graph(String)
    case engineUnavailable

    public var errorDescription: String? {
        switch self {
        case .argument: return "The DSP engine rejected an argument (slot, knob, id or parameter out of range)."
        case .busy: return "The DSP engine is still switching effects — try again in a moment."
        case .graph(let text): return "The DSP engine rejected the graph: \(text)."
        case .engineUnavailable: return "The DSP engine could not be created."
        }
    }

    static func from(code: Int32, err: String? = nil) -> DSPError {
        switch code {
        case BTP_ERR_BUSY: return .busy
        case BTP_ERR_GRAPH: return .graph(err ?? "GRAPH")
        default: return .argument
        }
    }
}

/// Safe Swift face of `btp_engine`: the pedal's own graph engine (same code as the Seed3
/// firmware) running on this device.
///
/// Threading, as the C header prescribes: `process` is real-time safe and may run on the
/// audio thread concurrently with the *control* calls (loads, knobs, maps, queries), but
/// control calls must not run concurrently with each other — `AuditionEngine` issues them
/// from the main actor only. Loads while audio runs are additionally guarded by
/// `CAuditionSupport` (see `aud_set_loading`).
public final class DSPEngine: @unchecked Sendable {

    public static let slotCount = Int(BTP_NUM_SLOTS)
    /// Pots (4). The expression pedal is knob index `knobCount` (protocol knob 5, v1.1).
    public static let knobCount = Int(BTP_NUM_KNOBS)
    public static let expressionKnobIndex = Int(BTP_NUM_KNOBS)
    /// Built-in effect ids as the firmware numbers them (`FXLIST`), asked from the
    /// library itself (0 = None … 9 = Boost since v1.1) so nothing here hard-codes a count.
    public static let builtinIDs: ClosedRange<Int> = {
        var last = -1
        for id in 0..<64 where DSPEngine.builtinName(id) != nil { last = id }
        return 0...max(last, 0)
    }()

    public let sampleRate: Double
    public let maxBlock: Int
    let handle: OpaquePointer

    /// `nil` when the library refuses the sample rate (8–192 kHz) or cannot allocate.
    public init?(sampleRate: Double = 48_000, maxBlock: Int = 4096) {
        guard let h = btp_engine_create(Float(sampleRate), Int32(maxBlock)) else { return nil }
        self.handle = h
        self.sampleRate = sampleRate
        self.maxBlock = maxBlock
    }

    deinit {
        btp_engine_destroy(handle)
    }

    // MARK: Library facts

    public static var version: String { String(cString: btp_dsp_version()) }
    public static var budget: Int { Int(btp_dsp_budget()) }

    public static func builtinName(_ id: Int) -> String? {
        readString(32) { btp_dsp_builtin_name(Int32(id), $0, $1) }
    }

    /// The firmware's built-ins, `(id, name)`, ids 0…5.
    public static var builtins: [(id: Int, name: String)] {
        builtinIDs.compactMap { id in builtinName(id).map { (id, $0) } }
    }

    /// Validate a graph without loading it. Returns the pedal's cost and budget.
    public static func graphCost(_ json: Data) throws -> (cost: Int, budget: Int) {
        var cost: Int32 = 0
        var budget: Int32 = 0
        var errText = ""
        let rc = json.withUnsafeBytes { raw -> Int32 in
            let base = raw.bindMemory(to: CChar.self).baseAddress
            return withErrorBuffer { err, len in
                let rc = btp_engine_graph_cost(base, raw.count, &cost, &budget, err, len)
                errText = String(cString: err)
                return rc
            }
        }
        guard rc == BTP_OK else { throw DSPError.from(code: rc, err: errText) }
        return (Int(cost), Int(budget))
    }

    // MARK: Loading

    public func loadBuiltin(_ id: Int, slot: Int = 0) throws {
        let rc = btp_engine_load_builtin(handle, Int32(slot), Int32(id))
        guard rc == BTP_OK else { throw DSPError.from(code: rc) }
    }

    /// Load an EFFECT_GRAPH.md graph (compact JSON ≤ 4096 bytes) into a slot.
    public func loadGraph(_ json: Data, slot: Int = 0) throws {
        var errText = ""
        let rc = json.withUnsafeBytes { raw -> Int32 in
            let base = raw.bindMemory(to: CChar.self).baseAddress
            return Self.withErrorBuffer { err, len in
                let rc = btp_engine_load_graph(handle, Int32(slot), base, raw.count, err, len)
                errText = String(cString: err)
                return rc
            }
        }
        guard rc == BTP_OK else { throw DSPError.from(code: rc, err: errText) }
    }

    /// Empty a slot (`FX <slot> 0`).
    public func unload(slot: Int = 0) throws {
        try loadBuiltin(0, slot: slot)
    }

    // MARK: Control (pedal semantics)

    public func setOn(_ on: Bool, slot: Int) {
        btp_engine_set_on(handle, Int32(slot), on ? 1 : 0)
    }

    public func setBypass(_ bypassed: Bool) {
        btp_engine_set_bypass(handle, bypassed ? 1 : 0)
    }

    /// `knob` 0-based (4 = expression pedal), `value` 0…1000 — applied at once to the
    /// mapped parameter. Setting the expression knob counts as "plugged in".
    public func setKnob(_ knob: Int, value: Int) {
        btp_engine_set_knob(handle, Int32(knob), Int32(min(max(value, 0), 1000)))
    }

    /// v1.1: the expression jack as the hardware would see it. Unplugged, the expression
    /// knob is never applied to its parameter.
    public func setExpressionPlugged(_ plugged: Bool) {
        btp_engine_set_expression_plugged(handle, plugged ? 1 : 0)
    }

    /// Map a knob to a slot's parameter; `slot == nil` unassigns.
    public func setMap(knob: Int, slot: Int?, param: Int) throws {
        let rc = btp_engine_set_map(handle, Int32(knob), Int32(slot ?? -1), Int32(param))
        guard rc == BTP_OK else { throw DSPError.from(code: rc) }
    }

    /// Tap tempo 100…2000 ms (clamped by the library; 0 = no change).
    public func setTempo(ms: Int) {
        btp_engine_set_tempo_ms(handle, Int32(ms))
    }

    // MARK: Queries

    public func paramCount(slot: Int) -> Int {
        Int(btp_engine_param_count(handle, Int32(slot)))
    }

    public func paramName(slot: Int, index: Int) -> String? {
        Self.readString(32) { btp_engine_param_name(handle, Int32(slot), Int32(index), $0, $1) }
    }

    public func paramUnit(slot: Int, index: Int) -> String? {
        Self.readString(16) { btp_engine_param_unit(handle, Int32(slot), Int32(index), $0, $1) }
    }

    /// Normalised 0…1 (the knob domain), `nil` when the parameter does not exist.
    public func paramValue(slot: Int, index: Int) -> Float? {
        let v = btp_engine_param_value(handle, Int32(slot), Int32(index))
        return v < 0 ? nil : v
    }

    /// As the pedal's OLED shows it: "350ms", "2.4kHz", "Tri".
    public func paramDisplay(slot: Int, index: Int) -> String? {
        Self.readString(32) { btp_engine_param_display(handle, Int32(slot), Int32(index), $0, $1) }
    }

    public func slotName(slot: Int) -> String {
        Self.readString(32) { btp_engine_slot_name(handle, Int32(slot), $0, $1) } ?? "None"
    }

    /// Current map of a knob (0-based): `nil` when unassigned.
    public func map(knob: Int) -> (slot: Int, param: Int)? {
        var s: Int32 = -1
        var p: Int32 = -1
        guard btp_engine_get_map(handle, Int32(knob), &s, &p) == BTP_OK, s >= 0 else { return nil }
        return (Int(s), Int(p))
    }

    /// What each pot drives right now, as `"Rate"`-style names (unassigned → nil).
    public var knobParamNames: [String?] {
        (0..<Self.knobCount).map { k in map(knob: k).flatMap { paramName(slot: $0.slot, index: $0.param) } }
    }

    /// Name of the parameter the expression pedal drives, if mapped.
    public var expressionParamName: String? {
        map(knob: Self.expressionKnobIndex).flatMap { paramName(slot: $0.slot, index: $0.param) }
    }

    // MARK: Audio

    /// Real-time safe. `input` and `output` must not alias; any frame count is accepted.
    public func process(_ input: UnsafeBufferPointer<Float>, into output: UnsafeMutableBufferPointer<Float>) {
        let n = min(input.count, output.count)
        guard n > 0, let i = input.baseAddress, let o = output.baseAddress else { return }
        var done = 0
        while done < n {
            let chunk = min(maxBlock, n - done)
            btp_engine_process(handle, i + done, o + done, Int32(chunk))
            done += chunk
        }
    }

    /// Offline convenience (tests, previews): run a whole signal through in blocks.
    public func render(_ input: [Float], blockSize: Int = 480) -> [Float] {
        var out = [Float](repeating: 0, count: input.count)
        input.withUnsafeBufferPointer { i in
            out.withUnsafeMutableBufferPointer { o in
                var done = 0
                while done < input.count {
                    let chunk = min(blockSize, input.count - done)
                    btp_engine_process(handle, i.baseAddress! + done, o.baseAddress! + done, Int32(chunk))
                    done += chunk
                }
            }
        }
        return out
    }

    // MARK: Helpers

    /// Runs a `(char* out, size_t len) -> int length-or-minus-one` C call into a String.
    static func readString(_ capacity: Int, _ call: (UnsafeMutablePointer<CChar>, Int) -> Int32) -> String? {
        var buf = [CChar](repeating: 0, count: capacity)
        return buf.withUnsafeMutableBufferPointer { p -> String? in
            let n = call(p.baseAddress!, p.count)
            return n >= 0 ? String(cString: p.baseAddress!) : nil
        }
    }

    /// A zeroed 96-byte `err` buffer for the library's `char* err, size_t err_len` pairs.
    static func withErrorBuffer(_ body: (UnsafeMutablePointer<CChar>, Int) -> Int32) -> Int32 {
        var buf = [CChar](repeating: 0, count: 96)
        return buf.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
    }
}
