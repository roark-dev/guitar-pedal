import CAuditionSupport
import CPedalDSP
import Foundation
import Observation

// MARK: - Vocabulary

/// What to hear: a built-in effect by firmware id, or a custom graph (compact JSON).
public struct AuditionTarget: Equatable, Sendable, Hashable {
    public enum Kind: Equatable, Sendable, Hashable {
        case builtin(id: Int)
        case graph(json: Data)
    }
    public let kind: Kind
    public let title: String

    public static func builtin(_ id: Int, name: String) -> AuditionTarget {
        AuditionTarget(kind: .builtin(id: id), title: name)
    }

    public static func graph(json: Data, title: String) -> AuditionTarget {
        AuditionTarget(kind: .graph(json: json), title: title)
    }

    public var isGraph: Bool {
        if case .graph = kind { return true }
        return false
    }
}

public enum AuditionInput: String, CaseIterable, Sendable, Codable {
    /// The bundled dry guitar clip, looped.
    case clip
    /// The default input device (guitar interface, microphone).
    case live

    public var title: String { self == .clip ? "Demo clip" : "Live input" }
}

public enum AuditionPermission: Equatable, Sendable {
    case unknown, granted, denied
}

public enum AuditionState: Equatable, Sendable {
    case idle
    /// Permission / audio hardware being set up.
    case starting
    case playing
    case failed(String)

    public var isPlaying: Bool { self == .playing }
    public var isBusy: Bool { self == .starting }
}

/// Cost as the pedal's own parser computes it (`btp_engine_graph_cost`).
public struct AuditionCost: Equatable, Sendable {
    public let cost: Int
    public let budget: Int
    public var fits: Bool { cost <= budget }
    public init(cost: Int, budget: Int) {
        self.cost = cost
        self.budget = budget
    }
}

/// One on-screen audition knob.
public struct AuditionKnob: Equatable, Sendable, Identifiable {
    public let index: Int                // 0-based
    public var value: Int                // 0…1000
    public var label: String             // "Rate" / "—"
    public var display: String           // "0.8Hz" / ""
    public var unit: String
    public var isAssigned: Bool
    public var id: Int { index }
    public var number: Int { index + 1 }
}

// MARK: - Seams for tests

public protocol AuditionClock: Sendable {
    var now: TimeInterval { get }
}

public struct SystemClock: AuditionClock {
    public init() {}
    public var now: TimeInterval { Date().timeIntervalSinceReferenceDate }
}

/// A `aud_state*` that can cross into audio callbacks (the C side is thread-safe by
/// construction; Swift just carries the pointer).
public struct AuditionRenderer: @unchecked Sendable {
    public let state: OpaquePointer
    /// Rate the DSP engine behind `state` runs at; the backend renders at this rate and
    /// lets the hardware mixer convert if the device runs at another one.
    public let sampleRate: Double
    public init(state: OpaquePointer, sampleRate: Double) {
        self.state = state
        self.sampleRate = sampleRate
    }
}

/// The audio hardware side (AVAudioEngine in the app, a fake in tests). The backend owns
/// the hardware; it only ever calls `aud_render*` / `aud_push_input_*` on the renderer.
@MainActor
public protocol AuditionAudioBackend: AnyObject {
    /// Output hardware sample rate (used to create the DSP engine).
    var outputSampleRate: Double { get }
    var isRunning: Bool { get }
    /// Ask the OS for input permission; true when granted.
    func requestInputPermission() async -> Bool
    /// Start pulling `renderer`. `wantsInput` also opens the input device.
    func start(renderer: AuditionRenderer, wantsInput: Bool) throws
    func stop()
    /// Route / sample-rate changes; the engine restarts itself.
    var onConfigurationChange: (@MainActor () -> Void)? { get set }
}

// MARK: - Engine

/// Plays effects through the pedal's own DSP on this device. One instance per app.
///
/// State machine: idle → starting → playing → idle, or → failed(reason). Everything here
/// runs on the main actor; the audio callbacks live in C (`CAuditionSupport`). The knobs
/// shown by the UI drive only this local engine — the app never sets values on the pedal.
@MainActor
@Observable
public final class AuditionEngine {

