// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation
import CryptoKit

/// Encrypted local storage: the whole snapshot (peers, messages, queue)
/// is one AES-256-GCM sealed file. The device key is generated once and
/// kept in the Keychain by the app; it never leaves the device and is
/// unrelated to the private key, so storage stays strong even
/// though the gate key is short (and legacy keys shorter still).
public final class PlaneChatEncryptedStore {
    private let fileURL: URL
    private let key: SymmetricKey

    public init(fileURL: URL, key: SymmetricKey) {
        self.fileURL = fileURL
        self.key = key
    }

    public func load() throws -> PlaneChatStoreSnapshot {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return PlaneChatStoreSnapshot() }
        let sealedData = try Data(contentsOf: fileURL)
        let box = try AES.GCM.SealedBox(combined: sealedData)
        let plain = try AES.GCM.open(box, using: key)
        return try JSONDecoder().decode(PlaneChatStoreSnapshot.self, from: plain)
    }

    public func save(_ snapshot: PlaneChatStoreSnapshot) throws {
        let plain = try JSONEncoder().encode(snapshot)
        let sealed = try AES.GCM.seal(plain, using: key)
        guard let combined = sealed.combined else { throw PlaneChatWireError.tooLarge }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        #if os(iOS)
        try combined.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try combined.write(to: fileURL, options: [.atomic])
        #endif
    }

    public func wipe() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    public static func newDeviceKey() -> SymmetricKey { SymmetricKey(size: .bits256) }
    public static func key(from data: Data) -> SymmetricKey { SymmetricKey(data: data) }
    public static func data(from key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }
}
