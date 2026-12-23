import HandbookCore
import PDFKit
import SwiftUI

struct PDFPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var page = 1

    var body: some View {
        VStack(spacing: 0) {
            if let target = model.target {
                HStack {
                    Text(target.document.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("Page \(min(page, target.document.pageCount)) of \(target.document.pageCount)").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                .padding(.horizontal, 14).padding(.vertical, 9)
                PDFViewer(target: target, url: model.pdfURL(target.document), page: $page)
            } else {
                Text("Choose a handbook to see it here.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.panel)
    }
}

private struct PDFViewer: NSViewRepresentable {
    let target: PDFTarget
    let url: URL
    @Binding var page: Int

    func makeCoordinator() -> Coordinator { Coordinator(page: $page) }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.backgroundColor = NSColor(Color.panel)
        context.coordinator.view = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.shown != target.id else { return }
        coordinator.shown = target.id
        let opened = coordinator.documentID != target.document.id
        if opened {
            coordinator.documentID = target.document.id
            view.document = PDFDocument(url: url)
            view.highlightedSelections = nil
        }
        let target = target
        // After this layout pass, so a newly opened document knows its size.
        DispatchQueue.main.async {
            guard target.id == coordinator.shown else { return }
            if opened {
                // Fit the new document to the pane and finish its layout before jumping into it.
                view.autoScales = true
                view.scaleFactor = view.scaleFactorForSizeToFit
                view.autoScales = true   // setting a scale by hand turns this off
                view.layoutDocumentView()
                view.layoutSubtreeIfNeeded()
                coordinator.watchScrolling()
            }
            Self.go(to: target, in: view)
            coordinator.report()
        }
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    private static func go(to target: PDFTarget, in view: PDFView) {
        guard let number = target.page, let page = view.document?.page(at: number - 1) else { return }
        let selections = PassageFinder.ranges(in: page.string ?? "", for: target.contexts).compactMap { range -> PDFSelection? in
            let selection = page.selection(for: range)
            selection?.color = NSColor(Color.gold).withAlphaComponent(0.55)
            return selection
        }
        view.highlightedSelections = selections.isEmpty ? nil : selections

        let box = page.bounds(for: view.displayBox)
        var top = box.maxY
        if let first = selections.map({ $0.bounds(for: page).maxY }).max() { top = min(box.maxY, first + 90) }
        view.go(to: PDFDestination(page: page, at: CGPoint(x: box.minX, y: top)))
    }

    final class Coordinator: NSObject {
        var shown: UUID?
        var documentID: String?
        weak var view: PDFView?
        private let page: Binding<Int>
        init(page: Binding<Int>) { self.page = page }

        func watchScrolling() {
            NotificationCenter.default.removeObserver(self)
            guard let clip = view?.documentView?.enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }

        @objc private func scrolled() { DispatchQueue.main.async { self.report() } }

        /// The page being read: the one a little way below the top edge, where jumps put
        /// the cited passage. PDFView's own idea of the current page is often the next one.
        func report() {
            guard let view, let document = view.document else { return }
            let top = view.isFlipped ? view.bounds.minY + 80 : view.bounds.maxY - 80
            guard let current = view.page(for: CGPoint(x: view.bounds.midX, y: top), nearest: true) else { return }
            let number = document.index(for: current) + 1
            if page.wrappedValue != number { page.wrappedValue = number }
        }
    }
}
