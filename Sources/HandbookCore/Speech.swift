import Foundation

public enum SpokenText {
    /// An answer as it should be read aloud: no page markers, bullets or formatting.
    public static func from(_ answer: String) -> String {
        var text = answer
        for range in Citations.ranges(in: text).reversed() { text.removeSubrange(range) }
        let lines = text.components(separatedBy: "\n").map { raw -> String in
            var line = raw.replacingOccurrences(of: #"^\s*(?:[-*•>]\s+)+"#, with: "", options: .regularExpression)
            for mark in ["**", "__", "`"] { line = line.replacingOccurrences(of: mark, with: "") }
            line = line.replacingOccurrences(of: #"\s+([.,;:!?])"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            // A pause at the end of every line, even a heading or bullet without a full stop.
            if let last = line.last, last.isLetter || last.isNumber { line += "." }
            return line
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// Builds one transcript from partial results. After a pause, the recognizer can start
/// over with only the newest words, so what came before has to be kept.
public struct TranscriptJoiner {
    private var kept = ""
    private var current = ""
    public init() {}

    public var text: String { [kept, current].filter { !$0.isEmpty }.joined(separator: " ") }

    public mutating func add(_ partial: String) {
        let partial = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !partial.isEmpty else { return }
        func first(_ s: String) -> String { s.split(separator: " ").first.map { $0.lowercased() } ?? "" }
        if partial.count * 10 < current.count * 6, first(partial) != first(current) { kept = text }
        current = partial
    }
}
