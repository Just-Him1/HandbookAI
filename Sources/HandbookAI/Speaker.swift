import AVFoundation
import HandbookCore

/// Reads answers aloud.
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    /// The message being read, if any.
    @Published private(set) var speaking: UUID?
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ answer: String, id: UUID, voice: String) {
        stop()
        let text = SpokenText.from(answer)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voice)
        if ProcessInfo.processInfo.environment["HANDBOOKAI_SILENT"] != nil { utterance.volume = 0 }
        current = utterance
        speaking = id
        synthesizer.speak(utterance)
    }

    func stop() {
        current = nil
        speaking = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finished = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let current = self.current, ObjectIdentifier(current) == finished { self.current = nil; self.speaking = nil }
        }
    }
}
