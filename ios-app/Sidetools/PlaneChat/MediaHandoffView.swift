// Imported from PlaneChat (github.com/Catoovey123/PlaneChat),
// MIT License, Copyright (c) 2026 Caspar. See LICENSE-PlaneChat.txt.
// Changes for Sidetools: `import PlaneChatCore` removed (same module),
// and types renamed with a PlaneChat prefix to avoid collisions in the
// single Sidetools module (e.g. Peer -> PlaneChatPeer).
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// A photo/video picked in the composer, copied to a temp file so the
/// share sheet can be handed the actual file.
struct PlaneChatPendingMedia: Identifiable {
    let id = UUID()
    let url: URL
    var fileName: String { url.lastPathComponent }
}

/// Sleek, minimal choice sheet. The share sheet is the reliable path
/// (it gets the real file; tap AirDrop inside it). The Shortcut button
/// only launches the user's "PlaneChat AirDrop" shortcut by URL — a
/// URL cannot carry the file bytes, so the shortcut has to ask for
/// the file again. Neither path confirms receipt.
struct PlaneChatMediaHandoffSheet: View {
    var media: PlaneChatPendingMedia
    var onShareSheet: () -> Void
    var onShortcut: () -> Void
    var onCancel: () -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
      // Scrollable: at large Dynamic Type the explanation + three
      // buttons exceed a phone sheet; scrolling beats clipping.
      ScrollView {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 34)).foregroundStyle(PlaneChatTheme.accent)
            Text(media.fileName).font(.headline)
                .lineLimit(1).truncationMode(.middle)
            Text("PlaneChat chat is text-only over Bluetooth, so photos and videos go by AirDrop. The share sheet gets the actual file — tap AirDrop in it. The Shortcut button just runs your \u{201C}PlaneChat AirDrop\u{201D} shortcut, which can't receive this file from a link and will ask you to choose it again. Either way, PlaneChat can't confirm the other person received it.")
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                dismiss()
                // Let this sheet finish dismissing before presenting
                // the system share sheet over the chat.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onShareSheet() }
            } label: {
                Label("AirDrop via share sheet (recommended)",
                      systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent).tint(PlaneChatTheme.sky)
            Button {
                dismiss()
                onShortcut()
            } label: {
                Label("Run \u{201C}PlaneChat AirDrop\u{201D} Shortcut (choose file again)",
                      systemImage: "bolt")
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.bordered)
            Button("Cancel", role: .cancel) {
                dismiss()
                onCancel()
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .frame(minHeight: PlaneChatTheme.tap)
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24).padding(.vertical, 24)
      }
      .scrollBounceBehavior(.basedOnSize)
      #if os(iOS)
      // No forced 340pt minimum (overflowed narrow windows); the
      // sheet sizes to the phone, capped by the column above.
      .presentationDetents([.height(560), .large])
      .presentationDragIndicator(.visible)
      #else
      .frame(minWidth: 400, idealWidth: 460, minHeight: 420)
      #endif
    }
}

/// Launches the user's shortcut by URL. Reports only whether Shortcuts
/// opened — it cannot tell whether the shortcut exists, ran, or
/// AirDropped anything.
enum PlaneChatShortcutRunner {
    static func run(onOpened: @escaping (Bool) -> Void) {
        guard let url = PlaneChatMediaHandoff.shortcutURL() else { onOpened(false); return }
        #if os(iOS)
        UIApplication.shared.open(url, options: [:]) { onOpened($0) }
        #else
        onOpened(NSWorkspace.shared.open(url))
        #endif
    }
}

/// Presents the system share UI with the actual file.
/// onComplete(completed, wasAirDrop): on iOS this fires when the
/// chosen activity finishes or is cancelled; on Mac it fires when a
/// service is chosen (the transfer itself is not observable).
enum PlaneChatShareSheetPresenter {
    #if os(iOS)
    static func present(url: URL, onComplete: @escaping (Bool, Bool) -> Void) {
        let activity = UIActivityViewController(activityItems: [url],
                                                applicationActivities: nil)
        activity.completionWithItemsHandler = { activityType, completed, _, _ in
            onComplete(completed, activityType == .airDrop)
        }
        guard let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive })
                as? UIWindowScene,
              var top = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        else { onComplete(false, false); return }
        while let presented = top.presentedViewController { top = presented }
        if let popover = activity.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX,
                                        y: top.view.bounds.midY, width: 1, height: 1)
        }
        top.present(activity, animated: true)
    }
    #else
    // Retained until the picker reports a choice.
    private static var picker: NSSharingServicePicker?
    private static var delegate: PlaneChatSharePickerDelegate?

    static func present(url: URL, onComplete: @escaping (Bool, Bool) -> Void) {
        guard let view = NSApp.keyWindow?.contentView else {
            onComplete(false, false); return
        }
        let picker = NSSharingServicePicker(items: [url])
        let delegate = PlaneChatSharePickerDelegate { chosen, wasAirDrop in
            Self.picker = nil
            Self.delegate = nil
            onComplete(chosen, wasAirDrop)
        }
        picker.delegate = delegate
        Self.picker = picker
        Self.delegate = delegate
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
    #endif
}

#if os(macOS)
final class PlaneChatSharePickerDelegate: NSObject, NSSharingServicePickerDelegate {
    private let onChoose: (Bool, Bool) -> Void
    init(onChoose: @escaping (Bool, Bool) -> Void) { self.onChoose = onChoose }
    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              didChoose service: NSSharingService?) {
        guard let service else { onChoose(false, false); return }
        onChoose(true, service.name == .sendViaAirDrop || service.title == "AirDrop")
    }
}
#endif
