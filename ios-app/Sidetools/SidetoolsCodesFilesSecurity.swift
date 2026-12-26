import SwiftUI
import AVFoundation
import CoreImage.CIFilterBuiltins
import CryptoKit
import CommonCrypto
import QuickLook
import UniformTypeIdentifiers
import Vision
import PhotosUI

// MARK: - Code images

struct SidetoolsQRImage: View {
    let text: String
    var body: some View {
        if let img = Self.make(text, filter: "CIQRCodeGenerator") {
            Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
        } else { Text("Can't encode") }
    }
    static func make(_ text: String, filter name: String) -> UIImage? {
        guard let filter = CIFilter(name: name) else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        if name == "CIQRCodeGenerator" { filter.setValue("M", forKey: "inputCorrectionLevel") }
        guard let out = filter.outputImage else { return nil }
        let scaled = out.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// EAN-13 drawn bar by bar (Core Image has no EAN generator).
struct SidetoolsEAN13: View {
    let digits: String
    var body: some View {
        Canvas { ctx, size in
            let bits = Self.bits(digits)
            guard !bits.isEmpty else { return }
            let w = size.width / CGFloat(bits.count)
            for (i, bit) in bits.enumerated() where bit == "1" {
                ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: 0, width: w, height: size.height * 0.85)),
                         with: .color(.black))
            }
        }
        .background(Color.white)
        .overlay(alignment: .bottom) { Text(digits).font(.caption.monospaced()).foregroundStyle(.black) }
    }
    static func checkDigit(_ first12: String) -> Int {
        let d = first12.compactMap { $0.wholeNumberValue }
        guard d.count == 12 else { return 0 }
        let sum = d.enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        return (10 - sum % 10) % 10
    }
    static func bits(_ input: String) -> String {
        var d = input.filter { $0.isNumber }
        if d.count == 12 { d += String(checkDigit(d)) }
        guard d.count == 13, let first = d.first?.wholeNumberValue else { return "" }
        let L = ["0001101","0011001","0010011","0111101","0100011","0110001","0101111","0111011","0110111","0001011"]
        let G = ["0100111","0110011","0011011","0100001","0011101","0111001","0000101","0010001","0001001","0010111"]
        let R = ["1110010","1100110","1101100","1000010","1011100","1001110","1010000","1000100","1001000","1110100"]
        let parity = ["LLLLLL","LLGLGG","LLGGLG","LLGGGL","LGLLGG","LGGLLG","LGGGLL","LGLGLG","LGLGGL","LGGLGL"]
        let nums = d.compactMap { $0.wholeNumberValue }
        var out = "101"
        for i in 1...6 {
            out += parity[first][parity[first].index(parity[first].startIndex, offsetBy: i - 1)] == "L"
                ? L[nums[i]] : G[nums[i]]
        }
        out += "01010"
        for i in 7...12 { out += R[nums[i]] }
        return out + "101"
    }
}

// MARK: - 8. Scanner & Codes

struct SidetoolsScannerCodes: View {
    @State private var genText = "https://example.com"
    @State private var genKind = "QR"
    @State private var ean = "400638133393"
    @State private var scanning = false
    @State private var scanned = ""
    @State private var ocrText = ""
    @State private var photoItem: PhotosPickerItem?
    @AppStorage("sidetools.scanHistory") private var historyJSON = "[]"

    private var history: [String] {
        (try? JSONDecoder().decode([String].self, from: Data(historyJSON.utf8))) ?? []
    }

