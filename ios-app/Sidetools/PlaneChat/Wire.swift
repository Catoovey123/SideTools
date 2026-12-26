// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation

public enum PlaneChatFrameType: UInt8 {
    case hello = 1, welcome = 2, chat = 3, ack = 4, nack = 5
    case ping = 6, pong = 7, bye = 8, auth = 9, authResult = 10
    /// Typing indicator (envelope, no ACK). Older peers drop the
    /// unknown type whole, so this is safe to send to any peer.
    case typing = 11
}

public enum PlaneChatAckStatus: UInt8 {
    case accepted = 0        // accepted / forwarded live
    case malformed = 1       // do not retry
    case storedAtRelay = 2   // final peer has NOT acked — UI must say so
    case privateRejected = 3 // missing/wrong key proof, or cooldown
}

/// One BLE frame: 12-byte header + payload chunk + 4-byte CRC-32 trailer.
/// All integers big-endian. See docs/PROTOCOL.md.
public struct PlaneChatFrame: Equatable {
    public var type: PlaneChatFrameType
    public var flags: UInt8          // bit 0 = relayed
    public var messageId: UInt32     // non-zero, per-sender per-hop; retries reuse it
    public var seq: UInt16
    public var total: UInt16
    public var payload: Data
    public init(type: PlaneChatFrameType, flags: UInt8 = 0, messageId: UInt32,
                seq: UInt16 = 0, total: UInt16 = 1, payload: Data = Data()) {
        self.type = type; self.flags = flags; self.messageId = messageId
        self.seq = seq; self.total = total; self.payload = payload
    }
}

public enum PlaneChatWireError: Error, Equatable {
    case tooLarge, truncated, badMagic, badVersion, badCRC, badType
}

public enum PlaneChatWire {
    public static func encode(_ frame: PlaneChatFrame) throws -> Data {
        guard frame.messageId != 0, frame.total >= 1, frame.seq < frame.total else {
            throw PlaneChatWireError.tooLarge
        }
        var out = Data()
        out.append(PlaneChatProtocol.magic)
        out.append((PlaneChatProtocol.version << 4) | frame.type.rawValue)
        out.append(frame.flags)
        out.append(0) // reserved
        appendBE(frame.messageId, to: &out)
        appendBE(frame.seq, to: &out)
        appendBE(frame.total, to: &out)
        out.append(frame.payload)
        appendBE(crc32(out), to: &out)
        return out
    }

    /// Bad magic/version/CRC frames are dropped whole, no NACK (header untrusted).
    public static func decode(_ data: Data) throws -> PlaneChatFrame {
        let bytes = [UInt8](data)
        guard bytes.count >= PlaneChatProtocol.headerBytes + PlaneChatProtocol.trailerBytes else {
            throw PlaneChatWireError.truncated
        }
        guard bytes.count <= PlaneChatProtocol.maxReceiveFrame else { throw PlaneChatWireError.tooLarge }
        guard bytes[0] == PlaneChatProtocol.magic else { throw PlaneChatWireError.badMagic }
        guard bytes[1] >> 4 == PlaneChatProtocol.version else { throw PlaneChatWireError.badVersion }
        guard let type = PlaneChatFrameType(rawValue: bytes[1] & 0x0F) else { throw PlaneChatWireError.badType }
        let stored = readBE32(bytes, at: bytes.count - 4)
        guard crc32(Data(bytes.dropLast(4))) == stored else { throw PlaneChatWireError.badCRC }
        let total = readBE16(bytes, at: 10)
        let seq = readBE16(bytes, at: 8)
        guard total >= 1, seq < total else { throw PlaneChatWireError.truncated }
        return PlaneChatFrame(type: type, flags: bytes[2],
                     messageId: readBE32(bytes, at: 4), seq: seq, total: total,
                     payload: Data(bytes[12..<(bytes.count - 4)]))
    }

