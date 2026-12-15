import PDFKit
import SwiftUI

// PDFKit does the rendering, zoom and page caching; Klover only downloads the file once and reports the page.
struct PDFReader: UIViewRepresentable {
    let document: PDFDocument
    let startIndex: Int
    let onPage: (Int) -> Void
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.usePageViewController(true, withViewOptions: [UIPageViewController.OptionsKey.interPageSpacing: 8])
        view.backgroundColor = .black
        if let page = document.page(at: startIndex) { view.go(to: page) }
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.changed), name: .PDFViewPageChanged, object: view,
        )
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) { context.coordinator.parent = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PDFReader
        init(_ parent: PDFReader) { self.parent = parent }

        @objc func changed(_ note: Notification) {
            guard let view = note.object as? PDFView, let page = view.currentPage, let doc = view.document else { return }
            parent.onPage(doc.index(for: page))
        }

        @objc func tapped() { parent.onTap() }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

enum PDFLoader {
    // PDFKit cannot stream from a URL with auth, so the file goes to the caches directory first
    static func fetch(_ url: URL, key: String) async throws -> PDFDocument {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("pdf", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("\(key).pdf")
        if let cached = PDFDocument(url: file) { return cached }
        let (temp, response) = try await URLSession.shared.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw KavitaError.http((response as? HTTPURLResponse)?.statusCode ?? 0) }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temp, to: file)
        guard let document = PDFDocument(url: file) else { throw KavitaError.decoding }
        return document
    }
}