    var body: some View {
        SidetoolsPage(title: "Scanner & Codes") {
            SidetoolsSection(title: "Scan QR / barcode") {
                Button("Open camera scanner") { scanning = true }.buttonStyle(.borderedProminent)
                if !scanned.isEmpty {
                    Text(scanned).textSelection(.enabled)
                    HStack {
                        Button("Copy") { sidetoolsCopy(scanned) }
                        if scanned.hasPrefix("http") { Button("Open") { sidetoolsOpen(scanned) } }
                    }
                }
                if !history.isEmpty {
                    Text("History").font(.subheadline.weight(.semibold))
                    ForEach(history.prefix(10), id: \.self) { Text($0).font(.caption).lineLimit(1) }
                    Button("Clear history", role: .destructive) { historyJSON = "[]" }
                }
            }
            SidetoolsSection(title: "Barcode / QR generator") {
                Picker("Type", selection: $genKind) {
                    ForEach(["QR", "Code 128", "Aztec", "PDF417", "EAN-13"], id: \.self) { Text($0) }
                }.pickerStyle(.segmented)
                if genKind == "EAN-13" {
                    TextField("12 digits (check digit added)", text: $ean)
                        .textFieldStyle(.roundedBorder).keyboardType(.numberPad)
                    SidetoolsEAN13(digits: ean).frame(height: 110)
                    Text("Full code: \(ean.filter { $0.isNumber })\(SidetoolsEAN13.checkDigit(String(ean.filter { $0.isNumber }.prefix(12))))")
                        .font(.caption.monospaced())
                } else {
                    TextField("Text / link / Wi-Fi / contact", text: $genText)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    let filter = ["QR": "CIQRCodeGenerator", "Code 128": "CICode128BarcodeGenerator",
                                  "Aztec": "CIAztecCodeGenerator", "PDF417": "CIPDF417BarcodeGenerator"][genKind]!
                    if let img = SidetoolsQRImage.make(genText, filter: filter) {
                        Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                            .frame(maxHeight: 220).background(Color.white)
                        ShareLink(item: Image(uiImage: img),
                                  preview: SharePreview("Code", image: Image(uiImage: img))) {
                            Label("Share / save code", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            SidetoolsSection(title: "OCR from photo") {
                PhotosPicker("Pick photo to read text", selection: $photoItem, matching: .images)
                if !ocrText.isEmpty {
                    Text(ocrText).textSelection(.enabled)
                    Button("Copy text") { sidetoolsCopy(ocrText) }
                }
            }
            SidetoolsSection(title: "NFC reader + writer") {
                Text("One tool in the plan. Reading/writing NFC tags needs the NFC entitlement in the signed build; until that's added to the provisioning, use the scanner above. iOS also blocks emulating a tag/card for other readers.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $scanning) {
            SidetoolsCameraScanner { code in
                scanned = code
                var h = history; h.insert(code, at: 0)
                historyJSON = String(data: (try? JSONEncoder().encode(Array(h.prefix(50)))) ?? Data(), encoding: .utf8) ?? "[]"
                scanning = false
            }
        }
        .onChange(of: photoItem) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self),
                      let img = UIImage(data: data), let cg = img.cgImage else { return }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                try? VNImageRequestHandler(cgImage: cg).perform([request])
                ocrText = (request.results ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
            }
        }
    }
}

struct SidetoolsCameraScanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    func makeUIViewController(context: Context) -> UIViewController {
        let vc = SidetoolsScannerVC()
        vc.onCode = onCode
        return vc
    }
    func updateUIViewController(_ vc: UIViewController, context: Context) {}
}

final class SidetoolsScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async { if granted { self?.setup() } }
        }
    }
    private func setup() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr, .ean13, .ean8, .code128, .code39, .upce, .pdf417, .aztec, .dataMatrix, .itf14]
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        DispatchQueue.global().async { self.session.startRunning() }
    }
    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput objects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let obj = objects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue else { return }
        session.stopRunning()
        onCode?(value)
    }
}

// MARK: - 9. File Viewer & Manager

struct SidetoolsFileViewer: View {
    @State private var picking = false
    @State private var previewURL: URL?
    @State private var info = ""
    @State private var textContent = ""
    @State private var editor = ""
    @AppStorage("sidetools.notesFile") private var savedText = ""

