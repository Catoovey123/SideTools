import SwiftUI
import AVFoundation
import CryptoKit
import UserNotifications

// MARK: - 14. Media & Creative

struct SidetoolsMediaCreative: View {
    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @State private var memeTop = "WHEN THE IPA"
    @State private var memeBottom = "FINALLY INSTALLS"
    @State private var pixels = Array(repeating: false, count: 256)
    @State private var baseHue = 0.6

    var body: some View {
        SidetoolsPage(title: "Media & Creative") {
            SidetoolsSection(title: "Sketch pad") {
                Canvas { ctx, _ in
                    for stroke in strokes + [current] where stroke.count > 1 {
                        var path = Path()
                        path.move(to: stroke[0])
                        for p in stroke.dropFirst() { path.addLine(to: p) }
                        ctx.stroke(path, with: .color(.primary), lineWidth: 3)
                    }
                }
                .frame(height: 220)
                .background(Color.secondary.opacity(0.06))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { current.append($0.location) }
                    .onEnded { _ in strokes.append(current); current = [] })
                Button("Clear sketch", role: .destructive) { strokes = []; current = [] }
            }
            SidetoolsSection(title: "Pixel art (16×16)") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 16), spacing: 1) {
                    ForEach(0..<256, id: \.self) { i in
                        Rectangle().fill(pixels[i] ? Color.accentColor : Color.secondary.opacity(0.15))
                            .aspectRatio(1, contentMode: .fit)
                            .onTapGesture { pixels[i].toggle() }
                    }
                }
                Button("Clear pixels", role: .destructive) { pixels = Array(repeating: false, count: 256) }
            }
            SidetoolsSection(title: "Meme maker") {
                TextField("Top text", text: $memeTop).textFieldStyle(.roundedBorder)
                TextField("Bottom text", text: $memeBottom).textFieldStyle(.roundedBorder)
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color(hue: baseHue, saturation: 0.5, brightness: 0.8))
                    VStack {
                        Text(memeTop).font(.title2.weight(.heavy)).foregroundStyle(.white)
                            .shadow(radius: 2)
                        Spacer()
                        Text(memeBottom).font(.title2.weight(.heavy)).foregroundStyle(.white)
                            .shadow(radius: 2)
                    }.padding()
                }.frame(height: 180)
            }
            SidetoolsSection(title: "Colour palette") {
                Slider(value: $baseHue, in: 0...1)
                HStack(spacing: 6) {
                    ForEach(0..<5, id: \.self) { i in
                        let hue = (baseHue + Double(i) * 0.12).truncatingRemainder(dividingBy: 1)
                        VStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(hue: hue, saturation: 0.7, brightness: 0.9))
                                .frame(height: 56)
                            Text(hex(hue)).font(.caption2.monospaced())
                        }
                        .onTapGesture { sidetoolsCopy(hex(hue)) }
                    }
                }
                Text("Tap a swatch to copy its hex.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func hex(_ hue: Double) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(hue: hue, saturation: 0.7, brightness: 0.9, alpha: 1).getRed(&r, green: &g, blue: &b, alpha: nil)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

// MARK: - 15. Music & Audio

final class SidetoolsTones {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var started = false
    func play(frequency: Double, seconds: Double = 0.6) {
        if !started {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
            started = true
        }
        let sampleRate = 44100.0
        let frames = AVAudioFrameCount(sampleRate * seconds)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let envelope = min(1, Double(frames - AVAudioFrameCount(i)) / (sampleRate * 0.05))
            channel[i] = Float(sin(2 * .pi * frequency * t) * 0.4 * envelope)
        }
        player.scheduleBuffer(buffer)
        player.play()
    }
}

