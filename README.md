# Sidetools

Tools-first fork of **SideInstaller by FrizzleM** — official repository:
https://github.com/FrizzleM/SideInstaller

Sidetools is not official SideInstaller. Tools is the first/default tab and
installing is an **Install apps** button inside Tools, not a tab. All of
SideInstaller's tools and IPA installation code are kept, plus 20 mega-tools
(compass, offline maps, barcode generator, all-file viewer, password vault,
calculator, shopping/product lists synced with GitHub, PlaneChat offline
messaging, and more). See [`SIDETOOLS.md`](SIDETOOLS.md) for the full list of
changes and the known iOS limits.

## Repository layout

| Path | What lives there |
| --- | --- |
| `ios-app/` | The iPhone/iPad app (SwiftUI). SideInstaller sources, `Assets.xcassets`, `Info.plist`, `ElleKit/` |
| `ios-app/Sidetools/` | The 20 added mega-tools |
| `ios-app/Sidetools/PlaneChat/` | PlaneChat offline messaging, imported verbatim (MIT, see its licence file) |
| `ios-live-activity/` | Live Activity widget extension (pairing code, install progress) |
| `ios-tests/` | Swift unit tests, run inside the app on a simulator |
| `rust-core/` | Rust core (signing/install engine), exposed to Swift as `SideInstallerFFI.xcframework` |
| `rust-core/vendor/` | Vendored crates — upstream code, do not reformat or edit casually |
| `scripts/` | Build and check scripts (`build-ipa.sh`, `check-ios.sh`, `test-rust.sh`, …) |
| `build-rust.sh` | Builds the Rust XCFramework into the repo root; kept at the root because the scripts call `./build-rust.sh` |
| `project.yml` | XcodeGen spec — the source of truth for the Xcode project |
| `.github/workflows/checks.yml` | CI: Rust tests + clippy, simulator build + Swift tests, translation check |
| `SIDETOOLS.md` | What this fork changed, attribution and licence notes |
| `LICENSE.md` | SideInstaller License (Copyright (c) 2026 FrizzleM) |

Generated files are not committed (see `.gitignore`): the Xcode project
(`SideInstaller.xcodeproj`, generated from `project.yml`), the Rust
XCFramework, build folders and IPAs.

## Building and checking

Needs a Mac with Xcode (iOS 27 SDK), Rust and XcodeGen
(`brew install xcodegen`).

```sh
# Simulator build + unit tests (same as CI)
bash scripts/check-ios.sh

# Rust tests
bash scripts/test-rust.sh

# Translation tables: every L("…") string translated in every language
python3 scripts/check_translations.py
```

No signing team is pinned in `project.yml` — select your own team in Xcode
(Signing & Capabilities) so the app signs with your account.

## Formatting

`.editorconfig` and `.gitattributes` set the house style: LF line endings,
UTF-8, final newline, no trailing whitespace; 4-space indent for Swift, Rust,
Python and shell, 2-space for YAML, JSON and Markdown. Xcode plists keep
their tab indent. Vendored code under `rust-core/vendor/` and the imported
PlaneChat sources keep their upstream formatting.

## Licence

Personal/educational/non-commercial use under the SideInstaller License in
[`LICENSE.md`](LICENSE.md): source distribution must include the licence and
copyright notice and clearly indicate changes (see `SIDETOOLS.md`). No
commercial use and no redistribution of official SideInstaller releases/IPAs
without prior written authorization from FrizzleM. PlaneChat is MIT-licensed;
see `ios-app/Sidetools/PlaneChat/LICENSE-PlaneChat.txt`.
