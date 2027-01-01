import Foundation

/// A `Transport` backed by `MockBridge` + `MockPedal`, so the whole app runs without
/// hardware and behaves like the real link: replies come back after a delay, lines are
/// split into MTU-sized notifications and several lines share one packet, `ESP?` is
/// answered by the "bridge", knob values drift on a timer so the UI moves, and the link
/// can be dropped on demand to exercise reconnection.
public actor MockTransport: Transport {

    public struct Options: Sendable {
        /// Round-trip delay for replies (BLE connection interval + UART).
        public var replyDelay: Duration = .milliseconds(25)
        public var connectDelay: Duration = .milliseconds(400)
        /// Emit outbound bytes in MTU-3 packets regardless of line boundaries.
        public var splitPackets = true
        /// ATT MTU. 23 = the BLE 4.0 minimum (20-byte payloads), the worst case.
        public var mtu = 23
        /// Move knobs on a timer while connected.
        public var knobDrift = true
        /// If set, every connect attempt fails with this reason.
        public var failConnect: String?
        /// Fake RSSI reported every few seconds.
        public var rssi = -58
        public var pedal = MockPedal()
        public var esp32Version = V1Effects.esp32Version

        public init() {}

        /// Deterministic settings for unit tests: instant replies, no drift.
        public static var test: Options {
            var o = Options()
            o.replyDelay = .milliseconds(1)
            o.connectDelay = .milliseconds(1)
            o.knobDrift = false
            return o
        }
    }

    /// Things a human would do to the pedal, scriptable for demos and tests.
    public enum Action: Sendable, Equatable {
        /// Left footswitch in BYPASS_TAP mode (no-op in AB mode, like the pedal).
        case toggleBypass
        /// Footswitch in AB mode / hold gesture: slot on/off.
        case toggleSlot(Slot)
        case tap(tempoMS: Int)
        case turnKnob(Int, to: Int)
        /// Move the expression pedal (knob 5): `EV KNOB 5` while plugged in.
        case moveExpression(to: Int)
        /// v1.1: plug an expression pedal in (optionally at a position) or pull it out.
        case plugExpression(Bool, value: Int?)
        /// Turn the encoder on the pedal: effect changes without the phone asking.
        case loadEffectOnPedal(slot: Slot, id: Int)
        case setSwitchMode(FootswitchMode)
        /// Walk out of range: the link drops *without* a user request, so the session's
        /// reconnect policy kicks in.
        case dropLink
        case setBusy(Bool)
        /// Pretend the Seed3 is unplugged: only `ESP?` answers.
        case setSeed3Absent(Bool)
        case setKnobDrift(Bool)
    }

    nonisolated public let displayName = "Demo pedal (simulated)"
    nonisolated public var consoleTag: String { "DEMO" }
    nonisolated public let events: AsyncStream<TransportEvent>

    private let channel: EventChannel
    private var options: Options
    private var pedal: MockPedal
    private var bridge: MockBridge
    private var state: ConnectionState = .disconnected(reason: nil)
    private var connectTask: Task<Void, Never>?
    private var driftTask: Task<Void, Never>?
    private var rssiTask: Task<Void, Never>?
    private var tick = 0

    public init(options: Options = Options()) {
        self.options = options
        self.pedal = options.pedal
        self.bridge = MockBridge(esp32Version: options.esp32Version, rssi: options.rssi, connected: false, mtu: options.mtu)
        self.channel = EventChannel()
        self.events = channel.stream
    }

    // MARK: Transport

    public func connect() {
        guard case .disconnected = state else { return }
        setState(.connecting)
        connectTask = Task { [connectDelay = options.connectDelay, failure = options.failConnect] in
            try? await Task.sleep(for: connectDelay)
            guard !Task.isCancelled else { return }
            await self.finishConnect(failure: failure)
        }
    }

    private func finishConnect(failure: String?) {
        guard case .connecting = state else { return }
        if let failure {
            setState(.disconnected(reason: failure))
            return
        }
        bridge = MockBridge(esp32Version: options.esp32Version, rssi: options.rssi, connected: true, mtu: options.mtu)
        setState(.connected)
        channel.send(.rssi(options.rssi))
        startBackgroundTasks()
    }

    public func disconnect() {
        connectTask?.cancel()
        connectTask = nil
        stopBackgroundTasks()
        bridge.connected = false
        if case .disconnected = state { return }
        setState(.disconnected(reason: nil))
    }

    public func send(_ data: Data) throws {
        guard state.isConnected else { throw TransportError.notConnected }
        let (toUART, toBLE) = bridge.fromBLE(data)
        var out: [String] = toBLE
        for line in toUART {
            // The Seed3 rejects frames of 64+ characters whole (framing vectors).
            let replies: [String]
            if line.utf8.count + 1 > PedalProtocol.maxLineBytes {
                replies = ["ERR BADCMD line-too-long"]
            } else {
                replies = pedal.handle(line: line)
            }
            for r in replies { out += bridge.fromUART(r) }
        }
        guard !out.isEmpty else { return }
        scheduleEmit(out)
    }

    // MARK: Scripting

    public func simulate(_ action: Action) {
        switch action {
        case .toggleBypass:
            emitNow(pedal.toggleBypass())
        case .toggleSlot(let slot):
            emitNow(pedal.toggleSlot(slot))
        case .tap(let ms):
            emitNow(pedal.tap(tempoMS: ms))
        case .turnKnob(let knob, let value):
            emitNow(pedal.turnKnob(knob, to: value))
        case .moveExpression(let value):
            emitNow(pedal.turnKnob(PedalProtocol.expressionKnob, to: value))
        case .plugExpression(let plugged, let value):
            emitNow(pedal.plugExpression(plugged, value: value))
        case .loadEffectOnPedal(let slot, let id):
            emitNow(pedal.load(effectID: id, into: slot))
        case .setSwitchMode(let mode):
            emitNow(pedal.setSwitchMode(mode))
        case .dropLink:
            stopBackgroundTasks()
            guard state.isConnected else { return }
            bridge.connected = false
            setState(.disconnected(reason: "simulated link loss"))
        case .setBusy(let busy):
            pedal.options.busy = busy
        case .setSeed3Absent(let absent):
            pedal.options.seed3Absent = absent
        case .setKnobDrift(let on):
            options.knobDrift = on
            if on, state.isConnected { startDrift() } else { driftTask?.cancel(); driftTask = nil }
        }
    }

    /// Current simulated pedal state (tests assert against this).
    public var pedalState: MockPedal.State { pedal.state }
    public var currentOptions: Options { options }

    public func setOptions(_ update: @Sendable (inout Options) -> Void) {
        update(&options)
    }

    // MARK: Emission

    private func setState(_ s: ConnectionState) {
        state = s
        channel.send(.state(s))
    }

    /// Emit after the configured reply delay; by then the audio thread has swapped any
    /// pending effect. Each batch is emitted inside one actor turn so the packets of one
    /// line are never interleaved with another's.
    private func scheduleEmit(_ lines: [String]) {
        let delay = options.replyDelay
        Task {
            try? await Task.sleep(for: delay)
            await self.settleAndEmit(lines)
        }
    }

    private func settleAndEmit(_ lines: [String]) {
        pedal.settle()
        emitNow(lines)
    }

    private func emitNow(_ lines: [String]) {
        guard state.isConnected, !lines.isEmpty else { return }
        let text = lines.map { $0 + "\n" }.joined()
        if options.splitPackets {
            for packet in bridge.packets(for: text) { channel.send(.data(packet)) }
        } else {
            for line in lines { channel.send(.data(Data((line + "\n").utf8))) }
        }
    }

    // MARK: Background behaviour

    private func startBackgroundTasks() {
        if options.knobDrift { startDrift() }
        rssiTask?.cancel()
        rssiTask = Task { [base = options.rssi] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                await self.reportRSSI(base + Int.random(in: -6...6))
            }
        }
    }

    private func stopBackgroundTasks() {
        driftTask?.cancel()
        driftTask = nil
        rssiTask?.cancel()
        rssiTask = nil
    }

    private func reportRSSI(_ value: Int) {
        guard state.isConnected else { return }
        bridge.rssi = value
        channel.send(.rssi(value))
    }

    private func startDrift() {
        driftTask?.cancel()
        driftTask = Task {
            // ~6 ticks/s × up to 3 knobs stays under the spec's 20 events/s.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
                await self.driftTick()
            }
        }
    }

    private func driftTick() {
        guard state.isConnected else { return }
        tick += 1
        let s = pedal.state
        var out: [String] = []
        // Knob 1: slow sine sweep, period ~16 s, so the bar visibly travels.
        let phase = Double(tick) / 100.0 * 2 * Double.pi
        out += pedal.turnKnob(1, to: Int(500 + 420 * sin(phase)))
        // Knob 2: random walk, like a hand nudging it.
        if tick % 2 == 0, s.knobs.count > 1 {
            out += pedal.turnKnob(2, to: s.knobs[1] + Int.random(in: -12...12))
        }
        // Knob 3: mostly still, occasional decisive move.
        if tick % 25 == 0 {
            out += pedal.turnKnob(3, to: Int.random(in: 100...950))
        }
        // Knob 4: slow triangle, period ~40 s.
        if tick % 3 == 0, s.knobs.count >= 4 {
            let t = Double(tick % 250) / 250.0
            let tri = t < 0.5 ? t * 2 : 2 - t * 2
            out += pedal.turnKnob(4, to: Int(100 + 800 * tri))
        }
        emitNow(out)
    }
}
