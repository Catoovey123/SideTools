import SwiftUI
import CryptoKit
import CoreLocation
import CoreMotion
import Network
import AVFoundation
import UniformTypeIdentifiers
import MapKit

// MARK: - 3. IPA & App Inspector

struct SidetoolsIPAInspector: View {
    @State private var picking = false
    @State private var name = ""
    @State private var size = 0
    @State private var sha = ""
    @State private var entries: [(String, Int)] = []
    @State private var error = ""
    @State private var linkText = ""

    var body: some View {
        SidetoolsPage(title: "IPA & App Inspector") {
            SidetoolsSection(title: "Inspect an IPA / ZIP") {
                Button("Pick IPA or ZIP file") { picking = true }
                    .buttonStyle(.borderedProminent)
                if !error.isEmpty { Text(error).foregroundStyle(.red).font(.callout) }
                if !name.isEmpty {
                    Text("\(name) · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))")
                    Text("SHA-256: \(sha)").font(.caption.monospaced()).textSelection(.enabled)
                    Button("Copy SHA-256") { sidetoolsCopy(sha) }
                    Text("\(entries.count) entries").font(.headline)
                    ForEach(entries.prefix(200), id: \.0) { e in
                        HStack { Text(e.0).font(.caption.monospaced()).lineLimit(1)
                                 Spacer(); Text("\(e.1)").font(.caption) }
                    }
                }
                Text("Lists archive contents and hashes without installing. Bundle ID/icon/entitlements editing stays in Install → customise, and Entitlements in Signing & Pairing.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Link tester") {
                TextField("URL, deep link or TestFlight link", text: $linkText)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                if let url = URL(string: linkText), url.scheme != nil {
                    Text("Scheme: \(url.scheme ?? "-") · Host: \(url.host ?? "-")")
                    Button("Open link") { UIApplication.shared.open(url) }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            inspect(url)
        }
    }

    private func inspect(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            name = url.lastPathComponent; size = data.count
            sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            entries = Self.zipEntries(data)
            error = entries.isEmpty ? "No ZIP entries found (not an IPA/ZIP?)" : ""
        } catch { self.error = error.localizedDescription }
    }

    /// Central-directory listing; no extraction, so nothing is executed.
    static func zipEntries(_ data: Data) -> [(String, Int)] {
        var out: [(String, Int)] = []
        var i = 0
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 3 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24 : 0 }
        while i + 46 < b.count {
            if b[i] == 0x50, b[i + 1] == 0x4B, b[i + 2] == 0x01, b[i + 3] == 0x02 {
                let nameLen = u16(i + 28), extra = u16(i + 30), comment = u16(i + 32)
                let uncompressed = u32(i + 24)
                if i + 46 + nameLen <= b.count {
                    out.append((String(bytes: b[(i + 46)..<(i + 46 + nameLen)], encoding: .utf8) ?? "?", uncompressed))
                }
                i += 46 + nameLen + extra + comment
            } else { i += 1 }
        }
        return out
    }
}

// MARK: - 4. Location & Maps

final class SidetoolsLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    @Published var heading: Double = 0
    private let manager = CLLocationManager()
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }
    func start() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) { location = locs.last }
    func locationManager(_ m: CLLocationManager, didUpdateHeading h: CLHeading) {
        heading = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
    }
}

struct SidetoolsLocationMaps: View {
    @ObservedObject var locationManager: LocationManager
    @StateObject private var loc = SidetoolsLocation()
    @State private var lat = "-33.8688"
    @State private var lon = "151.2093"

