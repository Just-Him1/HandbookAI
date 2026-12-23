import AppKit
import Foundation
import HandbookCore
import SwiftUI

/// What the PDF pane should show. A new id means "go there now", even if it's the same page.
struct PDFTarget: Equatable {
    let id = UUID()
    let document: HandbookDocument
    var page: Int?
    var contexts: [String] = []
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var connection: ClaudeInstall.Status?   // nil until the first check is done
    @Published var isCheckingConnection = false
    @Published var documents: [HandbookDocument] = []
    /// The documents new chats are about, in library order.
    @Published var selected: [HandbookDocument] = []
    /// The chat in the main window, and the one in the floating panel.
    @Published var chat = Chat()
    @Published var panelChat = Chat()
    @Published var history: [SavedChat] = []
    @Published var isImporting = false
    @Published var problem: String?
    @Published var target: PDFTarget?
    @Published var showsPDF = true
    @Published var shortcutTaken = false

    let store = DocumentStore()
    let settings = AppSettings()
    let speaker = Speaker()
    let voice = VoiceInput()
    private let hotKey = HotKey()
    private(set) lazy var panel = AskPanelController(model: self)
    /// Set by the interface, which is the only part that can open windows.
    var openMainWindow: () -> Void = {}
    /// Chats still being answered after they left the screen.
    private var live: [UUID: Chat] = [:]

    private init() {
        reloadLibrary()
        let saved = store.savedSelection()
        selected = documents.filter { saved.contains($0.id) }
        if selected.isEmpty, let recent = store.all().first { selected = [recent] }
        target = selected.first.map { PDFTarget(document: $0) }
        history = store.chats.all()
        checkConnection()
    }

    func startShortcut() {
        hotKey.pressed = { [weak self] in self?.panel.keyPressed() }
        hotKey.released = { [weak self] in self?.panel.keyReleased() }
        updateShortcut()
    }

    func updateShortcut() { shortcutTaken = !hotKey.set(settings.shortcut) }

