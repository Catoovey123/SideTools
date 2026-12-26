// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation
import CoreBluetooth

/// CoreBluetooth, both roles at once (native apps may be peripheral +
/// central and talk phone-to-phone where the OS allows):
/// - Peripheral: advertises the PlaneChat service, receives frames on the
///   inbox characteristic, pushes frames on the outbox (notify).
/// - Central: scans for the service, connects, writes frames to the
///   peer's inbox, subscribes to the peer's outbox.
/// Background behaviour is whatever the OS allows — iOS restricts
/// background advertising/scanning, so keep the app open on the plane.
final class PlaneChatBluetoothService: NSObject {
    var onFrameData: ((Data) -> Void)?
    var onPeerSeen: ((_ rssi: Int) -> Void)?
    var onLinkChange: ((_ connected: Bool) -> Void)?
    var onStateChange: ((String) -> Void)?
    /// Advertised "PlaneChat Relay" seen / its link dropped. The
    /// model turns this into Settings relay status; connecting is
    /// the same automatic scan/connect as any PlaneChat peripheral.
    var onRelayAdvertised: (() -> Void)?
    var onRelayGone: (() -> Void)?
    private var relayPeripheralIDs: Set<UUID> = []

    // Created lazily in start(): merely creating a CoreBluetooth
    // manager triggers the system Bluetooth permission prompt, and
    // that prompt belongs in onboarding step 2 (after the user has
    // chosen a name and tapped "Allow Bluetooth & connect"), not at
    // first launch over the profile sheet.
    private var central: CBCentralManager?
    private var peripheral: CBPeripheralManager?
    private var inboxChar: CBMutableCharacteristic?
    private var outboxChar: CBMutableCharacteristic?
    private var centrals: [CBCentral] = []
    private var links: [UUID: CBPeripheral] = [:]
    private var remoteInbox: [UUID: CBCharacteristic] = [:]
    private var displayName = "PlaneChat"
    /// Off until the profile sheet is saved (and after Erase
    /// everything): delegate state callbacks must not scan/advertise
    /// a name the user has not chosen.
    private var enabled = false
    private let serviceUUID = CBUUID(string: PlaneChatProtocol.serviceUUID)
    private let inboxUUID = CBUUID(string: PlaneChatProtocol.inboxUUID)
    private let outboxUUID = CBUUID(string: PlaneChatProtocol.outboxUUID)

    func start(displayName: String) {
        enabled = true
        self.displayName = displayName
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        }
        if peripheral == nil {
            peripheral = CBPeripheralManager(delegate: self, queue: .main)
        }
        if central?.state == .poweredOn { scan() }
        if peripheral?.state == .poweredOn { advertise() }
    }

    /// Name edited in the profile sheet: re-advertise under the new
    /// local name. The service/characteristics are reused (see
    /// advertise()), so subscribed centrals keep their link; the model
    /// also re-hellos so connected peers update at once.
    func updateDisplayName(_ name: String) {
        displayName = name
        guard let peripheral, peripheral.state == .poweredOn else { return }
        peripheral.stopAdvertising()
        advertise()
    }

    func stop() {
        enabled = false
        central?.stopScan()
        peripheral?.stopAdvertising()
        for link in links.values { central?.cancelPeripheralConnection(link) }
    }

    private func scan() {
        guard enabled, let central else { return }
        central.scanForPeripherals(withServices: [serviceUUID],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func advertise() {
        guard enabled, let peripheral else { return }
        // Build the service once; re-advertising for a name change must
        // not replace the characteristics centrals are subscribed to.
        if inboxChar == nil || outboxChar == nil {
            let inbox = CBMutableCharacteristic(type: inboxUUID,
                                                properties: [.write, .writeWithoutResponse],
                                                value: nil, permissions: [.writeable])
            let outbox = CBMutableCharacteristic(type: outboxUUID, properties: [.notify],
                                                 value: nil, permissions: [.readable])
            inboxChar = inbox
            outboxChar = outbox
            let service = CBMutableService(type: serviceUUID, primary: true)
            service.characteristics = [inbox, outbox]
            peripheral.removeAllServices()
            peripheral.add(service)
        }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: displayName,
        ])
    }

    /// Largest frame we can receive as a central (ATT payload = MTU - 3),
    /// advertised as maxFrame in hello. iOS typically gives 182.
    var receiveMaxFrame: Int {
        let lengths = links.values.filter { $0.state == .connected }
            .map { $0.maximumWriteValueLength(for: .withResponse) }
        return max(PlaneChatProtocol.defaultMaxFrame, lengths.min() ?? 182)
    }

    /// Send already-framed bytes over every live link. Returns true if at
    /// least one link accepted them.
    @discardableResult
    func send(frames: [Data]) -> Bool {
        var sent = false
        for (id, link) in links where link.state == .connected {
            guard let inbox = remoteInbox[id] else { continue }
            for frame in frames { link.writeValue(frame, for: inbox, type: .withResponse) }
            sent = true
        }
        if !centrals.isEmpty, let peripheral, let outboxChar {
            for frame in frames {
                if peripheral.updateValue(frame, for: outboxChar, onSubscribedCentrals: centrals) {
                    sent = true
                }
            }
        }
        return sent
    }

    var hasAnyLink: Bool {
        !centrals.isEmpty || links.values.contains { $0.state == .connected }
    }
}