    var body: some View {
        SidetoolsPage(title: "File Viewer & Manager") {
            SidetoolsSection(title: "View any file") {
                Text("Documents, PDF, images, audio, video, archives, text/code, plist/JSON/XML/SQLite, IPA, fonts, 3D models where Quick Look supports them; hex/text fallback below. iOS sandbox: only files you pick or share in.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Pick a file") { picking = true }.buttonStyle(.borderedProminent)
                if !info.isEmpty { Text(info).font(.callout.monospaced()).textSelection(.enabled) }
                if !textContent.isEmpty {
                    ScrollView { Text(textContent).font(.caption.monospaced()).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 260)
                }
            }
            SidetoolsSection(title: "Text editor") {
                TextEditor(text: $editor).frame(minHeight: 140)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                HStack {
                    Button("Save on device") { savedText = editor }
                    Button("Load saved") { editor = savedText }
                    ShareLink(item: editor) { Label("Share", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data, .item]) { result in
            guard case .success(let url) = result else { return }
            open(url)
        }
        .sheet(item: Binding(get: { previewURL.map { PreviewItem(url: $0) } },
                             set: { previewURL = $0?.url })) { item in
            SidetoolsQuickLook(url: item.url)
        }
    }

    private struct PreviewItem: Identifiable { let url: URL; var id: String { url.path } }

    private func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Copy into our sandbox so Quick Look can read it after the picker closes.
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: url, to: dest)
        previewURL = dest
        if let data = try? Data(contentsOf: dest) {
            let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            info = "\(url.lastPathComponent)\n\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))\nSHA-256 \(sha)"
            if let s = String(data: data.prefix(20000), encoding: .utf8) {
                textContent = s
            } else {
                textContent = data.prefix(512).map { String(format: "%02x", $0) }.joined(separator: " ")
            }
            if let src = CGImageSourceCreateWithURL(dest as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
               let exif = props[kCGImagePropertyExifDictionary as String] {
                info += "\nEXIF: \(exif)"
            }
        }
    }
}

struct SidetoolsQuickLook: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: QLPreviewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

// MARK: - 10. Security & Privacy

struct SidetoolsSecurityPrivacy: View {
    @State private var accounts: [String] = []
    @State private var newName = ""
    @State private var newValue = ""
    @State private var shown: String?
    @State private var totpSecret = ""
    @State private var totpCode = ""
    @State private var phone = ""
    @State private var pin = ""
    @State private var pinMessage = ""
    @State private var linkToClean = ""

    var body: some View {
        SidetoolsPage(title: "Security & Privacy") {
            SidetoolsSection(title: "Password vault (Keychain, in-app only)") {
                Text("System AutoFill needs a credential-provider entitlement; v1 vault stays in-app, stored in the iOS Keychain on this device.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(accounts.filter { !$0.hasPrefix("token:") }, id: \.self) { account in
                    HStack {
                        Text(account)
                        Spacer()
                        Button(shown == account ? "Hide" : "Show") {
                            shown = shown == account ? nil : account
                        }
                        Button(role: .destructive) {
                            SidetoolsKeychain.delete(account: account); reload()
                        } label: { Image(systemName: "trash") }
                    }
                    if shown == account, let v = SidetoolsKeychain.get(account: account) {
                        Text(v).font(.callout.monospaced()).textSelection(.enabled)
                    }
                }
                TextField("Name (e.g. GitHub)", text: $newName).textFieldStyle(.roundedBorder)
                SecureField("Password / secret", text: $newValue).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Save to vault") {
                        guard !newName.isEmpty else { return }
                        SidetoolsKeychain.set(newValue, account: newName)
                        newName = ""; newValue = ""; reload()
                    }.buttonStyle(.borderedProminent)
                    Button("Generate strong password") { newValue = Self.generatePassword() }
                }
            }
            SidetoolsSection(title: "2FA authenticator (TOTP)") {
                TextField("Base32 secret", text: $totpSecret)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                Button("Generate code") { totpCode = Self.totp(secret: totpSecret) ?? "Invalid secret" }
                if !totpCode.isEmpty { Text(totpCode).font(.title.monospaced()) }
            }
            SidetoolsSection(title: "Clarity check / reverse phone search") {
                Text("Public sources only — no private data, doxxing or leaked databases.")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Phone number", text: $phone).textFieldStyle(.roundedBorder).keyboardType(.phonePad)
                if !phone.isEmpty {
                    let q = phone.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? phone
                    Button("Search the public web") { sidetoolsOpen("https://duckduckgo.com/?q=\(q)") }
                    Button("Search spam/scam reports") { sidetoolsOpen("https://duckduckgo.com/?q=\(q)+spam+scam+who+called") }
                    Text(Self.auPrefixNote(phone)).font(.callout)
                }
            }
            SidetoolsSection(title: "Link cleaner") {
                TextField("Paste link with tracking", text: $linkToClean)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                let cleaned = Self.cleanLink(linkToClean)
                if !cleaned.isEmpty {
                    Text(cleaned).font(.caption).textSelection(.enabled)
                    Button("Copy cleaned link") { sidetoolsCopy(cleaned) }
                }
            }
            SidetoolsSection(title: "Master controls — PIN") {
                Text(SidetoolsPIN.isSet
                     ? "PIN is set. Installing is \(SidetoolsPIN.installLocked ? "locked" : "unlocked")."
                     : "No PIN set. Set one to lock installing behind it (in-app gate only).")
                SecureField("New PIN", text: $pin).textFieldStyle(.roundedBorder).keyboardType(.numberPad)
                HStack {
                    Button("Set PIN & lock installing") {
                        guard pin.count >= 4 else { pinMessage = "Use at least 4 digits"; return }
                        SidetoolsPIN.set(pin); pin = ""; pinMessage = "PIN set, installing locked"
                    }
                    if SidetoolsPIN.isSet {
                        Button("Remove PIN", role: .destructive) {
                            SidetoolsPIN.clear(); pinMessage = "PIN removed"
                        }
                    }
                }
                if !pinMessage.isEmpty { Text(pinMessage).font(.caption) }
            }
            SidetoolsSection(title: "Emergency info card") {
                SidetoolsEmergencyCard()
            }
        }
        .onAppear { reload() }
    }

