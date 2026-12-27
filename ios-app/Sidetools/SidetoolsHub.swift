import SwiftUI

/// The 20 mega-tools grid shown inside Tools, under the Install button.
struct SidetoolsHubView: View {
    @ObservedObject var pairingManager: PairingManager
    @ObservedObject var certManager: CertManager
    @ObservedObject var locationManager: LocationManager
    @ObservedObject var entitlementsManager: EntitlementsManager
    @ObservedObject var appsManager: SideloadedAppsManager
    @ObservedObject var sideBySideManager: SideBySideManager
    @ObservedObject var sourcesManager: SourcesManager
    @ObservedObject var jitManager: JITManager

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("20 mega-tools").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
            NavigationLink { SidetoolsExtraToolsView() } label: { Label("Extra Tools", systemImage:"wrench.and.screwdriver.fill").font(.headline) }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(SidetoolsCatalog.all) { mega in
                    NavigationLink {
                        detail(mega.id)
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: mega.icon).font(.system(size: 28))
                            Text(mega.title)
                                .font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.center)
                                .lineLimit(2).minimumScaleFactor(0.7)
                            Text(mega.summary)
                                .font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center).lineLimit(3)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 132)
                        .background(RoundedRectangle(cornerRadius: 18)
                            .fill(Theme.card).overlay(RoundedRectangle(cornerRadius:18).stroke(Theme.hairline))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func detail(_ id: Int) -> some View {
        switch id {
        case 1:
            SidetoolsSideloadingCentre(appsManager: appsManager,
                                       sideBySideManager: sideBySideManager,
                                       sourcesManager: sourcesManager,
                                       jitManager: jitManager)
        case 2:
            SidetoolsSigningCentre(pairingManager: pairingManager,
                                   certManager: certManager,
                                   entitlementsManager: entitlementsManager)
        case 3: SidetoolsIPAInspector()
        case 4: SidetoolsLocationMaps(locationManager: locationManager)
        case 5: SidetoolsNetworkCentre()
        case 6: SidetoolsDeviceHealth()
        case 7: SidetoolsSensors()
        case 8: SidetoolsScannerCodes()
        case 9: SidetoolsFileViewer()
        case 10: SidetoolsSecurityPrivacy()
        case 11: SidetoolsCalculator()
        case 12: SidetoolsProductivity()
        case 13: SidetoolsVoiceNotes()
        case 14: SidetoolsMediaCreative()
        case 15: SidetoolsMusicAudio()
        case 16: SidetoolsLanguage()
        case 17: SidetoolsDeveloper()
        case 18: SidetoolsElectronics()
        case 19: SidetoolsShortcutsCustom()
        default: SidetoolsFunTests()
        }
    }
}

/// Install entry point inside Tools. Gated by the PIN master control when set.
struct SidetoolsInstallButton: View {
    @State private var pinEntry = ""
    @State private var unlocked = false
    @State private var wrong = false

    var body: some View {
        if SidetoolsPIN.isSet && SidetoolsPIN.installLocked && !unlocked {
            VStack(spacing: 10) {
                Label("Installing is locked", systemImage: "lock.fill")
                    .font(.headline)
                SecureField("PIN", text: $pinEntry)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                if wrong { Text("Wrong PIN").foregroundStyle(.red).font(.caption) }
                Button("Unlock installing") {
                    if SidetoolsPIN.check(pinEntry) { unlocked = true; wrong = false }
                    else { wrong = true }
                    pinEntry = ""
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.secondary.opacity(0.08)))
        } else {
            NavigationLink {
                ContentView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Install apps").font(.headline)
                        Text("SideStore, LiveContainer, custom IPA — inside Tools")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.accentColor.opacity(0.15)))
            }
            .buttonStyle(.plain)
        }
    }
}

struct SidetoolsSideloadingCentre: View {
    @ObservedObject var appsManager: SideloadedAppsManager
    @ObservedObject var sideBySideManager: SideBySideManager
    @ObservedObject var sourcesManager: SourcesManager
    @ObservedObject var jitManager: JITManager
    var body: some View {
        SidetoolsPage(title: "Sideloading Centre") {
            SidetoolsInstallButton()
            linkRow("App sources", "tray.full.fill") { SourcesView(manager: sourcesManager, appsManager: appsManager) }
            linkRow("Sideloaded apps & expiry", "apps.iphone") { AppsView(manager: appsManager) }
            linkRow("Side by Side (nearby iPhone)", "iphone.radiowaves.left.and.right") { SideBySideView(manager: sideBySideManager) }
            linkRow("JIT enabler", "bolt.fill") { JITView(manager: jitManager) }
            SidetoolsSection(title: "Also in this tool") {
                Text("Custom IPA from Files or a link, batch queue, deep links (install / pairing file / certificate, asked before acting), TestFlight link checker and install history live in Install, Sources and Sideloaded apps above — the original SideTools engine, unchanged.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    private func linkRow<D: View>(_ title: String, _ icon: String,
                                  @ViewBuilder destination: () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack { Label(title, systemImage: icon); Spacer(); Image(systemName: "chevron.right") }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.08)))
        }.buttonStyle(.plain)
    }
}

struct SidetoolsSigningCentre: View {
    @ObservedObject var pairingManager: PairingManager
    @ObservedObject var certManager: CertManager
    @ObservedObject var entitlementsManager: EntitlementsManager
    var body: some View {
        SidetoolsPage(title: "Signing & Pairing Centre") {
            if Engine.deviceCanSelfPair {
                linkRow("Pairing file", "link") { PairingView(manager: pairingManager) }
            }
            linkRow("Certificates", "checkmark.seal.fill") { CertsView(manager: certManager) }
            linkRow("Entitlements", "list.bullet.rectangle.fill") { EntitlementsView(manager: entitlementsManager) }
            SidetoolsSection(title: "Loopback & Developer Mode") {
                Text("Loopback/WireGuard tester, Developer Mode section, saved Apple IDs, custom Anisette server and update checker are in Settings (gear in Tools) and the Pairing page — original SideTools tools, kept.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("Device: \(UIDevice.current.name) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                    .font(.callout)
                if let id = UIDevice.current.identifierForVendor {
                    Button("Copy vendor ID") { sidetoolsCopy(id.uuidString) }
                }
            }
        }
    }
    private func linkRow<D: View>(_ title: String, _ icon: String,
                                  @ViewBuilder destination: () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack { Label(title, systemImage: icon); Spacer(); Image(systemName: "chevron.right") }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.08)))
        }.buttonStyle(.plain)
    }
}
