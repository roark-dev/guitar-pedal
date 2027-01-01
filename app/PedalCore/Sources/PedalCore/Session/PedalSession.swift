import Foundation
import Observation

/// The one object the UI talks to. Owns a `Transport`, assembles lines, matches replies
/// to commands (one in flight at a time, with timeouts), keeps `PedalModel` current,
/// logs everything to the Console, runs the post-connect handshake and the reconnect
/// policy.
///
/// Everything is `@MainActor`: the protocol runs at human speed (≤ 20 events/s), so
/// confining the state machine to one actor buys simplicity and SwiftUI observation
/// for free, and costs nothing measurable.
@MainActor
@Observable
public final class PedalSession {

    // MARK: Observable state

    public let transport: any Transport
    public private(set) var connection: ConnectionState = .disconnected(reason: nil)
    public private(set) var model = PedalModel()
    public private(set) var console = ConsoleLog()
    public private(set) var handshake: HandshakeStatus = .idle
    /// Radio RSSI from the transport (CoreBluetooth `readRSSI`), dBm.
    public private(set) var linkRSSI: Int?
    /// Most recent error for the toast; `errorSerial` changes even if the same error
    /// repeats, so the UI can re-show it.
    public private(set) var lastError: SessionError?
    public private(set) var errorSerial = 0
    /// Command currently awaiting a reply (UI shows a subtle spinner).
    public private(set) var busyCommand: Command?
    /// True while params/map/knobs are being re-read after an effect change.
    public private(set) var isRefreshing = false

    public var reconnectPolicy: ReconnectPolicy
    public private(set) var reconnectAttempt = 0
    public private(set) var reconnectScheduledAt: Date?

    /// The user's saved knob maps per `(fxA, fxB)` pair (the app is the only map editor;
    /// the firmware re-applies its default map after every `FX`, so the session re-sends
    /// the saved one once the `EV MAP` burst has settled). Persisted by the app.
    public var knobMapPresets: [String: [KnobMapping?]] = [:] {
        didSet { onKnobMapPresetsChanged?(knobMapPresets) }
    }
    /// Called whenever a preset is saved or forgotten so the app can persist the table
    /// (the session itself owns no files).
    @ObservationIgnored public var onKnobMapPresetsChanged: (([String: [KnobMapping?]]) -> Void)?

    // MARK: Internals (not observed)

    @ObservationIgnored private let options: SessionOptions
    @ObservationIgnored private var assembler = LineAssembler()
    @ObservationIgnored private var inboundTask: Task<Void, Never>?
    @ObservationIgnored private var pending: Pending?
    @ObservationIgnored private var gateBusy = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var quietUntil: Date?
    /// True between `connect()` and `disconnect()`; drives auto-reconnect.
    @ObservationIgnored private var userWantsConnection = false
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var handshakeTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshStartedAt: Date?
    @ObservationIgnored private var espPollTask: Task<Void, Never>?

    /// One command awaiting its reply.
    @MainActor
    private final class Pending {
        let command: Command
        var collector: ReplyCollector
        let continuation: CheckedContinuation<Reply, Error>
        var timeoutTask: Task<Void, Never>?

        init(command: Command, continuation: CheckedContinuation<Reply, Error>) {
            self.command = command
            self.collector = ReplyCollector(command: command)
            self.continuation = continuation
        }
    }

    // MARK: Lifecycle

    public init(transport: any Transport,
                options: SessionOptions = SessionOptions(),
                reconnectPolicy: ReconnectPolicy = .default) {
        self.transport = transport
        self.options = options
        self.reconnectPolicy = reconnectPolicy
        self.console.tag = transport.consoleTag
        // The single consumer of the transport's event stream.
        inboundTask = Task { [weak self] in
            for await event in transport.events {
                guard let self else { return }
                self.handle(event)
            }
        }
    }

    /// Stops listening to the transport. Only needed if a session is thrown away while
    /// the app keeps running (tests, switching simulator ↔ Bluetooth).
    public func shutdown() {
        userWantsConnection = false
        reconnectTask?.cancel()
        handshakeTask?.cancel()
        refreshTask?.cancel()
        espPollTask?.cancel()
        failPending(pending, with: .cancelled)
        inboundTask?.cancel()
        inboundTask = nil
        Task { await transport.disconnect() }
    }

    public var isConnected: Bool { connection.isConnected }

