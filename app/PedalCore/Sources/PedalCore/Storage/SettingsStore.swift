import Foundation
import Observation

/// Everything the app remembers between launches, as one `settings.json`
/// (EFFECT_GRAPH.md "Storage on the phone"). Small on purpose; the pedal persists its
/// own state (footswitch mode, custom effects).
public struct AppSettings: Codable, Equatable, Sendable {
    /// Simulator (MockTransport) instead of Bluetooth. Defaults on so a first launch —
    /// and every launch without hardware — shows a working app.
    public var useSimulator = true
    public var lastDeviceID: UUID?
    public var lastDeviceName: String?
    public var reconnectPolicy = ReconnectPolicy.default
    /// Poll `ESP?` for bridge RSSI while connected.
    public var espPolling = true
    public var useICloud = false
    /// Scan list shows every BLE device, not just `BTPedal-*` / NUS advertisers.
    public var showAllDevices = false
    /// "auto" = on-device model when available, else fake; "fake" forces the canned backend.
    /// Raw `ComposerPreference` ("auto" / "onDevice" / "canned"; legacy "fake" = canned).
    public var composerBackend = "auto"
    public var composerPreference: ComposerPreference {
        get { ComposerPreference(stored: composerBackend) }
        set { composerBackend = newValue.rawValue }
    }
    /// Which slot "Try on pedal" loads into.
    public var composerSlot = Slot.b
    /// The user's saved knob maps, keyed by `"<fxA>-<fxB>"`, four `slot:param` / `-`
    /// tokens each. Re-sent after every `FX` because the firmware always re-applies its
    /// default map (vectors.json conventions); the app is the only map editor.
    public var knobMapPresets: [String: [String]] = [:]

    public init() {}

    /// Preset key for a pair of effect ids.
    public static func presetKey(fxA: Int, fxB: Int) -> String { "\(fxA)-\(fxB)" }

    // Tolerant decoding: a missing key keeps its default, so adding settings later never
    // throws away the file.
    enum CodingKeys: String, CodingKey {
        case useSimulator, lastDeviceID, lastDeviceName, reconnectPolicy, espPolling, useICloud,
             showAllDevices, composerBackend, composerSlot, knobMapPresets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        useSimulator = try c.decodeIfPresent(Bool.self, forKey: .useSimulator) ?? d.useSimulator
        lastDeviceID = try c.decodeIfPresent(UUID.self, forKey: .lastDeviceID)
        lastDeviceName = try c.decodeIfPresent(String.self, forKey: .lastDeviceName)
        reconnectPolicy = try c.decodeIfPresent(ReconnectPolicy.self, forKey: .reconnectPolicy) ?? d.reconnectPolicy
        espPolling = try c.decodeIfPresent(Bool.self, forKey: .espPolling) ?? d.espPolling
        useICloud = try c.decodeIfPresent(Bool.self, forKey: .useICloud) ?? d.useICloud
        showAllDevices = try c.decodeIfPresent(Bool.self, forKey: .showAllDevices) ?? d.showAllDevices
        composerBackend = try c.decodeIfPresent(String.self, forKey: .composerBackend) ?? d.composerBackend
        composerSlot = try c.decodeIfPresent(Slot.self, forKey: .composerSlot) ?? d.composerSlot
        knobMapPresets = try c.decodeIfPresent([String: [String]].self, forKey: .knobMapPresets) ?? [:]
    }
}

/// Loads `settings.json` at init and writes it after every `update`.
@MainActor
@Observable
public final class SettingsStore {
    public private(set) var settings: AppSettings
    public let url: URL
    public private(set) var lastError: String?

    /// `~/Library/Application Support/BTPedal/settings.json`.
    public static func defaultURL() -> URL {
        GraphLibrary.localFolder().deletingLastPathComponent().appendingPathComponent("settings.json")
    }

    public init(url: URL = SettingsStore.defaultURL()) {
        self.url = url
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = s
        } else {
            settings = AppSettings()
        }
    }

    /// In-memory store for previews and tests.
    public static func ephemeral(_ settings: AppSettings = AppSettings()) -> SettingsStore {
        let s = SettingsStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("btpedal-ephemeral-\(UUID().uuidString).json"))
        s.settings = settings
        return s
    }

    public func update(_ change: (inout AppSettings) -> Void) {
        var copy = settings
        change(&copy)
        guard copy != settings else { return }
        settings = copy
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(settings).write(to: url, options: .atomic)
            lastError = nil
        } catch {
            lastError = "Could not save settings: \(error.localizedDescription)"
        }
    }
}
