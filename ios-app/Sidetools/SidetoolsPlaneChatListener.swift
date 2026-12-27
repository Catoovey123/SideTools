import SwiftUI
import CoreBluetooth

/// PlaneChat Listener: overhear every PlaneChat frame nearby, even ones
/// not addressed to you. BLE GATT is not broadcast, so this connects to
/// every discovered PlaneChat device and subscribes to its outbox, and
/// also advertises the PlaneChat service to catch inbox writes.
/// Plaintext envelopes are decoded; anything not readable as plaintext
/// JSON is shown as ciphertext/hex — no decryption is claimed.
struct SidetoolsPlaneChatListener: View {
    @StateObject private var listener = PlaneChatListenerEngine()
    @State private var rawSelection: PlaneChatOverheard?
    var body: some View {
        SidetoolsPage(title: "PlaneChat Listener") {
            SidetoolsSection(title: "Listen") {
                Text(listener.status).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(listener.listening ? "Stop" : "Start listening") {
                        listener.listening ? listener.stop() : listener.start()
                    }.buttonStyle(.borderedProminent)
                    Button("Clear") { listener.clear() }.buttonStyle(.bordered)
                    if !listener.items.isEmpty {
                        ShareLink(item: listener.exportText()) { Label("Export", systemImage: "square.and.arrow.up") }
                    }
                }
                Text("Shows all PlaneChat messages overheard nearby, even if not sent to you. Encrypted/private content is only readable if it's plaintext or you know the key — otherwise ciphertext is shown as-is.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Overheard (\(listener.items.count))") {
                if listener.items.isEmpty {
                    Text("Nothing yet. Start listening near PlaneChat devices.").foregroundStyle(.secondary)
                }
                ForEach(listener.items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.sender).font(.headline)
                            Image(systemName: "arrow.right").font(.caption)
                            Text(item.recipient).font(.subheadline)
                            Spacer()
                            Text(item.time, style: .time).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(item.body).font(.callout)
                        HStack {
                            Text(item.kind).font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Button("Raw frame") { rawSelection = item }.font(.caption)
                        }
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
        .sheet(item: $rawSelection) { item in
            NavigationStack {
                ScrollView {
                    Text(item.rawHex).font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled).padding()
                }
                .navigationTitle("Raw frame")
                .toolbar { Button("Copy") { sidetoolsCopy(item.rawHex) } }
            }
        }
        .onDisappear { listener.stop() }
    }
}

struct PlaneChatOverheard: Identifiable {
    let id = UUID()
    var sender: String
    var recipient: String
    var time: Date
    var body: String
    var kind: String
    var rawHex: String
}

final class PlaneChatListenerEngine: NSObject, ObservableObject,
    CBCentralManagerDelegate, CBPeripheralDelegate, CBPeripheralManagerDelegate {
    @Published var listening = false
    @Published var status = "Idle"
    @Published var items: [PlaneChatOverheard] = []

    private var central: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var reassemblers: [UUID: PlaneChatEnvelopeReassembler] = [:]
    private let serviceUUID = CBUUID(string: PlaneChatProtocol.serviceUUID)
    private let inboxUUID = CBUUID(string: PlaneChatProtocol.inboxUUID)
    private let outboxUUID = CBUUID(string: PlaneChatProtocol.outboxUUID)

    func start() {
        listening = true
        status = "Scanning for PlaneChat devices…"
        central = CBCentralManager(delegate: self, queue: .main)
        peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
    }
    func stop() {
        listening = false
        status = "Stopped"
        central?.stopScan()
        for p in peripherals.values { central?.cancelPeripheralConnection(p) }
        peripherals.removeAll()
        peripheralManager?.stopAdvertising()
    }
    func clear() { items.removeAll() }
    func exportText() -> String {
        items.map { "[\($0.time)] \($0.sender) -> \($0.recipient) (\($0.kind)): \($0.body)\nraw: \($0.rawHex)" }
            .joined(separator: "\n\n")
    }

    // MARK: Central — connect to everyone, subscribe to outbox
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard listening else { return }
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: [serviceUUID],
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        } else { status = "Bluetooth state: \(central.state.rawValue)" }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if peripherals[peripheral.identifier] == nil {
            peripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
            status = "Listening — \(peripherals.count) device(s) nearby"
        }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        peripherals[peripheral.identifier] = nil
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] where s.uuid == serviceUUID {
            peripheral.discoverCharacteristics([inboxUUID, outboxUUID], for: s)
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.uuid == outboxUUID {
            peripheral.setNotifyValue(true, for: c)
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let v = characteristic.value { ingest(v, source: peripheral.identifier, via: peripheral.name ?? "device") }
    }

    // MARK: Peripheral — catch inbox writes addressed to anyone nearby
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard listening, peripheral.state == .poweredOn else { return }
        let inbox = CBMutableCharacteristic(type: inboxUUID, properties: [.write, .writeWithoutResponse],
                                            value: nil, permissions: [.writeable])
        let outbox = CBMutableCharacteristic(type: outboxUUID, properties: [.notify],
                                             value: nil, permissions: [.readable])
        let service = CBMutableService(type: serviceUUID, primary: true)
        service.characteristics = [inbox, outbox]
        peripheral.add(service)
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
                                     CBAdvertisementDataLocalNameKey: "PlaneChat Listener"])
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for r in requests {
            if let v = r.value { ingest(v, source: r.central.identifier, via: "inbox write") }
            peripheral.respond(to: r, withResult: .success)
        }
    }

    // MARK: Decode
    private func ingest(_ data: Data, source: UUID, via: String) {
        let rawHex = data.map { String(format: "%02x", $0) }.joined()
        guard let frame = try? PlaneChatWire.decode(data) else {
            add(sender: via, recipient: "?", body: "Undecodable frame (ciphertext/raw)", kind: "raw", rawHex: rawHex)
            return
        }
        let reassembler = reassemblers[source] ?? PlaneChatEnvelopeReassembler()
        reassemblers[source] = reassembler
        guard let assembled = reassembler.ingest(frame) else { return } // waiting for chunks
        decodeEnvelope(assembled.envelope, type: assembled.type, via: via, rawHex: rawHex)
    }
    private func decodeEnvelope(_ envelope: Data, type: PlaneChatFrameType, via: String, rawHex: String) {
        let decoder = JSONDecoder()
        switch type {
        case .chat:
            if let chat = try? decoder.decode(PlaneChatChatEnvelope.self, from: envelope) {
                add(sender: chat.from?.name ?? chat.from?.peerId ?? via,
                    recipient: chat.to ?? "everyone",
                    body: chat.text, kind: "chat", rawHex: rawHex)
                return
            }
        case .hello, .welcome:
            if let hello = try? decoder.decode(PlaneChatHelloEnvelope.self, from: envelope) {
                add(sender: hello.name, recipient: "nearby",
                    body: "\(hello.kind) from \(hello.app)", kind: hello.kind, rawHex: rawHex)
                return
            }
        case .typing:
            if let typing = try? decoder.decode(PlaneChatTypingEnvelope.self, from: envelope) {
                add(sender: typing.from?.name ?? via, recipient: typing.to ?? "?",
                    body: typing.typing ? "typing…" : "stopped typing", kind: "typing", rawHex: rawHex)
                return
            }
        default: break
        }
        // Not plaintext JSON we can read: show ciphertext, don't claim decrypt.
        let text = String(data: envelope, encoding: .utf8)
        add(sender: via, recipient: "?",
            body: text ?? "Ciphertext: \(envelope.map { String(format: "%02x", $0) }.joined())",
            kind: "\(type)", rawHex: rawHex)
    }
    private func add(sender: String, recipient: String, body: String, kind: String, rawHex: String) {
        DispatchQueue.main.async {
            self.items.insert(PlaneChatOverheard(sender: sender, recipient: recipient,
                time: Date(), body: body, kind: kind, rawHex: rawHex), at: 0)
            if self.items.count > 500 { self.items.removeLast(self.items.count - 500) }
        }
    }
}
