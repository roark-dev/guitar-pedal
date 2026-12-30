import Foundation
import Observation
import PedalCore
import PedalDSP
import SwiftUI

/// A transient message at the bottom of the screen.
struct Toast: Identifiable, Equatable {
    enum Style { case info, error, success }
    let id = UUID()
    let text: String
    let style: Style
}

/// Owns the session (simulator or Bluetooth), settings, library, composer and scanner.
/// One instance per app, injected through the environment.
@MainActor
@Observable
final class AppModel {

    let settings: SettingsStore
    let library: GraphLibrary
    private(set) var session: PedalSession
    /// Non-nil while the session runs on the simulator.
    private(set) var mock: MockTransport?
    /// Non-nil while the session runs on the virtual pedal (TCP).
    private(set) var tcp: TCPTransport?
    private(set) var composer: ComposerEngine
    /// Which composer backend is in use and why (never hidden from the user).
    private(set) var composerStatus: ComposerStatus
    /// Hear effects through the pedal's DSP on this device (no hardware needed).
    let audition: AuditionEngine
    #if canImport(CoreBluetooth)
    let scanner = BLEScanner()
    #endif

    private(set) var toasts: [Toast] = []
    private(set) var demoRunning = false
    private(set) var demoNarration: String?
    /// Last error serial we turned into a toast.
    @ObservationIgnored private var shownErrorSerial = 0
    @ObservationIgnored private var errorWatcher: Task<Void, Never>?

    var isSimulator: Bool { mock != nil }
    var isVirtual: Bool { tcp != nil }
    /// Which kind of link the current session uses.
    var activeTransport: TransportChoice { mock != nil ? .demo : (tcp != nil ? .virtual : .bluetooth) }

    // MARK: Init

    init(settings: SettingsStore, library: GraphLibrary, session: PedalSession, mock: MockTransport?,
         auditionBackend: (any AuditionAudioBackend)? = nil) {
        self.settings = settings
        self.library = library
        self.session = session
        self.mock = mock
        let resolved = ComposerBackends.resolve(settings.settings.composerPreference)
        self.composer = ComposerEngine(backend: resolved.backend, catalogue: .bundled)
        self.composerStatus = resolved.status
        self.audition = AuditionEngine(backend: auditionBackend ?? AVAuditionAudio())
        watchErrors()
    }

    /// The real app: settings from disk, library in Application Support (or iCloud),
    /// then the last chosen link: the demo connects at once, the virtual pedal connects
    /// at once (and keeps retrying while `virtual_pedal` is not running), Bluetooth waits
    /// on the Connect screen so the permission prompt only appears on request.
    static func live() -> AppModel {
        let settings = SettingsStore()
        let library = GraphLibrary(folder: GraphLibrary.localFolder())
        let mock = MockTransport()
        let session = PedalSession(transport: mock, options: sessionOptions(for: settings.settings, transport: .demo),
                                   reconnectPolicy: settings.settings.reconnectPolicy)
        let app = AppModel(settings: settings, library: library, session: session, mock: mock)
        app.installPresets(into: session)
        library.seedExamplesIfEmpty()
        if settings.settings.useICloud {
            Task { await app.setICloud(true, announce: false) }
        }
        switch settings.settings.transport {
        case .demo: app.session.connect()
        case .virtual: app.connectVirtual()
        case .bluetooth: break
        }
        return app
    }

    /// For SwiftUI previews: already connected to a mock with state filled in.
    static func preview(connection: ConnectionState = .connected) -> AppModel {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("btpedal-preview-\(UUID().uuidString)")
        let library = GraphLibrary(folder: folder)
        library.seedExamplesIfEmpty()
        let session = PedalSession.preview(connection: connection,
                                           handshake: connection.isConnected ? .complete : .idle)
        let mock = session.transport as? MockTransport
        let app = AppModel(settings: .ephemeral(), library: library, session: session, mock: mock,
                           auditionBackend: FakeAuditionAudio())
        app.installPresets(into: session)
        return app
    }

    // MARK: Connecting

    func startSimulator() {
        replaceSession(transport: MockTransport())
        settings.update { $0.transport = .demo }
        session.connect()
    }

    /// Connect to the firmware's virtual pedal (`virtual_pedal`, TCP). Reconnects by the
    /// usual policy while the process is not up yet.
    func connectVirtual() {
        let s = settings.settings
        let port = UInt16(clamping: max(1, min(s.virtualPort, 65535)))
        let endpoint = TCPTransport.Endpoint(host: s.virtualHost.trimmingCharacters(in: .whitespaces), port: port)
        replaceSession(transport: TCPTransport(endpoint: endpoint))
        settings.update { $0.transport = .virtual }
        session.connect()
    }

