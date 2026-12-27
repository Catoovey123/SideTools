// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation
import CryptoKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor
final class PlaneChatAppModel: ObservableObject {
    @Published var peers: [PlaneChatPeer] = []
    @Published var messages: [PlaneChatChatMessage] = []
    @Published var bluetoothStatus = "Bluetooth not started yet"
    /// Hardware relay (ESP32/Pi) status for Settings. The relay is
    /// infrastructure, not a peer: it never enters `peers`.
    @Published var relayStatus = "Not connected to a relay"
    private var relayPeerID: String?
    /// Chosen identity (name, avatar colour, private mode), persisted
    /// in the encrypted store. Before the first-open sheet is saved
    /// this is a placeholder and is NOT persisted (see persist()).
    @Published var profile: PlaneChatUserProfile
    /// True until two-step first-open onboarding finishes (profile,
    /// then Bluetooth permission/connect). Drives the Liquid Glass
    /// onboarding sheet; Bluetooth managers are not even created
    /// until step 2, so the system permission prompt appears in
    /// context and we never advertise a name the user did not choose.
    @Published var needsOnboarding: Bool
    /// Which onboarding step to show/resume at (see PlaneChatOnboarding.step).
    @Published var onboardingStep: PlaneChatOnboardingStep
    private var onboardingDone: Bool?
    @Published var hasPrivateKey = false
    /// Open profile: always true. Private profile: true once the key
    /// has been entered this launch (it is also the session key used
    /// to prove ourselves to private peers who share it).
    @Published var isUnlocked = false
    @Published var lockWait: TimeInterval = 0
    /// Private peers whose code we have entered and they accepted
    /// (auth-result ok) this session. In memory only.
    @Published var unlockedPeerIDs: Set<String> = []
    @Published var pendingAuthPeerID: String?
    /// Private peers who rejected our session key as their code, so
    /// the composer falls back to asking for their code explicitly.
    @Published var rejectedPeerIDs: Set<String> = []
    @Published var authFeedback: [String: String] = [:]
    /// Conversations with unread incoming messages (blue dot).
    @Published var unreadPeerIDs: Set<String> = []
    /// Peers currently showing the three-dot typing bubble.
    /// In memory only; each entry expires after 6s without a refresh.
    @Published var typingPeerIDs: Set<String> = []
    /// Conversation on screen right now, so its incoming messages
    /// do not mark themselves unread.
    var openPeerID: String?
    var displayName: String { profile.name }

    let deviceID: String   // peerId, e.g. "ios-8f3ka2"
    private let bluetooth = PlaneChatBluetoothService()
    private let store: PlaneChatEncryptedStore
    private var queue = PlaneChatOutboundQueue()
    private var reassembler = PlaneChatEnvelopeReassembler()
    private var gateRecord: PlaneChatGateRecord?
    private var rateLimiter = PlaneChatRateLimiter()
    private var sessionKey: String?      // in memory only, never persisted
    /// Codes entered for private peers, in memory only, never persisted.
    private var peerKeys: [String: String] = [:]
    private var bluetoothStarted = false
    private var nextWireId: UInt32 = UInt32.random(in: 1...1_000_000)
    private var flushTimer: Timer?
    private var typingExpiry: [String: Task<Void, Never>] = [:]
    private var lastTypingSent: [String: Date] = [:]