struct SidetoolsMusicAudio: View {
    private let tones = SidetoolsTones()
    @State private var bpm = 100.0
    @State private var metronome: Task<Void, Never>?
    @State private var beat = false
    private let notes: [(String, Double)] = [("C", 261.63), ("D", 293.66), ("E", 329.63),
                                             ("F", 349.23), ("G", 392.0), ("A", 440.0),
                                             ("B", 493.88), ("C′", 523.25)]
    var body: some View {
        SidetoolsPage(title: "Music & Audio") {
            SidetoolsSection(title: "Piano") {
                HStack(spacing: 4) {
                    ForEach(notes, id: \.0) { note in
                        Button(note.0) { tones.play(frequency: note.1) }
                            .frame(maxWidth: .infinity, minHeight: 120)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                            .foregroundStyle(.black)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary))
                    }
                }
            }
            SidetoolsSection(title: "Drum pad & tone generator") {
                HStack {
                    Button("Kick") { tones.play(frequency: 60, seconds: 0.25) }
                    Button("Snare-ish") { tones.play(frequency: 180, seconds: 0.12) }
                    Button("Hat-ish") { tones.play(frequency: 6000, seconds: 0.05) }
                    Button("A440 tuner") { tones.play(frequency: 440, seconds: 1.5) }
                }.buttonStyle(.bordered)
            }
            SidetoolsSection(title: "Metronome") {
                Text("\(Int(bpm)) BPM \(beat ? "●" : "○")").font(.title2.monospaced())
                Slider(value: $bpm, in: 40...208, step: 1)
                Button(metronome == nil ? "Start" : "Stop") {
                    if metronome != nil { metronome?.cancel(); metronome = nil; return }
                    metronome = Task {
                        while !Task.isCancelled {
                            await MainActor.run { beat.toggle(); tones.play(frequency: 1000, seconds: 0.05) }
                            try? await Task.sleep(nanoseconds: UInt64(60 / bpm * 1e9))
                        }
                    }
                }
            }
            SidetoolsSection(title: "Guitar chords") {
                Text("G 320003 · C x32010 · D xx0232 · Em 022000 · Am x02210 · F 133211")
                    .font(.callout.monospaced())
            }
        }
        .onDisappear { metronome?.cancel() }
    }
}

// MARK: - 16. Language & Accessibility

struct SidetoolsLanguage: View {
    @State private var speakText = "Hello from Sidetools"
    @State private var brailleInput = "hello"
    private let synth = AVSpeechSynthesizer()
    private let phrases: [(String, String, String)] = [
        ("Hello", "Bonjour (French)", "Hola (Spanish)"),
        ("Thank you", "Merci", "Gracias"),
        ("Please", "S'il vous plaît", "Por favor"),
        ("Where is…?", "Où est… ?", "¿Dónde está…?"),
        ("Help", "À l'aide", "Ayuda"),
    ]
    var body: some View {
        SidetoolsPage(title: "Language & Accessibility") {
            SidetoolsSection(title: "Text to speech") {
                TextField("Text", text: $speakText).textFieldStyle(.roundedBorder)
                Button("Speak") {
                    synth.speak(AVSpeechUtterance(string: speakText))
                }.buttonStyle(.borderedProminent)
            }
            SidetoolsSection(title: "Phrasebook") {
                ForEach(phrases, id: \.0) { p in
                    VStack(alignment: .leading) {
                        Text(p.0).font(.headline)
                        Text("\(p.1) · \(p.2)").foregroundStyle(.secondary)
                    }
                }
            }
            SidetoolsSection(title: "Braille translator") {
                TextField("Text", text: $brailleInput).textFieldStyle(.roundedBorder)
                Text(Self.braille(brailleInput)).font(.title2)
            }
            SidetoolsSection(title: "Sign language alphabet") {
                Text("A fist, thumb up · B flat hand, thumb in · C curved hand · D index up, others touch thumb · E curled fingers · F index+thumb circle · G index sideways · H index+middle sideways · I pinky up · J pinky swoop · K index+middle up, thumb between · L thumb+index L · M thumb under three fingers · N thumb under two · O O shape · P K pointing down · Q G pointing down · R crossed index+middle · S fist, thumb over · T thumb between index+middle · U index+middle up together · V V shape · W three fingers up · X hooked index · Y thumb+pinky · Z index draws Z")
                    .font(.callout)
            }
        }
    }
    static func braille(_ s: String) -> String {
        let map: [Character: String] = ["a":"⠁","b":"⠃","c":"⠉","d":"⠙","e":"⠑","f":"⠋","g":"⠛","h":"⠓","i":"⠊","j":"⠚","k":"⠅","l":"⠇","m":"⠍","n":"⠝","o":"⠕","p":"⠏","q":"⠟","r":"⠗","s":"⠎","t":"⠞","u":"⠥","v":"⠧","w":"⠺","x":"⠭","y":"⠽","z":"⠵"," ":"⠀"]
        return s.lowercased().map { map[$0] ?? "" }.joined()
    }
}

// MARK: - 17. Developer Tools

struct SidetoolsDeveloper: View {
    @State private var input = "{\"hello\": \"sidetools\"}"
    @State private var output = ""
    @State private var pattern = "\\d+"
    @State private var apiURL = "https://api.github.com/repos/Catoovey123/SideTools"

