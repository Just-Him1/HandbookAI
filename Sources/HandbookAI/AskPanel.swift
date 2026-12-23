import AppKit
import HandbookCore
import SwiftUI

/// The floating "Ask Handbook" panel. Tap the shortcut to type; hold it to talk.
@MainActor
final class AskPanelController: NSObject, NSWindowDelegate {
    private unowned let model: AppModel
    private var window: AskWindow?
    private var hold: Task<Void, Never>?
    private var talking = false
    private var wasVisible = false
    private var hiddenAt = Date.distantPast

    init(model: AppModel) { self.model = model }

    private var isVisible: Bool { window?.isVisible == true }

    func keyPressed() {
        wasVisible = isVisible
        show()
        hold?.cancel()
        hold = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            talking = true
            model.listen(for: model.panelChat, stopsItself: false)
        }
    }

    func keyReleased() {
        hold?.cancel()
        if talking { model.voice.finish() } else if wasVisible { hide() }
        talking = false
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        if !window.isVisible {
            // Come back to a recent exchange, otherwise start fresh.
            if Date().timeIntervalSince(hiddenAt) > 300, model.panelChat.answering == nil, !model.panelChat.messages.isEmpty { model.newPanelChat() }
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let area = screen?.visibleFrame {
                window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.maxY - window.frame.height - area.height * 0.12))
            }
        }
        window.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .askPanelOpened, object: nil)
    }

    func hide() {
        guard isVisible else { return }
        if model.voice.isListening(for: model.panelChat.id) { model.voice.cancel() }
        if let id = model.speaker.speaking, model.panelChat.messages.contains(where: { $0.id == id }) { model.speaker.stop() }
        hiddenAt = Date()
        window?.orderOut(nil)
    }

    /// Clicking elsewhere puts the panel away, unless it's in the middle of something.
    func windowDidResignKey(_ notification: Notification) {
        guard model.panelChat.answering == nil, !model.voice.isActive, model.speaker.speaking == nil else { return }
        hide()
    }

    private func makeWindow() -> AskWindow {
        let window = AskWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 560),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "Ask Handbook"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false        // drawn by the view, around the part that's filled in
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.close = { [weak self] in self?.hide() }
        window.contentView = NSHostingView(rootView: AskPanelView().environmentObject(model)
            .environmentObject(model.voice).environmentObject(model.speaker).preferredColorScheme(.dark).tint(.gold))
        return window
    }
}

extension Notification.Name { static let askPanelOpened = Notification.Name("askPanelOpened") }

private final class AskWindow: NSPanel {
    var close: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

private struct AskPanelView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            AskPanelContent(chat: model.panelChat).id(model.panelChat.id)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: 680, height: 560)
        .onExitCommand { model.panel.hide() }
    }
}

private struct AskPanelContent: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var chat: Chat

    var body: some View {
        VStack(spacing: 0) {
            Composer(chat: chat, prompt: "Ask the handbook", inPanel: true)
                .padding(16)
            if case .ready = model.connection {
                if !chat.messages.isEmpty {
                    Divider()
                    Transcript(chat: chat, padding: 16).frame(maxHeight: 380)
                }
            } else {
                note(model.connection == nil ? "Checking Claude Code…" : "Claude Code needs setting up. Open the main window to fix it.")
            }
            Divider()
            footer.padding(.horizontal, 16).padding(.vertical, 9)
        }
        .background(Color.backdrop, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.12)) }
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .bottom], 16)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            let docs = model.documents(for: chat)
            Text(docs.isEmpty ? "No handbook chosen. Pick one in the main window." : docs.map(\.name).joined(separator: ", "))
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            if chat.messages.isEmpty {
                if model.settings.shortcut != .off { Text("Hold \(model.settings.shortcut.label) to talk").fixedSize() }
            } else {
                Button("New Chat") { model.newPanelChat() }.keyboardShortcut("n").fixedSize()
            }
            Button("Open Window") { chat.messages.isEmpty ? openWindow() : model.movePanelChatToWindow() }.fixedSize()
        }
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func openWindow() {
        model.panel.hide()
        model.showMainWindow()
    }
}
