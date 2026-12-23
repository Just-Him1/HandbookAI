// Checks for the parts that aren't UI.
//   handbook-check                         quick offline checks
//   handbook-check --highlights answer.txt a.pdf [b.pdf …]   shows what a saved answer would highlight
//   handbook-check a.pdf [b.pdf …] "question" …   imports into a temporary folder and asks Claude, in one conversation
import Foundation
import PDFKit
@testable import HandbookCore

var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failures += 1 } }
func error(from lines: [String]) -> ClaudeError? {
    var parser = StreamParser()
    do { for line in lines { _ = try parser.parse(Data(line.utf8)) } } catch { return error as? ClaudeError }
    return nil
}

let arguments = Array(CommandLine.arguments.dropFirst())
let temp = FileManager.default.temporaryDirectory.appending(path: "handbook-check-\(UUID().uuidString)")
let store = DocumentStore(root: temp)
defer { try? FileManager.default.removeItem(at: temp) }

func showHighlights(_ answer: String, _ docs: [HandbookDocument]) {
    let pdfs = docs.map { PDFDocument(url: store.pdfURL($0)) } // kept open while their pages are read
    defer { withExtendedLifetime(pdfs) {} }
    for marker in Citations.markers(in: answer, pageCounts: docs.map(\.pageCount)) {
        for number in marker.pages {
            let text = pdfs[marker.document]?.page(at: number - 1)?.string ?? ""
            let found = PassageFinder.ranges(in: text, for: [marker.context]).map { (text as NSString).substring(with: $0).split(whereSeparator: \.isNewline).joined(separator: " / ") }
            print("   > \(marker.document):\(number) \(marker.context.prefix(90))\n       = \(found.isEmpty ? "(page only)" : found.joined(separator: " || "))")
        }
    }
}

