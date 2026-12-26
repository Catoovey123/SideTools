// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation

/// Pure presentation rules for the Messages-style list and thread:
/// when a centred timestamp separator appears, which bubbles group
/// together (tight spacing, tail only on the last), the right-hand
/// time in a conversation row, and emoji-only messages rendering
/// large with no bubble. Kept in Core so the rules are unit-tested
/// even though the SwiftUI layer cannot compile off a Mac.
public enum PlaneChatMessagesPresentation {
    /// Separator before the first message, after an hour's gap, or
    /// when the day changes — the cadence Messages uses.
    public static func showsTimestamp(previous: Date?, current: Date,
                                      calendar: Calendar = .current) -> Bool {
        guard let previous else { return true }
        if !calendar.isDate(previous, inSameDayAs: current) { return true }
        return current.timeIntervalSince(previous) >= 3_600
    }

    /// Consecutive same-direction messages inside two minutes read
    /// as one group: 2pt apart, only the last carries the tail.
    public static func sameGroup(previous: PlaneChatChatMessage,
                                 current: PlaneChatChatMessage,
                                 calendar: Calendar = .current) -> Bool {
        previous.outgoing == current.outgoing
            && calendar.isDate(previous.date, inSameDayAs: current.date)
            && current.date.timeIntervalSince(previous.date) < 120
            && current.date >= previous.date
    }

    /// "Today 9:41 AM" / "Yesterday 9:41 AM" / "Monday 9:41 AM" /
    /// "Dec 13, 2026, 9:41 AM" for the centred separator.
    public static func timestampLabel(for date: Date, now: Date = Date(),
                                      calendar: Calendar = .current,
                                      locale: Locale = .current) -> String {
        let time = formatter("h:mm a", locale).string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday \(time)"
        }
        let days = calendar.dateComponents([.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)).day ?? 99
        if days >= 0 && days < 7 {
            return "\(formatter("EEEE", locale).string(from: date)) \(time)"
        }
        return "\(formatter("MMM d, yyyy", locale).string(from: date)), \(time)"
    }

    /// Conversation-row time: today "9:41 AM", yesterday "Yesterday",
    /// this week "Monday", older "12/13/26" (locale short date).
    public static func listTimeLabel(for date: Date, now: Date = Date(),
                                     calendar: Calendar = .current,
                                     locale: Locale = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return formatter("h:mm a", locale).string(from: date)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let days = calendar.dateComponents([.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)).day ?? 99
        if days >= 0 && days < 7 {
            return formatter("EEEE", locale).string(from: date)
        }
        let f = DateFormatter()
        f.calendar = calendar; f.locale = locale
        f.dateStyle = .short; f.timeStyle = .none
        return f.string(from: date)
    }

    /// 1-3 emoji and nothing else render large, bubble-free.
    /// Returns the emoji count, or nil for ordinary text.
    public static func emojiOnlyCount(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 3 else { return nil }
        for character in trimmed {
            let scalars = Array(character.unicodeScalars)
            let isEmoji = scalars.contains {
                $0.properties.isEmojiPresentation
                    || ($0.properties.isEmoji && $0.value > 0x238C)
            }
            let onlyEmojiParts = scalars.allSatisfy {
                $0.properties.isEmoji || $0.value == 0x200D
                    || (0xFE00...0xFE0F).contains($0.value)
                    || (0x1F3FB...0x1F3FF).contains($0.value)
            }
            guard isEmoji && onlyEmojiParts else { return nil }
        }
        return trimmed.count
    }

    /// Conversation search: name or last-message preview, case- and
    /// diacritic-insensitive; empty query matches everything.
    public static func matches(query: String, name: String,
                               preview: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive,
                                              .diacriticInsensitive]
        return name.range(of: q, options: options) != nil
            || preview.range(of: q, options: options) != nil
    }

    /// Unread-count badge text: nil when nothing is unread, "3",
    /// capped at "99+" so the pill never stretches the toolbar.
    public static func unreadBadgeLabel(count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 99 ? "99+" : String(count)
    }

    /// Presence line for Nearby/recent/details: "Nearby now" when
    /// connected, else a relative last-seen ("Last seen 5m ago",
    /// "Last seen Yesterday 9:41 AM" once it is a day old).
    public static func presenceLabel(isConnected: Bool,
                                     lastSeen: Date,
                                     now: Date = Date(),
                                     calendar: Calendar = .current,
                                     locale: Locale = .current) -> String {
        if isConnected { return "Nearby now" }
        let seconds = max(0, now.timeIntervalSince(lastSeen))
        if seconds < 60 { return "Last seen just now" }
        if seconds < 3_600 {
            return "Last seen \(Int(seconds / 60))m ago"
        }
        if seconds < 86_400 {
            return "Last seen \(Int(seconds / 3_600))h ago"
        }
        return "Last seen \(timestampLabel(for: lastSeen, now: now, calendar: calendar, locale: locale))"
    }

    private static func formatter(_ format: String,
                                  _ locale: Locale) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = format
        return f
    }
}
