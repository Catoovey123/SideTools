// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import Foundation

/// Photo/video AirDrop handoff (Apple platforms only).
///
/// PlaneChat chat itself is text over Bluetooth; media never travels
/// over BLE. Instead the chosen file is handed to the system: either
/// the share sheet (which receives the actual file — the reliable
/// path, AirDrop is one tap inside it) or a user-made Shortcut run by
/// URL. A URL-run shortcut cannot receive the file bytes, so that
/// path only launches the shortcut, which must ask for the file again
/// (see the app READMEs for the "PlaneChat AirDrop" shortcut setup).
/// Neither path can confirm the other person received anything, and
/// the in-chat placeholder says exactly that. It is a local note in
/// this device's history only — it is not sent to the peer.
public enum PlaneChatMediaHandoffMethod: String, Codable, Equatable {
    case shortcut
    case shareSheet
}

public enum PlaneChatMediaHandoff {
    /// Name of the user-created shortcut the button launches.
    public static let shortcutName = "PlaneChat AirDrop"

    /// `shortcuts://run-shortcut?name=PlaneChat%20AirDrop`, with the
    /// name percent-encoded. No input is (or can be) attached.
    public static func shortcutURL(name: String = shortcutName) -> URL? {
        // Manual percent-encoding (unreserved characters only) so the
        // result is exactly ...?name=PlaneChat%20AirDrop on every OS
        // version, with &, =, + etc. in a name safely encoded too.
        let allowed = CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: "-._~"))
        guard let encoded = name.addingPercentEncoding(
            withAllowedCharacters: allowed) else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=\(encoded)")
    }

    public static func mediaKind(fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let videos: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv", "webm"]
        return videos.contains(ext) ? "Video" : "Photo"
    }

    /// Local placeholder shown in the thread after a handoff. Never
    /// claims delivery: AirDrop/Shortcuts give PlaneChat no receipt.
    public static func placeholderText(fileName: String,
                                       via method: PlaneChatMediaHandoffMethod) -> String {
        let name = fileName.isEmpty ? "" : " (\(fileName))"
        let kind = mediaKind(fileName: fileName)
        switch method {
        case .shortcut:
            return "\(kind) handed off to AirDrop via Shortcut\(name) — PlaneChat can't confirm receipt"
        case .shareSheet:
            return "\(kind) handed off to AirDrop via share sheet\(name) — PlaneChat can't confirm receipt"
        }
    }
}