    var body: some View {
        SidetoolsPage(title: "Developer Tools") {
            SidetoolsSection(title: "Input") {
                TextEditor(text: $input).frame(minHeight: 90)
                    .font(.callout.monospaced())
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                    Button("JSON format") { output = Self.jsonFormat(input) }
                    Button("Base64 encode") { output = Data(input.utf8).base64EncodedString() }
                    Button("Base64 decode") {
                        output = Data(base64Encoded: input.trimmingCharacters(in: .whitespacesAndNewlines))
                            .flatMap { String(data: $0, encoding: .utf8) } ?? "Invalid Base64"
                    }
                    Button("SHA-256") {
                        output = SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
                    }
                    Button("URL encode") {
                        output = input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    }
                    Button("JWT decode") { output = Self.jwtDecode(input) }
                    Button("UUID") { output = UUID().uuidString }
                    Button("Timestamp") {
                        output = "\(Int(Date().timeIntervalSince1970)) · \(ISO8601DateFormatter().string(from: Date()))"
                    }
                    Button("Word count") {
                        output = "\(input.split(whereSeparator: { $0.isWhitespace }).count) words, \(input.count) characters"
                    }
                }.buttonStyle(.bordered)
                if !output.isEmpty {
                    Text(output).font(.callout.monospaced()).textSelection(.enabled)
                    Button("Copy output") { sidetoolsCopy(output) }
                }
            }
            SidetoolsSection(title: "Regex tester") {
                TextField("Pattern", text: $pattern).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                Button("Find matches in input") {
                    guard let re = try? NSRegularExpression(pattern: pattern) else {
                        output = "Invalid regex"; return
                    }
                    let range = NSRange(input.startIndex..., in: input)
                    output = re.matches(in: input, range: range)
                        .compactMap { Range($0.range, in: input).map { String(input[$0]) } }
                        .joined(separator: ", ")
                    if output.isEmpty { output = "No matches" }
                }
            }
            SidetoolsSection(title: "API request tester (GET)") {
                TextField("URL", text: $apiURL).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                Button("GET") {
                    Task {
                        guard let url = URL(string: apiURL) else { return }
                        do {
                            let (data, resp) = try await URLSession.shared.data(from: url)
                            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                            output = "HTTP \(code)\n" + String((String(data: data, encoding: .utf8) ?? "").prefix(2000))
                        } catch { output = "Failed: \(error.localizedDescription)" }
                    }
                }
            }
        }
    }
    static func jsonFormat(_ s: String) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        else { return "Invalid JSON" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func jwtDecode(_ s: String) -> String {
        let parts = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 3 else { return "Not a JWT (needs 3 parts)" }
        return parts.prefix(2).map { part in
            var b64 = String(part).replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            while b64.count % 4 != 0 { b64 += "=" }
            return Data(base64Encoded: b64).flatMap { String(data: $0, encoding: .utf8) } ?? "?"
        }.joined(separator: "\n")
    }
}

// MARK: - 18. Electronics & Making

struct SidetoolsElectronics: View {
    var body: some View {
        SidetoolsPage(title: "Electronics & Making") {
            SidetoolsSection(title: "ESP32-S3 DevKitC-1 (your PlaneChat board)") {
                Text("44-pin, dual USB-C. Left row (top→bottom): 3V3, 3V3, RST, GPIO4, GPIO5, GPIO6, GPIO7, GPIO15, GPIO16, GPIO17, GPIO18, GPIO8, GPIO3, GPIO46, GPIO9, GPIO10, GPIO11, GPIO12, GPIO13, GPIO14, 5V, GND. Right row: GND, TX, RX, GPIO1, GPIO2, GPIO42, GPIO41, GPIO40, GPIO39, GPIO38, GPIO37, GPIO36, GPIO35, GPIO0, GPIO45, GPIO48, GPIO47, GPIO21, GPIO20, GPIO19, GND, GND. Always check your board's silkscreen — clones vary.")
                    .font(.callout)
            }
            SidetoolsSection(title: "Arduino Uno") {
                Text("Digital 0–13 (PWM ~3,5,6,9,10,11), Analog A0–A5, 5V/3.3V/GND, VIN 7–12V, I2C SDA=A4 SCL=A5, SPI SS=10 MOSI=11 MISO=12 SCK=13.")
            }
            SidetoolsSection(title: "Raspberry Pi GPIO") {
                Text("Pin 1 3V3, 2 5V, 3 GPIO2/SDA, 4 5V, 5 GPIO3/SCL, 6 GND, 7 GPIO4, 8 GPIO14/TX, 9 GND, 10 GPIO15/RX, 11 GPIO17, 12 GPIO18, 13 GPIO27, 14 GND, 15 GPIO22, 16 GPIO23, 17 3V3, 18 GPIO24, 19 GPIO10/MOSI, 20 GND, 21 GPIO9/MISO, 22 GPIO25, 23 GPIO11/SCLK, 24 GPIO8/CE0, 25 GND, 26 GPIO7/CE1.")
                    .font(.callout)
            }
            SidetoolsSection(title: "Soldering guide") {
                Text("Leaded solder ~320°C, lead-free ~350°C. Heat the joint, feed solder to the joint (not the iron), 2–3 seconds, shiny cone = good. Ventilate, wash hands after. Resistor/Ohm's-law maths is in Calculator & Maths.")
            }
        }
    }
}

