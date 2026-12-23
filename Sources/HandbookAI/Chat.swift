import Foundation
import HandbookCore

struct Message: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    /// What the chat is about; citation letters refer to this list.
    let documents: [HandbookDocument]
    var text = ""
    var status: String?
    var error: String?
    var cited: [CitedPage] = []
    var isStreaming = false

    var pageCounts: [Int] { documents.map(\.pageCount) }
}

/// One conversation. It keeps answering, and saves itself, even when it's no longer on screen.
@MainActor
final class Chat: ObservableObject, Identifiable {
    let id: UUID
    private let created: Date
    @Published private(set) var messages: [Message] = []
    @Published private(set) var answering: UUID?
    /// Set by the first question, then fixed.
    private(set) var documents: [HandbookDocument] = []
    private var session: String?
    private var task: Task<Void, Never>?
    private var deleted = false

    init() {
        id = UUID()
        created = Date()
    }

    init(_ saved: SavedChat) {
        id = saved.id
        created = saved.created
        session = saved.session
        documents = saved.documents
        messages = saved.turns.map { turn in
            var message = Message(role: turn.isUser ? .user : .assistant, documents: saved.documents, text: turn.text, error: turn.error)
            if !turn.isUser { message.cited = Citations.citedPages(in: turn.text, pageCounts: message.pageCounts) }
            return message
        }
    }

    private var turns: [SavedChat.Turn] {
        messages.map { .init(isUser: $0.role == .user, text: $0.text, error: $0.isStreaming ? "Interrupted." : $0.error) }
    }

    private func save(in model: AppModel) {
        guard !deleted else { return }
        model.save(SavedChat(id: id, created: created, updated: Date(), session: session, documents: documents, turns: turns))
    }

    func stop() { task?.cancel() }

    func markDeleted() {
        deleted = true
        stop()
    }

    func send(_ question: String, about selected: [HandbookDocument], aloud: Bool, client: ClaudeClient, model: AppModel) {
        guard answering == nil else { return }
        if documents.isEmpty { documents = selected }
        let earlier = turns
        messages.append(Message(role: .user, documents: documents, text: question))
        let reply = Message(role: .assistant, documents: documents, status: "Thinking…", isStreaming: true)
        messages.append(reply)
        answering = reply.id
        save(in: model)
        task = Task { await answer(question, earlier: earlier, reply: reply.id, aloud: aloud, client: client, model: model) }
    }

    /// The last question, if its answer failed or was stopped.
    var canRetry: Bool { answering == nil && messages.count >= 2 && messages.last?.error != nil }

    /// Takes the failed exchange back out and returns its question.
    func takeFailedQuestion() -> String? {
        guard canRetry else { return nil }
        let question = messages[messages.count - 2].text
        messages.removeLast(2)
        return question
    }

    private func answer(_ question: String, earlier: [SavedChat.Turn], reply: UUID, aloud: Bool, client: ClaudeClient, model: AppModel) async {
        var failure: Error?
        var client = client
        for attempt in 1...3 {
            failure = nil
            // Without Claude's own record of the conversation, remind it what was said.
            let prompt = session == nil ? SavedChat.recap(earlier, question: question) : question
            do {
                for try await event in client.ask(prompt, about: documents, in: model.store, session: session, spoken: aloud) {
                    switch event {
                    case .session(let id): session = id
                    case .status(let status): update(reply) { $0.status = status }
                    case .text(let text): update(reply) { $0.text += text; $0.status = nil }
                    case .dropLeadIn(let opening):
                        update(reply) {
                            guard $0.text.hasPrefix(opening) else { return }
                            $0.text = String($0.text.dropFirst(opening.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    case .finished(let text): update(reply) { if $0.text.isEmpty { $0.text = text } }
                    }
                }
            } catch { failure = error }
            guard attempt < 3, !Task.isCancelled else { break }
            if failure as? ClaudeError == .sessionLost { session = nil }
            else if failure as? ClaudeError == .missing, let found = await model.findClaudeAgain() { client = found }
            else { break }
        }
        let stopped = Task.isCancelled
        let written = messages.last { $0.id == reply }?.text ?? ""
        let docs = documents, store = model.store
        let checked = await Task.detached { CitationFixer(docs, in: store).fix(written) }.value
        update(reply) {
            if stopped { $0.error = "Stopped." } else if let failure { $0.error = failure.localizedDescription }
            $0.status = nil
            $0.isStreaming = false
            $0.text = checked
            $0.cited = Citations.citedPages(in: $0.text, pageCounts: $0.pageCounts)
        }
        answering = nil
        save(in: model)
        if [.notSignedIn, .missing].contains(failure as? ClaudeError) { model.checkConnection() }
        if aloud, !stopped, !deleted, let message = messages.last(where: { $0.id == reply }) {
            model.speaker.speak(failure == nil ? message.text : message.error ?? "", id: reply, voice: model.settings.voiceID)
        }
    }

    private func update(_ id: UUID, _ change: (inout Message) -> Void) {
        guard let index = messages.lastIndex(where: { $0.id == id }) else { return }
        change(&messages[index])
    }
}
