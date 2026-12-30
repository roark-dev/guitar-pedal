import PedalCore
import SwiftUI

/// First screen: pick the pedal (scan), reconnect to the remembered one, or run the
/// simulator. Bluetooth is not touched until the user asks for it.
struct ConnectView: View {
    @Environment(AppModel.self) private var app
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    rememberedDevice
                    #if canImport(CoreBluetooth)
                    scanSection
                    #endif
                    virtualSection
                    simulatorSection
                    if let reason = disconnectReason {
                        Text(reason)
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.bad)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("BTPedal")
            .inlineNavigationTitle()
        }
        .onDisappear { stopScan() }
    }

    private var disconnectReason: String? {
        if case .disconnected(let reason?) = app.session.connection { return reason }
        if case .incompatible(let v) = app.session.handshake {
            return "This pedal runs firmware \(v); the app speaks protocol \(PedalProtocol.supportedMajor).x. Update one of them."
        }
        return nil
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "dial.medium.fill")
                .font(.system(size: 56))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text("Connect to your pedal").font(Theme.titleFont)
            Text("Power the pedal; it advertises as BTPedal-xxxx.")
                .font(Theme.bodyFont).foregroundStyle(Theme.textDim)
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private var rememberedDevice: some View {
        #if canImport(CoreBluetooth)
        if let name = app.settings.settings.lastDeviceName, app.settings.settings.lastDeviceID != nil {
            VStack(spacing: 10) {
                Button {
                    app.connectToRememberedDevice()
                } label: {
                    Label("Connect to \(name)", systemImage: "bolt.horizontal.circle.fill").bigButton()
                }
                .buttonStyle(.plain)
                .accessibilityHint("Last used pedal")
                Button("Forget this pedal") { app.forgetDevice() }
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
            .card()
        }
        #endif
    }

    #if canImport(CoreBluetooth)
    private var scanSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Nearby pedals").font(Theme.labelFont)
                Spacer()
                if app.scanner.isScanning { ProgressView().controlSize(.small) }
                Button(scanning ? "Stop" : "Scan") { scanning ? stopScan() : startScan() }
                    .buttonStyle(.bordered)
            }
            if let message = app.scanner.radio.message {
                Text(message).font(Theme.captionFont).foregroundStyle(Theme.bad)
            }
            let devices = app.scanner.visibleDevices
            if devices.isEmpty {
                Text(scanning ? "Listening… (make sure the pedal is on and nothing else is connected to it)"
                               : "Tap Scan to look for BTPedal-xxxx.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            }
            ForEach(devices) { d in
                Button {
                    app.connect(to: d)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(d.name).font(Theme.labelFont)
                            Text(d.advertisesNUS ? "UART service" : "by name").font(Theme.captionFont).foregroundStyle(Theme.textDim)
                        }
                        Spacer()
                        Text("\(d.rssi) dBm").font(Theme.captionFont).foregroundStyle(Theme.textDim).monospacedDigit()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.textDim)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(d.name), signal \(d.rssi) dBm. Connect")
            }
            Toggle("Show all Bluetooth devices", isOn: Binding(
                get: { app.settings.settings.showAllDevices },
                set: { on in
                    app.settings.update { $0.showAllDevices = on }
                    app.scanner.showAll = on
                }))
                .font(Theme.captionFont)
                .tint(Theme.accent)
        }
        .card()
    }
    #endif

    /// The firmware core running as a program on this Mac, reached over TCP.
    private var virtualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Virtual pedal").font(Theme.labelFont)
            Text("The real firmware core running as a program (firmware/seed3/virtual/virtual_pedal) on \(app.settings.settings.virtualHost):\(app.settings.settings.virtualPort). Same protocol as Bluetooth, no hardware. Start it first; the app keeps retrying.")
                .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            Button {
                app.connectVirtual()
            } label: {
                Label("Connect to the virtual pedal", systemImage: "desktopcomputer").bigButton(fill: Theme.surfaceRaised, foreground: Theme.text)
            }
            .buttonStyle(.plain)
            .accessibilityHint("TCP \(app.settings.settings.virtualHost) port \(app.settings.settings.virtualPort); change it in Settings")
        }
        .card()
    }

    private var simulatorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No pedal yet?").font(Theme.labelFont)
            Text("The demo pedal is simulated inside the app: effects, moving knobs, footswitch events, uploads. Everything in the app works against it.")
                .font(Theme.captionFont).foregroundStyle(Theme.textDim)
            Button {
                app.startSimulator()
            } label: {
                Label("Use the demo pedal", systemImage: "play.circle.fill").bigButton(fill: Theme.surfaceRaised, foreground: Theme.text)
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    private func startScan() {
        #if canImport(CoreBluetooth)
        app.scanner.showAll = app.settings.settings.showAllDevices
        app.scanner.start()
        #endif
        scanning = true
    }

    private func stopScan() {
        #if canImport(CoreBluetooth)
        app.scanner.stop()
        #endif
        scanning = false
    }
}

#Preview {
    ConnectView()
        .environment(AppModel.preview(connection: .disconnected(reason: nil)))
        .preferredColorScheme(.dark)
}
