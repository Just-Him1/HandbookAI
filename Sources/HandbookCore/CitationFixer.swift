import Foundation

/// Checks quotes against the handbooks' real text. Claude sometimes quotes a rule correctly
/// but writes the wrong page or book next to it; the quote itself shows where it came from.
public struct CitationFixer: Sendable {
    /// Per document, each page as plain lowercase words with a space at either end.
    private let pages: [[String]]

    public init(pages: [[String]]) { self.pages = pages.map { $0.map(Self.plain) } }

    public init(_ docs: [HandbookDocument], in store: DocumentStore) {
        self.init(pages: docs.map { doc in
            let text = (try? String(contentsOf: store.textURL(doc), encoding: .utf8)) ?? ""
            var pages = [String](repeating: "", count: doc.pageCount)
            var current: Int?
            for line in text.components(separatedBy: "\n") {
                if line.hasPrefix("===== [p. "), line.hasSuffix("] ====="), let n = Int(line.dropFirst(10).dropLast(7)) {
                    current = n - 1
                } else if let current, pages.indices.contains(current) { pages[current] += line + "\n" }
            }
            return pages
        })
    }

    private static func plain(_ text: String) -> String {
        let joined = text.lowercased().filter { !"'’‘".contains($0) }
        return " " + joined.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
    }

    /// The parts of a statement's quotes long enough to recognise, without gaps or inserted words.
    private static func quotes(in statement: String) -> [String] {
        PassageFinder.quotes(in: statement).compactMap { quote in
            quote.replacingOccurrences(of: "...", with: "…").split { "…[]".contains($0) }
                .map { plain(String($0)) }.filter { $0.split(separator: " ").count >= 5 }
                .max { $0.count < $1.count }
        }
    }

    private struct Place: Hashable { let document: Int, page: Int }

    public func fix(_ answer: String) -> String {
        let markers = Citations.allMarkers(in: answer, pageCounts: pages.map(\.count))
        var edits: [(range: Range<String.Index>, text: String)] = []
        var i = 0
        while i < markers.count {
            // Neighbouring markers support the same statement.
            var j = i + 1
            while j < markers.count, markers[j].statement == markers[i].statement { j += 1 }
            let group = markers[i..<j]
            i = j

            let cited = Set(group.flatMap { m in m.pages.map { Place(document: m.document, page: $0) } })
            var missing: [Place] = []
            var someQuoteIsRight = false
            for quote in Self.quotes(in: group.first!.context) {
                let found = pages.indices.flatMap { d in
                    pages[d].indices.filter { pages[d][$0].contains(quote) }.map { Place(document: d, page: $0 + 1) }
                }
                if found.contains(where: cited.contains) { someQuoteIsRight = true; continue }
                // In several places: only sure if one has the page number that was written.
                let samePage = found.filter { place in cited.contains { $0.page == place.page } || group.contains { $0.written.contains(place.page) } }
                guard let place = found.count == 1 ? found[0] : samePage.count == 1 ? samePage[0] : nil else { continue }
                if !missing.contains(place) { missing.append(place) }
            }
            guard !missing.isEmpty else { continue }
            let text = missing.map { pages.count > 1 ? "[\(Citations.letter($0.document)) p. \($0.page)]" : "[p. \($0.page)]" }.joined(separator: " ")
            if group.count == 1, !someQuoteIsRight {
                edits.append((group.first!.range, text))
            } else {
                // The other pages may support the rest of the statement, so keep them.
                let end = group.last!.range.upperBound
                edits.append((end..<end, " " + text))
            }
        }
        var fixed = answer
        for edit in edits.reversed() { fixed.replaceSubrange(edit.range, with: edit.text) }
        return fixed
    }
}
