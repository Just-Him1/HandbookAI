import HandbookCore
import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var chat: Chat

    var body: some View {
        VStack(spacing: 0) {
            if chat.messages.isEmpty { emptyState } else { Transcript(chat: chat, padding: 24) }
            Composer(chat: chat, prompt: "Ask a question", inPanel: false)
                .padding(12)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: 712)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("Ask the handbook").font(.title2.weight(.semibold))
            if model.selected.isEmpty {
                Text("Tick a handbook in the sidebar first.").foregroundStyle(.secondary)
            } else {
                ForEach(model.selected) { doc in
                    Text(doc.name).foregroundStyle(.secondary)
                    if !doc.pagesWithoutText.isEmpty {
                        Text("\(doc.pagesWithoutText.count) of its pages have no readable text, so answers can't draw on them.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Button("What's the dress code?") { model.send("What's the dress code?", in: chat) }
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Transcript: View {
    @ObservedObject var chat: Chat
    let padding: CGFloat
    @State private var following = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(chat.messages) { MessageView(chat: chat, message: $0) }
                }
                .padding(padding)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .id("transcript")
            }
            .onAppear { proxy.scrollTo("transcript", anchor: .bottom) }
            // A new question always scrolls into view.
            .onChange(of: chat.messages.count) {
                following = true
                proxy.scrollTo("transcript", anchor: .bottom)
            }
            // Keep up with the answer, unless the user has scrolled up to read.
            .onChange(of: chat.messages.last) {
                if following { proxy.scrollTo("transcript", anchor: .bottom) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSScrollView.willStartLiveScrollNotification)) { _ in
                following = false
            }
            .onReceive(NotificationCenter.default.publisher(for: NSScrollView.didEndLiveScrollNotification)) { note in
                guard let view = note.object as? NSScrollView, let content = view.documentView else { return }
                following = view.documentVisibleRect.maxY >= content.frame.height - 40
            }
        }
    }
}

/// The question box, with the mic, used by both the main window and the floating panel.
struct Composer: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var voice: VoiceInput
    @ObservedObject var chat: Chat
    let prompt: String
    let inPanel: Bool
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var listening: Bool { voice.isListening(for: chat.id) }
    private var canAsk: Bool { !model.documents(for: chat).isEmpty }
    private var canSend: Bool { canAsk && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 10) {
                if listening {
                    Text(voice.transcript.isEmpty ? "Listening…" : voice.transcript)
                        .foregroundStyle(voice.transcript.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField(prompt, text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...6)
                        .focused($focused)
                        .onSubmit(send)
                }
                if chat.answering == nil { mic }
                if chat.answering != nil {
                    button("stop.circle.fill", "Stop", .gold) { chat.stop() }
                } else if !listening {
                    button("arrow.up.circle.fill", "Send", canSend ? .gold : .secondary, action: send).disabled(!canSend)
                }
            }
            .font(inPanel ? .title3 : .body)
            if let problem = voice.problem, !voice.isActive {
                Text(problem).font(.callout).foregroundStyle(.secondary)
            } else if !canAsk, !chat.messages.isEmpty {
                Text("This chat's handbook is no longer in your library. Start a new chat to ask more.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear { focused = true }
        .onChange(of: listening) { if !listening { focused = true } }
        .onChange(of: draft) { voice.problem = nil }
        .onReceive(NotificationCenter.default.publisher(for: .askPanelOpened)) { _ in if inPanel { focused = true } }
    }

    private var mic: some View {
        button(listening ? "mic.circle.fill" : "mic.circle", listening ? "Send what I said" : "Ask by voice",
               listening ? .gold : .secondary) {
            if listening { voice.finish() } else { model.listen(for: chat, stopsItself: true) }
        }
        .disabled(!canAsk)
    }

    private func button(_ symbol: String, _ label: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title2) }
            .buttonStyle(.plain).foregroundStyle(color).help(label).accessibilityLabel(label)
    }

    private func send() {
        guard canSend, chat.answering == nil else { return }
        model.send(draft, in: chat)
        draft = ""
        focused = true
    }
}

