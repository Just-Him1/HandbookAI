import HandbookCore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var picking = false
    @State private var dropTargeted = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.backdrop)
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 10).stroke(Color.gold, lineWidth: 2).padding(6).allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
                if pdfs.isEmpty { model.problem = "Only PDF files can be imported." }
                model.importPDFs(pdfs)
                return !pdfs.isEmpty
            } isTargeted: { dropTargeted = $0 }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { model.importPDFs(urls) }
            }
            .alert("Something went wrong", isPresented: Binding(get: { model.problem != nil },
                                                                set: { if !$0 { model.problem = nil } })) {
                Button("OK") {}
            } message: { Text(model.problem ?? "") }
            .navigationTitle("")
            .toolbarBackground(Color.backdrop, for: .windowToolbar)
            .toolbarBackground(.visible, for: .windowToolbar)
    }

    @ViewBuilder private var content: some View {
        switch model.connection {
        case nil: ProgressView("Checking Claude Code…")
        case .notInstalled: SetupView(install: nil)
        case .notSignedIn(let install): SetupView(install: install)
        case .ready:
            if model.documents.isEmpty { importPrompt } else { library }
        }
    }

    private var library: some View {
        NavigationSplitView {
            LibrarySidebar(picking: $picking)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            HSplitView {
                // Wrapped, so switching chats doesn't replace the pane and reset the divider.
                ZStack { ChatView(chat: model.chat).id(model.chat.id) }
                    .frame(minWidth: 340, idealWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                if model.showsPDF {
                    PDFPane().frame(minWidth: 320, idealWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color.backdrop)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { model.newChat() } label: { Label("New Chat", systemImage: "square.and.pencil") }
                        .help("New chat")
                    Button { model.showsPDF.toggle() } label: { Label("PDF", systemImage: "sidebar.right") }
                        .help(model.showsPDF ? "Hide the PDF" : "Show the PDF")
                }
            }
        }
    }

    private var importPrompt: some View {
        VStack(spacing: 14) {
            Image(systemName: "book").font(.system(size: 42, weight: .light)).foregroundStyle(Color.gold)
            Text("Add a handbook").font(.title2.weight(.semibold))
            Text("Drop a PDF here, or choose one.").foregroundStyle(.secondary)
            if model.isImporting {
                ProgressView().controlSize(.small)
            } else {
                Button("Choose PDF…") { picking = true }.controlSize(.large)
            }
        }
    }
}

/// Shown when Claude Code is missing or signed out.
struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    let install: ClaudeInstall?

    private var command: String? { install.map { "'\($0.path)' auth login" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(install == nil ? "Claude Code isn't installed" : "Claude Code is signed out").font(.title2.weight(.semibold))
            if let command {
                Text("HandbookAI uses your Claude subscription through Claude Code. To sign in, open Terminal, paste this command, and follow the steps in your browser:")
                Text(command).font(.callout.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text("HandbookAI needs Claude Code, version 2.1.248 or later. Open the Claude desktop app and start a Code session once, or follow the install guide. Then come back here.")
            }
            HStack {
                if let command {
                    Button("Copy Command") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                    }
                } else {
                    Link("Install Guide", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
                        .foregroundStyle(Color.gold)
                }
                Button { model.checkConnection() } label: { Text("Check Again").foregroundStyle(.black) }
                    .buttonStyle(.borderedProminent).tint(.gold)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isCheckingConnection)
                if model.isCheckingConnection { ProgressView().controlSize(.small) }
            }
        }
        .frame(maxWidth: 460)
        .padding(30)
    }
}
