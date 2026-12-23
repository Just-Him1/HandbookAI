import HandbookCore
import SwiftUI

struct LibrarySidebar: View {
    @EnvironmentObject private var model: AppModel
    @Binding var picking: Bool
    @State private var removing: HandbookDocument?
    @State private var deleting: SavedChat?
    @State private var search = ""

    private var chats: [SavedChat] { search.isEmpty ? model.history : model.history.filter { $0.matches(search) } }

    var body: some View {
        List {
            Section("Ask about") {
                ForEach(model.documents) { doc in row(doc) }
            }
            Section("History") {
                ForEach(chats) { ChatRow(saved: $0, isOpen: $0.id == model.chat.id, deleting: $deleting) }
                if chats.isEmpty {
                    Text(search.isEmpty ? "Your chats will be saved here." : "No chats match.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Color.panel)
        .safeAreaInset(edge: .top) { searchField }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { picking = true } label: { Label("Import PDF…", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .disabled(model.isImporting)
                if model.isImporting { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding(12)
        }
        .confirmationDialog("Remove \"\(removing?.name ?? "")\"?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { doc in
            Button("Move to Trash", role: .destructive) { model.remove(doc) }
        } message: { _ in
            Text("HandbookAI's copy goes to the Trash. Your original PDF isn't touched. Chats about it stay in History, but you can't ask more in them.")
        }
        .background {
            // A second dialog on the same view would replace the first.
            Color.clear.confirmationDialog("Delete this chat?",
                                           isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                           presenting: deleting) { saved in
                Button("Delete", role: .destructive) { model.delete(saved) }
            } message: { saved in
                Text("\"\(saved.title)\" will be deleted for good, including Claude Code's record of it on this Mac.")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search chats", text: $search).textFieldStyle(.plain).onExitCommand { search = "" }
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Clear search").accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    private func row(_ doc: HandbookDocument) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("Ask about \(doc.name)", isOn: Binding(get: { model.isIncluded(doc) }, set: { model.setIncluded(doc, $0) }))
                .toggleStyle(GoldCheckbox())
            Button { model.show(doc) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.name).lineLimit(3)
                        .foregroundStyle(model.showsPDF && model.target?.document.id == doc.id ? Color.gold : .primary)
                    Text("\(doc.pageCount) pages").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show this PDF")
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Show PDF") { model.show(doc) }
            Button("Remove from Library…", role: .destructive) { removing = doc }
        }
    }
}

/// The system checkbox ignores the app's tint and uses the Mac's accent color.
private struct GoldCheckbox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                .foregroundStyle(configuration.isOn ? Color.gold : .secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct ChatRow: View {
    @EnvironmentObject private var model: AppModel
    let saved: SavedChat
    let isOpen: Bool
    @Binding var deleting: SavedChat?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Button { model.open(saved) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(saved.title).lineLimit(2).foregroundStyle(isOpen ? Color.gold : .primary)
                    Text(saved.updated, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open chat: \(saved.title)")
            Button { deleting = saved } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .opacity(hovering ? 1 : 0.35)
                .help("Delete this chat").accessibilityLabel("Delete chat: \(saved.title)")
        }
        .padding(.vertical, 2)
        .onHover { hovering = $0 }
        .contextMenu { Button("Delete Chat…", role: .destructive) { deleting = saved } }
    }
}
