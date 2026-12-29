#if canImport(CoreBluetooth)
@preconcurrency import CoreBluetooth
import Foundation
import Observation

/// A pedal seen while scanning.
public struct DiscoveredPedal: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let name: String
    public var rssi: Int
    /// Advertised the Nordic UART service UUID (the bridge does; nRF Connect's UART demo
    /// does; a random headset does not).
    public var advertisesNUS: Bool
    public var lastSeen: Date

    public var looksLikePedal: Bool { advertisesNUS || name.hasPrefix(PedalProtocol.NUS.namePrefix) }
}

/// Scans for `BTPedal-*` / NUS advertisers. Creates its `CBCentralManager` only when
/// scanning starts, so simulator-only use never triggers the Bluetooth prompt.
@MainActor
@Observable
public final class BLEScanner {

    public enum RadioState: Equatable, Sendable {
        case unknown, poweredOn, poweredOff, unauthorized, unsupported

        public var message: String? {
            switch self {
            case .unknown, .poweredOn: return nil
            case .poweredOff: return "Bluetooth is off."
            case .unauthorized: return "Bluetooth permission was denied. Allow it in Settings → Privacy → Bluetooth."
            case .unsupported: return "This device has no Bluetooth LE."
            }
        }
    }

    public private(set) var devices: [DiscoveredPedal] = []
    public private(set) var isScanning = false
    public private(set) var radio: RadioState = .unknown
    /// Show every device, not only pedal-looking ones (debug aid).
    public var showAll = false

    private var central: CBCentralManager?
    private var proxy: Proxy!
    private var wantScan = false
    private var pruneTask: Task<Void, Never>?

    nonisolated static let serviceUUID = CBUUID(string: PedalProtocol.NUS.service)

    public init() {
        proxy = Proxy(owner: self)
    }

    public func start() {
        wantScan = true
        if central == nil {
            central = CBCentralManager(delegate: proxy, queue: .main)
        } else {
            beginIfPossible()
        }
        pruneTask?.cancel()
        pruneTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                // Drop devices not heard from in 10 s so the list reflects what is on.
                let cutoff = Date().addingTimeInterval(-10)
                self.devices.removeAll { $0.lastSeen < cutoff }
            }
        }
    }

    public func stop() {
        wantScan = false
        pruneTask?.cancel()
        pruneTask = nil
        central?.stopScan()
        isScanning = false
    }

    public var visibleDevices: [DiscoveredPedal] {
        let list = showAll ? devices : devices.filter(\.looksLikePedal)
        return list.sorted { a, b in
            if a.looksLikePedal != b.looksLikePedal { return a.looksLikePedal }
            return a.rssi > b.rssi
        }
    }

    private func beginIfPossible() {
        guard let central, wantScan else { return }
        switch central.state {
        case .poweredOn:
            radio = .poweredOn
            // Scan without a service filter: the bridge may not put the 128-bit NUS UUID
            // in its advertisement, and the name prefix is enough to find it in the
            // foreground. Duplicates on, so RSSI keeps updating.
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            isScanning = true
        case .poweredOff:
            radio = .poweredOff
            isScanning = false
        case .unauthorized:
            radio = .unauthorized
            isScanning = false
        case .unsupported:
            radio = .unsupported
            isScanning = false
        case .resetting, .unknown:
            radio = .unknown
        @unknown default:
            radio = .unknown
        }
    }

    fileprivate func handleState() {
        beginIfPossible()
    }

    fileprivate func handleDiscovery(_ peripheral: CBPeripheral, advertisement: [String: Any], rssi: Int) {
        let advertisedName = advertisement[CBAdvertisementDataLocalNameKey] as? String
        let name = advertisedName ?? peripheral.name ?? "Unnamed"
        let services = advertisement[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let nus = services.contains(Self.serviceUUID)
        if let i = devices.firstIndex(where: { $0.id == peripheral.identifier }) {
            devices[i].rssi = rssi
            devices[i].lastSeen = Date()
            if nus { devices[i].advertisesNUS = true }
        } else {
            devices.append(DiscoveredPedal(id: peripheral.identifier, name: name, rssi: rssi,
                                           advertisesNUS: nus, lastSeen: Date()))
        }
    }

    private final class Proxy: NSObject, CBCentralManagerDelegate {
        unowned let owner: BLEScanner

        init(owner: BLEScanner) {
            self.owner = owner
        }

        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            MainActor.assumeIsolated { owner.handleState() }
        }

        func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                            advertisementData: [String: Any], rssi RSSI: NSNumber) {
            // 127 means "unavailable" per the Bluetooth spec; skip those readings.
            let value = RSSI.intValue
            MainActor.assumeIsolated {
                owner.handleDiscovery(peripheral, advertisement: advertisementData, rssi: value == 127 ? -100 : value)
            }
        }
    }
}
#endif
