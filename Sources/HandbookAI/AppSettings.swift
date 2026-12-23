import AVFoundation
import Carbon.HIToolbox
import Foundation
import HandbookCore

enum SpeakAnswers: String, CaseIterable, Identifiable {
    case never, voice, always
    var id: Self { self }
    var label: String {
        switch self {
        case .never: return "Never"
        case .voice: return "When I ask by voice"
        case .always: return "Always"
        }
    }
}

enum ClaudeModel: String, CaseIterable, Identifiable {
    case sonnet, haiku, opus
    var id: Self { self }
    var label: String {
        switch self {
        case .sonnet: return "Sonnet (recommended)"
        case .haiku: return "Haiku (lightest on your plan)"
        case .opus: return "Opus (uses your plan fastest)"
        }
    }
}

enum Shortcut: String, CaseIterable, Identifiable {
    case optionSpace, controlOptionSpace, shiftOptionSpace, commandShiftSpace, off
    var id: Self { self }
    var label: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        case .shiftOptionSpace: return "⇧⌥ Space"
        case .commandShiftSpace: return "⇧⌘ Space"
        case .off: return "Off"
        }
    }
    var modifiers: Int? {
        switch self {
        case .optionSpace: return optionKey
        case .controlOptionSpace: return controlKey | optionKey
        case .shiftOptionSpace: return shiftKey | optionKey
        case .commandShiftSpace: return cmdKey | shiftKey
        case .off: return nil
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    // The suite is nil when the app itself has that id; then the standard settings are already separate.
    private let defaults = DocumentStore.testHome.flatMap { _ in UserDefaults(suiteName: "local.cj.handbookai.testing") } ?? .standard

    @Published var model: ClaudeModel { didSet { defaults.set(model.rawValue, forKey: "model") } }
    @Published var speak: SpeakAnswers { didSet { defaults.set(speak.rawValue, forKey: "speakAnswers") } }
    @Published var voiceID: String { didSet { defaults.set(voiceID, forKey: "voice") } }
    @Published var shortcut: Shortcut { didSet { defaults.set(shortcut.rawValue, forKey: "shortcut") } }

    let voices: [AVSpeechSynthesisVoice]

    init() {
        // Novelty voices (Bells, Zarvox…) and the older robotic set only get in the way.
        voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !$0.identifier.contains(".speech.synthesis.") && !$0.identifier.contains(".eloquence.") }
            .sorted { ($0.name, -$0.quality.rawValue) < ($1.name, -$1.quality.rawValue) }
        model = defaults.string(forKey: "model").flatMap(ClaudeModel.init) ?? .sonnet
        speak = defaults.string(forKey: "speakAnswers").flatMap(SpeakAnswers.init) ?? .voice
        shortcut = defaults.string(forKey: "shortcut").flatMap(Shortcut.init) ?? .optionSpace
        let saved = defaults.string(forKey: "voice")
        let usual = voices.first { $0.name.hasPrefix("Daniel") && $0.language == "en-GB" } ?? voices.first
        voiceID = voices.first { $0.identifier == saved }?.identifier ?? usual?.identifier ?? ""
    }

    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        let region = Locale.current.localizedString(forRegionCode: String(voice.language.suffix(2))) ?? voice.language
        let better = voice.quality.rawValue > 1 && !voice.name.contains("(") ? ", enhanced" : ""
        return "\(voice.name) (\(region)\(better))"
    }
}
