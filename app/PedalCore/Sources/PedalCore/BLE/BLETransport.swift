#if canImport(CoreBluetooth)
@preconcurrency import CoreBluetooth
import Foundation

/// CoreBluetooth `Transport` for the pedal's Nordic UART Service.
///
/// Design notes (why, not what):
///  * The `CBCentralManager` is created on first `connect()`, not at init, so merely
///    launching the app in simulator mode never triggers the Bluetooth permission prompt.
///  * All CoreBluetooth callbacks are delivered on the main queue and forwarded into this
///    `@MainActor` class through a small nonisolated proxy, which keeps strict
///    concurrency happy without locks.
///  * Lines are chunked to `maximumWriteValueLength`, using write-without-response when
///    the characteristic offers it (the ESP32 NUS does) and honouring
///    `canSendWriteWithoutResponse` back-pressure.
///  * Connecting is by peripheral identifier (remembered from the scan). If the system
///    no longer knows that identifier, we fall back to a short scan for it.
@MainActor
public final class BLETransport: Transport {

    public struct Options: Sendable {
        public var connectTimeout: TimeInterval = 12
        public var rssiInterval: TimeInterval = 3
        public init() {}
    }

    nonisolated public let displayName: String
    nonisolated public var consoleTag: String { "BLE" }
    nonisolated public let events: AsyncStream<TransportEvent>

    public let peripheralID: UUID
    private let options: Options
    private let channel = EventChannel()
    private var proxy: Proxy!
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var rxCharacteristic: CBCharacteristic?   // we write here
    private var txCharacteristic: CBCharacteristic?   // we subscribe here
    private var state: ConnectionState = .disconnected(reason: nil)
    private var wantConnection = false
    private var connectTimeoutWork: DispatchWorkItem?
    private var rssiTimer: Timer?
    private var outbound: [Data] = []
    private var awaitingWriteResponse = false

    nonisolated static let serviceUUID = CBUUID(string: PedalProtocol.NUS.service)
    nonisolated static let rxUUID = CBUUID(string: PedalProtocol.NUS.rx)
    nonisolated static let txUUID = CBUUID(string: PedalProtocol.NUS.tx)

    public init(peripheralID: UUID, name: String?, options: Options = Options()) {
        self.peripheralID = peripheralID
        self.displayName = name ?? "BTPedal"
        self.options = options
        self.events = channel.stream
        self.proxy = Proxy(owner: self)
    }

    // MARK: Transport

    public func connect() {
        guard case .disconnected = state else { return }
        wantConnection = true
        setState(.connecting)
        if central == nil {
            // Creating the manager asks the user for Bluetooth permission (iOS) and
            // reports the radio state asynchronously; we continue in handleCentralState.
            central = CBCentralManager(delegate: proxy, queue: .main)
        } else {
            beginConnectIfPoweredOn()
        }
        armConnectTimeout()
    }

    public func disconnect() {
        wantConnection = false
        tearDown(reason: nil)
    }

    public func send(_ data: Data) throws {
        guard state.isConnected, let peripheral, let rx = rxCharacteristic else {
            throw TransportError.notConnected
        }
        let type: CBCharacteristicWriteType = rx.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let mtu = max(1, peripheral.maximumWriteValueLength(for: type))
        var offset = 0
        while offset < data.count {
            let end = min(offset + mtu, data.count)
            outbound.append(data.subdata(in: offset..<end))
            offset = end
        }
        flushOutbound()
    }

    // MARK: Connection steps

    private func beginConnectIfPoweredOn() {
        guard let central, wantConnection else { return }
        switch central.state {
        case .poweredOn:
            if let known = central.retrievePeripherals(withIdentifiers: [peripheralID]).first {
                attach(known)
                central.connect(known, options: nil)
            } else {
                // Not in the system cache any more: find it again by identifier.
                channel.send(.diagnostic("peripheral not cached; scanning for it"))
                central.scanForPeripherals(withServices: nil, options: nil)
            }
        case .poweredOff:
            tearDown(reason: "Bluetooth is off")
        case .unauthorized:
            tearDown(reason: "Bluetooth permission denied — allow it in Settings")
        case .unsupported:
            tearDown(reason: "this device has no Bluetooth LE")
        case .resetting, .unknown:
            break // wait for the next state update
        @unknown default:
            break
        }
    }

    private func attach(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = proxy
    }