    init() {
        if let saved = PlaneChatKeychainStore.load(account: "peer-id"),
           let id = String(data: saved, encoding: .utf8), PlaneChatPeer.isValidPeerID(id) {
            deviceID = id
        } else {
            #if os(iOS)
            let prefix = "ios"
            #else
            let prefix = "mac"
            #endif
            let suffix = String((0..<6).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
            deviceID = "\(prefix)-\(suffix)"
            PlaneChatKeychainStore.save(Data(deviceID.utf8), account: "peer-id")
        }
        let legacyName = UserDefaults.standard.string(forKey: "planechat.name")

        let key: SymmetricKey
        if let saved = PlaneChatKeychainStore.load(account: "store-key") {
            key = PlaneChatEncryptedStore.key(from: saved)
        } else {
            key = PlaneChatEncryptedStore.newDeviceKey()
            PlaneChatKeychainStore.save(PlaneChatEncryptedStore.data(from: key), account: "store-key")
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PlaneChat", isDirectory: true)
        store = PlaneChatEncryptedStore(fileURL: dir.appendingPathComponent("store.sealed"), key: key)

        var savedProfile: PlaneChatUserProfile?
        var savedOnboardingDone: Bool?
        if let snapshot = try? store.load() {
            peers = snapshot.peers.map { var p = $0; p.isConnected = false; return p }
            messages = snapshot.messages
            queue = PlaneChatOutboundQueue(items: snapshot.queue, seenMessageIDs: snapshot.seenMessageIDs)
            savedProfile = snapshot.profile
            savedOnboardingDone = snapshot.onboardingDone
            unreadPeerIDs = Set(snapshot.unreadPeerIDs ?? [])
        }
        onboardingDone = savedOnboardingDone
        if let data = PlaneChatKeychainStore.load(account: "gate-record") {
            gateRecord = try? JSONDecoder().decode(PlaneChatGateRecord.self, from: data)
            hasPrivateKey = gateRecord != nil
        }
        if let savedProfile {
            profile = savedProfile
        } else if legacyName != nil || gateRecord != nil {
            // Existing user from before profiles: keep their name and
            // private key, pick a stable avatar colour, no sheet.
            profile = PlaneChatUserProfile(name: legacyName ?? Self.defaultName,
                                  colorIndex: PlaneChatUserProfile.colorIndex(forSeed: deviceID),
                                  privateMode: gateRecord != nil)
        } else {
            profile = PlaneChatUserProfile(name: "",
                                  colorIndex: PlaneChatUserProfile.colorIndex(forSeed: deviceID),
                                  privateMode: false)
        }
        onboardingStep = PlaneChatOnboarding.step(
            profileChosen: savedProfile != nil,
            onboardingDone: savedOnboardingDone,
            hasLegacyIdentity: legacyName != nil || gateRecord != nil)
        needsOnboarding = PlaneChatOnboarding.step(profileChosen: savedProfile != nil, onboardingDone: savedOnboardingDone, hasLegacyIdentity: legacyName != nil || gateRecord != nil) != .done
        // The Keychain gate record is the truth about private mode.
        if !needsOnboarding { profile.privateMode = gateRecord != nil }
        isUnlocked = gateRecord == nil
        if let data = PlaneChatKeychainStore.load(account: "rate-limiter") {
            rateLimiter = (try? JSONDecoder().decode(PlaneChatRateLimiter.self, from: data)) ?? PlaneChatRateLimiter()
        }
        lockWait = rateLimiter.waitRemaining()

        bluetooth.onStateChange = { [weak self] status in
            Task { @MainActor in self?.bluetoothStatus = status }
        }
        bluetooth.onPeerSeen = { [weak self] rssi in
            Task { @MainActor in self?.noteRSSI(rssi) }
        }
        bluetooth.onLinkChange = { [weak self] connected in
            Task { @MainActor in
                guard let self, connected else { return }
                self.sendHello(kind: "hello")
                self.flushQueue()
            }
        }
        bluetooth.onFrameData = { [weak self] data in
            Task { @MainActor in self?.handleFrameData(data) }
        }
        bluetooth.onRelayAdvertised = { [weak self] in
            Task { @MainActor in
                guard let self, self.relayPeerID == nil else { return }
                self.relayStatus =
                    "PlaneChat Relay nearby — connecting automatically…"
            }
        }
        bluetooth.onRelayGone = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.relayPeerID = nil
                self.relayStatus = "Relay disconnected — searching…"
            }
        }
        if !needsOnboarding {
            bluetoothStatus = "Starting Bluetooth…"
            bluetooth.start(displayName: displayName)
            bluetoothStarted = true
            persist() // writes a migrated profile back into the store
        }
        flushTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.flushQueue() }
        }
    }

    static var defaultName: String {
        #if os(iOS)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "Mac"
        #endif
    }
    static var platformName: String {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        return "Mac"
        #endif
    }
    var appName: String {
        #if os(iOS)
        return "planechat-ios"
        #else
        return "planechat-mac"
        #endif
    }
    var shareCode: String? {
        sessionKey.map { PlaneChatShareCode.make(peerId: deviceID, key: $0) }
    }

    // MARK: Profile

    /// Save from the first-open sheet or Settings > Edit profile.
    /// `newKey` is only consulted when private mode is on: a non-empty
    /// value sets/rotates the key, empty keeps the existing one (and
    /// is invalid if there is none yet). Turning private mode off
    /// deletes the gate: anyone nearby can then message you, and hello
    /// stops advertising private info. Returns false on bad input and
    /// changes nothing.
    @discardableResult
    func saveProfile(name: String, colorIndex: Int, privateMode: Bool,
                     newKey: String?) -> Bool {
        let cleanName = PlaneChatUserProfile.normalizedName(name)
        guard !cleanName.isEmpty else { return false }
        let key = newKey?.trimmingCharacters(in: .whitespaces) ?? ""
        if privateMode {
            if !key.isEmpty {
                // Own key (onboarding or rotate): NEW format only,
                // never a legacy 5-digit key.
                guard PlaneChatPrivateKey.isValid(key) else { return false }
            } else {
                guard gateRecord != nil else { return false }
            }
        }
        let wasOnboarding = needsOnboarding
        profile = PlaneChatUserProfile(name: cleanName, colorIndex: colorIndex,
                              privateMode: privateMode)
        if wasOnboarding {
            // Step 1 done; step 2 (Bluetooth permission/connect) is
            // still ahead, so the sheet stays up and Bluetooth stays
            // unstarted until the user taps connect there. Persisted
            // as onboardingDone=false so a kill resumes at step 2.
            onboardingDone = false
            onboardingStep = .bluetooth
        }
        // Legacy key kept in sync so a downgrade keeps the name.
        UserDefaults.standard.set(cleanName, forKey: "planechat.name")
        if privateMode {
            if !key.isEmpty { applyPrivateKey(key) }
            else { isUnlocked = sessionKey != nil }
        } else {
            removePrivateKey()
        }
        persist()
        if wasOnboarding {
            // Nothing to re-hello yet: no Bluetooth until step 2.
        } else if bluetoothStarted {
            // Broadcast the updated username: re-advertise under the
            // new name and re-hello (below) so nearby peers update
            // straight away. If Bluetooth was never started (onboarding
            // skipped), don't trigger the permission prompt from a
            // profile edit — Settings > Connect starts it, and the
            // saved name is in the first hello after that.
            bluetooth.updateDisplayName(displayName)
        }
        sendHello(kind: "hello") // name/colour/private info may differ
        return true
    }

    /// PlaneChatOnboarding step 2 / Settings > Bluetooth & pairing: create the
    /// CoreBluetooth managers (first time = system permission prompt)
    /// and start scanning + advertising under the chosen name. There
    /// is no pairing code: nearby PlaneChat devices connect
    /// automatically; private mode's key is separate.
    func connectBluetooth() {
        if bluetoothStarted {
            bluetooth.updateDisplayName(displayName)
        } else {
            bluetoothStatus = "Starting Bluetooth…"
            bluetooth.start(displayName: displayName)
            bluetoothStarted = true
        }
        sendHello(kind: "hello")
    }

    /// Settings > Bluetooth relay > Connect to relay. Native apps
    /// scan/connect automatically (no picker), so this (re)starts
    /// Bluetooth and re-hellos; a powered ESP32/Pi advertising
    /// "PlaneChat Relay" is picked up like any PlaneChat peripheral
    /// and its directory people appear in Nearby.
    func connectRelay() {
        if relayPeerID == nil {
            relayStatus = "Searching for PlaneChat Relay…"
        }
        connectBluetooth()
    }

    /// Finish onboarding and land on the clean Nearby screen. Called
    /// after connecting, or via "Not now" — in which case Bluetooth
    /// stays off for this session and can be started later from
    /// Settings (or automatically next launch, like any returning
    /// user, which is when the permission prompt would then appear).
    func finishOnboarding() {
        onboardingDone = true
        onboardingStep = .done
        needsOnboarding = false
        persist()
    }

    // MARK: Private key gate

    /// Set or rotate: new key + new salt + new challenge, re-hello so
    /// peers pick up the new public info. Old proofs stop working at once.
    func setPrivateKey(_ key: String) -> Bool {
        // Own key: NEW format only, never a legacy 5-digit key.
        guard PlaneChatPrivateKey.isValid(key) else { return false }
        applyPrivateKey(key)
        profile.privateMode = true
        persist()
        sendHello(kind: "hello")
        return true
    }

    private func applyPrivateKey(_ key: String) {
        let key = PlaneChatPrivateKey.normalize(key)
        let record = PlaneChatGateRecord(key: key)
        gateRecord = record
        hasPrivateKey = true
        if let data = try? JSONEncoder().encode(record) {
            PlaneChatKeychainStore.save(data, account: "gate-record")
        }
        sessionKey = key
        isUnlocked = true
        rateLimiter.recordSuccess()
        persistRateLimiter()
        retryAuthForAllPeers()
    }

    private func removePrivateKey() {
        gateRecord = nil
        hasPrivateKey = false
        sessionKey = nil
        isUnlocked = true // open profile: nothing to unlock
        PlaneChatKeychainStore.delete(account: "gate-record")
    }

    func unlock(with key: String) -> Bool {
        lockWait = rateLimiter.waitRemaining()
        guard lockWait <= 0, let record = gateRecord else { return false }
        // Existing stored verifier: a legacy 5-digit key still
        // unlocks (matches() normalises, legacy unchanged).
        if record.matches(key: key) {
            sessionKey = PlaneChatPrivateKey.normalize(key)
            isUnlocked = true
            rateLimiter.recordSuccess()
            persistRateLimiter()
            retryAuthForAllPeers()
            return true
        }
        rateLimiter.recordFailure()
        lockWait = rateLimiter.waitRemaining()
        persistRateLimiter()
        return false
    }

    func lock() {
        sessionKey = nil
        isUnlocked = false
        peerKeys = [:]
        unlockedPeerIDs = []
        rejectedPeerIDs = []
        pendingAuthPeerID = nil
    }

    // MARK: Messaging a private peer

    /// Open peers: tap and message, no code. Private peers: only once
    /// their code has been accepted, or we hold a session key of our
    /// own (the shared group key model: same key, proof attached).
    func canMessage(_ peer: PlaneChatPeer) -> Bool {
        !peer.isPrivate || unlockedPeerIDs.contains(peer.id)
            || (sessionKey != nil && !rejectedPeerIDs.contains(peer.id))
    }

    /// Enter a private peer's key (10 letters/numbers, case
    /// doesn't matter, or their legacy 5-digit key). Sends AUTH;
    /// the composer unlocks only when their auth-result comes back ok, so a wrong
    /// code is told to you here instead of silently queueing messages
    /// they will reject. The code is kept in memory for this session
    /// (per-message proofs still need it) and never persisted.
    func submitPeerCode(_ code: String, for peer: PlaneChatPeer) {
        guard peer.isPrivate, let info = peer.privateInfo else { return }
        guard PlaneChatPrivateKey.isAccepted(code) else {
            authFeedback[peer.id] = "Enter their 10-character key (letters/numbers, case doesn't matter) — or their old 5-digit key."
            return
        }
        let code = PlaneChatPrivateKey.normalize(code)
        peerKeys[peer.id] = code
        rejectedPeerIDs.remove(peer.id)
        authFeedback[peer.id] = nil
        sendAuth(code: code, info: info, peerID: peer.id)
    }

    private func sendAuth(code: String, info: PlaneChatPrivateInfo, peerID: String) {
        let proof = PlaneChatPrivateKey.proof(key: code, target: info,
                                     targetPeerId: peerID, senderPeerId: deviceID)
        let envelope = PlaneChatAuthEnvelope(for: peerID, from: deviceID, proof: proof)
        var sent = false
        if bluetooth.hasAnyLink, let data = try? JSONEncoder().encode(envelope),
           let frames = try? PlaneChatWire.frames(type: .auth, messageId: freshWireId(),
                                         envelope: data,
                                         maxFrame: PlaneChatProtocol.defaultMaxFrame) {
            sent = bluetooth.send(frames: frames)
        }
        guard sent else {
            pendingAuthPeerID = nil
            authFeedback[peerID] =
                "Not in range right now. Your code is kept for this session — try again when they're nearby."
            return
        }
        pendingAuthPeerID = peerID
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, self.pendingAuthPeerID == peerID else { return }
            self.pendingAuthPeerID = nil
            self.authFeedback[peerID] =
                "No reply. Check you're in range and the code is right, then try again."
        }
    }

    /// A private peer (re)appeared: re-run AUTH with a code we hold
    /// for them, or try our own session key (shared group key) so a
    /// private group still gets tap-and-message. A rejection is
    /// remembered, so we never spam their rate limiter retrying a
    /// code they already refused; the chat then asks for their code.
    private func retryAuthIfNeeded(for peer: PlaneChatPeer) {
        guard peer.isPrivate, let info = peer.privateInfo,
              !unlockedPeerIDs.contains(peer.id),
              pendingAuthPeerID == nil else { return }
        if let code = peerKeys[peer.id] {
            sendAuth(code: code, info: info, peerID: peer.id)
        } else if let key = sessionKey, !rejectedPeerIDs.contains(peer.id) {
            peerKeys[peer.id] = key
            sendAuth(code: key, info: info, peerID: peer.id)
        }
    }

    private func retryAuthForAllPeers() {
        for peer in peers { retryAuthIfNeeded(for: peer) }
    }

    private func persistRateLimiter() {
        if let data = try? JSONEncoder().encode(rateLimiter) {
            PlaneChatKeychainStore.save(data, account: "rate-limiter")
        }
    }

    // MARK: Sending

    func messages(for peerID: String) -> [PlaneChatChatMessage] {
        messages.filter { $0.peerID == peerID }.sorted { $0.date < $1.date }
    }

    func send(text: String, to peer: PlaneChatPeer) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Private peer with no accepted code / session key: refuse
        // here too, not just in the UI, so nothing queues up to be
        // rejected by their gate.
        guard canMessage(peer), !trimmed.isEmpty,
              trimmed.count <= PlaneChatProtocol.maxChatChars else { return }
        let message = PlaneChatChatMessage(peerID: peer.id, text: trimmed, outgoing: true, state: .queued)
        messages.append(message)
        enqueue(message: message, peer: peer)
        lastTypingSent[peer.id] = nil
        sendTyping(to: peer, isTyping: false)
        persist()
        flushQueue()
    }

    /// Build + queue the wire envelope for an outgoing message.
    /// Shared by send() and retry() so a retried "Not Delivered"
    /// message keeps its end-to-end id (receiver dedupes on it).
    private func enqueue(message: PlaneChatChatMessage, peer: PlaneChatPeer) {
        var envelope = PlaneChatChatEnvelope(
            id: message.id, text: message.text,
            ts: Int64(message.date.timeIntervalSince1970 * 1000),
            from: PlaneChatChatFrom(peerId: deviceID, name: displayName,
                           avatarColor: profile.colorIndex),
            to: peer.id, hops: 1)
        // Their code if we entered one, else our own session key
        // (shared group key). Per-message proof either way.
        if let info = peer.privateInfo, info.required,
           let key = peerKeys[peer.id] ?? sessionKey {
            envelope.auth = PlaneChatPrivateKey.proof(key: key, target: info, targetPeerId: peer.id,
                                             senderPeerId: deviceID, chatId: message.id)
        }
        if let data = try? JSONEncoder().encode(envelope) {
            queue.enqueue(PlaneChatQueuedFrame(id: message.id, peerID: peer.id,
                                      wireMessageId: freshWireId(), envelope: data))
        } else {
            updateState(message.id, .failed)
        }
    }

    /// Tap "Not Delivered" to try again with the same message id.
    func retry(message: PlaneChatChatMessage, peer: PlaneChatPeer) {
        guard message.outgoing, message.state == .failed,
              canMessage(peer) else { return }
        updateState(message.id, .queued)
        enqueue(message: message, peer: peer)
        persist()
        flushQueue()
    }

    // MARK: Unread / conversation list

    func markRead(peerID: String) {
        guard unreadPeerIDs.remove(peerID) != nil else { return }
        persist()
    }

    func toggleUnread(peerID: String) {
        if unreadPeerIDs.contains(peerID) { unreadPeerIDs.remove(peerID) }
        else { unreadPeerIDs.insert(peerID) }
        persist()
    }

    /// Swipe-to-delete a conversation: its messages and any queued
    /// frames go; the peer themselves stays discoverable in Nearby.
    func deleteConversation(peerID: String) {
        messages.removeAll { $0.peerID == peerID }
        queue.remove(peerID: peerID)
        unreadPeerIDs.remove(peerID)
        typingPeerIDs.remove(peerID)
        persist()
    }

    /// Last message per peer, for list previews/sorting.
    func lastMessage(for peerID: String) -> PlaneChatChatMessage? {
        messages(for: peerID).last
    }

    // MARK: Typing indicator

    /// Fire-and-forget typing signal, throttled to one "on" per 3s
    /// per peer (the receiver expires it after 6s). Never queued:
    /// a stale typing bubble is worse than none. Private peers get
    /// the same proof treatment as chat, windowed so it goes stale.
    func sendTyping(to peer: PlaneChatPeer, isTyping: Bool) {
        guard canMessage(peer), bluetooth.hasAnyLink else { return }
        if isTyping {
            if let last = lastTypingSent[peer.id],
               Date().timeIntervalSince(last) < 3 { return }
            lastTypingSent[peer.id] = Date()
        } else {
            lastTypingSent[peer.id] = nil
        }
        let ts = Int64(Date().timeIntervalSince1970 * 1000)
        var envelope = PlaneChatTypingEnvelope(
            ts: ts,
            from: PlaneChatChatFrom(peerId: deviceID, name: displayName,
                           avatarColor: profile.colorIndex),
            to: peer.id, typing: isTyping)
        if let info = peer.privateInfo, info.required,
           let key = peerKeys[peer.id] ?? sessionKey {
            envelope.auth = PlaneChatPrivateKey.proof(
                key: key, target: info, targetPeerId: peer.id,
                senderPeerId: deviceID,
                chatId: PlaneChatTypingEnvelope.proofChatID(ts: ts))
        }
        if let data = try? JSONEncoder().encode(envelope),
           let frames = try? PlaneChatWire.frames(type: .typing,
                                         messageId: freshWireId(),
                                         envelope: data,
                                         maxFrame: PlaneChatProtocol.defaultMaxFrame) {
            bluetooth.send(frames: frames)
        }
    }

    private func noteTyping(peerID: String, isTyping: Bool) {
        typingExpiry[peerID]?.cancel()
        typingExpiry[peerID] = nil
        guard isTyping else {
            typingPeerIDs.remove(peerID)
            return
        }
        typingPeerIDs.insert(peerID)
        typingExpiry[peerID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.typingPeerIDs.remove(peerID)
            self?.typingExpiry[peerID] = nil
        }
    }

    /// Record a photo/video AirDrop handoff as a local placeholder in
    /// the thread. Deliberately NOT queued or sent over Bluetooth and
    /// never marked delivered: the share sheet / Shortcut gives us no
    /// receipt, and the peer does not see this note.
    func recordMediaHandoff(fileName: String, via method: PlaneChatMediaHandoffMethod,
                            to peer: PlaneChatPeer) {
        messages.append(PlaneChatChatMessage(
            peerID: peer.id,
            text: PlaneChatMediaHandoff.placeholderText(fileName: fileName, via: method),
            outgoing: true, state: .handedOff, handoff: method.rawValue))
        persist()
    }

    private func flushQueue() {
        for id in queue.prune() { updateState(id, .failed) }
        guard bluetooth.hasAnyLink else { persist(); return }
        for peer in peers {
            // Stop-and-wait: one envelope in flight per peer.
            guard let item = queue.due(for: peer.id).first else { continue }
            let maxFrame = min(peer.maxFrame, PlaneChatProtocol.maxSendFrame)
            if let frames = try? PlaneChatWire.frames(type: .chat, messageId: item.wireMessageId,
                                             envelope: item.envelope, maxFrame: maxFrame),
               bluetooth.send(frames: frames) {
                queue.markAttempt(id: item.id)
                updateState(item.id, .sent)
            }
        }
        persist()
    }

    private func sendHello(kind: String) {
        guard bluetooth.hasAnyLink else { return }
        let hello = PlaneChatHelloEnvelope(
            kind: kind, peerId: deviceID, name: displayName, app: appName,
            maxFrame: bluetooth.receiveMaxFrame, caps: PlaneChatProtocol.caps,
            private: gateRecord?.publicInfo, avatarColor: profile.colorIndex)
        guard let data = try? JSONEncoder().encode(hello) else { return }
        // Hello goes at 20-byte frames until sizes are negotiated; a
        // welcome can use the peer's advertised size, but 20 always works.
        if let frames = try? PlaneChatWire.frames(type: kind == "hello" ? .hello : .welcome,
                                         messageId: freshWireId(), envelope: data,
                                         maxFrame: PlaneChatProtocol.defaultMaxFrame) {
            bluetooth.send(frames: frames)
        }
    }

    private func sendAck(wireMessageId: UInt32, status: PlaneChatAckStatus) {
        if let frame = try? PlaneChatWire.encode(PlaneChatFrame(type: .ack, messageId: wireMessageId,
                                              payload: Data([status.rawValue]))) {
            bluetooth.send(frames: [frame])
        }
    }

    private func freshWireId() -> UInt32 {
        nextWireId &+= 1
        if nextWireId == 0 { nextWireId = 1 }
        return nextWireId
    }

    // MARK: Receiving

    private func handleFrameData(_ data: Data) {
        guard let frame = try? PlaneChatWire.decode(data) else { return } // drop whole, no NACK
        switch frame.type {
        case .ack:
            guard let raw = frame.payload.first, let status = PlaneChatAckStatus(rawValue: raw) else { return }
            switch status {
            case .accepted, .storedAtRelay:
                if let id = queue.acknowledge(wireMessageId: frame.messageId) {
                    // Stored-at-relay is not delivered; UI label says so via .sent.
                    updateState(id, status == .accepted ? .delivered : .sent)
                }
            case .malformed:
                if let item = queue.item(wireMessageId: frame.messageId) {
                    _ = queue.acknowledge(wireMessageId: frame.messageId)
                    updateState(item.id, .failed)
                }
            case .privateRejected:
                if let item = queue.item(wireMessageId: frame.messageId) {
                    queue.requeue(id: item.id, now: Date().addingTimeInterval(60))
                }
            }
            persist()
        case .nack:
            // Resend whole envelope, same messageId (missing-seqs-only
            // resend is an optimisation; dedupe makes whole-resend safe).
            if let item = queue.item(wireMessageId: frame.messageId) {
                queue.requeue(id: item.id)
                flushQueue()
            }
        case .ping:
            if let pong = try? PlaneChatWire.encode(PlaneChatFrame(type: .pong, messageId: frame.messageId)) {
                bluetooth.send(frames: [pong])
            }
        case .pong, .bye:
            break
        case .hello, .welcome, .chat, .auth, .authResult, .typing:
            guard let assembled = reassembler.ingest(frame) else {
                // Final chunk but gaps: NACK the missing seqs.
                if frame.seq == frame.total - 1 {
                    let missing = reassembler.missingSeqs(messageId: frame.messageId)
                    if !missing.isEmpty,
                       let nack = try? PlaneChatWire.encode(PlaneChatFrame(
                           type: .nack, messageId: frame.messageId,
                           payload: PlaneChatWire.nackPayload(missing: Array(missing.prefix(2))))) {
                        bluetooth.send(frames: [nack])
                    }
                }
                return
            }
            handleEnvelope(type: assembled.type, wireMessageId: assembled.messageId,
                           data: assembled.envelope)
        }
    }

    private func handleEnvelope(type: PlaneChatFrameType, wireMessageId: UInt32, data: Data) {
        switch type {
        case .hello, .welcome:
            guard let hello = try? JSONDecoder().decode(PlaneChatHelloEnvelope.self, from: data),
                  hello.peerId != deviceID, PlaneChatPeer.isValidPeerID(hello.peerId) else { return }
            if PlaneChatProtocol.isHardwareRelay(app: hello.app,
                                             peerId: hello.peerId) {
                // Infrastructure, not a person: status + directory
                // only, never a peer/conversation.
                relayPeerID = hello.peerId
                let people = (hello.directory ?? []).filter {
                    $0.peerId != deviceID
                        && !PlaneChatProtocol.isHardwareRelay(
                            app: nil, peerId: $0.peerId)
                }
                relayStatus = "Connected to PlaneChat Relay · "
                    + (people.count == 1
                        ? "1 person via relay"
                        : "\(people.count) people via relay")
                for entry in people
                where peers.first(where: { $0.id == entry.peerId }) == nil {
                    upsertPeer(PlaneChatPeer(id: entry.peerId, name: entry.name,
                                    platform: "via relay",
                                    lastSeen: Date(), isConnected: false,
                                    privateInfo: entry.`private`,
                                    avatarColorIndex: entry.avatarColor))
                }
                if type == .hello { sendHello(kind: "welcome") }
                flushQueue()
                return
            }
            let existing = peers.first { $0.id == hello.peerId }
            let peer = PlaneChatPeer(id: hello.peerId, name: String(hello.name.prefix(64)),
                            platform: hello.app, rssi: existing?.rssi,
                            lastSeen: Date(), isConnected: true,
                            privateInfo: hello.`private`, maxFrame: max(20, hello.maxFrame),
                            avatarColorIndex: hello.avatarColor ?? existing?.avatarColorIndex)
            upsertPeer(peer)
            for entry in hello.directory ?? []
            where entry.peerId != deviceID
                && !PlaneChatProtocol.isHardwareRelay(app: nil,
                                                  peerId: entry.peerId) {
                if peers.first(where: { $0.id == entry.peerId }) == nil {
                    upsertPeer(PlaneChatPeer(id: entry.peerId, name: entry.name, platform: "via relay",
                                    lastSeen: Date(), isConnected: false,
                                    privateInfo: entry.`private`,
                                    avatarColorIndex: entry.avatarColor))
                }
            }
            retryAuthIfNeeded(for: peer)
            if type == .hello { sendHello(kind: "welcome") } // duplicate hellos re-answered
            flushQueue()
        case .chat:
            guard let chat = try? JSONDecoder().decode(PlaneChatChatEnvelope.self, from: data),
                  let from = chat.from, from.peerId != deviceID else {
                sendAck(wireMessageId: wireMessageId, status: .malformed)
                return
            }
            // Nobody messages the relay itself; drop without a chat.
            if PlaneChatProtocol.isHardwareRelay(app: nil,
                                             peerId: from.peerId) { return }
            // Relayed frame for someone else: drop without ACKing.
            if let to = chat.to, to != deviceID, to != "*" { return }
            if !queue.markSeen(chat.id) {
                sendAck(wireMessageId: wireMessageId, status: .accepted) // re-ACK duplicate
                persist()
                return
            }
            if let record = gateRecord {
                let wait = rateLimiter.waitRemaining()
                let ok = wait <= 0 && chat.auth.map {
                    record.verify(proof: $0, targetPeerId: deviceID,
                                  senderPeerId: from.peerId, chatId: chat.id)
                } ?? false
                guard ok else {
                    rateLimiter.recordFailure()
                    persistRateLimiter()
                    sendAck(wireMessageId: wireMessageId, status: .privateRejected)
                    persist()
                    return
                }
                rateLimiter.recordSuccess()
                persistRateLimiter()
            }
            if let i = peers.firstIndex(where: { $0.id == from.peerId }) {
                // Keep their avatar/name fresh even without a hello.
                if let color = from.avatarColor { peers[i].avatarColorIndex = color }
                peers[i].name = String(from.name.prefix(64))
                peers[i].lastSeen = Date()
            } else {
                upsertPeer(PlaneChatPeer(id: from.peerId, name: from.name, platform: "nearby",
                                lastSeen: Date(), isConnected: true,
                                avatarColorIndex: from.avatarColor))
            }
            noteTyping(peerID: from.peerId, isTyping: false)
            if openPeerID != from.peerId {
                unreadPeerIDs.insert(from.peerId)
            }
            messages.append(PlaneChatChatMessage(
                id: chat.id, peerID: from.peerId,
                text: String(chat.text.prefix(PlaneChatProtocol.maxChatChars)),
                outgoing: false,
                date: Date(timeIntervalSince1970: TimeInterval(chat.ts) / 1000),
                state: .received))
            sendAck(wireMessageId: wireMessageId, status: .accepted)
            persist()
        case .auth:
            guard let auth = try? JSONDecoder().decode(PlaneChatAuthEnvelope.self, from: data),
                  auth.`for` == deviceID, let record = gateRecord else { return }
            let wait = rateLimiter.waitRemaining()
            let ok = wait <= 0 && record.verify(proof: auth.proof, targetPeerId: deviceID,
                                                senderPeerId: auth.from)
            if ok { rateLimiter.recordSuccess() } else { rateLimiter.recordFailure() }
            persistRateLimiter()
            let result = PlaneChatAuthResultEnvelope(
                ok: ok, reason: ok ? nil : (wait > 0 ? "cooldown" : "bad-proof"),
                retryAfterMs: wait > 0 ? Int(wait * 1000) : nil)
            if let payload = try? JSONEncoder().encode(result),
               let frames = try? PlaneChatWire.frames(type: .authResult, messageId: freshWireId(),
                                             envelope: payload,
                                             maxFrame: PlaneChatProtocol.defaultMaxFrame) {
                bluetooth.send(frames: frames)
            }
        case .authResult:
            // auth-result carries no peer id, so it is matched to the
            // one AUTH we have outstanding. With several private peers
            // in range at once a stray result could be misattributed;
            // per-message proofs are still verified by the receiver,
            // so the worst case is a composer that unlocks early and
            // messages their gate then rejects.
            guard let peerID = pendingAuthPeerID,
                  let result = try? JSONDecoder().decode(PlaneChatAuthResultEnvelope.self, from: data)
            else { return }
            pendingAuthPeerID = nil
            if result.ok {
                unlockedPeerIDs.insert(peerID)
                rejectedPeerIDs.remove(peerID)
                authFeedback[peerID] = nil
            } else {
                peerKeys[peerID] = nil
                unlockedPeerIDs.remove(peerID)
                rejectedPeerIDs.insert(peerID)
                authFeedback[peerID] = result.reason == "cooldown"
                    ? "Too many wrong tries on their device. Wait a minute and try again."
                    : "That key didn't work for them. Ask for their 10-character key (or old 5-digit key) and enter it here."
            }
        case .typing:
            guard let typing = try? JSONDecoder().decode(
                    PlaneChatTypingEnvelope.self, from: data),
                  let from = typing.from, from.peerId != deviceID,
                  PlaneChatPeer.isValidPeerID(from.peerId),
                  typing.to == deviceID else { return }
            // Stale or future-dated signals are dropped, not shown.
            let ageMs = Int64(Date().timeIntervalSince1970 * 1000) - typing.ts
            guard ageMs > -30_000 && ageMs < 60_000 else { return }
            if let record = gateRecord {
                // Private profile: only a valid, fresh proof may put
                // a typing bubble on screen. No rate-limit penalty —
                // typing is unauthenticated noise until proved, and
                // punishing it would lock out real messages.
                let windows = [typing.ts, typing.ts - 30_000]
                let ok = typing.auth.map { proof in
                    windows.contains {
                        record.verify(
                            proof: proof, targetPeerId: deviceID,
                            senderPeerId: from.peerId,
                            chatId: PlaneChatTypingEnvelope.proofChatID(ts: $0))
                    }
                } ?? false
                guard ok else { return }
            }
            noteTyping(peerID: from.peerId, isTyping: typing.typing)
        default:
            break
        }
    }

    private func noteRSSI(_ rssi: Int) {
        for i in peers.indices where peers[i].isConnected { peers[i].rssi = rssi }
    }

    private func upsertPeer(_ peer: PlaneChatPeer) {
        if let i = peers.firstIndex(where: { $0.id == peer.id }) { peers[i] = peer }
        else { peers.append(peer) }
        persist()
    }

    private func updateState(_ id: String, _ state: PlaneChatMessageState) {
        if let i = messages.firstIndex(where: { $0.id == id }) { messages[i].state = state }
    }

    func wipeEverything() {
        lock()
        peers = []; messages = []; queue = PlaneChatOutboundQueue()
        unreadPeerIDs = []; typingPeerIDs = []; openPeerID = nil
        typingExpiry.values.forEach { $0.cancel() }; typingExpiry = [:]
        gateRecord = nil; hasPrivateKey = false
        authFeedback = [:]
        PlaneChatKeychainStore.delete(account: "gate-record")
        UserDefaults.standard.removeObject(forKey: "planechat.name")
        // Back to first open: profile sheet again, Bluetooth off
        // until a new name is chosen.
        profile = PlaneChatUserProfile(name: "",
                              colorIndex: PlaneChatUserProfile.colorIndex(forSeed: deviceID),
                              privateMode: false)
        onboardingDone = false
        onboardingStep = .profile
        needsOnboarding = true
        bluetoothStatus = "Bluetooth not started yet"
        relayPeerID = nil
        relayStatus = "Not connected to a relay"
        isUnlocked = true
        rejectedPeerIDs = []
        bluetooth.updateDisplayName("PlaneChat")
        bluetooth.stop()
        bluetoothStarted = false
        try? store.wipe()
        persist()
    }

    private func persist() {
        var snapshot = PlaneChatStoreSnapshot()
        // Never persist the empty pre-onboarding placeholder, or the
        // next launch would think a profile was already chosen. A
        // chosen profile IS persisted during onboarding step 2 (with
        // onboardingDone=false) so an interruption resumes there.
        snapshot.profile = profile.name.isEmpty ? nil : profile
        snapshot.onboardingDone = onboardingDone
        snapshot.peers = peers
        snapshot.messages = messages
        snapshot.queue = queue.items
        snapshot.seenMessageIDs = Array(queue.seenMessageIDs)
        snapshot.unreadPeerIDs = Array(unreadPeerIDs).sorted()
        try? store.save(snapshot)
    }
}
