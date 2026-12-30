import PedalCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var iCloudBusy = false

    private var session: PedalSession { app.session }
    private var model: PedalModel { session.model }
    private var settings: AppSettings { app.settings.settings }

    var body: some View {
        List {
            connectionSection
            footswitchSection
            reconnectSection
            librarySection
            composerSection
            versionsSection
            demoSection
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .inlineNavigationTitle()
    }

    // MARK: Connection

    private var connectionSection: some View {
        Section {
            Picker("Link", selection: Binding(
                get: { settings.transport },
                set: { app.chooseTransport($0) })) {
                ForEach(TransportChoice.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Pedal link: Bluetooth, virtual pedal or demo")

            LabeledContent("State", value: session.connection.label)
            LabeledContent("Transport", value: transportName)
            if settings.transport == .virtual {
                VirtualEndpointEditor(host: settings.virtualHost, port: settings.virtualPort) { host, port in
                    app.setVirtualEndpoint(host: host, port: port)
                }
            }
            if session.isConnected {
                Button("Disconnect", role: .destructive) { app.disconnect() }
            } else {
                Button("Connect") { app.connect() }
            }
            if settings.transport == .bluetooth {
                Toggle("Poll bridge RSSI (ESP?)", isOn: Binding(
                    get: { settings.espPolling },
                    set: { on in app.settings.update { $0.espPolling = on } }))
                .tint(Theme.accent)
                Text("Polling applies from the next connection.").font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
        } header: {
            Text("Connection")
        } footer: {
            Text(connectionFootnote)
        }
        .listRowBackground(Theme.surface)
    }

    private var transportName: String {
        switch app.activeTransport {
        case .demo: return "Demo pedal (simulated)"
        case .virtual: return session.transport.displayName
        case .bluetooth: return session.transport.displayName
        }
    }

    private var connectionFootnote: String {
        switch settings.transport {
        case .bluetooth:
            return "The real pedal over Bluetooth LE through the ESP32 bridge. Pick it on the Connect screen; the last one is remembered."
        case .virtual:
            return "The firmware's virtual pedal: the real Seed3 firmware core running as a program on this Mac (firmware/seed3/virtual/virtual_pedal), reached over TCP. Same line protocol as Bluetooth, no bridge. The app keeps retrying while it is not running."
        case .demo:
            return "The in-app simulated pedal (reproduces protocol/vectors.json). No hardware, no other program."
        }
    }

    // MARK: Footswitch mode

    private var footswitchSection: some View {
        Section {
            Picker("Footswitch mode", selection: Binding(
                get: { model.switchMode },
                set: { mode in Task { await session.setSwitchMode(mode) } })) {
                ForEach(FootswitchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!session.isConnected)
            ForEach(FootswitchMode.allCases) { mode in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: model.switchMode == mode ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(model.switchMode == mode ? Theme.accent : Theme.textDim)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title).font(Theme.bodyFont)
                        Text(mode.explanation).font(Theme.captionFont).foregroundStyle(Theme.textDim)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Footswitches")
        } footer: {
            Text("Stored on the pedal; it survives power cycles.")
        }
        .listRowBackground(Theme.surface)
    }

    // MARK: Reconnect

    private var reconnectSection: some View {
        Section {
            Toggle("Reconnect automatically", isOn: Binding(
                get: { settings.reconnectPolicy.enabled },
                set: { on in
                    var p = settings.reconnectPolicy
                    p.enabled = on
                    app.setReconnectPolicy(p)
                }))
            .tint(Theme.accent)
            if settings.reconnectPolicy.enabled {
                Picker("Give up after", selection: Binding(
                    get: { settings.reconnectPolicy.maxAttempts },
                    set: { n in
                        var p = settings.reconnectPolicy
                        p.maxAttempts = n
                        app.setReconnectPolicy(p)
                    })) {
                    Text("Never").tag(0)
                    Text("5 tries").tag(5)
                    Text("20 tries").tag(20)
                }
                Picker("Longest wait", selection: Binding(
                    get: { Int(settings.reconnectPolicy.maxDelay) },
                    set: { s in
                        var p = settings.reconnectPolicy
                        p.maxDelay = TimeInterval(s)
                        app.setReconnectPolicy(p)
                    })) {
                    Text("10 s").tag(10)
                    Text("30 s").tag(30)
                    Text("2 min").tag(120)
                }
            }
        } header: {
            Text("When the link drops")
        } footer: {
            Text("Retries back off 1 s, 2 s, 4 s… up to the longest wait. A manual disconnect never reconnects.")
        }
        .listRowBackground(Theme.surface)
    }

    // MARK: Library / iCloud

    private var librarySection: some View {
        Section {
            Toggle("Sync library with iCloud Drive", isOn: Binding(
                get: { settings.useICloud },
                set: { on in
                    iCloudBusy = true
                    Task {
                        await app.setICloud(on)
                        iCloudBusy = false
                    }
                }))
            .tint(Theme.accent)
            .disabled(iCloudBusy)
            LabeledContent("Folder") {
                Text(app.library.folder.path)
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
                    .lineLimit(2).truncationMode(.head)
                    .textSelection(.enabled)
            }
            LabeledContent("Graphs", value: "\(app.library.graphs.count)")
        } header: {
            Text("Custom effect library")
        } footer: {
            Text("One JSON file per effect. iCloud needs a paid developer account's entitlement; with a free Apple ID this toggle explains and stays off.")
        }
        .listRowBackground(Theme.surface)
    }

    // MARK: Composer

    private var composerSection: some View {
        Section {
            Picker("Model", selection: Binding(
                get: { settings.composerPreference },
                set: { app.setComposerPreference($0) })) {
                ForEach(ComposerPreference.allCases, id: \.self) { p in
                    Text(p.title).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Composer model preference")

            let status = app.composerStatus
            LabeledContent("In use", value: status.activeName)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: status.usingOnDevice ? "checkmark.circle.fill" : (status.usingCanned ? "info.circle" : "exclamationmark.triangle.fill"))
                    .foregroundStyle(status.usingOnDevice ? Theme.good : (status.usingCanned ? Theme.textDim : Theme.accent))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("On-device model: \(status.onDevice.shortReason)").font(Theme.captionFont)
                    Text(status.detail).font(Theme.captionFont).foregroundStyle(Theme.textDim)
                }
            }
            .accessibilityElement(children: .combine)
            if !status.onDevice.isAvailable && status.onDevice != .notCompiledIn && status.onDevice != .osTooOld {
                Button {
                    app.refreshComposerBackend(force: true)
                } label: {
                    Label("Check again", systemImage: "arrow.clockwise")
                }
            }
            Picker("“Try on pedal” loads into", selection: Binding(
                get: { settings.composerSlot },
                set: { s in app.settings.update { $0.composerSlot = s } })) {
                ForEach(PedalCore.Slot.allCases) { s in Text("Slot \(s.letter)").tag(s) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("AI composer")
        } footer: {
            Text("Auto uses Apple's on-device model whenever it is available (simulator or pedal alike) and canned answers otherwise. On-device never falls back. Nothing leaves the device; no account or key is needed.")
        }
        .listRowBackground(Theme.surface)
        .onAppear { app.refreshComposerBackend() }
    }

    // MARK: Versions

    private var versionsSection: some View {
        Section("Versions") {
            LabeledContent("Seed3 firmware", value: model.seed3Version?.raw ?? "—")
            LabeledContent("ESP32 bridge", value: model.esp32Version?.raw ?? "—")
            LabeledContent("Protocol", value: "v\(PedalProtocol.supportedMajor)")
            LabeledContent("Compatibility", value: compatibilityText)
            LabeledContent("App", value: appVersion)
            LabeledContent("Knobs", value: "\(model.knobCount)")
        }
        .listRowBackground(Theme.surface)
    }

    private var compatibilityText: String {
        switch model.isProtocolCompatible {
        case .some(true): return "OK"
        case .some(false): return "Mismatch"
        case .none: return "Unknown"
        }
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }

    // MARK: Demo

    private var demoSection: some View {
        Section {
            Button {
                app.runDemo()
            } label: {
                Label(app.demoRunning ? "Demo running…" : "Run scripted demo (simulator)", systemImage: "play.rectangle")
            }
            .disabled(app.demoRunning)
            Button("Retry handshake") { session.retryHandshake() }
                .disabled(!session.isConnected)
        } header: {
            Text("Diagnostics")
        } footer: {
            Text("The demo switches to the simulator, lists effects, loads Delay into A and Reverb into B, remaps knob 2, moves knobs and works the footswitches. Watch Home while it runs.")
        }
        .listRowBackground(Theme.surface)
    }
}

/// Host/port fields for the virtual pedal; applied on commit (Return / focus loss).
private struct VirtualEndpointEditor: View {
    @State var host: String
    @State var port: Int
    let onCommit: (String, Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("Host", text: $host)
                .textFieldStyle(.roundedBorder)
                .font(Theme.monoFont)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
                .onSubmit(commit)
                .accessibilityLabel("Virtual pedal host")
            Text(":").foregroundStyle(Theme.textDim)
            TextField("Port", value: $port, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .font(Theme.monoFont)
                .frame(width: 76)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onSubmit(commit)
                .accessibilityLabel("Virtual pedal port")
            Button("Apply", action: commit)
                .font(Theme.captionFont)
        }
    }

    private func commit() {
        onCommit(host.trimmingCharacters(in: .whitespaces), port)
    }
}

#Preview {
    NavigationStack { SettingsView() }
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
