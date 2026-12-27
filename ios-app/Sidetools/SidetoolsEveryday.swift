import SwiftUI
import AVFoundation

// MARK: - 11. Calculator & Maths (all maths in one tool)

struct SidetoolsCalculator: View {
    @State private var expr = "12*(3+4)"
    @State private var answer = ""
    @State private var value = "100"
    @State private var fromUnit = "km"
    @State private var bill = "80"
    @State private var people = "4"
    @State private var tip = "10"
    @State private var loan = "10000"
    @State private var rate = "5"
    @State private var years = "3"
    @State private var resistor = "470"

    private let conversions: [(String, String, Double)] = [
        ("km", "miles", 0.621371), ("miles", "km", 1.60934),
        ("kg", "lb", 2.20462), ("lb", "kg", 0.453592),
        ("m", "ft", 3.28084), ("ft", "m", 0.3048),
        ("L", "gal", 0.264172), ("cm", "inch", 0.393701),
    ]

    var body: some View {
        SidetoolsPage(title: "Calculator & Maths") {
            SidetoolsSection(title: "Calculator") {
                TextField("Expression, e.g. 12*(3+4) or sqrt(81)", text: $expr)
                    .textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation)
                Button("Calculate") { answer = Self.evaluate(expr) }
                    .buttonStyle(.borderedProminent)
                if !answer.isEmpty { Text(answer).font(.title2.monospaced()) }
            }
            SidetoolsSection(title: "Unit converter") {
                HStack {
                    TextField("Value", text: $value).textFieldStyle(.roundedBorder).keyboardType(.decimalPad)
                    Picker("From", selection: $fromUnit) {
                        ForEach(conversions, id: \.0) { Text($0.0).tag($0.0) }
                    }
                }
                if let v = Double(value), let c = conversions.first(where: { $0.0 == fromUnit }) {
                    Text("\(v) \(c.0) = \(String(format: "%.4g", v * c.2)) \(c.1)")
                    if fromUnit == "km" || fromUnit == "miles" { EmptyView() }
                }
                Text("Temperature: °F = °C×9/5+32 · Currency: offline rates you type in Productivity lists.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Tip / split bill") {
                labeled("Bill $", $bill); labeled("People", $people); labeled("Tip %", $tip)
                if let b = Double(bill), let p = Double(people), let t = Double(tip), p > 0 {
                    Text(String(format: "Each pays $%.2f (total $%.2f)", b * (1 + t / 100) / p, b * (1 + t / 100)))
                }
            }
            SidetoolsSection(title: "Loan") {
                labeled("Amount $", $loan); labeled("Rate %/yr", $rate); labeled("Years", $years)
                if let p = Double(loan), let r = Double(rate), let y = Double(years), y > 0 {
                    let monthly = r / 100 / 12, n = y * 12
                    let pay = monthly == 0 ? p / n : p * monthly / (1 - pow(1 + monthly, -n))
                    Text(String(format: "Monthly $%.2f · Total $%.2f", pay, pay * n))
                }
            }
            SidetoolsSection(title: "Electronics maths") {
                labeled("Resistor Ω", $resistor)
                if let r = Double(resistor) {
                    Text("At 5V: \(String(format: "%.1f", 5000 / max(r, 0.001))) mA · \(String(format: "%.3f", 25 / max(r, 0.001))) W (Ohm's law)")
                    Text("Colour code: \(Self.resistorColours(r))")
                }
                Text("Binary/hex: \(Int(Double(value) ?? 0)) = 0b\(String(Int(Double(value) ?? 0), radix: 2)) = 0x\(String(Int(Double(value) ?? 0), radix: 16, uppercase: true))")
                    .font(.callout.monospaced())
            }
            SidetoolsSection(title: "Periodic table (first 20)") {
                Text("H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca")
                Text("Hydrogen, Helium, Lithium, Beryllium, Boron, Carbon, Nitrogen, Oxygen, Fluorine, Neon, Sodium, Magnesium, Aluminium, Silicon, Phosphorus, Sulfur, Chlorine, Argon, Potassium, Calcium")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func labeled(_ label: String, _ binding: Binding<String>) -> some View {
        HStack { Text(label).frame(width: 110, alignment: .leading)
                 TextField(label, text: binding).textFieldStyle(.roundedBorder).keyboardType(.decimalPad) }
    }

    static func evaluate(_ expr: String) -> String {
        var e = expr.replacingOccurrences(of: "^", with: "**")
        // Only digits and maths symbols reach NSExpression.
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/() %")
        if e.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            // Support sqrt(x) by rewriting to x**0.5
            if e.hasPrefix("sqrt("), e.hasSuffix(")") {
                e = "(\(e.dropFirst(5).dropLast()))**0.5"
            } else {
                return "Use numbers and + - * / ( ) % ^, or sqrt(x)"
            }
        }
        let result = NSExpression(format: e).expressionValue(with: nil, context: nil)
        if let n = result as? NSNumber { return "\(n.doubleValue)" }
        return "Couldn't calculate that"
    }

    static func resistorColours(_ ohms: Double) -> String {
        let names = ["black","brown","red","orange","yellow","green","blue","violet","grey","white"]
        guard ohms >= 10 else { return "—" }
        let exp = Int(floor(log10(ohms))) - 1
        let sig = Int((ohms / pow(10, Double(exp))).rounded())
        let d1 = sig / 10, d2 = sig % 10
        guard (0...9).contains(d1), (0...9).contains(d2), (0...9).contains(exp) else { return "—" }
        return "\(names[d1]) \(names[d2]) \(names[exp]) gold (±5%)"
    }
}

// MARK: - 12. Productivity, Time & Lists (shopping/product lists linked to GitHub)

struct SidetoolsListItem: Codable, Identifiable {
    var id = UUID()
    var name: String
    var price: Double = 0
    var store: String = ""
    var link: String = ""
    var quantity: Int = 1
    var bought: Bool = false
}

struct SidetoolsProductivity: View {
    @AppStorage("sidetools.listItems") private var itemsJSON = "[]"
    @State private var newName = ""
    @State private var newPrice = ""
    @State private var newLink = ""
    @State private var repo = "Catoovey123/SideTools"
    @State private var path = "shopping-list.md"
    @State private var token = ""
    @State private var syncStatus = ""
    @State private var stopwatchStart: Date?
    @State private var stopwatchText = "00:00.0"
    @State private var timerTask: Task<Void, Never>?

    private var items: [SidetoolsListItem] {
        (try? JSONDecoder().decode([SidetoolsListItem].self, from: Data(itemsJSON.utf8))) ?? []
    }
    private func save(_ new: [SidetoolsListItem]) {
        itemsJSON = String(data: (try? JSONEncoder().encode(new)) ?? Data(), encoding: .utf8) ?? "[]"
    }

    var body: some View {
        SidetoolsPage(title: "Productivity, Time & Lists") {
            SidetoolsSection(title: "Shopping / product list") {
                ForEach(items) { item in
                    HStack {
                        Button { toggle(item) } label: {
                            Image(systemName: item.bought ? "checkmark.circle.fill" : "circle")
                        }
                        VStack(alignment: .leading) {
                            Text(item.name).strikethrough(item.bought)
                            if item.price > 0 || !item.store.isEmpty {
                                Text("\(item.store) $\(String(format: "%.2f", item.price)) ×\(item.quantity)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if item.link.hasPrefix("http") {
                            Button("Open") { sidetoolsOpen(item.link) }.font(.caption)
                        }
                        Button(role: .destructive) { save(items.filter { $0.id != item.id }) } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
                Text("Total: $\(String(format: "%.2f", items.reduce(0) { $0 + $1.price * Double($1.quantity) }))")
                    .font(.headline)
                TextField("Product name", text: $newName).textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Price", text: $newPrice).textFieldStyle(.roundedBorder).keyboardType(.decimalPad)
                    TextField("Link (AliExpress/Amazon…)", text: $newLink)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                }
                Button("Add item") {
                    guard !newName.isEmpty else { return }
                    save(items + [SidetoolsListItem(name: newName,
                                                    price: Double(newPrice) ?? 0,
                                                    link: newLink)])
                    newName = ""; newPrice = ""; newLink = ""
                }.buttonStyle(.borderedProminent)
                Text("Scan a barcode in Scanner & Codes, then add it here; generate its label back there.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Sync list with GitHub") {
                Text("Stored as Markdown in your repo: versioned, shareable, editable on GitHub. Private repo recommended; token stays in Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("owner/repo", text: $repo).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                TextField("File path", text: $path).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                SecureField("GitHub token (fine-grained, contents write)", text: $token)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Push to GitHub") { Task { await pushGitHub() } }
                    Button("Pull from GitHub") { Task { await pullGitHub() } }
                }
                if !syncStatus.isEmpty { Text(syncStatus).font(.caption) }
            }
            SidetoolsSection(title: "Stopwatch & world clock") {
                Text(stopwatchText).font(.largeTitle.monospaced())
                HStack {
                    Button(stopwatchStart == nil ? "Start" : "Stop") { toggleStopwatch() }
                    Button("Reset") { stopwatchStart = nil; timerTask?.cancel(); stopwatchText = "00:00.0" }
                }
                ForEach(["Australia/Sydney", "America/New_York", "Europe/London", "Asia/Tokyo"], id: \.self) { zone in
                    HStack {
                        Text(zone)
                        Spacer()
                        Text(timeIn(zone)).monospaced()
                    }
                }
            }
        }
        .onAppear { token = SidetoolsKeychain.get(account: "token:github") ?? "" }
    }

    private func toggle(_ item: SidetoolsListItem) {
        save(items.map { var i = $0; if i.id == item.id { i.bought.toggle() }; return i })
    }
    private func markdown() -> String {
        var md = "# Shopping / product list\n\n"
        for i in items {
            md += "- [\(i.bought ? "x" : " ")] \(i.name)"
            if i.price > 0 { md += " — $\(String(format: "%.2f", i.price)) ×\(i.quantity)" }
            if !i.store.isEmpty { md += " @ \(i.store)" }
            if i.link.hasPrefix("http") { md += " ([link](\(i.link)))" }
            md += "\n"
        }
        md += "\nTotal: $\(String(format: "%.2f", items.reduce(0) { $0 + $1.price * Double($1.quantity) }))\n"
        return md
    }
    private func githubRequest(method: String, body: [String: Any]?) async throws -> (Data, Int) {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/contents/\(path)")!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
    private func pushGitHub() async {
        guard !token.isEmpty else { syncStatus = "Add a GitHub token first"; return }
        SidetoolsKeychain.set(token, account: "token:github")
        do {
            var sha: String?
            if let (data, code) = try? await githubRequest(method: "GET", body: nil), code == 200 {
                sha = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["sha"] as? String
            }
            var body: [String: Any] = ["message": "Update shopping list from Sidetools",
                                       "content": Data(markdown().utf8).base64EncodedString()]
            if let sha { body["sha"] = sha }
            let (_, code) = try await githubRequest(method: "PUT", body: body)
            syncStatus = (code == 200 || code == 201) ? "Pushed to \(repo)/\(path)" : "GitHub returned \(code)"
        } catch { syncStatus = "Failed: \(error.localizedDescription)" }
    }
    private func pullGitHub() async {
        do {
            let (data, code) = try await githubRequest(method: "GET", body: nil)
            guard code == 200,
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let b64 = (obj["content"] as? String)?.replacingOccurrences(of: "\n", with: ""),
                  let raw = Data(base64Encoded: b64),
                  let md = String(data: raw, encoding: .utf8) else {
                syncStatus = "Pull failed (\(code))"; return
            }
            var pulled: [SidetoolsListItem] = []
            for line in md.split(separator: "\n") where line.hasPrefix("- [") {
                let bought = line.hasPrefix("- [x]")
                var rest = String(line.dropFirst(6))
                var link = ""
                if let r = rest.range(of: "([link]("), let e = rest.range(of: "))", range: r.upperBound..<rest.endIndex) {
                    link = String(rest[r.upperBound..<e.lowerBound])
                    rest = String(rest[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                }
                let name = rest.split(separator: "—").first.map(String.init)?
                    .trimmingCharacters(in: .whitespaces) ?? rest
                pulled.append(SidetoolsListItem(name: name, link: link, bought: bought))
            }
            save(pulled)
            syncStatus = "Pulled \(pulled.count) items from GitHub"
        } catch { syncStatus = "Failed: \(error.localizedDescription)" }
    }
    private func toggleStopwatch() {
        if stopwatchStart != nil { stopwatchStart = nil; timerTask?.cancel(); return }
        stopwatchStart = Date()
        timerTask = Task {
            while !Task.isCancelled, let start = stopwatchStart {
                let t = Date().timeIntervalSince(start)
                await MainActor.run {
                    stopwatchText = String(format: "%02d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60))
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }
    private func timeIn(_ zone: String) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: zone)
        f.dateFormat = "EEE h:mm a"
        return f.string(from: Date())
    }
}

// MARK: - 13. Voice, Notes & Offline Messaging

struct SidetoolsVoiceNotes: View {
    @AppStorage("sidetools.notes") private var notes = ""
    @StateObject private var recorder = SidetoolsRecorder()
    @StateObject private var planeChatModel = PlaneChatAppModel()

    var body: some View {
        SidetoolsPage(title: "Voice, Notes & Offline Messaging") {
            SidetoolsSection(title: "Voice memos") {
                Button(recorder.isRecording ? "Stop recording" : "Record memo") {
                    recorder.toggle()
                }.buttonStyle(.borderedProminent)
                ForEach(recorder.memos, id: \.self) { url in
                    HStack {
                        Text(url.lastPathComponent).font(.caption).lineLimit(1)
                        Spacer()
                        Button("Play") { recorder.play(url) }
                    }
                }
                Text("Call recording isn't possible on iOS — this records your microphone only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SidetoolsSection(title: "Notes") {
                TextEditor(text: $notes).frame(minHeight: 120)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
            }
            SidetoolsSection(title: "Offline messaging (PlaneChat)") {
                Text("Imported PlaneChat (MIT, Caspar) — Bluetooth offline chat, private key gate, relay support. Not a remake.")
                    .font(.caption).foregroundStyle(.secondary)
                NavigationLink {
                    PlaneChatRootView().environmentObject(planeChatModel)
                } label: {
                    HStack { Label("Open PlaneChat", systemImage: "airplane")
                             Spacer(); Image(systemName: "chevron.right") }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.15)))
                }.buttonStyle(.plain)
                NavigationLink {
                    SidetoolsPlaneChatListener()
                } label: {
                    HStack { Label("PlaneChat Listener", systemImage: "ear.badge.waveform")
                             Spacer(); Image(systemName: "chevron.right") }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.15)))
                }.buttonStyle(.plain)
                Text("Overhear all PlaneChat messages nearby, even ones not sent to you.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

final class SidetoolsRecorder: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var memos: [URL] = []
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    override init() { super.init(); reload() }
    private var folder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SidetoolsMemos")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private func reload() {
        memos = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }
    func toggle() {
        if isRecording {
            recorder?.stop(); isRecording = false; reload(); return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            guard granted, let self else { return }
            DispatchQueue.main.async {
                try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default)
                try? AVAudioSession.sharedInstance().setActive(true)
                let url = self.folder.appendingPathComponent("memo-\(Int(Date().timeIntervalSince1970)).m4a")
                let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                                               AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]
                self.recorder = try? AVAudioRecorder(url: url, settings: settings)
                self.recorder?.record()
                self.isRecording = true
            }
        }
    }
    func play(_ url: URL) {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }
}

