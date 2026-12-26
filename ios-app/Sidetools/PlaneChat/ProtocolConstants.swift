// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation

/// PlaneChat Protocol v1 — mirrors docs/PROTOCOL.md byte-for-byte.
/// If this file and the doc disagree, the doc + shared/test_vectors.json win.
public enum PlaneChatProtocol {
    public static let version: UInt8 = 1
    public static let serviceUUID = "706C616E-6563-4841-5400-000000000001"
    public static let inboxUUID = "706C616E-6563-4841-5400-000000000002"
    public static let outboxUUID = "706C616E-6563-4841-5400-000000000003"
    public static let magic: UInt8 = 0x50 // 'P'
    public static let headerBytes = 12
    public static let trailerBytes = 4   // CRC-32
    public static let defaultMaxFrame = 20
    public static let maxSendFrame = 512
    public static let maxReceiveFrame = 1024
    public static let maxEnvelopeBytes = 64 * 1024
    public static let maxChatChars = 4000
    public static let ackTimeout: TimeInterval = 4
    public static let maxRetries = 3
    public static let queueTTL: TimeInterval = 60 * 60
    public static let caps = ["chat", "ack", "nack", "crc32", "private", "typing"]
    /// Hardware relays (ESP32 / Raspberry Pi, docs/PROTOCOL.md):
    /// advertised local name + hello app ids. Infrastructure, not a
    /// person: never listed in Nearby/conversations.
    public static let relayDeviceName = "PlaneChat Relay"
    public static let hardwareRelayApps = ["planechat-esp32-relay",
                                           "planechat-pi-relay"]
    public static func isHardwareRelay(app: String?, peerId: String?) -> Bool {
        if let app, hardwareRelayApps.contains(app) { return true }
        guard let peerId else { return false }
        return peerId.hasPrefix("esp32-relay-")
            || peerId.hasPrefix("pi-relay-")
    }
}
