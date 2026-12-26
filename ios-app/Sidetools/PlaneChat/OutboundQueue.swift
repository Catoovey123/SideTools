// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation

/// A chat envelope waiting for its peer / an ACK. Retries reuse the
/// same wire messageId (protocol rule); end-to-end id is the chat id.
public struct PlaneChatQueuedFrame: Codable, Equatable, Identifiable {
    public var id: String            // end-to-end chat id
    public var peerID: String
    public var wireMessageId: UInt32
    public var envelope: Data        // JSON chat envelope bytes
    public var enqueuedAt: Date
    public var attempts: Int
    public var nextAttemptAt: Date
    public init(id: String, peerID: String, wireMessageId: UInt32,
                envelope: Data, enqueuedAt: Date = Date()) {
        self.id = id; self.peerID = peerID; self.wireMessageId = wireMessageId
        self.envelope = envelope; self.enqueuedAt = enqueuedAt
        self.attempts = 0; self.nextAttemptAt = enqueuedAt
    }
}

/// Offline queue: stop-and-wait per peer, ~4s ACK timeout, ≤3 retries,
/// 1-hour TTL (matching relay store-and-forward bounds), duplicate
/// suppression for incoming end-to-end ids (remember ≥256).
public struct PlaneChatOutboundQueue: Equatable {
    public private(set) var items: [PlaneChatQueuedFrame]
    public private(set) var seenMessageIDs: Set<String>
    public init(items: [PlaneChatQueuedFrame] = [], seenMessageIDs: [String] = []) {
        self.items = items
        self.seenMessageIDs = Set(seenMessageIDs)
    }

    public mutating func enqueue(_ item: PlaneChatQueuedFrame) {
        items.removeAll { $0.id == item.id }
        items.append(item)
    }

    public func due(for peerID: String, now: Date = Date()) -> [PlaneChatQueuedFrame] {
        items.filter { $0.peerID == peerID && $0.nextAttemptAt <= now }
             .sorted { $0.enqueuedAt < $1.enqueuedAt }
    }

    public mutating func markAttempt(id: String, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].attempts += 1
        items[i].nextAttemptAt = now.addingTimeInterval(PlaneChatProtocol.ackTimeout)
    }

    /// NACK / private-rejected: make it due again now (same messageId).
    public mutating func requeue(id: String, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].nextAttemptAt = now
    }

    @discardableResult
    public mutating func acknowledge(wireMessageId: UInt32) -> String? {
        guard let item = items.first(where: { $0.wireMessageId == wireMessageId }) else { return nil }
        items.removeAll { $0.id == item.id }
        return item.id
    }

    public func item(wireMessageId: UInt32) -> PlaneChatQueuedFrame? {
        items.first { $0.wireMessageId == wireMessageId }
    }

    /// Forget queued frames (conversation deleted by the user).
    public mutating func remove(peerID: String) {
        items.removeAll { $0.peerID == peerID }
    }
    public mutating func remove(id: String) {
        items.removeAll { $0.id == id }
    }

    /// Drop expired / retry-exhausted items; returns ids to mark failed.
    public mutating func prune(now: Date = Date()) -> [String] {
        let dead = items.filter {
            now.timeIntervalSince($0.enqueuedAt) > PlaneChatProtocol.queueTTL
                || $0.attempts > PlaneChatProtocol.maxRetries
        }
        items.removeAll { item in dead.contains { $0.id == item.id } }
        return dead.map(\.id)
    }

    public mutating func markSeen(_ messageID: String) -> Bool {
        if seenMessageIDs.contains(messageID) { return false }
        seenMessageIDs.insert(messageID)
        if seenMessageIDs.count > 2_000 { seenMessageIDs = Set(seenMessageIDs.suffix(1_000)) }
        return true
    }
}
