// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation

public struct PlaneChatPrivateInfo: Codable, Equatable, Hashable {
    public var required: Bool
    public var salt: String       // 32 hex, public by design
    public var challenge: String  // 32 hex, public by design
    public init(required: Bool, salt: String, challenge: String) {
        self.required = required; self.salt = salt; self.challenge = challenge
    }
}

/// The local user's chosen identity: display name, avatar colour and
/// whether private mode (10-character key gate) is on. Persisted inside the
/// encrypted PlaneChatStoreSnapshot; the key itself never is (Keychain verifier
/// only, see PrivateGate). Initials are derived from the name, never
/// stored, so they can never disagree with it.
public struct PlaneChatUserProfile: Codable, Equatable {
    public static let colorCount = 8
    public static let maxNameLength = 32
    public var name: String
    /// Index into the app's avatar palette, always 0..<colorCount.
    public var colorIndex: Int
    public var privateMode: Bool
    public init(name: String, colorIndex: Int, privateMode: Bool) {
        self.name = Self.normalizedName(name)
        self.colorIndex = Self.clampedColorIndex(colorIndex)
        self.privateMode = privateMode
    }
    public var initials: String { Self.initials(for: name) }
    public static func normalizedName(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(maxNameLength))
    }
    public static func clampedColorIndex(_ index: Int) -> Int {
        ((index % colorCount) + colorCount) % colorCount
    }
    /// "Caspar Toovey" -> "CT", "caspar" -> "C", "" -> "?".
    public static func initials(for name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace })
        let letters = words.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
    /// Stable palette pick for a peer that sent no colour (older app,
    /// relay directory entry): same peerId, same colour, every launch.
    public static func colorIndex(forSeed seed: String) -> Int {
        var hash: UInt32 = 5381
        for byte in seed.utf8 { hash = hash &* 33 &+ UInt32(byte) }
        return Int(hash % UInt32(colorCount))
    }
}

public struct PlaneChatDirectoryEntry: Codable, Equatable {
    public var peerId: String
    public var name: String
    public var `private`: PlaneChatPrivateInfo?
    /// Optional avatar palette index; absent from older senders.
    public var avatarColor: Int?
    public init(peerId: String, name: String, `private`: PlaneChatPrivateInfo? = nil,
                avatarColor: Int? = nil) {
        self.peerId = peerId; self.name = name; self.`private` = `private`
        self.avatarColor = avatarColor
    }
}

/// hello / welcome envelope (kind distinguishes them).
public struct PlaneChatHelloEnvelope: Codable, Equatable {
    public var kind: String
    public var v: Int = 1
    public var peerId: String
    public var name: String
    public var app: String
    public var maxFrame: Int
    public var caps: [String]
    public var `private`: PlaneChatPrivateInfo?
    public var directory: [PlaneChatDirectoryEntry]?
    /// Optional avatar palette index (PlaneChatUserProfile.colorIndex); absent
    /// from older senders, ignored by older receivers.
    public var avatarColor: Int?
    public init(kind: String, peerId: String, name: String, app: String,
                maxFrame: Int, caps: [String], `private`: PlaneChatPrivateInfo? = nil,
                directory: [PlaneChatDirectoryEntry]? = nil, avatarColor: Int? = nil) {
        self.kind = kind; self.peerId = peerId; self.name = name; self.app = app
        self.maxFrame = maxFrame; self.caps = caps
        self.`private` = `private`; self.directory = directory
        self.avatarColor = avatarColor
    }
}

public struct PlaneChatChatFrom: Codable, Equatable {
    public var peerId: String
    public var name: String
    public var avatarColor: Int?
    public init(peerId: String, name: String, avatarColor: Int? = nil) {
        self.peerId = peerId; self.name = name; self.avatarColor = avatarColor
    }
}

public struct PlaneChatChatEnvelope: Codable, Equatable {
    public var kind: String = "chat"
    public var v: Int = 1
    public var id: String
    public var text: String
    public var ts: Int64
    public var from: PlaneChatChatFrom?
    public var to: String?
    public var hops: Int?
    public var auth: String?
    public init(id: String, text: String, ts: Int64, from: PlaneChatChatFrom? = nil,
                to: String? = nil, hops: Int? = nil, auth: String? = nil) {
        self.id = id; self.text = text; self.ts = ts
        self.from = from; self.to = to; self.hops = hops; self.auth = auth
    }
}

/// Typing indicator envelope (frame type 11, no ACK, never stored).
/// `auth` carries the same private-key proof as chat when the
/// recipient is private, with chatId "typing:<30s window>" so a
/// captured proof goes stale within a minute.
public struct PlaneChatTypingEnvelope: Codable, Equatable {
    public var kind: String = "typing"
    public var v: Int = 1
    public var ts: Int64
    public var from: PlaneChatChatFrom?
    public var to: String?
    public var typing: Bool
    public var auth: String?
    public init(ts: Int64, from: PlaneChatChatFrom? = nil, to: String? = nil,
                typing: Bool, auth: String? = nil) {
        self.ts = ts; self.from = from; self.to = to
        self.typing = typing; self.auth = auth
    }
    /// 30-second proof window for a millisecond timestamp.
    public static func proofWindow(ts: Int64) -> Int64 { ts / 30_000 }
    public static func proofChatID(ts: Int64) -> String {
        "typing:\(proofWindow(ts: ts))"
    }
}