    // MARK: Connect / disconnect

    public func connect() {
        userWantsConnection = true
        reconnectTask?.cancel()
        reconnectAttempt = 0
        reconnectScheduledAt = nil
        Task { await transport.connect() }
    }

    public func disconnect() {
        userWantsConnection = false
        reconnectTask?.cancel()
        reconnectAttempt = 0
        reconnectScheduledAt = nil
        Task { await transport.disconnect() }
    }

    // MARK: Sending

    /// Send one command and wait for its complete reply. Commands are serialised: a
    /// second caller waits until the first reply (or timeout) is in. Throws
    /// `SessionError.pedalError` for an `ERR` reply.
    @discardableResult
    public func send(_ command: Command) async throws -> Reply {
        if case .none = command.expectation {
            throw SessionError.command(.invalidArgument("raw lines go through sendRaw"))
        }
        await acquireGate()
        defer { releaseGate() }

        guard connection.isConnected else { throw SessionError.notConnected }
        let bytes: Data
        do {
            bytes = try command.encoded()
        } catch let e as CommandError {
            throw SessionError.command(e)
        }

        // Quiet period after a timeout: a late reply to the *previous* command must not
        // be mistaken for this one's.
        if let until = quietUntil {
            let wait = until.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            quietUntil = nil
        }

        busyCommand = command
        defer { busyCommand = nil }
        console.append(.tx, command.line)
        let timeout = command.defaultTimeout * options.timeoutScale

        do {
            let reply: Reply = try await withCheckedThrowingContinuation { continuation in
                let p = Pending(command: command, continuation: continuation)
                // Register before the bytes leave so a fast reply cannot race us.
                self.pending = p
                p.timeoutTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(timeout))
                    guard !Task.isCancelled else { return }
                    self?.failPending(p, with: .timeout(command))
                }
                Task { [weak self] in
                    do {
                        try await self?.transport.send(bytes)
                    } catch {
                        self?.failPending(p, with: .transport(error.localizedDescription))
                    }
                }
            }
            if case .error(let code, let text) = reply {
                throw SessionError.pedalError(code: code, text: text)
            }
            return reply
        } catch let e as SessionError {
            if case .timeout = e {
                quietUntil = Date().addingTimeInterval(options.quietAfterTimeout)
            }
            throw e
        }
    }

    /// Console send box. Known commands go through `send` so their replies are matched
    /// and applied; anything else is transmitted verbatim.
    public func sendRaw(_ text: String) async {
        let command = Command(parsing: text)
        if case .raw(let line) = command {
            await acquireGate()
            defer { releaseGate() }
            guard connection.isConnected else {
                report(SessionError.notConnected)
                return
            }
            do {
                let bytes = try Command.raw(line).encoded()
                console.append(.tx, line)
                try await transport.send(bytes)
            } catch {
                report(error)
            }
        } else {
            do {
                try await send(command)
            } catch {
                report(error)
            }
        }
    }

    // MARK: High-level actions used by the screens

    /// Load an effect into a slot (0 = None). The pedal answers `OK FX` and then `EV FX`
    /// + `EV MAP`s; either way we re-read params, map and knobs.
    public func loadEffect(id: Int, into slot: Slot) async {
        do {
            try await send(.loadEffect(slot: slot, id: id))
            scheduleRefresh()
        } catch {
            report(error)
        }
    }

    public func setSlot(_ slot: Slot, on: Bool) async {
        do { try await send(.setOn(slot: slot, on: on)) } catch { report(error) }
    }

    public func setBypass(_ on: Bool) async {
        do { try await send(.setBypass(on)) } catch { report(error) }
    }

    public func setSwitchMode(_ mode: FootswitchMode) async {
        do { try await send(.setSwitchMode(mode)) } catch { report(error) }
    }

    /// Tap tempo from the app (`TEMPO`). Clamped to the protocol's range by the caller.
    public func setTempo(ms: Int) async {
        do { try await send(.setTempo(ms: ms)) } catch { report(error) }
    }

    public func mapKnob(_ knob: Int, to slot: Slot, param: Int) async {
        do { try await send(.map(knob: knob, slot: slot, param: param)) } catch { report(error) }
    }

    public func unmapKnob(_ knob: Int) async {
        do { try await send(.unmap(knob: knob)) } catch { report(error) }
    }

    /// The protocol has no "reset map" command; re-loading the slots' effects is the
    /// documented way to get the firmware's default map back (PROTOCOL.md `FX`). This
    /// restarts the effects, which may be audible.
    public func resetMapToDefault() async {
        for slot in Slot.allCases {
            let id = model.slot(slot).effectID
            do { try await send(.loadEffect(slot: slot, id: id)) } catch { report(error) }
        }
        scheduleRefresh()
    }

    // MARK: Knob map presets

    /// Presets as stored in `AppSettings.knobMapPresets` (one `slot:param` / `-` token per knob).
    public static func presetTokens(_ presets: [String: [KnobMapping?]]) -> [String: [String]] {
        presets.mapValues { $0.map { KnobMapping.token(for: $0) } }
    }

    /// Inverse of `presetTokens`; malformed tokens become "unassigned" rather than failing.
    public static func presets(fromTokens tokens: [String: [String]]) -> [String: [KnobMapping?]] {
        tokens.mapValues { $0.map { KnobMapping.parse(Substring($0)) ?? nil } }
    }

    public var currentPresetKey: String {
        AppSettings.presetKey(fxA: model.slot(.a).effectID, fxB: model.slot(.b).effectID)
    }

    /// The saved map for the effects currently loaded, if any.
    public var currentPreset: [KnobMapping?]? { knobMapPresets[currentPresetKey] }

    /// The pedal's current map in preset layout: the pots, then the expression pedal
    /// (v1.1) as a fifth entry.
    private var currentMapAsPreset: [KnobMapping?] {
        model.knobMap + [model.expressionMap]
    }

    /// Preset entry for a knob number (pots 1…n, then the expression pedal), or nil when
    /// the preset predates the expression pedal and says nothing about it.
    private func presetEntry(_ preset: [KnobMapping?], forKnob knob: Int) -> KnobMapping?? {
        if knob == PedalProtocol.expressionKnob {
            return preset.count > model.knobCount ? .some(preset[model.knobCount]) : nil
        }
        return knob - 1 < preset.count ? .some(preset[knob - 1]) : nil
    }

    /// True when the pedal's map differs from the saved preset (or no preset exists).
    public var currentMapIsSaved: Bool {
        guard let preset = currentPreset else { return false }
        let knobs = Array(1...model.knobCount) + [PedalProtocol.expressionKnob]
        for knob in knobs {
            guard let wanted = presetEntry(preset, forKnob: knob) else {
                // Old four-token preset: the expression pedal is not part of it.
                if knob == PedalProtocol.expressionKnob { continue }
                return false
            }
            if KnobMapping.token(for: wanted) != KnobMapping.token(for: model.mapping(forKnob: knob)) { return false }
        }
        return true
    }

    /// Remember the pedal's current map (pots + expression pedal) for this pair of effects.
    public func saveCurrentMapAsPreset() {
        knobMapPresets[currentPresetKey] = currentMapAsPreset
    }

    public func forgetCurrentPreset() {
        knobMapPresets[currentPresetKey] = nil
    }

    /// Send the saved map for the current pair, knob by knob, where it differs from
    /// what the pedal reports — the expression pedal included, since `FX` clears it too.
    /// Called after every effect change and from the UI.
    public func applyCurrentPreset() async {
        guard let preset = currentPreset else { return }
        let knobs = Array(1...model.knobCount) + [PedalProtocol.expressionKnob]
        for knob in knobs {
            guard let wanted = presetEntry(preset, forKnob: knob) else { continue }
            if KnobMapping.token(for: wanted) == KnobMapping.token(for: model.mapping(forKnob: knob)) { continue }
            if Task.isCancelled { return }
            if let m = wanted {
                // A preset may point at a param the new effect does not have; the pedal
                // answers NOPARAM and we move on rather than aborting the whole map.
                _ = await run(.map(knob: knob, slot: m.slot, param: m.paramIndex))
            } else {
                _ = await run(.unmap(knob: knob))
            }
        }
    }

    /// Re-read the live state (pull-to-refresh on Home).
    public func refresh() async {
        for command in [Command.currentEffects, .state, .knobs, .expression] {
            _ = await run(command)
        }
        await loadMissingParams()
    }

    /// `PRIMS` from the pedal; the bundled copy of primitives.json when the pedal cannot answer
    /// (simulator-less previews, old firmware).
    public func loadPrimitives() async -> PrimitiveCatalogue {
        if let cached = model.primitives { return cached }
        if isConnected, await run(.primitives), let fetched = model.primitives { return fetched }
        return .bundled
    }

    /// Run the handshake again, e.g. after powering the Seed3 while the bridge was
    /// already connected.
    public func retryHandshake() {
        guard connection.isConnected else { return }
        startHandshake()
    }

    public func clearConsole() {
        console.clear()
    }

    public func clearError() {
        lastError = nil
    }

    // MARK: Inbound

    private func handle(_ event: TransportEvent) {
        switch event {
        case .state(let s):
            handleState(s)
        case .data(let data):
            for line in assembler.feed(data) {
                handle(line: line)
            }
        case .rssi(let rssi):
            linkRSSI = rssi
        case .diagnostic(let text):
            console.append(.note, text)
        }
    }

    private func handleState(_ s: ConnectionState) {
        let previous = connection
        connection = s
        console.append(.note, s.label)
        switch s {
        case .connected:
            reconnectAttempt = 0
            reconnectScheduledAt = nil
            assembler.reset()
            model.hasSnapshot = false
            startHandshake()
        case .connecting:
            break
        case .disconnected(let reason):
            failPending(pending, with: .notConnected)
            handshakeTask?.cancel()
            refreshTask?.cancel()
            espPollTask?.cancel()
            refreshStartedAt = nil
            isRefreshing = false
            busyCommand = nil
            linkRSSI = nil
            if case .incompatible = handshake {
                // Keep the status visible so the UI can explain why we let go.
            } else {
                handshake = .idle
            }
            model.hasSnapshot = false
            let lostUnexpectedly = reason != nil || previous.isConnected || previous.isConnecting
            if userWantsConnection, lostUnexpectedly {
                if let reason { report(SessionError.transport(reason)) }
                scheduleReconnect()
            }
        }
    }

    private func handle(line: String) {
        console.append(.rx, line)
        switch LineParser.parse(line) {
        case .event(let event):
            model.apply(event)
            react(to: event)
        case .reply(let replyLine):
            if let p = pending {
                switch p.collector.accept(replyLine) {
                case .needMore:
                    break
                case .complete(let reply):
                    completePending(p, with: reply)
                case .unexpected:
                    console.append(.note, "unexpected \(replyLine.keyword) while waiting for \(p.command.line)")
                    model.apply(unsolicited: replyLine)
                }
            } else {
                model.apply(unsolicited: replyLine)
            }
        case .malformed(_, let reason):
            console.append(.note, "malformed line: \(reason)")
        }
    }

    private func react(to event: Event) {
        switch event {
        case .effectChanged:
            scheduleRefresh()
        case .slotOn, .bypass, .switchModeChanged, .mapChanged, .tap, .knob, .link, .unknown:
            break
        }
    }

    // MARK: Pending bookkeeping

    private func completePending(_ p: Pending, with reply: Reply) {
        guard pending === p else { return }
        pending = nil
        p.timeoutTask?.cancel()
        model.apply(reply, for: p.command)
        p.continuation.resume(returning: reply)
    }

    private func failPending(_ p: Pending?, with error: SessionError) {
        guard let p, pending === p else { return }
        pending = nil
        p.timeoutTask?.cancel()
        console.append(.note, error.localizedDescription)
        p.continuation.resume(throwing: error)
    }

    // MARK: Serial gate (one command in flight)

    private func acquireGate() async {
        if !gateBusy {
            gateBusy = true
            return
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            waiters.append(c)
        }
    }

    private func releaseGate() {
        if waiters.isEmpty {
            gateBusy = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    // MARK: Handshake

    private func startHandshake() {
        handshakeTask?.cancel()
        handshakeTask = Task { [weak self] in
            guard let self else { return }
            await self.runHandshake()
        }
    }

    private func runHandshake() async {
        var failed: [String] = []

        // 1. PING, with retries: the first packets after connect can be lost while the
        //    peripheral is still enabling notifications.
        handshake = .running(step: "PING")
        var pinged = false
        for attempt in 1...max(1, options.pingAttempts) {
            if Task.isCancelled { return }
            if await run(.ping) {
                pinged = true
                break
            }
            console.append(.note, "PING attempt \(attempt) failed")
        }

        // 2. The bridge answers ESP? by itself, so it works even without a Seed3.
        //    A direct link (virtual pedal) has no bridge: skip it.
        if options.expectsBridge {
            handshake = .running(step: "ESP?")
            _ = await run(.esp)
        }

        if !pinged {
            // Nothing behind the bridge. Do not burn 15 s of timeouts on the rest.
            failed.append("PING")
            handshake = .degraded(failedSteps: failed)
            startESPPolling()
            return
        }

        // 3. VER? and the pairing check.
        handshake = .running(step: "VER?")
        if await run(.version) {
            if options.enforceVersionCheck, model.isProtocolCompatible == false {
                let found = model.seed3Version?.raw ?? "?"
                handshake = .incompatible(found)
                report(SessionError.incompatibleFirmware(found: found, needsMajor: PedalProtocol.supportedMajor))
                userWantsConnection = false
                await transport.disconnect()
                return
            }
        } else {
            failed.append("VER?")
        }

        // 4. Catalogue and live state. STATE? carries slots, bypass, mode, tempo and map.
        let steps: [(String, Command)] = [
            ("FXLIST", .effectList), ("STATE?", .state), ("KNOBS?", .knobs),
        ]
        for (name, command) in steps {
            if Task.isCancelled { return }
            handshake = .running(step: name)
            let ok = await run(command)
            if !ok { failed.append(name) }
        }
        // v1.1: the expression pedal. A v1 firmware answers ERR BADCMD — not a failure.
        handshake = .running(step: "EXP?")
        _ = await run(.expression)
        handshake = .running(step: "PARAMS")
        let paramsOK = await loadMissingParams()
        if !paramsOK { failed.append("PARAMS") }

        handshake = failed.isEmpty ? .complete : .degraded(failedSteps: failed)
        startESPPolling()
    }

    /// Send and swallow the error (logged to the Console). Returns success.
    @discardableResult
    private func run(_ command: Command) async -> Bool {
        do {
            try await send(command)
            return true
        } catch {
            return false
        }
    }

    /// `PARAMS` for every effect sitting in a slot whose parameter list we do not have.
    @discardableResult
    private func loadMissingParams() async -> Bool {
        var ok = true
        for slot in Slot.allCases {
            let id = model.slot(slot).effectID
            guard id != PedalProtocol.noEffectID, model.paramsByEffect[id] == nil else { continue }
            if Task.isCancelled { return ok }
            let fetched = await run(.params(effectID: id))
            if !fetched { ok = false }
        }
        return ok
    }

    // MARK: Refresh after an effect change

    /// Coalesces the refresh triggered by our own `FX` with the one triggered by the
    /// pedal's `EV FX` a few milliseconds later.
    private func scheduleRefresh() {
        if let started = refreshStartedAt, Date().timeIntervalSince(started) < 0.5 {
            return
        }
        refreshTask?.cancel()
        refreshStartedAt = Date()
        isRefreshing = true
        refreshTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshAfterEffectChange()
            if !Task.isCancelled {
                self.refreshStartedAt = nil
                self.isRefreshing = false
            }
        }
    }

    private func refreshAfterEffectChange() async {
        await loadMissingParams()
        if Task.isCancelled { return }
        _ = await run(.mapQuery)
        if Task.isCancelled { return }
        if model.expressionPlugged || model.expressionMap != nil {
            _ = await run(.expression)   // v1.1: FX cleared knob 5's map; re-read it
            if Task.isCancelled { return }
        }
        await applyCurrentPreset()
        if Task.isCancelled { return }
        _ = await run(.knobs)
    }

    // MARK: ESP? polling (bridge RSSI)

    private func startESPPolling() {
        espPollTask?.cancel()
        guard options.espPollInterval > 0, options.expectsBridge else { return }
        espPollTask = Task { [weak self, interval = options.espPollInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }
                guard let self else { return }
                guard self.connection.isConnected, self.pending == nil else { continue }
                _ = await self.run(.esp)
            }
        }
    }

    // MARK: Reconnect

    private func scheduleReconnect() {
        let next = reconnectAttempt + 1
        guard reconnectPolicy.allows(attempt: next) else {
            if reconnectPolicy.enabled {
                report(SessionError.transport("Gave up after \(reconnectAttempt) reconnect attempts"))
            }
            userWantsConnection = false
            reconnectScheduledAt = nil
            return
        }
        reconnectAttempt = next
        let delay = reconnectPolicy.delay(forAttempt: next)
        reconnectScheduledAt = Date().addingTimeInterval(delay)
        console.append(.note, "reconnect attempt \(next) in \(Int(delay.rounded())) s")
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            guard self.userWantsConnection, case .disconnected = self.connection else { return }
            self.reconnectScheduledAt = nil
            await self.transport.connect()
        }
    }

    // MARK: Errors

    func report(_ error: Error) {
        let e: SessionError
        if let s = error as? SessionError {
            e = s
        } else if error is CancellationError {
            e = .cancelled
        } else {
            e = .transport(error.localizedDescription)
        }
        lastError = e
        errorSerial += 1
        console.append(.note, "error: \(e.localizedDescription)")
    }
}