    var body: some View {
        SidetoolsPage(title: "Location & Maps") {
            NavigationLink {
                LocationView(manager: locationManager)
            } label: {
                HStack { Label("Location spoofer (saved places, GPX, routes)", systemImage: "location.fill")
                         Spacer(); Image(systemName: "chevron.right") }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.15)))
            }.buttonStyle(.plain)
            SidetoolsSection(title: "My coordinates") {
                if let l = loc.location {
                    Text(String(format: "%.6f, %.6f", l.coordinate.latitude, l.coordinate.longitude))
                        .font(.title3.monospaced())
                    Text("Altitude \(Int(l.altitude)) m · Accuracy ±\(Int(l.horizontalAccuracy)) m · Heading \(Int(loc.heading))°")
                    Button("Copy coordinates") {
                        sidetoolsCopy("\(l.coordinate.latitude), \(l.coordinate.longitude)")
                    }
                    Button("Share / open in Maps") {
                        sidetoolsOpen("https://maps.apple.com/?ll=\(l.coordinate.latitude),\(l.coordinate.longitude)")
                    }
                } else {
                    Button("Get my location") { loc.start() }.buttonStyle(.borderedProminent)
                }
            }
            SidetoolsOfflineMaps(latitude: loc.location?.coordinate.latitude,
                                 longitude: loc.location?.coordinate.longitude)
            SidetoolsSection(title: "Coordinate converter") {
                HStack {
                    TextField("Latitude", text: $lat).textFieldStyle(.roundedBorder).keyboardType(.decimalPad)
                    TextField("Longitude", text: $lon).textFieldStyle(.roundedBorder).keyboardType(.decimalPad)
                }
                if let la = Double(lat), let lo = Double(lon) {
                    Text("DMS lat: \(dms(la, north: "N", south: "S"))")
                    Text("DMS lon: \(dms(lo, north: "E", south: "W"))")
                    let sun = sunTimes(lat: la, lon: lo)
                    Text("Sunrise ~\(sun.0) · Sunset ~\(sun.1) (local solar estimate)")
                }
            }
        }
        .onAppear { loc.start() }
    }

    private func dms(_ v: Double, north: String, south: String) -> String {
        let dir = v >= 0 ? north : south
        let a = abs(v), d = Int(a), mFull = (a - Double(d)) * 60, m = Int(mFull)
        let s = (mFull - Double(m)) * 60
        return String(format: "%d° %d′ %.1f″ %@", d, m, s, dir)
    }

    /// Simple NOAA-style approximation; labelled an estimate in the UI.
    private func sunTimes(lat: Double, lon: Double) -> (String, String) {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        let decl = -23.44 * cos(2 * .pi * Double(day + 10) / 365) * .pi / 180
        let latR = lat * .pi / 180
        let cosH = -tan(latR) * tan(decl)
        guard cosH >= -1, cosH <= 1 else { return ("—", "—") }
        let h = acos(cosH) * 180 / .pi / 15
        let noonUTC = 12 - lon / 15
        let tz = Double(TimeZone.current.secondsFromGMT()) / 3600
        func fmt(_ utc: Double) -> String {
            var t = utc + tz
            while t < 0 { t += 24 }; while t >= 24 { t -= 24 }
            return String(format: "%02d:%02d", Int(t), Int((t - floor(t)) * 60))
        }
        return (fmt(noonUTC - h), fmt(noonUTC + h))
    }
}

// MARK: - 5. Network Centre

struct SidetoolsNetworkCentre: View {
    @State private var result = ""
    @State private var host = "1.1.1.1"
    @State private var port = "443"
    @State private var ssid = ""
    @State private var wifiPass = ""
    @State private var bonjour: [String] = []
    @State private var busy = false