    private func armConnectTimeout() {
        connectTimeoutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state.isConnecting else { return }
            self.tearDown(reason: "connect timed out")
        }
        connectTimeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + options.connectTimeout, execute: work)
    }

    private func becameReady() {
        connectTimeoutWork?.cancel()
        connectTimeoutWork = nil
        outbound.removeAll()
        awaitingWriteResponse = false
        setState(.connected)
        peripheral?.readRSSI()
        rssiTimer?.invalidate()
        rssiTimer = Timer.scheduledTimer(withTimeInterval: options.rssiInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.peripheral?.readRSSI()
            }
        }
    }

    /// Common exit path: cancel everything, report the final state once.
    private func tearDown(reason: String?) {
        connectTimeoutWork?.cancel()
        connectTimeoutWork = nil
        rssiTimer?.invalidate()
        rssiTimer = nil
        outbound.removeAll()
        awaitingWriteResponse = false
        central?.stopScan()
        if let p = peripheral, let central, p.state != .disconnected {
            central.cancelPeripheralConnection(p)
        }
        rxCharacteristic = nil
        txCharacteristic = nil
        if case .disconnected = state { return }
        setState(.disconnected(reason: reason))
    }

    private func setState(_ s: ConnectionState) {
        state = s
        channel.send(.state(s))
    }

    // MARK: Writes

    private func flushOutbound() {
        guard let peripheral, let rx = rxCharacteristic else { return }
        let withoutResponse = rx.properties.contains(.writeWithoutResponse)
        while let chunk = outbound.first {
            if withoutResponse {
                guard peripheral.canSendWriteWithoutResponse else { return } // resumes in peripheralIsReady
                peripheral.writeValue(chunk, for: rx, type: .withoutResponse)
            } else {
                guard !awaitingWriteResponse else { return } // resumes in didWriteValue
                awaitingWriteResponse = true
                peripheral.writeValue(chunk, for: rx, type: .withResponse)
            }
            outbound.removeFirst()
        }
    }

    // MARK: Callbacks (forwarded from Proxy, already on the main actor)

    fileprivate func handleCentralState(_ central: CBCentralManager) {
        beginConnectIfPoweredOn()
    }

    fileprivate func handleDiscovered(_ p: CBPeripheral) {
        guard p.identifier == peripheralID, let central else { return }
        central.stopScan()
        attach(p)
        central.connect(p, options: nil)
    }

    fileprivate func handleConnected(_ p: CBPeripheral) {
        p.discoverServices([Self.serviceUUID])
    }

    fileprivate func handleFailedToConnect(_ p: CBPeripheral, error: Error?) {
        tearDown(reason: error?.localizedDescription ?? "failed to connect")
    }

    fileprivate func handleDisconnected(_ p: CBPeripheral, error: Error?) {
        let reason: String? = wantConnection ? (error?.localizedDescription ?? "link lost") : nil
        tearDown(reason: reason)
    }

    fileprivate func handleServices(_ p: CBPeripheral, error: Error?) {
        if let error {
            tearDown(reason: "service discovery failed: \(error.localizedDescription)")
            return
        }
        guard let service = p.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            tearDown(reason: "device has no Nordic UART service")
            return
        }
        p.discoverCharacteristics([Self.rxUUID, Self.txUUID], for: service)
    }

    fileprivate func handleCharacteristics(_ p: CBPeripheral, service: CBService, error: Error?) {
        if let error {
            tearDown(reason: "characteristic discovery failed: \(error.localizedDescription)")
            return
        }
        for c in service.characteristics ?? [] {
            if c.uuid == Self.rxUUID { rxCharacteristic = c }
            if c.uuid == Self.txUUID { txCharacteristic = c }
        }
        guard rxCharacteristic != nil, let tx = txCharacteristic else {
            tearDown(reason: "UART characteristics missing")
            return
        }
        p.setNotifyValue(true, for: tx)
    }

    fileprivate func handleNotifyState(_ p: CBPeripheral, characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.txUUID else { return }
        if let error {
            tearDown(reason: "could not subscribe: \(error.localizedDescription)")
            return
        }
        if characteristic.isNotifying, state.isConnecting {
            becameReady()
        } else if !characteristic.isNotifying, state.isConnected {
            tearDown(reason: "notifications stopped")
        }
    }

    fileprivate func handleValue(_ p: CBPeripheral, characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.txUUID else { return }
        if let error {
            channel.send(.diagnostic("read error: \(error.localizedDescription)"))
            return
        }
        if let value = characteristic.value, !value.isEmpty {
            channel.send(.data(value))
        }
    }

    fileprivate func handleWrote(_ p: CBPeripheral, error: Error?) {
        awaitingWriteResponse = false
        if let error {
            channel.send(.diagnostic("write failed: \(error.localizedDescription)"))
            outbound.removeAll()
            return
        }
        flushOutbound()
    }

    fileprivate func handleReadyToWrite(_ p: CBPeripheral) {
        flushOutbound()
    }

    fileprivate func handleRSSI(_ p: CBPeripheral, rssi: NSNumber, error: Error?) {
        guard error == nil else { return }
        channel.send(.rssi(rssi.intValue))
    }

    // MARK: Proxy

    /// Nonisolated CoreBluetooth delegate. Callbacks arrive on the main queue (we asked
    /// for it), so hopping onto the main actor is an assertion, not a dispatch.
    private final class Proxy: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
        unowned let owner: BLETransport

        init(owner: BLETransport) {
            self.owner = owner
        }

        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            MainActor.assumeIsolated { owner.handleCentralState(central) }
        }

        func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                            advertisementData: [String: Any], rssi RSSI: NSNumber) {
            MainActor.assumeIsolated { owner.handleDiscovered(peripheral) }
        }

        func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
            MainActor.assumeIsolated { owner.handleConnected(peripheral) }
        }

        func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
            MainActor.assumeIsolated { owner.handleFailedToConnect(peripheral, error: error) }
        }

        func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
            MainActor.assumeIsolated { owner.handleDisconnected(peripheral, error: error) }
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
            MainActor.assumeIsolated { owner.handleServices(peripheral, error: error) }
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
            MainActor.assumeIsolated { owner.handleCharacteristics(peripheral, service: service, error: error) }
        }

        func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
            MainActor.assumeIsolated { owner.handleNotifyState(peripheral, characteristic: characteristic, error: error) }
        }

        func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
            MainActor.assumeIsolated { owner.handleValue(peripheral, characteristic: characteristic, error: error) }
        }

        func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
            MainActor.assumeIsolated { owner.handleWrote(peripheral, error: error) }
        }

        func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
            MainActor.assumeIsolated { owner.handleReadyToWrite(peripheral) }
        }

        func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
            MainActor.assumeIsolated { owner.handleRSSI(peripheral, rssi: RSSI, error: error) }
        }
    }
}
#endif