// MARK: - Graph upload pipeline (EFFECT_GRAPH.md "Protocol additions")

public enum GraphUploadError: Error, LocalizedError, Equatable, Sendable {
    case invalidGraph([String])
    /// The pedal said `ERR GRAPH <reason>` (or another ERR) at some stage.
    case rejected(stage: String, reason: String)
    case protocolMismatch(String)

    public var errorDescription: String? {
        switch self {
        case .invalidGraph(let problems): return "Graph is not valid: " + problems.joined(separator: "; ")
        case .rejected(let stage, let reason): return "Pedal refused the upload at \(stage): \(reason)"
        case .protocolMismatch(let what): return what
        }
    }
}

public struct UploadProgress: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        case preparing
        case sending(chunk: Int, of: Int)
        case committing
        case done(cost: Int)
    }

    public let stage: Stage

    public init(stage: Stage) {
        self.stage = stage
    }

    /// 0…1 for progress bars.
    public var fraction: Double {
        switch stage {
        case .preparing: return 0
        case .sending(let i, let n): return n == 0 ? 0 : Double(i) / Double(n) * 0.9
        case .committing: return 0.95
        case .done: return 1
        }
    }

    public var label: String {
        switch stage {
        case .preparing: return "Preparing…"
        case .sending(let i, let n): return "Sending \(i)/\(n)…"
        case .committing: return "Pedal is compiling…"
        case .done(let cost): return "On the pedal (cost \(cost))"
        }
    }
}