    var body: some View {
        SidetoolsPage(title: "Network Centre") {
            SidetoolsSection(title: "Wi-Fi / internet tester") {
                Text("iOS can't scan nearby Wi-Fi networks or channels; this tests the current connection.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(busy ? "Testing…" : "Speed + ping test") { Task { await speedTest() } }
                    .buttonStyle(.borderedProminent).disabled(busy)
                Button("Public IP") { Task { await publicIP() } }
                if !result.isEmpty { Text(result).font(.callout.monospaced()).textSelection(.enabled) }
            }
            SidetoolsSection(title: "Port check") {
                HStack {
                    TextField("Host / IP", text: $host).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    TextField("Port", text: $port).textFieldStyle(.roundedBorder).keyboardType(.numberPad).frame(width: 80)
                }
                Button("Check port") { portCheck() }
            }
            SidetoolsSection(title: "Bonjour services nearby") {
                Button("Browse _http._tcp") { browseBonjour() }
                ForEach(bonjour, id: \.self) { Text($0).font(.callout) }
            }
            SidetoolsSection(title: "Wi-Fi QR join generator") {
                TextField("Network name (SSID)", text: $ssid).textFieldStyle(.roundedBorder)
                SecureField("Password", text: $wifiPass).textFieldStyle(.roundedBorder)
                if !ssid.isEmpty {
                    SidetoolsQRImage(text: "WIFI:T:WPA;S:\(ssid);P:\(wifiPass);;")
                        .frame(width: 200, height: 200)
                }
            }
        }
    }

    private func speedTest() async {
        busy = true; defer { busy = false }
        let start = Date()
        do {
            let url = URL(string: "https://speed.cloudflare.com/__down?bytes=5000000")!
            let (data, _) = try await URLSession.shared.data(from: url)
            let secs = Date().timeIntervalSince(start)
            let mbps = Double(data.count) * 8 / secs / 1_000_000
            result = String(format: "Download %.1f Mbps (%.1f MB in %.2fs)", mbps, Double(data.count) / 1e6, secs)
        } catch { result = "Failed: \(error.localizedDescription)" }
    }
    private func publicIP() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "https://api.ipify.org")!)
            result = "Public IP: \(String(data: data, encoding: .utf8) ?? "?")"
        } catch { result = "Failed: \(error.localizedDescription)" }
    }
    private func portCheck() {
        guard let p = UInt16(port) else { result = "Bad port"; return }
        let conn = NWConnection(host: NWEndpoint.Host(host),
                                port: NWEndpoint.Port(rawValue: p)!,
                                using: .tcp)
        result = "Checking \(host):\(p)…"
        conn.stateUpdateHandler = { state in
            DispatchQueue.main.async {
                switch state {
                case .ready: result = "\(host):\(p) is OPEN"; conn.cancel()
                case .failed(let e): result = "\(host):\(p) closed/failed: \(e)"; conn.cancel()
                default: break
                }
            }
        }
        conn.start(queue: .global())
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { conn.cancel() }
    }
    private func browseBonjour() {
        bonjour = ["Browsing…"]
        let browser = NWBrowser(for: .bonjour(type: "_http._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { results, _ in
            DispatchQueue.main.async {
                bonjour = results.map { "\($0.endpoint)" }
                if bonjour.isEmpty { bonjour = ["None found yet"] }
            }
        }
        browser.start(queue: .global())
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { browser.cancel() }
    }
}

// MARK: - 6. Device Health

struct SidetoolsDeviceHealth: View {
    @State private var battery = UIDevice.current.batteryLevel
    var body: some View {
        SidetoolsPage(title: "Device Health & Diagnostics") {
            SidetoolsSection(title: "Device") {
                row("Name", UIDevice.current.name)
                row("Model", UIDevice.current.model)
                row("System", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                row("Screen", "\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) pt @\(Int(UIScreen.main.scale))x, max \(UIScreen.main.maximumFramesPerSecond) Hz")
                row("Thermal", thermalName)
                row("Low Power Mode", ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off")
                row("Processors", "\(ProcessInfo.processInfo.processorCount)")
                row("Memory", ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
            }
            SidetoolsSection(title: "Battery & storage") {
                Text(battery >= 0 ? "Battery \(Int(battery * 100))%" : "Battery unknown")
                Text("iOS doesn't give apps cycle count or true health; level only.")
                    .font(.caption).foregroundStyle(.secondary)
                if let free = freeSpace, let total = totalSpace {
                    Text("Storage free \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))")
                    ProgressView(value: Double(total - free), total: Double(total))
                }
                Button("Refresh") { battery = UIDevice.current.batteryLevel }
            }
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true
                    battery = UIDevice.current.batteryLevel }
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).multilineTextAlignment(.trailing) }
    }
    private var thermalName: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Nominal"; case .fair: return "Fair"
        case .serious: return "Serious"; case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
    private var freeSpace: Int64? {
        (try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }
    private var totalSpace: Int64? {
        (try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeTotalCapacityKey]))?.volumeTotalCapacity.map(Int64.init)
    }
}

