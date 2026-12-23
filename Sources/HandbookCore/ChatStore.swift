import Foundation

public struct SavedChat: Codable, Identifiable, Equatable, Sendable {
    public struct Turn: Codable, Equatable, Sendable {
        public var isUser: Bool
        public var text: String
        public var error: String?
        public init(isUser: Bool, text: String, error: String? = nil) {
            self.isUser = isUser; self.text = text; self.error = error
        }
    }

    public let id: UUID
    public let created: Date
    public var updated: Date
    /// Claude Code's own id for the conversation, used to pick it up again.
    public var session: String?
    /// In the order the citation letters refer to.
    public var documents: [HandbookDocument]
    public var turns: [Turn]

    public init(id: UUID, created: Date, updated: Date, session: String?, documents: [HandbookDocument], turns: [Turn]) {
        self.id = id; self.created = created; self.updated = updated
        self.session = session; self.documents = documents; self.turns = turns
    }

    public var title: String { turns.first(where: \.isUser)?.text ?? "New chat" }

    /// Every word has to appear somewhere in the chat.
    public func matches(_ search: String) -> Bool {
        search.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            turns.contains { $0.text.localizedStandardContains(word) }
        }
    }

    /// Reminds Claude of the conversation when its own record of it is gone.
    public static func recap(_ turns: [Turn], question: String) -> String {
        let earlier = turns.filter { !$0.text.isEmpty }.suffix(8)
            .map { ($0.isUser ? "Question: " : "Answer: ") + $0.text.prefix(1500) }
        guard !earlier.isEmpty else { return question }
        return "For context, this is how our conversation went so far:\n\n" + earlier.joined(separator: "\n\n")
            + "\n\nNow answer this, checking the pages again before citing them:\n\n" + question
    }
}

/// One small file per chat, in Chats/<id>.json.
public struct ChatStore: Sendable {
    private let folder: URL
    private let transcripts: URL

    public init(root: URL, transcripts: URL = URL.homeDirectory.appending(path: ".claude/projects")) {
        folder = root.appending(path: "Chats", directoryHint: .isDirectory)
        self.transcripts = transcripts
    }

    private func file(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    /// Newest first. A file that can't be read is skipped, not deleted.
    public func all() -> [SavedChat] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap {
            (try? Data(contentsOf: folder.appending(path: $0))).flatMap { try? JSONDecoder().decode(SavedChat.self, from: $0) }
        }
        .sorted { $0.updated > $1.updated }
    }

    public func save(_ chat: SavedChat) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(chat).write(to: file(chat.id), options: .atomic)
    }

    /// Deletes a chat for good, along with the record Claude Code kept of that same conversation.
    public func delete(_ chat: SavedChat) throws {
        let files = FileManager.default
        if files.fileExists(atPath: file(chat.id).path) { try files.removeItem(at: file(chat.id)) }
        guard let session = chat.session, UUID(uuidString: session) != nil else { return }
        for project in (try? files.contentsOfDirectory(atPath: transcripts.path)) ?? [] {
            let base = transcripts.appending(path: project)
            for name in ["\(session).jsonl", session] where files.fileExists(atPath: base.appending(path: name).path) {
                try files.removeItem(at: base.appending(path: name))
            }
        }
    }
}
