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
    @ObservationIgnored private var refreshInFlight: (effectID: Int, startedAt: Date)?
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

    /// Load an effect. The pedal answers `OK FX` and then (per spec) `EV FX`; either way
    /// we re-read params, map and knobs for the new effect.
    public func loadEffect(id: Int) async {
        do {
            try await send(.loadEffect(id: id))
            scheduleRefresh(effectID: id)
        } catch {
            report(error)
        }
    }

    public func mapKnob(_ knob: Int, toParam param: Int) async {
        do {
            try await send(.map(knob: knob, param: param))
        } catch {
            report(error)
        }
    }

    /// The protocol has no "reset map" command; re-loading the current effect is the
    /// documented way to get the firmware's default map back (PROTOCOL.md `FX`). Note
    /// this restarts the effect, which may be audible.
    public func resetMapToDefault() async {
        guard let id = model.currentEffectID else { return }
        await loadEffect(id: id)
    }

    /// Re-read the live state (pull-to-refresh on Home).
    public func refresh() async {
        for command in [Command.currentEffect, .state, .mapQuery, .knobs] {
            _ = await run(command)
        }
        if let id = model.currentEffectID, model.paramsByEffect[id] == nil {
            _ = await run(.params(effectID: id))
        }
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
            refreshInFlight = nil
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
        case .effectChanged(let id):
            scheduleRefresh(effectID: id)
        case .mapChanged, .bypass, .tap, .knob, .link, .unknown:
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
        handshake = .running(step: "ESP?")
        _ = await run(.esp)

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

        // 4. Catalogue and live state.
        let steps: [(String, Command)] = [
            ("FXLIST", .effectList), ("FX?", .currentEffect), ("STATE?", .state),
            ("MAP?", .mapQuery), ("KNOBS?", .knobs),
        ]
        for (name, command) in steps {
            if Task.isCancelled { return }
            handshake = .running(step: name)
            let ok = await run(command)
            if !ok { failed.append(name) }
        }
        if let id = model.currentEffectID, model.paramsByEffect[id] == nil {
            handshake = .running(step: "PARAMS")
            let ok = await run(.params(effectID: id))
            if !ok { failed.append("PARAMS") }
        }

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

    // MARK: Refresh after an effect change

    /// Coalesces the refresh triggered by our own `FX` with the one triggered by the
    /// pedal's `EV FX` for the same effect.
    private func scheduleRefresh(effectID id: Int) {
        if let inFlight = refreshInFlight, inFlight.effectID == id,
           Date().timeIntervalSince(inFlight.startedAt) < 1.0 {
            return
        }
        refreshTask?.cancel()
        refreshInFlight = (id, Date())
        isRefreshing = true
        refreshTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshAfterEffectChange(id)
            if self.refreshInFlight?.effectID == id {
                self.refreshInFlight = nil
                self.isRefreshing = false
            }
        }
    }

    private func refreshAfterEffectChange(_ id: Int) async {
        if model.paramsByEffect[id] == nil {
            _ = await run(.params(effectID: id))
        }
        if Task.isCancelled { return }
        _ = await run(.mapQuery)
        if Task.isCancelled { return }
        _ = await run(.knobs)
    }

    // MARK: ESP? polling (bridge RSSI)

    private func startESPPolling() {
        espPollTask?.cancel()
        guard options.espPollInterval > 0 else { return }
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

    private func report(_ error: Error) {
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
            session.console.append(.rx, "FXL \(fx.id) \(fx.name) \(fx.params.count)", at: t.addingTimeInterval(0.08))
        }
        session.console.append(.rx, "END", at: t.addingTimeInterval(0.09))
        session.console.append(.rx, "EV KNOB 2 512", at: t.addingTimeInterval(0.4))
        return session
    }
}

extension PedalModel {
    /// Delay loaded, default map, mid-travel knobs — what Home looks like in use.
    public static var previewConnected: PedalModel {
        var m = PedalModel()
        m.effects = V1Effects.all.map(\.summary)
        for fx in V1Effects.all { m.paramsByEffect[fx.id] = fx.params }
        m.currentEffectID = V1Effects.delay.id
        m.reportedEffectName = V1Effects.delay.name
        m.knobMap = [0, 1, 2]
        m.knobValues = [420, 650, 300]
        m.bypass = false
        m.tempoMS = 500
        m.versions = [VersionEntry(board: "seed3", semver: V1Effects.seed3Version),
                      VersionEntry(board: "esp32", semver: V1Effects.esp32Version)]
        m.espVersion = V1Effects.esp32Version
        m.espRSSI = -61
        m.hasSnapshot = true
        return m
    }
}
