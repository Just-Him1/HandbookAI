import Foundation

/// One [p. 14] in an answer. When a chat covers several documents the marker
/// also carries a letter, [B p. 14], saying which one.
public struct CitationMarker: Equatable, Sendable {
    public let range: Range<String.Index>
    /// Position in the chat's document list.
    public let document: Int
    public let pages: [Int]
    /// The statement being cited, used to find the passage on the page.
    public let context: String
}

/// A cited page, with every statement that cited it.
public struct CitedPage: Equatable, Hashable, Identifiable, Sendable {
    public let document: Int
    public let page: Int
    public var contexts: [String]
    public var id: String { "\(document)-\(page)" }
}

public enum Citations {
    // Claude is told to write exactly [p. 14]. Ranges and lists such as
    // [pp. 14-15] or [p. 14, p. 16] are accepted too, in case it slips.
    private static let pattern = try! NSRegularExpression(
        pattern: #"\[(?:([A-Z])[,:]?\s+)?pp?\.\s*(\d+(?:\s*(?:[-–,;&]|and)\s*(?:pp?\.\s*)?\d+)*)\]"#)
    private static let part = try! NSRegularExpression(
        pattern: #"(\d+)(?:\s*[-–]\s*(?:pp?\.\s*)?(\d+))?"#)

    public static func letter(_ index: Int) -> String { String(UnicodeScalar(UInt8(65 + index % 26))) }

    /// Where anything that looks like a marker is, valid or not.
    static func ranges(in text: String) -> [Range<String.Index>] {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
    }

    /// Every marker in the text. `pageCounts` has one entry per document in the chat;
    /// markers for pages or documents that don't exist are left out.
    public static func markers(in text: String, pageCounts: [Int]) -> [CitationMarker] {
        allMarkers(in: text, pageCounts: pageCounts).filter { !$0.pages.isEmpty }.map {
            CitationMarker(range: $0.range, document: $0.document, pages: $0.pages, context: $0.context)
        }
    }

    struct RawMarker {
        let range: Range<String.Index>
        let document: Int
        /// Pages that exist, and the numbers as Claude wrote them.
        let pages: [Int], written: [Int]
        let context: String
        /// Neighbouring markers have the same number.
        let statement: Int
    }

    static func allMarkers(in text: String, pageCounts: [Int]) -> [RawMarker] {
        var result: [RawMarker] = []
        var statement = 0
        var contextStart = text.startIndex   // just after the previous marker
        var context = ""
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let numbers = Range(match.range(at: 2), in: text) else { continue }
            // Neighbouring markers, [p. 14] [p. 15], share the statement before them.
            let between = text[contextStart..<range.lowerBound]
            if between.contains(where: { $0.isLetter || $0.isNumber }) {
                let line = between.lastIndex(of: "\n").map { between[between.index(after: $0)...] } ?? between
                let source = line.contains(where: { $0.isLetter || $0.isNumber }) ? line : between
                context = source.trimmingCharacters(in: .whitespacesAndNewlines)
                statement += 1
            }
            contextStart = range.upperBound

            var document = 0
            if pageCounts.count > 1 {
                document = Range(match.range(at: 1), in: text).flatMap { text[$0].unicodeScalars.first }.map { Int($0.value) - 65 } ?? -1
            }
            let count = pageCounts.indices.contains(document) ? pageCounts[document] : 0
            let written = self.pages(in: String(text[numbers]), pageCount: 9999)
            result.append(RawMarker(range: range, document: document, pages: written.filter { $0 <= count }, written: written,
                                    context: context, statement: statement))
        }
        return result
    }

    /// Cited pages in order of first mention, each listed once.
    public static func citedPages(in text: String, pageCounts: [Int]) -> [CitedPage] {
        var result: [CitedPage] = []
        for marker in markers(in: text, pageCounts: pageCounts) {
            for page in marker.pages {
                if let i = result.firstIndex(where: { $0.document == marker.document && $0.page == page }) {
                    if !result[i].contexts.contains(marker.context) { result[i].contexts.append(marker.context) }
                } else {
                    result.append(CitedPage(document: marker.document, page: page, contexts: [marker.context]))
                }
            }
        }
        return result
    }

    private static func pages(in piece: String, pageCount: Int) -> [Int] {
        var found: [Int] = []
        for match in part.matches(in: piece, range: NSRange(piece.startIndex..., in: piece)) {
            guard let r1 = Range(match.range(at: 1), in: piece), let first = Int(piece[r1]) else { continue }
            var last = first
            if let r2 = Range(match.range(at: 2), in: piece), let n = Int(piece[r2]) { last = n }
            guard first >= 1, last >= first, last <= pageCount, last - first < 1000 else { continue }
            for page in first...last where !found.contains(page) { found.append(page) }
        }
        return found
    }
}