extension PedalSession {

    /// Validates, then streams a graph to the pedal as `UPLOAD` / `DATA`… / `COMMIT`.
    /// Returns the cost the pedal reported. On any refusal the partial upload is aborted.
    @discardableResult
    public func uploadGraph(_ graph: EffectGraph,
                            id: Int,
                            progress: @MainActor (UploadProgress) -> Void = { _ in }) async throws -> Int {
        progress(UploadProgress(stage: .preparing))
        let catalogue = await loadPrimitives()
        let report = GraphValidator.validate(graph, catalogue: catalogue)
        guard report.isValid else {
            throw GraphUploadError.invalidGraph(report.errors.map(\.message))
        }
        guard !model.effectIDsInUse.contains(id) else {
            throw GraphUploadError.rejected(stage: "UPLOAD", reason: "effect \(id) is loaded in a slot — load something else first")
        }
        let data = try graph.wireData()
        let crc = CRC32.checksum(data)
        let chunks = Self.base64Chunks(data)

        _ = try await uploadStage("UPLOAD", .uploadBegin(id: id, name: graph.name, bytes: data.count))
        for (i, chunk) in chunks.enumerated() {
            progress(UploadProgress(stage: .sending(chunk: i + 1, of: chunks.count)))
            _ = try await uploadStage("DATA", .uploadData(chunk))
        }
        progress(UploadProgress(stage: .committing))
        let reply = try await uploadStage("COMMIT", .uploadCommit(crc32: crc))
        guard case .ok(let args) = reply, args.count >= 3, args[0] == "COMMIT", let cost = Int(args[2]) else {
            throw GraphUploadError.protocolMismatch("unexpected COMMIT reply: \(reply)")
        }
        progress(UploadProgress(stage: .done(cost: cost)))
        // The pedal's definition of this id changed: forget cached params and re-read
        // the effect list so the new name shows up.
        model.paramsByEffect[id] = nil
        _ = await run(.effectList)
        return cost
    }

