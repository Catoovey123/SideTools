import SwiftUI
import CoreBluetooth
import CommonCrypto

/// PlaneChat Listener: overhear every PlaneChat frame nearby, even ones
/// not addressed to you. BLE GATT is not broadcast, so this connects to
/// every discovered PlaneChat device and subscribes to its outbox, and
/// also advertises the PlaneChat service to catch inbox writes.
/// Plaintext envelopes are decoded; anything not readable as plaintext
/// JSON is shown as ciphertext/hex. A known private key (exactly 6
/// letters/numbers, case-sensitive, as in current PlaneChat) can be
/// entered: PlaneChat's key is an auth proof, not message encryption
/// (chat text is plaintext on the radio), so the key is used with the
/// existing PBKDF2/proof crypto to verify overheard private messages
/// and mark the ones that match. It is stored only in the Keychain
/// (this device only) and can be cleared.
struct SidetoolsPlaneChatListener: View {
    @StateObject private var listener = PlaneChatListenerEngine()
    @State private var rawSelection: PlaneChatOverheard?
    @State private var keyEntry = ""
    var body: some View {
        SidetoolsPage(title: "PlaneChat Listener") {
            SidetoolsSection(title: "Listen") {
                Toggle(isOn: Binding(get: { listener.listening },
                                     set: { $0 ? listener.start() : listener.stop() })) {
                    Label(listener.listening ? "Listening" : "Not listening",
                          systemImage: listener.listening ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                        .font(.headline)
                }
                .toggleStyle(.switch)
                .tint(.green)
                Text(listener.status).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Clear") { listener.clear() }.buttonStyle(.bordered)
                    if !listener.items.isEmpty {
                        ShareLink(item: listener.exportText()) { Label("Export", systemImage: "square.and.arrow.up") }
                    }
                }
                Text("Shows all PlaneChat messages overheard nearby, even if not sent to you. Private messages carry a proof made from the recipient's key — enter a key you know below and matching messages are marked verified.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Known private key") {
                if listener.hasKnownKey {
                    HStack {
                        Label("Key saved in Keychain", systemImage: "key.fill")
                            .font(.callout)
                        Spacer()
                        Button("Clear key", role: .destructive) {
                            listener.clearKnownKey()
                            keyEntry = ""
                        }.buttonStyle(.bordered)
                    }
                }
                HStack {
                    SecureField("6-character key (case sensitive)", text: $keyEntry)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button(listener.hasKnownKey ? "Replace" : "Save key") {
                        if listener.setKnownKey(keyEntry) { keyEntry = "" }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!PlaneChatListenerEngine.isValidKnownKey(keyEntry))
                }
                if let feedback = listener.keyFeedback {
                    Text(feedback).font(.caption).foregroundStyle(.secondary)
                }
                Text("Exactly 6 letters/numbers, case sensitive. Stored only in this device's Keychain, never sent anywhere. Clear removes it from memory and Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Overheard (\(listener.items.count))") {
                if listener.items.isEmpty {
                    Text("Nothing yet. Turn listening on near PlaneChat devices. Overheard messages are saved on this device for 72 hours — turn Keep on to save one for good.").foregroundStyle(.secondary)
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
                        if let keyStatus = item.keyStatus {
                            Label(keyStatus, systemImage: item.keyVerified == true ? "lock.open.fill" : "lock.fill")
                                .font(.caption)
                                .foregroundStyle(item.keyVerified == true ? Color.green : Color.secondary)
                        }
                        HStack {
                            Text(item.kind).font(.caption2).foregroundStyle(.secondary)
                            Toggle(isOn: Binding(get: { item.kept },
                                                 set: { listener.setKept(item.id, $0) })) {
                                Label("Keep", systemImage: item.kept ? "bookmark.fill" : "bookmark")
                                    .font(.caption)
                            }
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .fixedSize()
                            Spacer()
                            Button("Raw frame") { rawSelection = item }.font(.caption)
                        }
                        if item.kept {
                            Text("Kept — won't be deleted after 72 hours")
                                .font(.caption2).foregroundStyle(.secondary)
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

struct PlaneChatOverheard: Identifiable, Codable {
    var id = UUID()
    var sender: String
    var recipient: String
    var time: Date
    var body: String
    var kind: String
    var rawHex: String
    /// Private-key proof carried by the envelope, if any, plus the
    /// context it was made over — kept so entering/clearing a known
    /// key (or a later hello) can re-check already-overheard items.
    var authProof: String?
    var authTargetPeerId: String?
    var authSenderPeerId: String?
    var authChatId: String?
    var keyVerified: Bool?
    var keyStatus: String?
    /// Kept messages are exempt from the 72-hour pruning.
    var kept: Bool = false
}

extension PlaneChatOverheard {
    // Custom decoding so saves from before `kept` existed still load
    // (missing key defaults to false). Memberwise init is preserved
    // because this lives in an extension.
    enum CodingKeys: String, CodingKey {
        case id, sender, recipient, time, body, kind, rawHex
        case authProof, authTargetPeerId, authSenderPeerId, authChatId
        case keyVerified, keyStatus, kept
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sender = try c.decode(String.self, forKey: .sender)
        recipient = try c.decode(String.self, forKey: .recipient)
        time = try c.decode(Date.self, forKey: .time)
        body = try c.decode(String.self, forKey: .body)
        kind = try c.decode(String.self, forKey: .kind)
        rawHex = try c.decode(String.self, forKey: .rawHex)
        authProof = try c.decodeIfPresent(String.self, forKey: .authProof)
        authTargetPeerId = try c.decodeIfPresent(String.self, forKey: .authTargetPeerId)
        authSenderPeerId = try c.decodeIfPresent(String.self, forKey: .authSenderPeerId)
        authChatId = try c.decodeIfPresent(String.self, forKey: .authChatId)
        keyVerified = try c.decodeIfPresent(Bool.self, forKey: .keyVerified)
        keyStatus = try c.decodeIfPresent(String.self, forKey: .keyStatus)
        kept = try c.decodeIfPresent(Bool.self, forKey: .kept) ?? false
    }
}

final class PlaneChatListenerEngine: NSObject, ObservableObject,
    CBCentralManagerDelegate, CBPeripheralDelegate, CBPeripheralManagerDelegate {
    @Published var listening = false
    @Published var status = "Idle"
    @Published var items: [PlaneChatOverheard] = []
    @Published var hasKnownKey = false
    @Published var keyFeedback: String?

    private var knownKey: String?
    private var privateInfoByPeerId: [String: PlaneChatPrivateInfo] = [:]
    private static let knownKeyAccount = "listener-known-private-key"

    private static var savedItemsURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("PlaneChatListener", isDirectory: true)
            .appendingPathComponent("overheard.json")
    }
    /// Kept messages never expire; others are deleted after 72 hours.
    /// Non-kept are also capped at the newest 500 so kept items are
    /// never pushed out by volume.
    private static func retained(_ items: [PlaneChatOverheard]) -> [PlaneChatOverheard] {
        let cutoff = Date().addingTimeInterval(-72*3600)
        var nonKept = 0
        return items.filter { item in
            if item.kept { return true }
            guard item.time >= cutoff else { return false }
            nonKept += 1
            return nonKept <= 500
        }
    }
    private func saveItems() {
        guard let url = Self.savedItemsURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Self.retained(items))
            try data.write(to: url, options: .atomic)
        } catch { status = "Could not save overheard messages: \(error.localizedDescription)" }
    }
    private func loadItems() {
        guard let url = Self.savedItemsURL,
              let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode([PlaneChatOverheard].self, from: data)
        else { return }
        items = Self.retained(saved)
        reevaluateKeyStatus()
    }

    override init() {
        super.init()
        if let data = PlaneChatKeychainStore.load(account: Self.knownKeyAccount),
           let saved = String(data: data, encoding: .utf8),
           Self.isValidKnownKey(saved) {
            knownKey = saved
            hasKnownKey = true
        }
        loadItems()
    }

    /// Current PlaneChat key format: exactly 6 letters/numbers,
    /// case-sensitive (never normalised).
    static func isValidKnownKey(_ key: String) -> Bool {
        key.count == 6 && key.allSatisfy { ch in
            guard let value = ch.asciiValue else { return false }
            return (48...57).contains(value) || (65...90).contains(value)
                || (97...122).contains(value)
        }
    }

    @discardableResult
    func setKnownKey(_ key: String) -> Bool {
        guard Self.isValidKnownKey(key) else {
            keyFeedback = "Enter exactly 6 letters/numbers — case sensitive."
            return false
        }
        knownKey = key
        hasKnownKey = true
        PlaneChatKeychainStore.save(Data(key.utf8), account: Self.knownKeyAccount)
        reevaluateKeyStatus()
        let matched = items.filter { $0.keyVerified == true }.count
        keyFeedback = matched > 0
            ? "Key saved. \(matched) overheard message(s) verified with it."
            : "Key saved. Matching private messages will be marked verified."
        return true
    }

    func clearKnownKey() {
        knownKey = nil
        hasKnownKey = false
        PlaneChatKeychainStore.delete(account: Self.knownKeyAccount)
        reevaluateKeyStatus()
        keyFeedback = "Key cleared from memory and Keychain."
    }

    /// PBKDF2-HMAC-SHA256 exactly as PlaneChatPrivateKey.verifier,
    /// but without its legacy uppercase normalisation — current
    /// 6-character keys are case-sensitive.
    private func verifierHex(key: String, saltHex: String) -> String {
        let salt = Data(hex: saltHex)
        var derived = Data(count: 32)
        let password = Array(key.utf8)
        _ = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    password, password.count,
                    saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(PlaneChatPrivateKey.iterations),
                    derivedBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), 32)
            }
        }
        return derived.hexString
    }

    private func evaluateKeyStatus(_ item: inout PlaneChatOverheard) {
        guard let proof = item.authProof,
              let target = item.authTargetPeerId,
              let sender = item.authSenderPeerId else {
            item.keyVerified = nil
            item.keyStatus = nil
            return
        }
        guard let info = privateInfoByPeerId[target], info.required else {
            item.keyVerified = nil
            item.keyStatus = "Private — waiting for recipient's hello to check key"
            return
        }
        guard let key = knownKey else {
            item.keyVerified = nil
            item.keyStatus = "Private — enter their known key above to verify"
            return
        }
        let context = item.authChatId.map { "\(target):\(sender):\($0)" }
            ?? "\(target):\(sender)"
        let expected = PlaneChatPrivateKey.proof(
            verifierHex: verifierHex(key: key, saltHex: info.salt),
            challengeHex: info.challenge, context: context)
        let matches = expected == proof.lowercased()
        item.keyVerified = matches
        item.keyStatus = matches
            ? "Verified with entered key"
            : "Entered key doesn't match this message"
    }

    private func reevaluateKeyStatus() {
        for index in items.indices { evaluateKeyStatus(&items[index]) }
        saveItems()
    }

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
    func setKept(_ id: UUID, _ kept: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].kept = kept
        saveItems()
    }
    func clear() {
        items.removeAll()
        if let url = Self.savedItemsURL { try? FileManager.default.removeItem(at: url) }
    }
    func exportText() -> String {
        items.map { "[\($0.time)]\($0.kept ? " [kept]" : "") \($0.sender) -> \($0.recipient) (\($0.kind)): \($0.body)\( $0.keyStatus.map { "\nkey: \($0)" } ?? "")\nraw: \($0.rawHex)" }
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
                    body: chat.text, kind: "chat", rawHex: rawHex,
                    authProof: chat.auth, authTargetPeerId: chat.to,
                    authSenderPeerId: chat.from?.peerId, authChatId: chat.id)
                return
            }
        case .hello, .welcome:
            if let hello = try? decoder.decode(PlaneChatHelloEnvelope.self, from: envelope) {
                if let info = hello.private { privateInfoByPeerId[hello.peerId] = info }
                for entry in hello.directory ?? [] {
                    if let info = entry.private { privateInfoByPeerId[entry.peerId] = info }
                }
                reevaluateKeyStatus()
                add(sender: hello.name, recipient: "nearby",
                    body: "\(hello.kind) from \(hello.app)", kind: hello.kind, rawHex: rawHex)
                return
            }
        case .typing:
            if let typing = try? decoder.decode(PlaneChatTypingEnvelope.self, from: envelope) {
                add(sender: typing.from?.name ?? via, recipient: typing.to ?? "?",
                    body: typing.typing ? "typing…" : "stopped typing", kind: "typing", rawHex: rawHex,
                    authProof: typing.auth, authTargetPeerId: typing.to,
                    authSenderPeerId: typing.from?.peerId,
                    authChatId: PlaneChatTypingEnvelope.proofChatID(ts: typing.ts))
                return
            }
        case .auth:
            if let auth = try? decoder.decode(PlaneChatAuthEnvelope.self, from: envelope) {
                add(sender: auth.from, recipient: auth.for,
                    body: "Key proof (AUTH)", kind: "auth", rawHex: rawHex,
                    authProof: auth.proof, authTargetPeerId: auth.for,
                    authSenderPeerId: auth.from, authChatId: nil)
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
    private func add(sender: String, recipient: String, body: String, kind: String, rawHex: String,
                     authProof: String? = nil, authTargetPeerId: String? = nil,
                     authSenderPeerId: String? = nil, authChatId: String? = nil) {
        DispatchQueue.main.async {
            var item = PlaneChatOverheard(sender: sender, recipient: recipient,
                time: Date(), body: body, kind: kind, rawHex: rawHex,
                authProof: authProof, authTargetPeerId: authTargetPeerId,
                authSenderPeerId: authSenderPeerId, authChatId: authChatId)
            self.evaluateKeyStatus(&item)
            self.items.insert(item, at: 0)
            self.items = Self.retained(self.items)
            self.saveItems()
        }
    }
}
