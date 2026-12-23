import CryptoKit
import Foundation
import PDFKit

public struct HandbookDocument: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let pageCount: Int
    /// Pages with no readable text (usually scanned images).
    public let pagesWithoutText: [Int]
    public var lastOpened: Date
}

public enum ImportError: LocalizedError {
    case unreadable, locked, noText

    public var errorDescription: String? {
        switch self {
        case .unreadable: return "That file couldn't be read as a PDF."
        case .locked: return "That PDF is password-protected. Save an unlocked copy and import that instead."
        case .noText: return "That PDF has no readable text. It's probably a scan, so there's nothing for Claude to search."
        }
    }
}

/// Each document gets its own folder:
///   Documents/<id>/original.pdf
///   Documents/<id>/info.json
///   Documents/<id>/Text/handbook.txt   <- the only folder Claude can read
public struct DocumentStore: Sendable {
    public let root: URL

    public init(root: URL? = nil) {
        if let root {
            self.root = root
        } else if let override = Self.testHome {
            self.root = URL(fileURLWithPath: override, isDirectory: true) // used for testing
        } else {
            self.root = URL.applicationSupportDirectory.appending(path: "HandbookAI", directoryHint: .isDirectory)
        }
    }

    /// Set while testing, so the real library and settings aren't touched.
    public static var testHome: String? { ProcessInfo.processInfo.environment["HANDBOOKAI_HOME"] }

    private var documents: URL { root.appending(path: "Documents", directoryHint: .isDirectory) }
    private func folder(_ id: String) -> URL { documents.appending(path: id, directoryHint: .isDirectory) }
    public var chats: ChatStore { ChatStore(root: root) }
    public func pdfURL(_ doc: HandbookDocument) -> URL { folder(doc.id).appending(path: "original.pdf") }
    public func textFolder(_ doc: HandbookDocument) -> URL { folder(doc.id).appending(path: "Text", directoryHint: .isDirectory) }
    public func textURL(_ doc: HandbookDocument) -> URL { textFolder(doc).appending(path: "handbook.txt") }

    /// Most recently used first.
    public func all() -> [HandbookDocument] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.compactMap { name -> HandbookDocument? in
            guard let data = try? Data(contentsOf: folder(name).appending(path: "info.json")),
                  let doc = try? JSONDecoder().decode(HandbookDocument.self, from: data),
                  FileManager.default.fileExists(atPath: textURL(doc).path) else { return nil }
            return doc
        }
        .sorted { $0.lastOpened > $1.lastOpened }
    }

    /// Moves a document's folder to the Trash.
    public func remove(_ doc: HandbookDocument) throws {
        try FileManager.default.trashItem(at: folder(doc.id), resultingItemURL: nil)
    }

    private var selectionURL: URL { root.appending(path: "selection.json") }

    /// Which documents the chat was about last time.
    public func savedSelection() -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(contentsOf: selectionURL))) ?? []
    }

    public func saveSelection(_ ids: [String]) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? JSONEncoder().encode(ids).write(to: selectionURL, options: .atomic)
    }

    public func markOpened(_ doc: HandbookDocument) -> HandbookDocument {
        var doc = doc
        doc.lastOpened = Date()
        try? save(doc, in: folder(doc.id))
        return doc
    }

    private func save(_ doc: HandbookDocument, in folder: URL) throws {
        try JSONEncoder().encode(doc).write(to: folder.appending(path: "info.json"), options: .atomic)
    }

    /// Copies the PDF in and caches its text. Importing the same file again reuses the first copy.
    public func importPDF(from source: URL) throws -> HandbookDocument {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: source), let pdf = PDFDocument(data: data) else { throw ImportError.unreadable }
        if pdf.isLocked { throw ImportError.locked }

        let id = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
        if let existing = all().first(where: { $0.id == id }) { return markOpened(existing) }

        var text = ""
        var blank: [Int] = []
        for index in 0..<pdf.pageCount {
            let page = (pdf.page(at: index)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if page.isEmpty { blank.append(index + 1) }
            text += "===== [p. \(index + 1)] =====\n" + (page.isEmpty ? "(no readable text on this page)" : page) + "\n\n"
        }
        guard blank.count < pdf.pageCount else { throw ImportError.noText }

        let doc = HandbookDocument(id: id, name: source.deletingPathExtension().lastPathComponent,
                                   pageCount: pdf.pageCount, pagesWithoutText: blank, lastOpened: Date())

        // Build in a temporary folder, then move it into place, so a failed import leaves nothing half-done.
        let files = FileManager.default
        try files.createDirectory(at: documents, withIntermediateDirectories: true)
        let staging = documents.appending(path: ".importing-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: staging) }
        let textDir = staging.appending(path: "Text", directoryHint: .isDirectory)
        try files.createDirectory(at: textDir, withIntermediateDirectories: true)
        try data.write(to: staging.appending(path: "original.pdf"))
        try text.write(to: textDir.appending(path: "handbook.txt"), atomically: true, encoding: .utf8)
        try save(doc, in: staging)
        if files.fileExists(atPath: folder(id).path) { try files.removeItem(at: folder(id)) } // an incomplete copy
        try files.moveItem(at: staging, to: folder(id))
        return doc
    }
}