    private func reloadLibrary() {
        documents = store.all().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func pdfURL(_ doc: HandbookDocument) -> URL { store.pdfURL(doc) }

    func checkConnection() {
        guard !isCheckingConnection else { return }
        isCheckingConnection = true
        Task {
            connection = await Task.detached { Self.lookForClaude() }.value
            isCheckingConnection = false
        }
    }

    /// Coming back to the app after fixing the problem should be enough.
    func checkConnectionIfNeeded() {
        if case .ready = connection { return }
        checkConnection()
    }

    /// For when the program vanished mid-question.
    func findClaudeAgain() async -> ClaudeClient? {
        let found = await Task.detached { Self.lookForClaude() }.value
        connection = found
        guard case .ready(let install) = found else { return nil }
        return ClaudeClient(install: install, model: settings.model.rawValue)
    }

    private nonisolated static func lookForClaude() -> ClaudeInstall.Status {
        // Testing only: pretend, to see the setup screens.
        if DocumentStore.testHome != nil, let pretend = ProcessInfo.processInfo.environment["HANDBOOKAI_CLAUDE"] {
            if pretend == "missing" { return .notInstalled }
            if pretend == "signedout", case .ready(let install) = ClaudeInstall.check() { return .notSignedIn(install) }
        }
        return ClaudeInstall.check()
    }

    func showMainWindow() {
        openMainWindow()
        NSApp.activate()
    }

    // MARK: Library

    func importPDFs(_ urls: [URL]) {
        guard !isImporting, !urls.isEmpty else { return }
        isImporting = true
        let store = store
        Task {
            var added: [HandbookDocument] = []
            for url in urls {
                do { added.append(try await Task.detached(priority: .userInitiated) { try store.importPDF(from: url) }.value) }
                catch { problem = "\(url.lastPathComponent): \(error.localizedDescription)" }
            }
            isImporting = false
            reloadLibrary()
            guard let first = added.first else { return }
            // A chat in progress keeps its documents; the new one just joins the library.
            if chat.messages.isEmpty { select(added) }
            show(first)
        }
    }

    func setIncluded(_ doc: HandbookDocument, _ included: Bool) {
        let next = documents.filter { $0.id == doc.id ? included : isIncluded($0) }
        // A chat is always about the same documents, so a change starts a new one. The old one is in History.
        if !chat.messages.isEmpty { newChat() }
        select(next)
    }

    func isIncluded(_ doc: HandbookDocument) -> Bool { selected.contains { $0.id == doc.id } }

    private func select(_ docs: [HandbookDocument]) {
        selected = documents.filter { doc in docs.contains { $0.id == doc.id } }
        store.saveSelection(selected.map(\.id))
        if target == nil, let first = selected.first { target = PDFTarget(document: first) }
    }

    func remove(_ doc: HandbookDocument) {
        for chat in [chat, panelChat] + Array(live.values) where chat.documents.contains(where: { $0.id == doc.id }) { chat.stop() }
        do { try store.remove(doc) } catch {
            problem = "\(doc.name) couldn't be moved to the Trash. \(error.localizedDescription)"
            return
        }
        reloadLibrary()
        if target?.document.id == doc.id { target = nil }
        select(selected.filter { $0.id != doc.id })
    }

    // MARK: PDF pane

    func show(_ doc: HandbookDocument) {
        showsPDF = true
        if target?.document.id != doc.id { target = PDFTarget(document: doc) }
    }

    /// A citation was clicked. From the floating panel, the chat moves to the main window, next to the PDF.
    func show(page: Int, of doc: HandbookDocument, contexts: [String], from source: Chat) {
        if source === panelChat { movePanelChatToWindow() }
        guard documents.contains(where: { $0.id == doc.id }) else {
            problem = "\(doc.name) is no longer in your library."
            return
        }
        showsPDF = true
        target = PDFTarget(document: doc, page: page, contexts: contexts)
    }

    // MARK: Chats

    func newChat() {
        leave(chat)
        chat = Chat()
    }

    func newPanelChat() {
        leave(panelChat)
        panelChat = Chat()
    }

    func movePanelChatToWindow() {
        let moving = panelChat
        panelChat = Chat()
        panel.hide()
        show(chat: moving)
        showMainWindow()
    }

    func open(_ saved: SavedChat) {
        guard saved.id != chat.id else { return }
        if saved.id == panelChat.id {
            let moving = panelChat
            panelChat = Chat()
            show(chat: moving)
        } else {
            show(chat: live[saved.id] ?? Chat(saved))
        }
    }

    private func show(chat next: Chat) {
        leave(chat)
        live[next.id] = nil
        chat = next
        if !next.documents.isEmpty { select(next.documents) }
    }

    /// The chat is going off screen. If Claude is still answering, let it finish.
    private func leave(_ chat: Chat) {
        if voice.isListening(for: chat.id) { voice.cancel() }
        if let id = speaker.speaking, chat.messages.contains(where: { $0.id == id }) { speaker.stop() }
        if chat.answering != nil { live[chat.id] = chat }
    }

    func save(_ saved: SavedChat) {
        do { try store.chats.save(saved) } catch { problem = "This chat couldn't be saved. \(error.localizedDescription)" }
        history.removeAll { $0.id == saved.id }
        history.insert(saved, at: 0)
        if let chat = live[saved.id], chat.answering == nil { live[saved.id] = nil }
    }

    func delete(_ saved: SavedChat) {
        for chat in [chat, panelChat] + Array(live.values) where chat.id == saved.id { chat.markDeleted() }
        do { try store.chats.delete(saved) } catch {
            problem = "That chat couldn't be deleted. \(error.localizedDescription)"
            return
        }
        live[saved.id] = nil
        history.removeAll { $0.id == saved.id }
        if chat.id == saved.id { newChat() }
        if panelChat.id == saved.id { newPanelChat() }
    }

    /// The documents a question in this chat would be about. Empty if it can't be asked.
    func documents(for chat: Chat) -> [HandbookDocument] {
        if chat.documents.isEmpty { return selected }
        return chat.documents.allSatisfy { doc in documents.contains { $0.id == doc.id } } ? chat.documents : []
    }

    func send(_ question: String, in chat: Chat, byVoice: Bool = false) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let docs = documents(for: chat)
        guard !question.isEmpty, chat.answering == nil, !docs.isEmpty, case .ready(let install) = connection else { return }
        speaker.stop()
        let aloud = settings.speak == .always || (settings.speak == .voice && byVoice)
        chat.send(question, about: docs, aloud: aloud, client: ClaudeClient(install: install, model: settings.model.rawValue), model: self)
    }

    func retry(in chat: Chat) {
        guard case .ready = connection, !documents(for: chat).isEmpty, let question = chat.takeFailedQuestion() else { return }
        send(question, in: chat)
    }

    func listen(for chat: Chat, stopsItself: Bool) {
        guard chat.answering == nil, !documents(for: chat).isEmpty else { return }
        speaker.stop()
        voice.start(for: chat.id, hints: documents.map(\.name), stopsItself: stopsItself) { [weak self, weak chat] text in
            guard let self, let chat else { return }
            self.send(text, in: chat, byVoice: true)
        }
    }
}