// MARK: - 19. Shortcuts, Widgets & Customisation

struct SidetoolsShortcutsCustom: View {
    @State private var shortcutName = ""
    var body: some View {
        SidetoolsPage(title: "Shortcuts, Widgets & Customisation") {
            SidetoolsSection(title: "Shortcut runner") {
                Text("SideInstaller's tools are already Shortcuts actions (install, location, apps, pairing). Run any of your shortcuts here:")
                    .font(.callout).foregroundStyle(.secondary)
                TextField("Shortcut name", text: $shortcutName).textFieldStyle(.roundedBorder)
                Button("Run shortcut") {
                    let name = shortcutName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    sidetoolsOpen("shortcuts://run-shortcut?name=\(name)")
                }.buttonStyle(.borderedProminent)
                Button("Open Shortcuts app") { sidetoolsOpen("shortcuts://") }
            }
            SidetoolsSection(title: "Deep links") {
                Text("sidetools links use the original sideinstaller:// scheme so existing links keep working: install?url=, pairingFile?data=, certificate links — always asked before acting.")
                    .font(.callout)
            }
            SidetoolsSection(title: "Notification tester") {
                Button("Send test notification in 3s") {
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                        guard granted else { return }
                        let content = UNMutableNotificationContent()
                        content.title = "Sidetools"
                        content.body = "Test notification works."
                        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
                        UNUserNotificationCenter.current().add(
                            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger))
                    }
                }
            }
        }
    }
}

// MARK: - 20. Fun, Tests & Random

struct SidetoolsFunTests: View {
    @State private var dice = "🎲"
    @State private var options = "Yes,No,Maybe"
    @State private var picked = ""
    @State private var screenColour: Color?
    @State private var reactionState = "Tap Start, wait for green, tap fast"
    @State private var reactionStart: Date?
    @State private var reactionTask: Task<Void, Never>?

    var body: some View {
        SidetoolsPage(title: "Fun, Tests & Random") {
            SidetoolsSection(title: "Dice & coin") {
                Text(dice).font(.system(size: 64)).frame(maxWidth: .infinity)
                HStack {
                    Button("Roll dice") { dice = ["⚀","⚁","⚂","⚃","⚄","⚅"].randomElement()! }
                    Button("Flip coin") { dice = Bool.random() ? "Heads" : "Tails" }
                }.buttonStyle(.borderedProminent)
            }
            SidetoolsSection(title: "Decision picker") {
                TextField("Options, comma separated", text: $options).textFieldStyle(.roundedBorder)
                Button("Pick one") {
                    picked = options.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                        .randomElement() ?? ""
                }
                if !picked.isEmpty { Text(picked).font(.title2.weight(.bold)) }
            }
            SidetoolsSection(title: "Reaction timer") {
                Button(reactionState) {
                    if let start = reactionStart {
                        reactionState = "\(Int(Date().timeIntervalSince(start) * 1000)) ms — tap to go again"
                        reactionStart = nil
                    } else {
                        reactionState = "Wait for it…"
                        reactionTask?.cancel()
                        reactionTask = Task {
                            try? await Task.sleep(nanoseconds: UInt64.random(in: 1_000_000_000...3_000_000_000))
                            if !Task.isCancelled {
                                await MainActor.run {
                                    reactionStart = Date()
                                    reactionState = "TAP!"
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 80)
                .background(RoundedRectangle(cornerRadius: 14)
                    .fill(reactionStart != nil ? Color.green.opacity(0.4) : Color.secondary.opacity(0.1)))
            }
            SidetoolsSection(title: "Screen colour / dead-pixel test") {
                HStack {
                    ForEach([("Red", Color.red), ("Green", Color.green), ("Blue", Color.blue),
                             ("White", Color.white), ("Black", Color.black)], id: \.0) { item in
                        Button(item.0) { screenColour = item.1 }
                    }
                }
                Text("Tap the colour screen to exit.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .fullScreenCover(item: Binding(get: { screenColour.map { ColourItem(colour: $0) } },
                                       set: { screenColour = $0?.colour })) { item in
            item.colour.ignoresSafeArea()
                .onTapGesture { screenColour = nil }
        }
    }
    private struct ColourItem: Identifiable {
        let colour: Color
        var id: String { "\(colour)" }
    }
}