    /// Change the virtual pedal's endpoint (Settings). Reconnects if that link is in use.
    func setVirtualEndpoint(host: String, port: Int) {
        settings.update {
            $0.virtualHost = host.isEmpty ? TCPTransport.defaultHost : host
            $0.virtualPort = (1...65535).contains(port) ? port : Int(TCPTransport.defaultPort)
        }
        if isVirtual { connectVirtual() }
    }

    /// Settings → Connection picker.
    func chooseTransport(_ choice: TransportChoice) {
        switch choice {
        case .demo: startSimulator()
        case .virtual: connectVirtual()
        case .bluetooth:
            settings.update { $0.transport = .bluetooth }
            #if canImport(CoreBluetooth)
            if settings.settings.lastDeviceID != nil {
                connectToRememberedDevice()
                return
            }
            #endif
            // No remembered pedal: leave the current link and show the Connect screen.
            session.disconnect()
            mock = nil
            tcp = nil
            toast("Scan for your pedal on the Connect screen.", .info)
        }
    }

    /// Skip the reconnect back-off and try immediately (status bar "Retry now").
    func retryNow() {
        session.connect()
    }

    /// (Re)connect with the chosen link — Settings' Connect button and the status bar.
    func connect() {
        switch settings.settings.transport {
        case .demo:
            if isSimulator { session.connect() } else { startSimulator() }
        case .virtual:
            if isVirtual { session.connect() } else { connectVirtual() }
        case .bluetooth:
            #if canImport(CoreBluetooth)
            if settings.settings.lastDeviceID != nil {
                connectToRememberedDevice()
            } else {
                toast("Scan for your pedal on the Connect screen.", .info)
            }
            #else
            toast("Bluetooth is not available on this platform.", .error)
            #endif
        }
    }

    #if canImport(CoreBluetooth)
    func connect(to device: DiscoveredPedal) {
        connect(id: device.id, name: device.name)
    }

    func connect(id: UUID, name: String?) {
        scanner.stop()
        let transport = BLETransport(peripheralID: id, name: name)
        replaceSession(transport: transport)
        settings.update {
            $0.transport = .bluetooth
            $0.lastDeviceID = id
            $0.lastDeviceName = name
        }
        session.connect()
    }

    func connectToRememberedDevice() {
        guard let id = settings.settings.lastDeviceID else { return }
        connect(id: id, name: settings.settings.lastDeviceName)
    }
    #endif

    func disconnect() {
        session.disconnect()
    }

    func forgetDevice() {
        settings.update {
            $0.lastDeviceID = nil
            $0.lastDeviceName = nil
        }
    }

    /// Session tuning derived from settings and the kind of link (applied when a session
    /// is created). The virtual pedal includes the real ESP32 bridge logic, so `ESP?` is
    /// answered there too (`expectsBridge` stays on); a bare UART link would turn it off.
    static func sessionOptions(for s: AppSettings, transport: TransportChoice) -> SessionOptions {
        var o = SessionOptions()
        o.espPollInterval = s.espPolling ? 10 : 0
        // Every link today ends at the ESP32 bridge logic (BLE: the real one; virtual
        // pedal: the same BridgeCore compiled into the program; demo: MockBridge).
        switch transport {
        case .bluetooth, .virtual, .demo: o.expectsBridge = true
        }
        return o
    }

    private func replaceSession(transport: any Transport) {
        session.shutdown()
        let newMock = transport as? MockTransport
        let newTCP = transport as? TCPTransport
        let kind: TransportChoice = newMock != nil ? .demo : (newTCP != nil ? .virtual : .bluetooth)
        session = PedalSession(transport: transport, options: Self.sessionOptions(for: settings.settings, transport: kind),
                               reconnectPolicy: settings.settings.reconnectPolicy)
        mock = newMock
        tcp = newTCP
        installPresets(into: session)
        watchErrors()
    }

    /// Hand the saved knob-map presets to a (new) session and persist whatever it saves.
    /// The table lives in settings.json, so it survives switching simulator ↔ pedal.
    private func installPresets(into session: PedalSession) {
        session.knobMapPresets = PedalSession.presets(fromTokens: settings.settings.knobMapPresets)
        session.onKnobMapPresetsChanged = { [weak self] presets in
            self?.settings.update { $0.knobMapPresets = PedalSession.presetTokens(presets) }
        }
    }