// MARK: - 7. Sensors & Measurement

final class SidetoolsMotion: ObservableObject {
    @Published var pitch = 0.0
    @Published var roll = 0.0
    @Published var yaw = 0.0
    @Published var pressure: Double?
    @Published var altitude: Double?
    @Published var steps = 0
    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let pedometer = CMPedometer()
    func start() {
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 0.1
            motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let a = data?.attitude else { return }
                self?.pitch = a.pitch * 180 / .pi
                self?.roll = a.roll * 180 / .pi
                self?.yaw = a.yaw * 180 / .pi
            }
        }
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                self?.pressure = data.map { $0.pressure.doubleValue * 10 }
                self?.altitude = data?.relativeAltitude.doubleValue
            }
        }
        if CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: Date()) { [weak self] data, _ in
                DispatchQueue.main.async { self?.steps = data?.numberOfSteps.intValue ?? 0 }
            }
        }
    }
    func stop() { motion.stopDeviceMotionUpdates(); altimeter.stopRelativeAltitudeUpdates(); pedometer.stopUpdates() }
}

struct SidetoolsSensors: View {
    @StateObject private var motion = SidetoolsMotion()
    @StateObject private var loc = SidetoolsLocation()
    @State private var torchOn = false
    @State private var morse = "SOS"
    @State private var db: Float?

    var body: some View {
        SidetoolsPage(title: "Sensors & Measurement") {
            SidetoolsSection(title: "Compass & level") {
                Text("Heading \(Int(loc.heading))° \(compassPoint)")
                    .font(.title2.monospaced())
                Text(String(format: "Pitch %.1f° · Roll %.1f° · Yaw %.1f°", motion.pitch, motion.roll, motion.yaw))
                ZStack {
                    Circle().stroke(Color.secondary, lineWidth: 1).frame(width: 120, height: 120)
                    Circle().fill(abs(motion.pitch) < 1 && abs(motion.roll) < 1 ? Color.green : Color.orange)
                        .frame(width: 18, height: 18)
                        .offset(x: CGFloat(motion.roll * 2), y: CGFloat(motion.pitch * 2))
                }.frame(maxWidth: .infinity)
            }
            SidetoolsSection(title: "Barometer & steps") {
                Text(motion.pressure.map { String(format: "Pressure %.1f hPa", $0) } ?? "Pressure unavailable")
                Text(motion.altitude.map { String(format: "Relative altitude %.1f m", $0) } ?? "")
                Text("Steps this session: \(motion.steps)")
            }
            SidetoolsSection(title: "Flashlight, strobe & Morse") {
                Toggle("Torch", isOn: $torchOn).onChange(of: torchOn) { _, v in setTorch(v) }
                HStack {
                    TextField("Morse text", text: $morse).textFieldStyle(.roundedBorder)
                    Button("Flash it") { Task { await flashMorse(morse) } }
                }
                Text(morseCode(morse)).font(.callout.monospaced())
            }
            SidetoolsSection(title: "Decibel meter") {
                Button("Measure 2 seconds") { Task { await measureDB() } }
                if let db { Text(String(format: "%.0f dB (uncalibrated estimate)", db)) }
            }
        }
        .onAppear { motion.start(); loc.start() }
        .onDisappear { motion.stop(); setTorch(false) }
    }