    /// Split an envelope into frames of at most maxFrame bytes.
    /// Start at 20-byte frames; after hello use min(peer maxFrame, ATT, 512).
    public static func frames(type: PlaneChatFrameType, messageId: UInt32, envelope: Data,
                              maxFrame: Int, flags: UInt8 = 0) throws -> [Data] {
        guard envelope.count <= PlaneChatProtocol.maxEnvelopeBytes else { throw PlaneChatWireError.tooLarge }
        let payloadPerFrame = max(1, min(maxFrame, PlaneChatProtocol.maxSendFrame)
                                  - PlaneChatProtocol.headerBytes - PlaneChatProtocol.trailerBytes)
        let total = max(1, (envelope.count + payloadPerFrame - 1) / payloadPerFrame)
        guard total <= Int(UInt16.max) else { throw PlaneChatWireError.tooLarge }
        return try (0..<total).map { seq in
            let start = seq * payloadPerFrame
            let end = min(start + payloadPerFrame, envelope.count)
            return try encode(PlaneChatFrame(type: type, flags: flags, messageId: messageId,
                                    seq: UInt16(seq), total: UInt16(total),
                                    payload: envelope.subdata(in: start..<end)))
        }
    }

    /// NACK payload: missing seqs, uint16 BE each.
    public static func nackPayload(missing: [UInt16]) -> Data {
        var out = Data()
        for seq in missing { appendBE(seq, to: &out) }
        return out
    }
    public static func nackSeqs(from payload: Data) -> [UInt16] {
        let bytes = [UInt8](payload)
        return stride(from: 0, to: bytes.count - 1, by: 2).map { readBE16(bytes, at: $0) }
    }

    /// CRC-32 IEEE (reflected poly 0xEDB88320, init/xorout 0xFFFFFFFF).
    /// Error detection only — not authentication, not encryption.
    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    static func appendBE(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value >> 24)); data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF)); data.append(UInt8(value & 0xFF))
    }
    static func appendBE(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value >> 8)); data.append(UInt8(value & 0xFF))
    }
    static func readBE32(_ bytes: [UInt8], at i: Int) -> UInt32 {
        UInt32(bytes[i]) << 24 | UInt32(bytes[i + 1]) << 16
            | UInt32(bytes[i + 2]) << 8 | UInt32(bytes[i + 3])
    }
    static func readBE16(_ bytes: [UInt8], at i: Int) -> UInt16 {
        UInt16(bytes[i]) << 8 | UInt16(bytes[i + 1])
    }
}

/// Reassembles chunked envelopes. One envelope in flight per direction
/// per connection (stop-and-wait); duplicates are ignored here and
/// deduped again by end-to-end id in the model.
public final class PlaneChatEnvelopeReassembler {
    private struct Partial { var type: PlaneChatFrameType; var total: UInt16; var parts: [UInt16: Data] }
    private var partials: [UInt32: Partial] = [:]
    public init() {}

    /// Returns the assembled envelope when the last missing chunk arrives.
    public func ingest(_ frame: PlaneChatFrame) -> (type: PlaneChatFrameType, messageId: UInt32, envelope: Data)? {
        if frame.total == 1 { return (frame.type, frame.messageId, frame.payload) }
        var partial = partials[frame.messageId]
            ?? Partial(type: frame.type, total: frame.total, parts: [:])
        partial.parts[frame.seq] = frame.payload
        partials[frame.messageId] = partial
        guard partial.parts.count == Int(partial.total) else { return nil }
        var joined = Data()
        for seq in 0..<partial.total { joined.append(partial.parts[seq] ?? Data()) }
        partials[frame.messageId] = nil
        guard joined.count <= PlaneChatProtocol.maxEnvelopeBytes else { return nil }
        return (partial.type, frame.messageId, joined)
    }

    /// Seqs still missing for an in-flight envelope (for NACK), if known.
    public func missingSeqs(messageId: UInt32) -> [UInt16] {
        guard let partial = partials[messageId] else { return [] }
        return (0..<partial.total).filter { partial.parts[$0] == nil }
    }

    public func reset() { partials.removeAll() }
}