    // MARK: Settings that need side effects

    func setReconnectPolicy(_ policy: ReconnectPolicy) {
        settings.update { $0.reconnectPolicy = policy }
        session.reconnectPolicy = policy
    }

    func setComposerPreference(_ preference: ComposerPreference) {
        settings.update { $0.composerPreference = preference }
        refreshComposerBackend(force: true)
    }

    /// Re-check the on-device model (Apple Intelligence can be switched on, or finish
    /// downloading, while the app runs) and swap the backend if the answer changed.
    /// Called when the app becomes active and when Settings / Composer appear.
    func refreshComposerBackend(force: Bool = false) {
        let resolved = ComposerBackends.resolve(settings.settings.composerPreference)
        guard force || resolved.status != composerStatus else { return }
        let changed = resolved.status.activeName != composerStatus.activeName
        composerStatus = resolved.status
        if force || changed {
            composer.setBackend(resolved.backend)
        }
        if changed, resolved.status.usingOnDevice {
            toast("Composer now uses \(resolved.status.activeName).", .success)
        }
    }

    /// Switch the library folder to the iCloud Drive container (or back). The container
    /// lookup can block, so it runs off the main actor.
    func setICloud(_ on: Bool, announce: Bool = true) async {
        if on {
            let url = await Task.detached(priority: .userInitiated) { GraphLibrary.iCloudFolder() }.value
            guard let url else {
                settings.update { $0.useICloud = false }
                if announce {
                    toast("iCloud Drive is not available (not signed in, or this build has no iCloud entitlement — see SETUP-MAC.md).", .error)
                }
                return
            }
            library.move(to: url)
            settings.update { $0.useICloud = true }
            if announce { toast("Library now syncs through iCloud Drive.", .success) }
        } else {
            library.move(to: GraphLibrary.localFolder())
            settings.update { $0.useICloud = false }
            if announce { toast("Library is local to this device.", .info) }
        }
    }

    // MARK: Audition helpers

    /// A built-in effect from the pedal's list as a local audition target (ids 1–5 exist
    /// in the local engine; custom ids on the pedal cannot be auditioned by id).
    func auditionTarget(forBuiltin fx: EffectSummary) -> AuditionTarget? {
        guard !fx.isCustom, DSPEngine.builtinIDs.contains(fx.id), fx.id != PedalProtocol.noEffectID else { return nil }
        return .builtin(fx.id, name: fx.name)
    }

    /// A custom graph as a local audition target (the same bytes the upload sends).
    func auditionTarget(for graph: EffectGraph) -> AuditionTarget? {
        guard let json = try? graph.wireData() else { return nil }
        return .graph(json: json, title: graph.displayTitle)
    }

    // MARK: Composer helpers

    /// Refresh the catalogue from the pedal before composing (falls back to bundled).
    func refreshCatalogue() async {
        let cat = await session.loadPrimitives()
        composer.setCatalogue(cat)
    }

    // MARK: Demo

    func runDemo() {
        guard !demoRunning else { return }
        if mock == nil { startSimulator() }
        guard let mock else { return }
        demoRunning = true
        Task {
            defer { demoRunning = false }
            do {
                try await DemoScript.run(session: session, mock: mock) { [weak self] line in
                    self?.demoNarration = line
                }
                toast("Demo finished.", .success)
            } catch {
                toast("Demo failed: \(error.localizedDescription)", .error)
            }
            try? await Task.sleep(for: .seconds(3))
            demoNarration = nil
        }
    }

    // MARK: Toasts

    func toast(_ text: String, _ style: Toast.Style = .info) {
        let t = Toast(text: text, style: style)
        toasts.append(t)
        Task {
            try? await Task.sleep(for: .seconds(style == .error ? 5 : 3))
            toasts.removeAll { $0.id == t.id }
        }
    }

    func dismiss(_ toast: Toast) {
        toasts.removeAll { $0.id == toast.id }
    }

    /// Turn session errors into toasts without the views having to watch `errorSerial`.
    private func watchErrors() {
        errorWatcher?.cancel()
        shownErrorSerial = session.errorSerial
        let session = self.session
        errorWatcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.session === session else { return }
                if session.errorSerial != self.shownErrorSerial, let e = session.lastError {
                    self.shownErrorSerial = session.errorSerial
                    self.toast(e.localizedDescription, .error)
                }
            }
        }
    }
}
