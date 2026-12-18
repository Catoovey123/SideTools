# Sidetools

Tools-first fork of **SideInstaller by FrizzleM** — official repository:
https://github.com/FrizzleM/SideInstaller

Sidetools is not official SideInstaller. It reuses SideInstaller's open-source
tools and IPA installation code (Install, My apps, Pairing, Certificates,
Entitlements, Location spoofing, Sideloaded apps, Sources, Side by Side, JIT,
Loopback/Developer Mode in Settings, Shortcuts actions and the Rust core)
under the SideInstaller License in `LICENSE.md` (Copyright (c) 2026 FrizzleM):
personal/educational/non-commercial use, source distribution with licence and
copyright notice included, changes indicated below. No commercial use and no
redistribution of official SideInstaller releases/IPAs without prior written
authorization from FrizzleM.

## Changes from SideInstaller

- Tools is the first/default tab; installing is an **Install apps button
  inside Tools**, not a tab. My apps and About remain.
- 20 mega-tools in Tools (`ios-app/Sidetools/`), grouping all original
  SideInstaller tools plus added tools: Sideloading Centre; Signing &
  Pairing Centre; IPA & App Inspector; Location & Maps (incl. offline map
  snapshots); Network Centre; Device Health; Sensors & Measurement (compass,
  level, barometer…); Scanner & Codes (QR/barcode scan + barcode generator
  incl. EAN-13); File Viewer & Manager (all file types); Security & Privacy
  (Keychain vault, TOTP, clarity check from public sources, PIN master
  controls locking installing in-app); Calculator & Maths (one tool);
  Productivity/Time/Lists (shopping & product lists synced with GitHub);
  Voice/Notes/Offline Messaging; Media & Creative; Music & Audio; Language
  & Accessibility; Developer Tools; Electronics & Making; Shortcuts/Widgets/
  Customisation; Fun/Tests/Random.
- Display name Sidetools; camera/microphone/photo/motion/Bluetooth usage
  descriptions added for the new tools.
- Known iOS limits are noted in-app (no Wi-Fi scanning, no native call
  recording, no NFC tag emulation, vault AutoFill needs an entitlement,
  sandbox-only file access, PIN gate is in-app only).

## Repository layout

See the layout table in `README.md`. In short: app in `ios-app/` (added
tools in `ios-app/Sidetools/`), Live Activity in `ios-live-activity/`, tests
in `ios-tests/`, Rust engine in `rust-core/` (vendored crates under
`rust-core/vendor/` keep upstream formatting), build/check scripts in
`scripts/`, and `project.yml` as the XcodeGen source of truth. Formatting
house style is in `.editorconfig` / `.gitattributes`.

## PlaneChat

Offline messaging imports **PlaneChat** verbatim from
https://github.com/Catoovey123/PlaneChat (`apps/ios` sources, minus its
`@main` entry) into `ios-app/Sidetools/PlaneChat/`, under the MIT License,
Copyright (c) 2026 Caspar — see
`ios-app/Sidetools/PlaneChat/LICENSE-PlaneChat.txt`. Only changes:
`import PlaneChatCore` removed (same module) and `RootView`/`SettingsView`
renamed `PlaneChatRootView`/`PlaneChatSettingsView` to avoid name collisions
with SideInstaller. Each imported file carries an attribution header.