extension PlaneChatBluetoothService {
    /// Plain-words status for onboarding step 2, the Nearby pill and
    /// Settings. Denied permission and Bluetooth-off need different
    /// fixes, so they must not collapse into one "unavailable".
    static func statusText(for state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "Bluetooth on"
        case .poweredOff: return "Bluetooth is off"
        case .unauthorized:
            return "Bluetooth permission denied — allow it in Settings"
        case .unsupported: return "Bluetooth LE isn't supported here"
        case .resetting: return "Bluetooth restarting…"
        case .unknown: return "Starting Bluetooth…"
        @unknown default: return "Bluetooth unavailable"
        }
    }
}

extension PlaneChatBluetoothService: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ manager: CBCentralManager) {
        onStateChange?(Self.statusText(for: manager.state))
        if manager.state == .poweredOn { scan() }
    }
    func centralManager(_ manager: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey]
            as? String
        if localName == PlaneChatProtocol.relayDeviceName
            || peripheral.name == PlaneChatProtocol.relayDeviceName {
            relayPeripheralIDs.insert(peripheral.identifier)
            onRelayAdvertised?()
        }
        onPeerSeen?(RSSI.intValue)
        if links[peripheral.identifier] == nil {
            links[peripheral.identifier] = peripheral
            peripheral.delegate = self
            manager.connect(peripheral, options: nil)
        }
    }
    func centralManager(_ manager: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }
    func centralManager(_ manager: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        remoteInbox[peripheral.identifier] = nil
        links[peripheral.identifier] = nil
        if relayPeripheralIDs.remove(peripheral.identifier) != nil {
            onRelayGone?()
        }
        onLinkChange?(false)
    }
    func centralManager(_ manager: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        links[peripheral.identifier] = nil
        onLinkChange?(false)
    }
}

extension PlaneChatBluetoothService: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] where service.uuid == serviceUUID {
            peripheral.discoverCharacteristics([inboxUUID, outboxUUID], for: service)
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == inboxUUID { remoteInbox[peripheral.identifier] = characteristic }
            if characteristic.uuid == outboxUUID { peripheral.setNotifyValue(true, for: characteristic) }
        }
        onLinkChange?(true) // link usable: model sends hello + flushes queue
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let value = characteristic.value { onFrameData?(value) }
    }
}

extension PlaneChatBluetoothService: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ manager: CBPeripheralManager) {
        onStateChange?(Self.statusText(for: manager.state))
        if manager.state == .poweredOn { advertise() }
    }
    func peripheralManager(_ manager: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            if let value = request.value { onFrameData?(value) }
            manager.respond(to: request, withResult: .success)
        }
    }
    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        if !centrals.contains(where: { $0.identifier == central.identifier }) {
            centrals.append(central)
        }
        onLinkChange?(true)
    }
    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        centrals.removeAll { $0.identifier == central.identifier }
        onLinkChange?(false)
    }
}