    private func reload() { accounts = SidetoolsKeychain.accounts() }

    static func generatePassword() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789!@#$%")
        return String((0..<20).map { _ in chars.randomElement()! })
    }

    static func auPrefixNote(_ phone: String) -> String {
        let d = phone.filter { $0.isNumber }
        if d.hasPrefix("04") || d.hasPrefix("614") { return "Looks like an Australian mobile." }
        if d.hasPrefix("02") { return "NSW/ACT landline area." }
        if d.hasPrefix("03") { return "VIC/TAS landline area." }
        if d.hasPrefix("07") { return "QLD landline area." }
        if d.hasPrefix("08") { return "WA/SA/NT landline area." }
        if d.hasPrefix("1300") || d.hasPrefix("1800") { return "Australian business/free-call number." }
        return "Check the country/area code against public listings."
    }

    static func cleanLink(_ s: String) -> String {
        guard var comps = URLComponents(string: s) else { return "" }
        let tracking = ["utm_source","utm_medium","utm_campaign","utm_term","utm_content",
                        "fbclid","gclid","igshid","mc_cid","mc_eid","ref","si"]
        comps.queryItems = comps.queryItems?.filter { !tracking.contains($0.name) }
        if comps.queryItems?.isEmpty == true { comps.queryItems = nil }
        return comps.string ?? ""
    }

    static func totp(secret: String) -> String? {
        guard let key = base32Decode(secret) else { return nil }
        var counter = UInt64(Date().timeIntervalSince1970 / 30).bigEndian
        var mac = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        key.withUnsafeBytes { keyPtr in
            withUnsafeBytes(of: &counter) { msgPtr in
                CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA1), keyPtr.baseAddress, key.count,
                       msgPtr.baseAddress, 8, &mac)
            }
        }
        let offset = Int(mac[mac.count - 1] & 0x0F)
        let code = (UInt32(mac[offset]) & 0x7F) << 24 | UInt32(mac[offset + 1]) << 16
            | UInt32(mac[offset + 2]) << 8 | UInt32(mac[offset + 3])
        return String(format: "%06d", code % 1_000_000)
    }

    static func base32Decode(_ s: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, value = 0, out = Data()
        for ch in s.uppercased() where ch != "=" && ch != " " {
            guard let idx = alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | idx; bits += 5
            if bits >= 8 { out.append(UInt8((value >> (bits - 8)) & 0xFF)); bits -= 8 }
        }
        return out.isEmpty ? nil : out
    }
}

struct SidetoolsEmergencyCard: View {
    @AppStorage("sidetools.emergency") private var text = ""
    var body: some View {
        TextEditor(text: $text).frame(minHeight: 80)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
        Text("Name, allergies, medicines, emergency contact — saved on this device only.")
            .font(.caption).foregroundStyle(.secondary)
    }
}
