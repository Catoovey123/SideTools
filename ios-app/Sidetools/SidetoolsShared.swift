import SwiftUI
import CryptoKit
import Security
import UIKit

// Sidetools: Tools-first fork of SideInstaller (attribution in About/README).
// Installing lives as a button inside Tools; the 20 mega-tools below group
// every SideInstaller tool plus Caspar's added tools, massively merged.

struct SidetoolsMega: Identifiable {
    let id: Int
    let title: String
    let icon: String
    let summary: String
}

enum SidetoolsCatalog {
    static let all: [SidetoolsMega] = [
        .init(id: 1, title: "Sideloading Centre", icon: "square.and.arrow.down", summary: "Install, sources, Side by Side, JIT, sideloaded apps"),
        .init(id: 2, title: "Signing & Pairing Centre", icon: "key.fill", summary: "Pairing file, certificates, entitlements, Loopback, Developer Mode"),
        .init(id: 3, title: "IPA & App Inspector", icon: "shippingbox.fill", summary: "IPA info, contents, hashes, plist, links tester"),
        .init(id: 4, title: "Location & Maps", icon: "location.fill", summary: "Location spoofer, coordinates, sun/moon, converters"),
        .init(id: 5, title: "Network Centre", icon: "wifi", summary: "Wi-Fi tester, ping, port scan, Bonjour, Wi-Fi QR"),
        .init(id: 6, title: "Device Health & Diagnostics", icon: "iphone", summary: "Specs, battery, storage, thermal, carrier"),
        .init(id: 7, title: "Sensors & Measurement", icon: "compass.drawing", summary: "Compass, level, barometer, decibel, flashlight"),
        .init(id: 8, title: "Scanner & Codes", icon: "barcode.viewfinder", summary: "QR/barcode scan + generator, NFC note, OCR, magnifier"),
        .init(id: 9, title: "File Viewer & Manager", icon: "folder.fill", summary: "View all file types, hashes, EXIF, text editor"),
        .init(id: 10, title: "Security & Privacy", icon: "lock.shield.fill", summary: "Password vault, 2FA, clarity check, PIN master controls"),
        .init(id: 11, title: "Calculator & Maths", icon: "function", summary: "Every calculator and converter in one tool"),
        .init(id: 12, title: "Productivity, Time & Lists", icon: "checklist", summary: "Shopping/product lists linked to GitHub, timers, clocks"),
        .init(id: 13, title: "Voice, Notes & Offline Messaging", icon: "mic.fill", summary: "Voice memos, notes, PlaneChat + Listener (overhear nearby)"),
        .init(id: 14, title: "Media & Creative", icon: "paintpalette.fill", summary: "Sketch, pixel art, meme, palettes, icon maker"),
        .init(id: 15, title: "Music & Audio", icon: "music.note", summary: "Piano, drum pad, metronome, tuner tones, chords"),
        .init(id: 16, title: "Language & Accessibility", icon: "character.bubble.fill", summary: "Phrasebook, Braille, sign alphabet, text to speech"),
        .init(id: 17, title: "Developer Tools", icon: "hammer.fill", summary: "JSON, regex, hashes, Base64, JWT, API tester"),
        .init(id: 18, title: "Electronics & Making", icon: "cpu.fill", summary: "Arduino/ESP32/Pi pinouts, resistor, soldering guide"),
        .init(id: 19, title: "Shortcuts, Widgets & Customisation", icon: "square.grid.2x2.fill", summary: "Shortcut runner, deep links, notification tester"),
        .init(id: 20, title: "Fun, Tests & Random", icon: "dice.fill", summary: "Dice, decision wheel, screen/touch/speaker tests"),
    ]
}

/// PIN master control: when set and locked, installing is gated in-app.
/// (In-app gate only; it cannot stop other installers or deleting the app.)
enum SidetoolsPIN {
    private static let hashKey = "sidetools.pinHash"
    private static let lockedKey = "sidetools.installLocked"
    static var isSet: Bool { UserDefaults.standard.string(forKey: hashKey) != nil }
    static var installLocked: Bool {
        get { UserDefaults.standard.bool(forKey: lockedKey) }
        set { UserDefaults.standard.set(newValue, forKey: lockedKey) }
    }
    static func set(_ pin: String) {
        UserDefaults.standard.set(sha256(pin), forKey: hashKey)
        installLocked = true
    }
    static func clear() {
        UserDefaults.standard.removeObject(forKey: hashKey)
        installLocked = false
    }
    static func check(_ pin: String) -> Bool {
        UserDefaults.standard.string(forKey: hashKey) == sha256(pin)
    }
    static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Minimal Keychain wrapper for vault entries and tokens.
enum SidetoolsKeychain {
    static func set(_ value: String, account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "Sidetools",
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "Sidetools",
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete(account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "Sidetools",
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
    }
    static func accounts() -> [String] {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "Sidetools",
                                    kSecReturnAttributes as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }
}

struct SidetoolsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.08)))
    }
}

struct SidetoolsPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(spacing: 14) { content }
                .padding(16)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

func sidetoolsCopy(_ s: String) { UIPasteboard.general.string = s }

func sidetoolsOpen(_ urlString: String) {
    guard let url = URL(string: urlString) else { return }
    UIApplication.shared.open(url)
}

extension Data {
    var sidetoolsHex: String { map { String(format: "%02x", $0) }.joined() }
}