public struct PlaneChatAuthEnvelope: Codable, Equatable {
    public var kind: String = "auth"
    public var v: Int = 1
    public var `for`: String
    public var from: String
    public var proof: String
    public init(for target: String, from: String, proof: String) {
        self.`for` = target; self.from = from; self.proof = proof
    }
}

public struct PlaneChatAuthResultEnvelope: Codable, Equatable {
    public var kind: String = "auth-result"
    public var v: Int = 1
    public var ok: Bool
    public var reason: String?
    public var retryAfterMs: Int?
    public init(ok: Bool, reason: String? = nil, retryAfterMs: Int? = nil) {
        self.ok = ok; self.reason = reason; self.retryAfterMs = retryAfterMs
    }
}

public struct PlaneChatPeer: Codable, Identifiable, Equatable, Hashable {
    public var id: String            // peerId, stable per device
    public var name: String
    public var platform: String
    public var rssi: Int?
    public var lastSeen: Date
    public var isConnected: Bool
    public var privateInfo: PlaneChatPrivateInfo?
    public var maxFrame: Int
    /// Avatar palette index the peer advertised; nil in stores written
    /// before profiles existed and for peers that never sent one.
    public var avatarColorIndex: Int?
    public init(id: String, name: String, platform: String, rssi: Int? = nil,
                lastSeen: Date = Date(), isConnected: Bool = false,
                privateInfo: PlaneChatPrivateInfo? = nil, maxFrame: Int = PlaneChatProtocol.defaultMaxFrame,
                avatarColorIndex: Int? = nil) {
        self.id = id; self.name = name; self.platform = platform; self.rssi = rssi
        self.lastSeen = lastSeen; self.isConnected = isConnected
        self.privateInfo = privateInfo; self.maxFrame = maxFrame
        self.avatarColorIndex = avatarColorIndex
    }
    public var initials: String { PlaneChatUserProfile.initials(for: name) }
    public var resolvedAvatarColorIndex: Int {
        avatarColorIndex.map(PlaneChatUserProfile.clampedColorIndex)
            ?? PlaneChatUserProfile.colorIndex(forSeed: id)
    }
    /// Private peers need their key (10 letters/numbers, or a
    /// legacy 5-digit key) before you can message them; everyone
    /// else is tap-and-message.
    public var isPrivate: Bool { privateInfo?.required == true }
    public static func isValidPeerID(_ id: String) -> Bool {
        (4...64).contains(id.count) && id.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-"
        }
    }
}

public enum PlaneChatMessageState: String, Codable {
    case queued, sending, sent, delivered, failed, received
    /// Local note for a photo/video handed to AirDrop/Shortcut/share
    /// sheet. Not sent over Bluetooth; receipt is never confirmed.
    case handedOff
}

public struct PlaneChatChatMessage: Codable, Identifiable, Equatable {
    public var id: String
    public var peerID: String
    public var text: String
    public var outgoing: Bool
    public var date: Date
    public var state: PlaneChatMessageState
    /// PlaneChatMediaHandoffMethod raw value for handedOff notes. Optional so
    /// stores written before media handoff still decode (nil).
    public var handoff: String?
    public init(id: String = UUID().uuidString, peerID: String, text: String,
                outgoing: Bool, date: Date = Date(), state: PlaneChatMessageState,
                handoff: String? = nil) {
        self.id = id; self.peerID = peerID; self.text = text
        self.outgoing = outgoing; self.date = date; self.state = state
        self.handoff = handoff
    }
}

/// First-open onboarding: step 1 chooses username/colour/private
/// key, step 2 asks for Bluetooth permission and connects, then the
/// clean AirDrop-style Nearby is the whole main screen (profile,
/// pairing and key controls live behind Settings from then on).
public enum PlaneChatOnboardingStep: Equatable {
    case profile
    case bluetooth
    case done
}

public enum PlaneChatOnboarding {
    /// `onboardingDone` is tri-state on purpose: nil = store written
    /// before onboarding existed (an existing profile/identity means
    /// never nag), false = onboarding started but not finished (so a
    /// kill between steps resumes at the Bluetooth step), true = done.
    public static func step(profileChosen: Bool,
                            onboardingDone: Bool?,
                            hasLegacyIdentity: Bool) -> PlaneChatOnboardingStep {
        switch onboardingDone {
        case .some(true):
            return .done
        case .some(false):
            return profileChosen ? .bluetooth : .profile
        case .none:
            return (profileChosen || hasLegacyIdentity) ? .done : .profile
        }
    }
}

/// Everything persisted on disk, sealed as one AES-GCM blob (PlaneChatEncryptedStore).
public struct PlaneChatStoreSnapshot: Codable, Equatable {
    /// Nil until the first-open profile sheet is saved (and in stores
    /// written before profiles existed).
    public var profile: PlaneChatUserProfile?
    /// Nil in stores written before two-step onboarding; see
    /// PlaneChatOnboarding.step for the tri-state meaning.
    public var onboardingDone: Bool?
    public var peers: [PlaneChatPeer] = []
    public var messages: [PlaneChatChatMessage] = []
    public var queue: [PlaneChatQueuedFrame] = []
    public var seenMessageIDs: [String] = []
    /// Conversations with an unread incoming message (blue dot in
    /// the list). Optional so stores written before unread tracking
    /// still decode (nil = nothing unread).
    public var unreadPeerIDs: [String]?
    public init() {}
}
