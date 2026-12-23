import Foundation

/// Finds the part of a page that an answer is talking about, so it can be highlighted.
/// Word-for-word quotes are matched exactly; otherwise it picks the sentences that
/// share the most telling words with the statement, or nothing if none are close enough.
public enum PassageFinder {
    struct Word { let key: String; let range: NSRange; let unit: Int }

    private static let common: Set<String> = [
        "the", "and", "for", "are", "can", "may", "must", "not", "you", "your", "with", "that", "this", "from", "have",
        "has", "will", "any", "all", "but", "its", "they", "their", "them", "who", "which", "when", "than", "then", "also",
        "into", "only", "such", "each", "both", "should", "handbook", "student", "students", "school", "says", "rule", "rules",
    ]

    public static func ranges(in page: String, for contexts: [String]) -> [NSRange] {
        let words = split(page)
        guard !words.isEmpty else { return [] }
        var found: [NSRange] = []
        for context in contexts {
            let quoted = quotes(in: context).compactMap { exact($0, in: words) }
            let ranges = quoted.isEmpty ? [closest(to: context, in: words)].compactMap { $0 } : quoted
            for range in ranges where !found.contains(range) { found.append(range) }
        }
        return found.sorted { $0.location < $1.location }
    }

    /// Splits text into words, numbering the piece each belongs to. A piece is a sentence,
    /// heading or bullet. A sentence that wraps onto the next line stays in one piece.
    static func split(_ text: String) -> [Word] {
        let string = text as NSString
        let breaks = lineBreaks(in: string)   // where a new line also starts a new piece
        var nextBreak = 0
        var words: [Word] = []
        var unit = 0
        var end = 0
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byWords) { word, range, _, _ in
            guard let word else { return }
            var starts = false
            while nextBreak < breaks.count, breaks[nextBreak] <= range.location { starts = true; nextBreak += 1 }
            var ended = false   // sentence punctuation, then a space
            for scalar in string.substring(with: NSRange(location: end, length: range.location - end)).unicodeScalars {
                if "●•".unicodeScalars.contains(scalar) { starts = true }
                if ".!?;".unicodeScalars.contains(scalar) { ended = true }
                if ended, scalar.properties.isWhitespace { starts = true }
            }
            if starts, !words.isEmpty { unit += 1 }
            end = NSMaxRange(range)
            let key = word.lowercased().filter { $0.isLetter || $0.isNumber }
            if !key.isEmpty { words.append(Word(key: key, range: range, unit: unit)) }
        }
        return words
    }

    private static func lineBreaks(in string: NSString) -> [Int] {
        var lines: [(start: Int, text: String)] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byLines) { line, range, _, _ in
            let text = (line ?? "").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { lines.append((range.location, text)) }
        }
        let widest = lines.map(\.text.count).max() ?? 0
        func isHeading(_ line: String) -> Bool { line == line.uppercased() && line.contains(where: \.isLetter) }
        return lines.indices.dropFirst().filter { i in
            let before = lines[i - 1].text, line = lines[i].text
            let footer = i == lines.count - 1 && line.first!.isNumber && line.count < 60
            return before.count * 10 < widest * 7 || before.hasSuffix(":") || isHeading(before) || isHeading(line) || footer
        }.map { lines[$0].start }
    }

    static func quotes(in text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"["“]([^"“”]+)["”]"#)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    private static func exact(_ quote: String, in words: [Word]) -> NSRange? {
        let keys = split(quote).map(\.key)
        guard keys.count >= 3, keys.count <= words.count else { return nil }
        for start in 0...(words.count - keys.count) where zip(words[start...], keys).allSatisfy({ $0.key == $1 }) {
            return NSUnionRange(words[start].range, words[start + keys.count - 1].range)
        }
        return nil
    }

    /// Crude stem, so "sweatshirt" meets "sweatshirts" and "wearing" meets "wear".
    private static func stem(_ key: String) -> String? {
        guard !common.contains(key), key.count >= 3 || key.allSatisfy(\.isNumber) else { return nil }
        var key = key
        if key.hasSuffix("ies"), key.count > 5 { return key.dropLast(3) + "y" }
        for ending in ["ing", "ed", "es", "s"] where key.hasSuffix(ending) && key.count - ending.count >= (ending == "s" ? 3 : 4) {
            key.removeLast(ending.count)
            break
        }
        return key
    }

    private static func closest(to context: String, in words: [Word]) -> NSRange? {
        let wanted = Set(split(context).compactMap { stem($0.key) })
        guard wanted.count >= 2 else { return nil }
        // A word that appears all over the page says little about where to look.
        var counts: [String: Int] = [:]
        let stems = words.map { stem($0.key) }
        for case let s? in stems { counts[s, default: 0] += 1 }
        func weight(_ s: String) -> Double { 1 / Double(counts[s] ?? 1).squareRoot() }
        let possible = wanted.filter { counts[$0] != nil }.map(weight).reduce(0, +)

        let units = Dictionary(grouping: words.indices, by: { words[$0].unit })
        let order = units.keys.sorted()
        var best: (score: Double, range: NSRange)?
        for start in order.indices {
            for length in 1...6 where start + length <= order.count {
                let indices = order[start..<(start + length)].flatMap { units[$0]! }
                let matched = Set(indices.compactMap { stems[$0] }).intersection(wanted)
                let total = matched.map(weight).reduce(0, +)
                guard matched.count >= 2, total >= 0.3 * possible,
                      Double(matched.count) >= 0.2 * Double(wanted.count) else { continue }
                // Longer passages have to earn their extra words.
                let score = total / Double(indices.count + 8)
                if score > (best?.score ?? 0) {
                    best = (score, NSUnionRange(words[indices.first!].range, words[indices.last!].range))
                }
            }
        }
        return best?.range
    }
}
