import HandbookCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var speaker: Speaker
    private let sample = UUID()
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginProblem: String?

    var body: some View {
        Form {
            Section("Claude") {
                LabeledContent("Claude Code") {
                    HStack(spacing: 10) {
                        if model.isCheckingConnection { ProgressView().controlSize(.small) }
                        Label(connection.text, systemImage: connection.symbol)
                            .foregroundStyle(connection.ready ? Color.gold : .primary)
                        Button("Check Again") { model.checkConnection() }.disabled(model.isCheckingConnection)
                    }
                }
                if !connection.ready, model.connection != nil {
                    Text("The main window shows how to fix this.").font(.callout).foregroundStyle(.secondary)
                }
                Picker("Model", selection: $settings.model) {
                    ForEach(ClaudeModel.allCases) { Text($0.label).tag($0) }
                }
            }
            Section("Voice") {
                Picker("Read answers aloud", selection: $settings.speak) {
                    ForEach(SpeakAnswers.allCases) { Text($0.label).tag($0) }
                }
                Picker("Voice", selection: $settings.voiceID) {
                    ForEach(settings.voices, id: \.identifier) { Text(AppSettings.label($0)).tag($0.identifier) }
                }
                LabeledContent("Better voices can be added in System Settings, Accessibility, Spoken Content.") {
                    Button(speaker.speaking == sample ? "Stop" : "Play Sample") {
                        if speaker.speaking == sample { speaker.stop() } else {
                            speaker.speak("Students may wear hats outdoors, but not in class.", id: sample, voice: settings.voiceID)
                        }
                    }
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            Section("Shortcut") {
                Picker("Ask from anywhere", selection: $settings.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.label).tag($0) }
                }
                Text(model.shortcutTaken ? "Another app is using that shortcut. Pick a different one."
                     : "Tap it to type a question. Hold it to talk, then let go to send. If another app opens too, pick a different one.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: setLogin))
                if loginStatus == .requiresApproval {
                    LabeledContent("macOS needs your approval first.") {
                        Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
                Text(loginProblem ?? "It starts quietly in the menu bar, without opening a window.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: settings.shortcut) { model.updateShortcut() }
        .onDisappear { if speaker.speaking == sample { speaker.stop() } }
    }

    private var connection: (text: String, symbol: String, ready: Bool) {
        switch model.connection {
        case nil: return ("Checking…", "ellipsis.circle", false)
        case .ready(let install): return ("Connected, version \(install.version)", "checkmark.circle.fill", true)
        case .notSignedIn: return ("Signed out", "exclamationmark.triangle.fill", false)
        case .notInstalled: return ("Not installed", "exclamationmark.triangle.fill", false)
        }
    }

    private func setLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = "That couldn't be changed. \(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }
}
