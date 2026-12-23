import AppKit
import HandbookCore
import SwiftUI

@main
struct HandbookAIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("HandbookAI", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(model.voice)
                .environmentObject(model.speaker)
                .frame(minWidth: 900, minHeight: 500)
                .preferredColorScheme(.dark)
                .tint(.gold)
        }
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Chat") { model.newChat() }.keyboardShortcut("n")
                Button("Ask in Floating Panel") { model.panel.show() }.keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarMenu(settings: model.settings).environmentObject(model)
        } label: {
            MenuBarIcon(model: model)
        }

        Settings {
            SettingsView(settings: model.settings, speaker: model.speaker)
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(.gold)
        }
    }
}

/// Always on screen, so it's also what lets the rest of the app open the main window.
private struct MenuBarIcon: View {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel

    var body: some View {
        Image(systemName: "book")
            .accessibilityLabel("HandbookAI")
            .onAppear { model.openMainWindow = { openWindow(id: "main") } }
    }
}

private struct MenuBarMenu: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @ObservedObject var settings: AppSettings

    var body: some View {
        Button(settings.shortcut == .off ? "Ask" : "Ask  (\(settings.shortcut.label))") { model.panel.show() }
        Button("Open Main Window") { model.showMainWindow() }
        Divider()
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        Button("Quit HandbookAI") { NSApp.terminate(nil) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN) // Claude exiting early must not take the app with it
        AppModel.shared.startShortcut()
        if Self.openedAtLogin {
            // Stay in the menu bar. The window is a click or a shortcut away.
            DispatchQueue.main.async {
                for window in NSApp.windows where window.identifier?.rawValue.hasPrefix("main") == true { window.close() }
            }
        }
    }

    private static var openedAtLogin: Bool {
        if DocumentStore.testHome != nil, ProcessInfo.processInfo.environment["HANDBOOKAI_AT_LOGIN"] != nil { return true }
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidBecomeActive(_ notification: Notification) { AppModel.shared.checkConnectionIfNeeded() }

    func applicationWillTerminate(_ notification: Notification) { RunningClaude.stopAll() }

    /// Closing the window leaves the menu bar icon and shortcut working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        AppModel.shared.showMainWindow()
        return false
    }
}

extension Color {
    static let gold = Color(red: 0.85, green: 0.69, blue: 0.36)
    static let backdrop = Color(red: 0.075, green: 0.073, blue: 0.07)
    static let panel = Color(red: 0.125, green: 0.12, blue: 0.115)
}