if arguments.first == "--units" { // debugging: how one page is split up
    let pdf = PDFDocument(url: URL(fileURLWithPath: arguments[1]))
    let text = pdf?.page(at: Int(arguments[2])! - 1)?.string ?? ""
    withExtendedLifetime(pdf) {}
    for (unit, words) in Dictionary(grouping: PassageFinder.split(text), by: \.unit).sorted(by: { $0.key < $1.key }) {
        let range = NSUnionRange(words.first!.range, words.last!.range)
        print(unit, (text as NSString).substring(with: range).debugDescription)
    }
} else if arguments.first == "--highlights" {
    let docs = try arguments.dropFirst(2).map { try store.importPDF(from: URL(fileURLWithPath: $0)) }
    showHighlights(try String(contentsOfFile: arguments[1], encoding: .utf8), docs)
} else if arguments.isEmpty {
    func pages(_ text: String) -> [Int] { Citations.citedPages(in: text, pageCounts: [20]).map(\.page) }
    check("cites in order, once each", pages("A [p. 14]. B [p. 3] [p. 14].") == [14, 3])
    check("accepts ranges and lists", pages("[pp. 4-6] [p. 8, p. 9]") == [4, 5, 6, 8, 9])
    check("drops pages that don't exist", pages("[p. 0] [p. 99] [pp. 1-9999999]").isEmpty)
    check("ignores other brackets", pages("[14] [page] p. 5").isEmpty)
    check("tells documents apart", Citations.citedPages(in: "X [A p. 2]. Y [B p. 2] [C p. 1] [p. 3]", pageCounts: [20, 20]).map(\.id) == ["0-2", "1-2"])
    check("neighbouring markers share a statement", Citations.markers(in: "Intro.\n- No hats [p. 1] [p. 2], no slides [p. 3]", pageCounts: [20]).map(\.context) == ["- No hats", "- No hats", ", no slides"])
    let sample = "SHOES\nStudents must wear closed\ntoes at all times.\nSCARVES\nScarves may be worn in the garden.\nLunch is at noon."
    func passages(_ context: String) -> [String] { PassageFinder.ranges(in: sample, for: [context]).map { (sample as NSString).substring(with: $0) } }
    check("finds a quote across lines", passages("It says \u{201C}must wear closed toes\u{201D}") == ["must wear closed\ntoes"])
    check("finds a paraphrase", passages("- **Scarves:** fine to wear in the garden") == ["Scarves may be worn in the garden"])
    let wrapped = "EXAM RULES\nStudents must always bring sharpened pencils and lined\npaper to every exam in May. Pens are banned\n27 | Page"
    func units(_ text: String) -> [String] {
        Dictionary(grouping: PassageFinder.split(text), by: \.unit).sorted { $0.key < $1.key }.map { $0.value.map(\.key).joined(separator: " ") }
    }
    check("joins wrapped lines, separates headings and footers", units(wrapped) == ["exam rules", "students must always bring sharpened pencils and lined paper to every exam in may", "pens are banned", "27 page"])
    check("highlights nothing when unsure", passages("Tuition is due in January").isEmpty)
    let books = [["Contents", "Swimmers must bring a clean towel to every practice"],
                 ["Contents", "Keep phones away", "Lunch. On most days, snacks may not be\nstored in lockers; this includes the student\u{2019}s backpack."]]
    let fixer = CitationFixer(pages: books)
    let food = "It says \"snacks may not be stored in lockers; this includes the student's backpack.\" Ask a dean."
    check("corrects the book and page of a quote", fixer.fix(food + " [A p. 1]") == food + " [B p. 3]")
    check("corrects a page that doesn't exist", fixer.fix(food + " [A p. 3] More [B p. 2].") == food + " [B p. 3] More [B p. 2].")
    check("leaves right citations alone", fixer.fix(food + " [B p. 3]") == food + " [B p. 3]")
    check("leaves paraphrases and unknown quotes alone", fixer.fix("No phones [B p. 2]. \"Some words found in neither book\" [A p. 1]") == "No phones [B p. 2]. \"Some words found in neither book\" [A p. 1]")
    check("adds a missing page, keeps the rest", fixer.fix(food + " [B p. 1] [B p. 2]") == food + " [B p. 1] [B p. 2] [B p. 3]")
    check("handles gaps in a quote", CitationFixer(pages: [books[1]]).fix("\"snacks may not be stored in lockers \u{2026} backpack\" [p. 1]") == "\"snacks may not be stored in lockers \u{2026} backpack\" [p. 3]")
    func leadIn(_ first: String, _ second: String) -> [AnswerEvent] {
        var parser = StreamParser()
        func text(_ s: String) -> String { #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(s)"}}}"# }
        let tool = #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use","name":"Grep"}}}"#
        return [tool, text(first), tool, text(second), #"{"type":"result","subtype":"success","result":"x"}"#].flatMap { (try? parser.parse(Data($0.utf8))) ?? [] }
    }
    check("drops a lead-in", leadIn("Checking gum.", "Neither handbook mentions gum.").contains(.dropLeadIn("Checking gum.")))
    check("keeps a real first answer", !leadIn("No gum [p. 3].", "I checked the other pages too, and it holds.").contains { if case .dropLeadIn = $0 { return true }; return false }
          && !leadIn("The handbook doesn't cover gum at all.", "Confirmed.").contains { if case .dropLeadIn = $0 { return true }; return false })
    check("reads an answer aloud cleanly", SpokenText.from("**Shoes:** closed toes [p. 28] [p. 29].\n\n- **Hats** outdoors [A p. 2]\n- No slides [p. 3], ever") == "Shoes: closed toes.\nHats outdoors.\nNo slides, ever.")
    var joiner = TranscriptJoiner()
    for partial in ["what", "what is the dress code", "What is the dress code for", "middle", "middle school", ""] { joiner.add(partial) }
    check("keeps words from before a pause", joiner.text == "What is the dress code for middle school")
    var revised = TranscriptJoiner()
    for partial in ["can I wear a", "Can I wear her", "Can I wear a hat"] { revised.add(partial) }
    check("lets the recognizer correct itself", revised.text == "Can I wear a hat")

    let fakeTranscripts = temp.appending(path: "projects"), session = UUID().uuidString.lowercased()
    let chats = ChatStore(root: temp, transcripts: fakeTranscripts)
    try FileManager.default.createDirectory(at: fakeTranscripts.appending(path: "one"), withIntermediateDirectories: true)
    let mine = fakeTranscripts.appending(path: "one/\(session).jsonl"), other = fakeTranscripts.appending(path: "one/\(UUID().uuidString).jsonl")
    for url in [mine, other] { try Data("x".utf8).write(to: url) }
    func chat(_ question: String, _ answer: String, _ time: Double, _ session: String?) -> SavedChat {
        SavedChat(id: UUID(), created: Date(timeIntervalSince1970: time), updated: Date(timeIntervalSince1970: time), session: session,
                  documents: [], turns: [.init(isUser: true, text: question), .init(isUser: false, text: answer)])
    }
    let older = chat("Can I wear a hat?", "Only outdoors.", 1, session), newer = chat("Phones?", "Not in class.", 2, "../../etc")
    for c in [older, newer] { try chats.save(c) }
    check("saves chats, newest first", chats.all() == [newer, older])
    check("searches questions and answers", chats.all().filter { $0.matches("HAT outdoors") } == [older] && !newer.matches("phones outdoors"))
    try chats.delete(older)
    check("deletes a chat and only its own Claude record", chats.all() == [newer] && !FileManager.default.fileExists(atPath: mine.path) && FileManager.default.fileExists(atPath: other.path))
    try chats.delete(newer)
    check("a strange session id deletes nothing else", chats.all().isEmpty && FileManager.default.fileExists(atPath: other.path))
    check("recap carries the conversation", SavedChat.recap(older.turns, question: "And inside?").contains("Only outdoors.") && SavedChat.recap([], question: "Hi") == "Hi")
    func retry(_ attempt: Int, _ status: String) -> ClaudeError? {
        var parser = StreamParser()
        do { _ = try parser.parse(Data("{\"type\":\"system\",\"subtype\":\"api_retry\",\"attempt\":\(attempt),\"error_status\":\(status)}".utf8)); return nil }
        catch { return error as? ClaudeError }
    }
    check("offline: retries briefly, then says so", retry(4, "null") == nil && retry(5, "null") == .offline)
    check("busy servers get longer", retry(5, "529") == nil && retry(6, "529") == .busy && retry(9, "429") == nil)
    var wrongModel = StreamParser()
    _ = try wrongModel.parse(Data(#"{"type":"assistant","error":"model_not_found"}"#.utf8))
    check("model not on the plan", wrongModel.classify("There's an issue with the selected model") == .modelUnavailable)
    check("signed out", error(from: [#"{"type":"assistant","error":"authentication_failed"}"#, #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}"#]) == .notSignedIn)
    check("usage limit with reset time", error(from: [#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1797666600}}"#, #"{"type":"result","subtype":"success","is_error":true,"result":"You've hit your session limit"}"#]) == .usageLimit(resets: Date(timeIntervalSince1970: 1797666600)))
    check("lost conversation", error(from: [#"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["No conversation found with session ID: x"]}"#]) == .sessionLost)
    check("offline", error(from: [#"{"type":"result","subtype":"success","is_error":true,"result":"API Error: Unable to connect to API (ENOTFOUND)"}"#]) == .offline)
    var parser = StreamParser()
    var joined = ""
    for line in [
        #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First."}}}"#,
        #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use","name":"Grep"}}}"#,
        #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Second."}}}"#,
    ] { for case .text(let text) in try parser.parse(Data(line.utf8)) { joined += text } }
    check("keeps text written before another lookup", joined == "First.\n\nSecond.")
    let junk = temp.appending(path: "junk.pdf")
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    try Data("not a pdf".utf8).write(to: junk)
    var refused = false
    do { _ = try store.importPDF(from: junk) } catch ImportError.unreadable { refused = true }
    check("refuses a broken PDF and leaves nothing behind", refused && store.all().isEmpty)
    check("Claude Code found and signed in", { if case .ready(let i) = ClaudeInstall.check() { print("      \(i.version) \(i.path)"); return true }; return false }())
} else {
    let files = arguments.prefix { $0.lowercased().hasSuffix(".pdf") }.map { URL(fileURLWithPath: $0) }
    let docs = try files.map { try store.importPDF(from: $0) }
    let again = try store.importPDF(from: files[0])
    check("imported \(docs.map(\.pageCount)) pages; importing again reuses it", again.id == docs[0].id && store.all().count == docs.count)
    guard case .ready(let install) = ClaudeInstall.check() else { print("FAIL  Claude Code isn't ready"); exit(1) }
    var session: String?
    for question in arguments.dropFirst(files.count) {
        print("\nQ: \(question)")
        let start = Date()
        var first: TimeInterval?, pieces = 0, answer = ""
        for try await event in ClaudeClient(install: install, model: ProcessInfo.processInfo.environment["HANDBOOK_MODEL"] ?? "sonnet").ask(question, about: docs, in: store, session: session) {
            switch event {
            case .session(let id): session = id
            case .status(let status): print("   … \(status)")
            case .text(let text): answer += text; pieces += 1; first = first ?? Date().timeIntervalSince(start)
            case .dropLeadIn(let opening): answer = String(answer.dropFirst(opening.count)).trimmingCharacters(in: .whitespacesAndNewlines); print("   (dropped lead-in: \(opening))")
            case .finished(let text): if answer.isEmpty { answer = text }
            }
        }
        print(answer)
        let cited = Citations.citedPages(in: answer, pageCounts: docs.map(\.pageCount))
        let fixed = CitationFixer(docs, in: store).fix(answer)
        if fixed != answer { print("   (citations corrected)\n\(fixed)") }
        answer = fixed
        showHighlights(answer, docs)
        print(String(format: "   pages %@ · first words %.1fs · done %.1fs · %d pieces", "\(cited.map { "\($0.document):\($0.page)" })", first ?? -1, Date().timeIntervalSince(start), pieces))
        check("answered", !answer.isEmpty)
    }
}
try? FileManager.default.removeItem(at: temp)
exit(failures == 0 ? 0 : 1)