struct MessageView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var speaker: Speaker
    let chat: Chat
    let message: Message

    var body: some View {
        if message.role == .user {
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 60)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !message.text.isEmpty {
                    Text(AnswerText.format(message.text, pageCounts: message.pageCounts))
                        .lineSpacing(4).textSelection(.enabled)
                        .environment(\.openURL, OpenURLAction(handler: open))
                }
                if let status = message.status {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(status).foregroundStyle(.secondary)
                    }
                }
                if !message.cited.isEmpty { PageChips(chat: chat, message: message) }
                if let error = message.error {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(error).foregroundStyle(.secondary).textSelection(.enabled)
                        if chat.canRetry, message.id == chat.messages.last?.id {
                            Button("Try Again") { model.retry(in: chat) }
                                .buttonStyle(.plain).foregroundStyle(Color.gold)
                        }
                    }
                    .font(.callout)
                }
                if !message.isStreaming, !message.text.isEmpty {
                    let reading = speaker.speaking == message.id
                    Button {
                        if reading { speaker.stop() } else { speaker.speak(message.text, id: message.id, voice: model.settings.voiceID) }
                    } label: {
                        Label(reading ? "Stop reading" : "Read aloud", systemImage: reading ? "stop.fill" : "speaker.wave.2")
                            .font(.caption)
                    }
                    .buttonStyle(.plain).foregroundStyle(reading ? Color.gold : .secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A page marker inside the answer was clicked.
    private func open(_ url: URL) -> OpenURLAction.Result {
        let markers = Citations.markers(in: message.text, pageCounts: message.pageCounts)
        if let index = AnswerText.markerIndex(url), markers.indices.contains(index) {
            let marker = markers[index]
            model.show(page: marker.pages[0], of: message.documents[marker.document], contexts: [marker.context], from: chat)
        }
        return .handled   // answers never open web links
    }
}

struct PageChips: View {
    @EnvironmentObject private var model: AppModel
    let chat: Chat
    let message: Message

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(message.documents.indices, id: \.self) { index in
                let cited = message.cited.filter { $0.document == index }
                if !cited.isEmpty {
                    if message.documents.count > 1 {
                        Text("\(Citations.letter(index))  \(message.documents[index].name)")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52, maximum: 60), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(cited) { chip($0, in: message.documents[index]) }
                    }
                }
            }
        }
    }

    private func chip(_ cited: CitedPage, in doc: HandbookDocument) -> some View {
        Button { model.show(page: cited.page, of: doc, contexts: cited.contexts, from: chat) } label: {
            Text("p. \(cited.page)")
                .font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
                .foregroundStyle(Color.gold)
                .frame(maxWidth: .infinity).padding(.vertical, 4)
                .background(Color.gold.opacity(0.13), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Show page \(cited.page) of \(doc.name)")
        .accessibilityLabel("Show page \(cited.page)")
    }
}

enum AnswerText {
    static func markerIndex(_ url: URL) -> Int? {
        url.scheme == "handbook-marker" ? Int(url.absoluteString.dropFirst("handbook-marker:".count)) : nil
    }

    /// Bold, bullets, and clickable gold page markers.
    static func format(_ text: String, pageCounts: [Int]) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var output = AttributedString()
        for (index, rawLine) in text.components(separatedBy: "\n").enumerated() {
            var line = rawLine
            if let bullet = line.range(of: #"^\s*[-*]\s+"#, options: .regularExpression) { line.replaceSubrange(bullet, with: "•  ") }
            if let quote = line.range(of: #"^\s*>\s?"#, options: .regularExpression) { line.removeSubrange(quote) }
            if index > 0 { output += AttributedString("\n") }
            output += (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
        }
        // Formatting never adds or removes markers, so they count the same here as in the original text.
        let plain = String(output.characters)
        for (number, marker) in Citations.markers(in: plain, pageCounts: pageCounts).enumerated() {
            let start = plain.distance(from: plain.startIndex, to: marker.range.lowerBound)
            let length = plain.distance(from: marker.range.lowerBound, to: marker.range.upperBound)
            let from = output.index(output.startIndex, offsetByCharacters: start)
            let to = output.index(from, offsetByCharacters: length)
            // Non-breaking spaces keep a marker on one line. Same length, so later offsets still hold.
            let unbroken = plain[marker.range].replacingOccurrences(of: " ", with: "\u{00A0}")
            output.characters.replaceSubrange(from..<to, with: unbroken)
            let start2 = output.index(output.startIndex, offsetByCharacters: start)
            let whole = start2..<output.index(start2, offsetByCharacters: length)
            output[whole].link = URL(string: "handbook-marker:\(number)")
            output[whole].foregroundColor = .gold.opacity(0.8)
            output[whole].font = .caption
        }
        return output
    }
}