    /// One step of the upload; any refusal aborts the partial upload before rethrowing.
    private func uploadStage(_ name: String, _ command: Command) async throws -> Reply {
        do {
            return try await send(command)
        } catch SessionError.pedalError(let code, let text) {
            _ = try? await send(.uploadAbort)
            throw GraphUploadError.rejected(stage: name, reason: text.isEmpty ? code : "\(code) \(text)")
        } catch {
            _ = try? await send(.uploadAbort)
            throw error
        }
    }

    /// Upload to the scratch id and load it into `slot` ("Try on pedal").
    public func tryGraphOnPedal(_ graph: EffectGraph, in slot: Slot,
                                progress: @MainActor (UploadProgress) -> Void = { _ in }) async throws {
        let id = PedalProtocol.scratchEffectID
        if model.slot(slot).effectID == id {
            // Scratch is already playing in this slot: empty it so the upload is allowed.
            try await send(.loadEffect(slot: slot, id: PedalProtocol.noEffectID))
        }
        try await uploadGraph(graph, id: id, progress: progress)
        try await send(.loadEffect(slot: slot, id: id))
        scheduleRefresh()
    }

    /// Remove a custom effect from the pedal.
    public func deleteGraphOnPedal(id: Int) async throws {
        try await send(.deleteGraph(id: id))
        _ = await run(.effectList)
    }

