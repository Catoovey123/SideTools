// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation
import CryptoKit
import CommonCrypto

/// The private key gate (docs/PROTOCOL.md "Private mode").
///
/// "Someone needs your key to message you." New keys are exactly 10
/// letters/numbers (A-Za-z0-9, no symbols or spaces), case-insensitive
/// and normalised to uppercase before PBKDF2, storage, sharing or
/// display. Legacy exactly-5-digit keys are accepted only when
/// entering/verifying a peer's old key or parsing a share code (and
/// when unlocking an existing stored verifier); they are never
/// accepted when setting/rotating your own key or in onboarding.
/// The key itself is never sent or stored: we keep a PBKDF2 verifier
/// in the Keychain, advertise a public salt+challenge in hello, and
/// senders prove knowledge with
/// SHA256("planechat-private-v1:" + verifier + ":" + challenge + ":" + context).
///
/// Honest limit: a new key has 36^10 possibilities, but a legacy
/// 5-digit key still has only 100,000. This is a convenience gate
/// against random nearby strangers, not strong crypto — captured
/// salt+challenge+proof can be brute-forced offline (PBKDF2 only slows
/// it), identity is self-asserted, and chat text is plaintext on the
/// radio unless BLE link encryption is negotiated. Never reuse an
/// important password or PIN as this key.
public enum PlaneChatPrivateKey {
    public static let iterations = 60_000

    /// ASCII-uppercase a key (a-z -> A-Z; everything else unchanged,
    /// so legacy 5-digit keys pass through exactly as before).
    public static func normalize(_ key: String) -> String {
        String(key.map { ch -> Character in
            guard let value = ch.asciiValue, (97...122).contains(value)
            else { return ch }
            return Character(UnicodeScalar(value - 32))
        })
    }

    /// NEW key format only: exactly 10 chars, A-Za-z0-9.
    public static func isValid(_ key: String) -> Bool {
        key.count == 10 && key.allSatisfy { ch in
            guard let value = ch.asciiValue else { return false }
            return (48...57).contains(value) || (65...90).contains(value)
                || (97...122).contains(value)
        }
    }

    /// Legacy key format: exactly 5 digits.
    public static func isLegacy(_ key: String) -> Bool {
        key.count == 5 && key.allSatisfy { ch in
            guard let value = ch.asciiValue else { return false }
            return (48...57).contains(value)
        }
    }

    /// Accepted for entering/verifying a peer's key and for parsing
    /// share codes: a new key, or a peer's legacy 5-digit key.
    /// NOT for setting/rotating your own key or onboarding.
    public static func isAccepted(_ key: String) -> Bool {
        isValid(key) || isLegacy(key)
    }

    /// Generate a new key: 10 chars from A-Z0-9. Rejection sampling
    /// (bytes >= 252 = 7*36 are discarded) over the secure system
    /// RNG, so every character is unbiased.
    public static func generate() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var result = ""
        result.reserveCapacity(10)
        while result.count < 10 {
            let byte = UInt8.random(in: 0...255)
            guard byte < 252 else { continue }
            result.append(alphabet[Int(byte) % 36])
        }
        return result
    }

    /// PBKDF2-HMAC-SHA256(key, saltBytes, 60000, 32 bytes), hex.
    public static func verifier(key: String, saltHex: String) -> String {
        let salt = Data(hex: saltHex)
        var derived = Data(count: 32)
        let password = Array(normalize(key).utf8)
        _ = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    password, password.count,
                    saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    derivedBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), 32)
            }
        }
        return derived.hexString
    }

    public static func proof(verifierHex: String, challengeHex: String, context: String) -> String {
        let material = "planechat-private-v1:\(verifierHex):\(challengeHex):\(context)"
        return Data(SHA256.hash(data: Data(material.utf8))).hexString
    }

    /// Proof a sender attaches: context "<target>:<sender>" for AUTH,
    /// "<target>:<sender>:<chatId>" per message in chat.auth.
    public static func proof(key: String, target: PlaneChatPrivateInfo, targetPeerId: String,
                             senderPeerId: String, chatId: String? = nil) -> String {
        let context = chatId.map { "\(targetPeerId):\(senderPeerId):\($0)" }
            ?? "\(targetPeerId):\(senderPeerId)"
        return proof(verifierHex: verifier(key: key, saltHex: target.salt),
                     challengeHex: target.challenge, context: context)
    }

    public static func randomHex(bytes: Int = 16) -> String {
        Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }).hexString
    }
}

/// What we store (Keychain): verifier + the public salt/challenge we
/// advertise. Rotation = new key, new salt, new challenge; old proofs
/// stop working immediately.
public struct PlaneChatGateRecord: Codable, Equatable {
    public var salt: String
    public var challenge: String
    public var verifier: String
    public init(key: String, salt: String = PlaneChatPrivateKey.randomHex(),
                challenge: String = PlaneChatPrivateKey.randomHex()) {
        self.salt = salt
        self.challenge = challenge
        self.verifier = PlaneChatPrivateKey.verifier(key: key, saltHex: salt)
    }
    public var publicInfo: PlaneChatPrivateInfo {
        PlaneChatPrivateInfo(required: true, salt: salt, challenge: challenge)
    }
    public func matches(key: String) -> Bool {
        Self.constantTimeEqual(PlaneChatPrivateKey.verifier(key: key, saltHex: salt), verifier)
    }
    /// Verify a sender's proof against our verifier.
    public func verify(proof: String, targetPeerId: String, senderPeerId: String,
                       chatId: String? = nil) -> Bool {
        let context = chatId.map { "\(targetPeerId):\(senderPeerId):\($0)" }
            ?? "\(targetPeerId):\(senderPeerId)"
        let expected = PlaneChatPrivateKey.proof(verifierHex: verifier, challengeHex: challenge,
                                        context: context)
        return Self.constantTimeEqual(expected, proof.lowercased())
    }
    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8), bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }
}

/// Spec rate limit: 5 failures → 60s cooldown during which even correct
/// proofs are rejected. Persisted by the app so relaunch doesn't reset it.
public struct PlaneChatRateLimiter: Codable, Equatable {
    public var failures: Int = 0
    public var lockedUntil: Date?
    public init() {}
    public func waitRemaining(now: Date = Date()) -> TimeInterval {
        guard let until = lockedUntil else { return 0 }
        return max(0, until.timeIntervalSince(now))
    }
    public mutating func recordFailure(now: Date = Date()) {
        failures += 1
        if failures >= 5 { lockedUntil = now.addingTimeInterval(60) }
    }
    public mutating func recordSuccess() { failures = 0; lockedUntil = nil }
}

/// Share code, exact text a QR code encodes:
/// PLANECHAT1:<peerId>:<10 letters/numbers, uppercase>
/// (a legacy 5-digit key still parses, for old share codes).
public enum PlaneChatShareCode {
    public static func make(peerId: String, key: String) -> String {
        "PLANECHAT1:\(peerId):\(PlaneChatPrivateKey.normalize(key))"
    }
    public static func parse(_ text: String) -> (peerId: String, key: String)? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "PLANECHAT1",
              PlaneChatPeer.isValidPeerID(String(parts[1])),
              PlaneChatPrivateKey.isAccepted(String(parts[2]))
        else { return nil }
        return (String(parts[1]), PlaneChatPrivateKey.normalize(String(parts[2])))
    }
}

extension Data {
    init(hex: String) {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            if let byte = UInt8(hex[index..<next], radix: 16) { data.append(byte) }
            index = next
        }
        self = data
    }
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