    private var compassPoint: String {
        let pts = ["N","NE","E","SE","S","SW","W","NW"]
        return pts[Int((loc.heading + 22.5) / 45) % 8]
    }
    private func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }
    private func morseCode(_ text: String) -> String {
        let table: [Character: String] = ["A":".-","B":"-...","C":"-.-.","D":"-..","E":".","F":"..-.","G":"--.","H":"....","I":"..","J":".---","K":"-.-","L":".-..","M":"--","N":"-.","O":"---","P":".--.","Q":"--.-","R":".-.","S":"...","T":"-","U":"..-","V":"...-","W":".--","X":"-..-","Y":"-.--","Z":"--..","1":".----","2":"..---","3":"...--","4":"....-","5":".....","6":"-....","7":"--...","8":"---..","9":"----.","0":"-----"," ":"/"]
        return text.uppercased().map { table[$0] ?? "" }.joined(separator: " ")
    }
    private func flashMorse(_ text: String) async {
        for ch in morseCode(text) {
            switch ch {
            case ".": setTorch(true); try? await Task.sleep(nanoseconds: 200_000_000); setTorch(false)
            case "-": setTorch(true); try? await Task.sleep(nanoseconds: 600_000_000); setTorch(false)
            default: try? await Task.sleep(nanoseconds: 200_000_000)
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }
    private func measureDB() async {
        let session = AVAudioSession.sharedInstance()
        let granted = await withCheckedContinuation { cont in
            session.requestRecordPermission { cont.resume(returning: $0) }
        }
        guard granted else { db = nil; return }
        try? session.setCategory(.playAndRecord, mode: .measurement)
        try? session.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("db.m4a")
        let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                                       AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]
        guard let recorder = try? AVAudioRecorder(url: url, settings: settings) else { return }
        recorder.isMeteringEnabled = true
        recorder.record()
        var peak: Float = -160
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            recorder.updateMeters()
            peak = max(peak, recorder.averagePower(forChannel: 0))
        }
        recorder.stop()
        db = peak + 100
    }
}


// MARK: - Offline maps (cached MapKit snapshots, no API key)

struct SidetoolsOfflineMaps: View {
    var latitude: Double?
    var longitude: Double?
    @State private var saved: [URL] = []
    @State private var status = ""
    @State private var viewing: URL?

    private var folder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SidetoolsOfflineMaps")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    var body: some View {
        SidetoolsSection(title: "Offline maps") {
            if let latitude, let longitude {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))))
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Button("Save this area for offline") {
                    Task { await save(latitude: latitude, longitude: longitude) }
                }.buttonStyle(.borderedProminent)
            } else {
                Text("Get your location above, then save the map area here for offline use.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !status.isEmpty { Text(status).font(.caption) }
            ForEach(saved, id: \.self) { url in
                HStack {
                    Text(url.lastPathComponent).font(.caption).lineLimit(1)
                    Spacer()
                    Button("View") { viewing = url }
                    Button(role: .destructive) {
                        try? FileManager.default.removeItem(at: url); reload()
                    } label: { Image(systemName: "trash") }
                }
            }
            Text("Saved snapshots work with no signal. Apple Maps tiles are cached as an image of the area, not routable offline navigation.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { reload() }
        .sheet(item: Binding(get: { viewing.map { MapItem(url: $0) } },
                             set: { viewing = $0?.url })) { item in
            if let img = UIImage(contentsOfFile: item.url.path) {
                Image(uiImage: img).resizable().scaledToFit()
            }
        }
    }

    private struct MapItem: Identifiable { let url: URL; var id: String { url.path } }

    private func reload() {
        saved = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private func save(latitude: Double, longitude: Double) async {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
        options.size = CGSize(width: 1024, height: 1024)
        options.showsBuildings = true
        do {
            let snapshot = try await MKMapSnapshotter(options: options).start()
            let name = String(format: "map-%.4f-%.4f.png", latitude, longitude)
            try snapshot.image.pngData()?.write(to: folder.appendingPathComponent(name))
            status = "Saved \(name) for offline"
            reload()
        } catch {
            status = "Couldn't save map: \(error.localizedDescription)"
        }
    }
}