    /// Base64 of `data` split into ≤ 48-char pieces (multiples of 4, so each piece is
    /// independently decodable if the firmware decodes incrementally).
    nonisolated public static func base64Chunks(_ data: Data) -> [String] {
        let text = data.base64EncodedString()
        var out: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: PedalProtocol.uploadChunkChars, limitedBy: text.endIndex) ?? text.endIndex
            out.append(String(text[start..<end]))
            start = end
        }
        return out
    }
}

// MARK: - Previews & tests

extension PedalSession {
    /// A session wired to a `MockTransport` with state already filled in, so SwiftUI
    /// previews render instantly without awaiting a handshake.
    public static func preview(model: PedalModel = .previewConnected,
                               connection: ConnectionState = .connected,
                               handshake: HandshakeStatus = .complete) -> PedalSession {
        let session = PedalSession(transport: MockTransport(options: .test),
                                   options: .test,
                                   reconnectPolicy: .off)
        session.model = model
        session.connection = connection
        session.handshake = handshake
        session.linkRSSI = connection.isConnected ? -58 : nil
        let t = Date()
        session.console.append(.note, "Connected", at: t)
        session.console.append(.tx, "PING", at: t.addingTimeInterval(0.01))
        session.console.append(.rx, "PONG", at: t.addingTimeInterval(0.04))
        session.console.append(.tx, "FXLIST", at: t.addingTimeInterval(0.05))
        for fx in V1Effects.all {
            session.console.append(.rx, "FXL \(fx.id) \(fx.name) \(fx.params.count) \(fx.usesTempo ? 1 : 0)", at: t.addingTimeInterval(0.08))
        }
        session.console.append(.rx, "END", at: t.addingTimeInterval(0.09))
        session.console.append(.rx, "EV KNOB 2 512", at: t.addingTimeInterval(0.4))
        return session
    }
}

extension PedalModel {
    /// Delay in A, Reverb in B, default map, mid-travel knobs — what Home looks like in use.
    public static var previewConnected: PedalModel {
        var m = PedalModel()
        m.effects = V1Effects.all.map(\.summary)
        for fx in V1Effects.all { m.paramsByEffect[fx.id] = fx.params }
        m.slots = [SlotState(effectID: V1Effects.delay.id, isOn: true),
                   SlotState(effectID: V1Effects.reverb.id, isOn: true)]
        m.knobCount = 4
        m.knobMap = [KnobMapping(slot: .a, paramIndex: 0), KnobMapping(slot: .a, paramIndex: 1),
                     KnobMapping(slot: .a, paramIndex: 2), KnobMapping(slot: .b, paramIndex: 0)]
        m.knobValues = [420, 650, 300, 780]
        m.bypass = false
        m.switchMode = .bypassTap
        m.tempoMS = 500
        m.versions = [VersionEntry(board: "seed3", semver: V1Effects.seed3Version),
                      VersionEntry(board: "esp32", semver: V1Effects.esp32Version)]
        m.espVersion = V1Effects.esp32Version
        m.espRSSI = -61
        m.primitives = .compiledIn
        m.hasSnapshot = true
        return m
    }
}