    public static let knobCount = DSPEngine.knobCount
    /// Audition slot inside the local engine (slot B stays empty).
    public static let slot = 0
    /// The pedal fades 5 ms (240 frames at 48 kHz) around a swap; we wait for that plus
    /// two render blocks before the next load so the handover guard never has to wait.
    static let fadeFrames: Int64 = 240

    public private(set) var state: AuditionState = .idle
    public private(set) var target: AuditionTarget?
    public private(set) var input: AuditionInput = .clip
    public private(set) var permission: AuditionPermission = .unknown
    public private(set) var knobs: [AuditionKnob]
    public private(set) var cost: AuditionCost?
    public private(set) var bypassed = false
    public private(set) var inputPeak: Float = 0
    public private(set) var outputPeak: Float = 0
    public private(set) var clipPosition: TimeInterval = 0
    public private(set) var clipDuration: TimeInterval = 0
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var underruns = 0
    /// Last problem worth a toast (permission denied, load refused…). Cleared on play.
    public private(set) var notice: String?
    public private(set) var engineSampleRate: Double = 0
    public var engineVersion: String { DSPEngine.version }
    /// Safety stop so a forgotten audition does not run for hours.
    public var maxPlaySeconds: TimeInterval = 20 * 60
    /// Updated by `tick()`; the UI polls at ~20 Hz while playing.
    public private(set) var lastTick: TimeInterval = 0

    @ObservationIgnored private let backend: any AuditionAudioBackend
    @ObservationIgnored private let clock: any AuditionClock
    @ObservationIgnored private let clipLoader: @Sendable () throws -> WAVFile
    @ObservationIgnored private var dsp: DSPEngine?
    @ObservationIgnored private var aud: OpaquePointer?
    @ObservationIgnored private var clip: WAVFile?
    @ObservationIgnored private var knobPrimed = [Bool](repeating: false, count: DSPEngine.knobCount)
    @ObservationIgnored private var startedAt: TimeInterval = 0
    @ObservationIgnored private var lastLoadFrames: Int64 = 0
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init(backend: any AuditionAudioBackend,
                clock: any AuditionClock = SystemClock(),
                clipLoader: @escaping @Sendable () throws -> WAVFile = { try WAVFile.bundledDryClip() }) {
        self.backend = backend
        self.clock = clock
        self.clipLoader = clipLoader
        self.knobs = (0..<DSPEngine.knobCount).map {
            AuditionKnob(index: $0, value: 500, label: "—", display: "", unit: "", isAssigned: false)
        }
        backend.onConfigurationChange = { [weak self] in self?.handleConfigurationChange() }
    }

    deinit {
        if let aud { aud_destroy(aud) }
    }

    // MARK: Playing

    public func isPlaying(_ t: AuditionTarget) -> Bool {
        state == .playing && target == t
    }

    /// Play (or switch to) a target. Loads into the local engine's slot A; starts the
    /// audio hardware when needed.
    public func play(_ t: AuditionTarget) async {
        notice = nil
        generation += 1
        let gen = generation
        if state != .playing {
            state = .starting
            do {
                try ensureEngine()
                if input == .live {
                    let ok = await ensureInputPermission()
                    guard gen == generation else { return }
                    if !ok { input = .clip }
                }
                guard let aud else { throw DSPError.engineUnavailable }
                aud_set_input(aud, Int32(input == .live ? AUD_INPUT_LIVE : AUD_INPUT_CLIP))
                try backend.start(renderer: AuditionRenderer(state: aud, sampleRate: engineSampleRate), wantsInput: input == .live)
            } catch {
                state = .failed(error.localizedDescription)
                return
            }
            startedAt = clock.now
            elapsed = 0
            state = .playing
            startTicking()
        }
        await load(t)
    }

    public func stop() {
        generation += 1
        tickTask?.cancel()
        tickTask = nil
        backend.stop()
        if case .failed = state {} else { state = .idle }
        outputPeak = 0
        inputPeak = 0
    }

    public func toggle(_ t: AuditionTarget) async {
        if isPlaying(t) { stop() } else { await play(t) }
    }

    /// Change the input source. Switching to live asks for permission when needed and
    /// restarts the hardware so the input device opens.
    public func setInput(_ newInput: AuditionInput) async {
        guard newInput != input else { return }
        if newInput == .live {
            let ok = await ensureInputPermission()
            if !ok { return }
        }
        input = newInput
        guard let aud else { return }
        aud_set_input(aud, Int32(input == .live ? AUD_INPUT_LIVE : AUD_INPUT_CLIP))
        if state == .playing {
            // Opening/closing the input device needs a restart of the hardware graph.
            backend.stop()
            do {
                try backend.start(renderer: AuditionRenderer(state: aud, sampleRate: engineSampleRate), wantsInput: input == .live)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    public func setBypass(_ on: Bool) {
        bypassed = on
        dsp?.setBypass(on)
    }

    /// Move an audition knob (0-based). Local engine only.
    public func setKnob(_ index: Int, value: Int) {
        guard knobs.indices.contains(index) else { return }
        let v = min(max(value, 0), 1000)
        knobs[index].value = v
        knobPrimed[index] = true
        dsp?.setKnob(index, value: v)
        refreshKnobDisplay(index)
    }

    /// Forget the knob positions so the effect's own defaults apply again. The pedal's
    /// mapper remembers every knob it has seen (knob position = value), so this rebuilds
    /// the local engine; a running audition restarts on the same target.
    public func resetKnobs() async {
        knobPrimed = [Bool](repeating: false, count: Self.knobCount)
        let wasPlaying = state == .playing
        let t = target
        if wasPlaying { stop() }
        dropEngine()
        for k in knobs.indices {
            knobs[k].value = 500
            knobs[k].display = ""
        }
        if wasPlaying, let t { await play(t) }
    }

    // MARK: Cost (no audio needed)

    /// The pedal's own cost for a graph, or nil with the reason in `notice`.
    public static func cost(of json: Data) -> Result<AuditionCost, DSPError> {
        do {
            let c = try DSPEngine.graphCost(json)
            return .success(AuditionCost(cost: c.cost, budget: c.budget))
        } catch let e as DSPError {
            return .failure(e)
        } catch {
            return .failure(.argument)
        }
    }

    // MARK: Polling

    /// Refresh meters, position and timers. Called ~20×/s while playing (and by tests).
    public func tick() {
        lastTick = clock.now
        guard let aud, state == .playing else { return }
        inputPeak = aud_take_peak_in(aud)
        outputPeak = aud_take_peak_out(aud)
        underruns = Int(aud_ring_underruns(aud))
        if let dsp, clipDuration > 0 {
            clipPosition = Double(aud_clip_position(aud)) / dsp.sampleRate
        }
        elapsed = clock.now - startedAt
        if elapsed >= maxPlaySeconds {
            stop()
            notice = "Audition stopped after \(Int(maxPlaySeconds / 60)) min to save the battery. Press Play to continue."
        }
    }

    // MARK: Internals

    private func dropEngine() {
        if let aud { aud_destroy(aud) }
        aud = nil
        dsp = nil
    }

    private func ensureEngine() throws {
        let rate = backend.outputSampleRate > 0 ? backend.outputSampleRate : 48_000
        if let dsp, dsp.sampleRate == rate, aud != nil { return }
        dropEngine()
        guard let engine = DSPEngine(sampleRate: rate, maxBlock: 4096) else { throw DSPError.engineUnavailable }
        guard let state = aud_create(engine.handle, 4096, Int32(rate / 2)) else { throw DSPError.engineUnavailable }
        dsp = engine
        aud = state
        engineSampleRate = rate
        engine.setBypass(bypassed)
        if clip == nil { clip = try? clipLoader() }
        if let c = clip?.resampled(to: rate) {
            c.samples.withUnsafeBufferPointer { aud_set_clip(state, $0.baseAddress, Int32($0.count)) }
            clipDuration = c.duration
        }
        lastLoadFrames = 0
        // Knobs were never set on a fresh engine; keep the user's positions for the primed ones.
        for k in knobs.indices where knobPrimed[k] { engine.setKnob(k, value: knobs[k].value) }
    }

    private func ensureInputPermission() async -> Bool {
        if permission == .granted { return true }
        let ok = await backend.requestInputPermission()
        permission = ok ? .granted : .denied
        if !ok {
            notice = "Microphone access was denied, so the demo clip is used. Allow it in System Settings → Privacy & Security → Microphone to play through your interface."
        }
        return ok
    }

    /// Load into slot A with the handover guard. Retries BUSY a few times.
    private func load(_ t: AuditionTarget) async {
        guard let dsp, let aud else { return }
        let gen = generation
        await settlePreviousSwap()
        guard gen == generation else { return }
        var attempt = 0
        while true {
            aud_set_loading(aud, 1)
            let result = Result { try loadNow(t, into: dsp) }
            aud_set_loading(aud, 0)
            lastLoadFrames = aud_frames_rendered(aud)
            switch result {
            case .success:
                target = t
                cost = t.isGraph ? Self.costOrNil(t) : nil
                refreshKnobs()
                return
            case .failure(let e as DSPError) where e == .busy && attempt < 5:
                attempt += 1
                try? await Task.sleep(for: .milliseconds(10))
                guard gen == generation else { return }
            case .failure(let e):
                notice = e.localizedDescription
                return
            }
        }
    }

    private func loadNow(_ t: AuditionTarget, into dsp: DSPEngine) throws {
        switch t.kind {
        case .builtin(let id): try dsp.loadBuiltin(id, slot: Self.slot)
        case .graph(let json): try dsp.loadGraph(json, slot: Self.slot)
        }
    }

    private static func costOrNil(_ t: AuditionTarget) -> AuditionCost? {
        guard case .graph(let json) = t.kind, case .success(let c) = cost(of: json) else { return nil }
        return c
    }

    /// Wait until the audio thread has consumed the previous swap (fade + two blocks),
    /// so `btp_engine_load_*` never has to wait on the audio thread while the guard is up.
    private func settlePreviousSwap() async {
        guard let aud, state == .playing, lastLoadFrames > 0 else { return }
        let block = Int64(max(Int(aud_last_render_frames(aud)), 256))
        let need = lastLoadFrames + Self.fadeFrames + 2 * block
        // Bounded by iterations, not the clock (tests inject a frozen clock): ≤ 250 ms.
        for _ in 0..<50 {
            if aud_frames_rendered(aud) >= need || Task.isCancelled { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// After a load: names/units from the engine's (default) map; unprimed knobs show the
    /// effect's own default values, primed ones keep the user's position (pedal rule:
    /// the knob position is the value).
    private func refreshKnobs() {
        guard let dsp else { return }
        for k in knobs.indices {
            if let m = dsp.map(knob: k) {
                knobs[k].isAssigned = true
                knobs[k].label = dsp.paramName(slot: m.slot, index: m.param) ?? "?"
                knobs[k].unit = dsp.paramUnit(slot: m.slot, index: m.param) ?? ""
                if !knobPrimed[k], let v = dsp.paramValue(slot: m.slot, index: m.param) {
                    knobs[k].value = Int((v * 1000).rounded())
                }
            } else {
                knobs[k].isAssigned = false
                knobs[k].label = "—"
                knobs[k].unit = ""
            }
            refreshKnobDisplay(k)
        }
    }

    private func refreshKnobDisplay(_ k: Int) {
        guard let dsp, let m = dsp.map(knob: k) else {
            knobs[k].display = ""
            return
        }
        knobs[k].display = dsp.paramDisplay(slot: m.slot, index: m.param) ?? ""
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.state == .playing else { return }
                self.tick()
            }
        }
    }

    private func handleConfigurationChange() {
        guard state == .playing, let t = target else { return }
        // Sample rate or route changed: rebuild at the new rate and carry on.
        backend.stop()
        Task { [weak self] in
            guard let self else { return }
            self.state = .idle
            await self.play(t)
        }
    }
}
