import SwiftUI

// The EPUB surface: the web view, and what floats over it (selection actions, the search stepper, the loading spinner).
struct BookReaderView: View {
    @Environment(AppModel.self) private var app
    let book: BookModel
    let insets: UIEdgeInsets
    let size: CGSize
    // two pages side by side, with the shading of a spine between them
    var spread = false
    @State private var noteFor: BookHighlight?
    @State private var noteText = ""

    var body: some View {
        let values = book.settings
        ZStack {
            BookPagerView(book: book, style: BookStyle(values: values, insets: insets), spread: spread).ignoresSafeArea()
            if book.loading || book.waiting { ProgressView().tint(book.style?.palette.text ?? .white) }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if let aloud = book.aloud, aloud.active { ReadAloudBar(aloud: aloud, book: book) }
                if !book.hits.isEmpty { searchStepper }
                if let sel = book.selection, !sel.text.isEmpty { selectionBar(sel) }
            }
            .padding(.bottom, 90)
            .padding(.horizontal, 16)
        }
        .task { await book.start(language: "") }
        .sheet(item: Binding(get: { book.footnote.map { Footnote(text: $0) } }, set: { if $0 == nil { book.footnote = nil } })) { note in
            FootnoteSheet(text: note.text)
        }
        .sheet(item: Binding(get: { book.imageURL.map { ImageItem(url: $0) } }, set: { if $0 == nil { book.imageURL = nil } })) { item in
            BookImageSheet(url: item.url)
        }
        .alert("Note", isPresented: Binding(get: { noteFor != nil }, set: { if !$0 { noteFor = nil } })) {
            TextField("Write a note", text: $noteText)
            Button("Save") { if let h = noteFor { app.services.highlights.setNote(h.id, String(noteText.prefix(600))); book.refreshMarks() }; noteFor = nil }
            if noteFor != nil {
                Button("Remove highlight", role: .destructive) { if let h = noteFor { app.services.highlights.remove(h.id); book.refreshMarks() }; noteFor = nil }
            }
            Button("Cancel", role: .cancel) { noteFor = nil }
        }
        .onAppear { book.onNeedNote = { h in noteText = h.note; noteFor = h } }
    }

    private struct Footnote: Identifiable { let text: String; var id: String { text } }
    private struct ImageItem: Identifiable { let url: URL; var id: URL { url } }

    private var searchStepper: some View {
        HStack(spacing: 14) {
            Button { book.stepHit(-1) } label: { Image(systemName: "chevron.up") }.accessibilityLabel("Previous result")
            Text("\(book.hitIndex + 1) / \(book.hits.count)").font(.footnote.monospacedDigit())
            Button { book.stepHit(1) } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Next result")
            Button { book.clearSearch() } label: { Image(systemName: "xmark") }.accessibilityLabel("Clear search")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassSurface(in: .capsule)
    }

    private func selectionBar(_ sel: SelectionInfo) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ForEach(Array(highlightColors.enumerated()), id: \.offset) { i, c in
                    Button { book.highlightSelection(color: i) } label: {
                        Circle().fill(Color(hex: c.hex)).frame(width: 30, height: 30)
                            .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                    }
                    .accessibilityLabel(Text(LocalizedStringKey(c.name)))
                }
                Divider().frame(height: 24)
                Button { book.noteSelection() } label: { Image(systemName: "note.text") }.accessibilityLabel("Note")
                Button { UIPasteboard.general.string = sel.text; book.clearSelection() } label: { Image(systemName: "doc.on.doc") }.accessibilityLabel("Copy")
                ShareLink(item: sel.text) { Image(systemName: "square.and.arrow.up") }
                Button { lookUp(sel.text) } label: { Image(systemName: "character.book.closed") }.accessibilityLabel("Look up")
                Button { book.clearSelection(); book.listen(from: sel.from) } label: { Image(systemName: "speaker.wave.2") }.accessibilityLabel("Listen")
                Menu {
                    Button("Widen to the sentence") { book.extend(1) }
                    Button("Widen to the paragraph") { book.extend(2) }
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More")
            }
            .font(.title3)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassSurface(in: .capsule)
    }

    private func lookUp(_ text: String) {
        guard let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        top.present(UIReferenceLibraryViewController(term: text), animated: true)
    }
}

extension Color {
    init(hex: String) {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: 1)
    }
}

struct FootnoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let text: String

    var body: some View {
        NavigationStack {
            ScrollView { Text(text).padding() .frame(maxWidth: .infinity, alignment: .leading) }
                .navigationTitle("Note").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
        }
        .presentationDetents([.fraction(0.35), .medium])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

struct BookImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                if let image { Image(uiImage: image).resizable().scaledToFit().scaleEffect(scale) } else { ProgressView().padding(60) }
            }
            .gesture(MagnifyGesture().onChanged { scale = min(max($0.magnification, 1), 5) })
            .navigationTitle("Picture").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
            .task {
                if let loaded = await ImagePipeline.shared.image(for: url, maxPixel: nil) { image = loaded; return }
                if let (data, _) = try? await URLSession.shared.data(from: url) { image = UIImage(data: data) }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

// Contents, with the book's marks and notes beside it.
struct BookContentsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let book: BookModel
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Contents", selection: $tab) { Text("Contents").tag(0); Text("Notes").tag(1) }
                        .pickerStyle(.segmented).labelsHidden()
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if tab == 0 {
                    if book.toc.isEmpty { Text("This book has no table of contents.").foregroundStyle(.secondary) }
                    ForEach(Array(book.toc.enumerated()), id: \.offset) { _, entry in
                        Button { dismiss(); book.openContents(entry) } label: {
                            Text(entry.title).foregroundStyle(entry.page == book.section ? Color.accentColor : .primary)
                                .padding(.leading, CGFloat(entry.depth) * 16)
                        }
                    }
                } else {
                    let items = book.allHighlights
                    if items.isEmpty {
                        ContentUnavailableView("No highlights yet", systemImage: "highlighter",
                                               description: Text("Press and hold a word, then choose Highlight or Note."))
                            .listRowBackground(Color.clear)
                    }
                    ForEach(items) { h in
                        Button { dismiss(); book.goTo(highlight: h) } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(Color(hex: highlightColors[min(max(h.color, 0), 3)].hex)).frame(width: 10, height: 10).padding(.top, 6)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(h.text).foregroundStyle(.primary).lineLimit(3)
                                    if !h.note.isEmpty { Text(h.note).font(.footnote).foregroundStyle(.secondary) }
                                }
                            }
                        }
                        .swipeActions { Button("Delete", role: .destructive) { app.services.highlights.remove(h.id); book.refreshMarks() } }
                    }
                }
            }
            .toolbar {
                if tab == 1, !book.allHighlights.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        ShareLink(item: book.allHighlights.map { "“\($0.text)”" + ($0.note.isEmpty ? "" : "\n— \($0.note)") }.joined(separator: "\n\n")) { Text("Share all") }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } }
            }
            .navigationTitle("Contents").navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

struct BookSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let book: BookModel
    @State private var text = ""
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                if book.searching { HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) } }
                else if book.hits.isEmpty, text.count >= 2 { ContentUnavailableView.search(text: text) }
                ForEach(Array(book.hits.enumerated()), id: \.element.id) { i, hit in
                    Button { dismiss(); book.show(hit: hit, at: i) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.snippet).foregroundStyle(.primary).lineLimit(3)
                            Text(book.toc.last(where: { $0.page <= hit.section })?.title ?? String(localized: "Section \(hit.section + 1)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search the book")
            .onChange(of: text) { _, new in
                task?.cancel()
                task = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled { await book.search(new) } }
            }
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

// The look of the text. Changes belong to the series when it has a look of its own.
struct BookSettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let reader: ReaderModel

    var body: some View {
        let mine = !reader.seriesPrefs.book.isEmpty
        NavigationStack {
            Form {
                Section {
                    Toggle("A look of its own for this series", isOn: Binding(get: { mine }, set: { on in reader.remember { $0.book = on ? app.settings.v.bookLook() : [:] } }))
                }
                Section { BookPreview(values: reader.prefs) }
                Section("Text") {
                    slider("Text size", \.bookFontScale, 0.7...2.2) { "\(Int($0 * 100))%" }
                    slider("Line spacing", \.bookLineSpacing, 1.2...2.2) { String(format: "%.1f", $0) }
                    slider("Letter spacing", \.bookLetterSpacing, 0...0.12) { String(format: "%.2f em", $0) }
                    slider("Word spacing", \.bookWordSpacing, 0...0.5) { String(format: "%.2f em", $0) }
                    Picker("Font", selection: bind(\.bookFont)) { ForEach(BookFont.allCases, id: \.self) { Text($0.title).tag($0) } }
                    Picker("Weight", selection: bind(\.bookWeight)) { ForEach(BookWeight.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                }
                Section("Page") {
                    intSlider("Side margins", \.bookMargin, 8...72)
                    intSlider("Top margin", \.bookTopPad, 0...80)
                    intSlider("Bottom margin", \.bookBottomPad, 0...80)
                    Picker("Page colour", selection: bind(\.bookTheme)) { ForEach(BookTheme.allCases, id: \.self) { Text($0.title).tag($0) } }
                    Picker("Page turn", selection: Binding(get: { app.settings.v.pageTurn }, set: { app.settings.v.pageTurn = $0 })) { ForEach(PageTurn.allCases, id: \.self) { Text($0.title).tag($0) } }
                }
                Section("Layout") {
                    Toggle("Justify text", isOn: Binding(get: { app.settings.v.bookJustify }, set: { app.settings.v.bookJustify = $0 }))
                    Toggle("Hyphenate", isOn: Binding(get: { app.settings.v.bookHyphenate }, set: { app.settings.v.bookHyphenate = $0 }))
                    Toggle("Use the book's styles", isOn: Binding(get: { app.settings.v.bookStyles }, set: { app.settings.v.bookStyles = $0 }))
                    Toggle("Indent paragraphs", isOn: Binding(get: { app.settings.v.bookIndent }, set: { app.settings.v.bookIndent = $0 }))
                    Picker("Paragraph spacing", selection: Binding(get: { app.settings.v.bookParagraphs }, set: { app.settings.v.bookParagraphs = $0 })) { ForEach(ParagraphSpacing.allCases, id: \.self) { Text($0.title).tag($0) } }
                }
                Section("Screen") {
                    @Bindable var s = app.settings
                    SliderRow(title: "Brightness", value: $s.v.readerBrightness, range: 0...1) { $0 < 0.05 ? String(localized: "System") : "\(Int($0 * 100))%" }
                    SliderRow(title: "Warm tint", value: $s.v.readerWarmth, range: 0...1) { "\(Int($0 * 100))%" }
                }
            }
            .navigationTitle("Text").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    // a change to the text look lands on the series' own look when it has one, else on the general settings
    private func bind<T: RawRepresentable & Hashable>(_ key: WritableKeyPath<SettingsValues, T>) -> Binding<T> where T.RawValue == String {
        Binding(get: { reader.prefs[keyPath: key] }, set: { new in write(key, new) })
    }

    private func write<T>(_ key: WritableKeyPath<SettingsValues, T>, _ new: T) {
        if !reader.seriesPrefs.book.isEmpty, let name = Self.names[key as AnyKeyPath] {
            reader.remember { $0.book[name] = "\(((new as? any RawRepresentable)?.rawValue as? String) ?? "\(new)")" }
        } else {
            app.settings.v[keyPath: key] = new
        }
    }

    private func slider(_ title: LocalizedStringKey, _ key: WritableKeyPath<SettingsValues, Double>, _ range: ClosedRange<Double>, _ format: @escaping (Double) -> String) -> some View {
        SliderRow(title: title, value: Binding(get: { reader.prefs[keyPath: key] }, set: { write(key, $0) }), range: range, format: format)
    }

    private func intSlider(_ title: LocalizedStringKey, _ key: WritableKeyPath<SettingsValues, Int>, _ range: ClosedRange<Int>) -> some View {
        IntSliderRow(title: title, value: Binding(get: { reader.prefs[keyPath: key] }, set: { write(key, $0) }), range: range)
    }

    static let names: [AnyKeyPath: String] = [
        \SettingsValues.bookFontScale: "bookFontScale", \SettingsValues.bookLineSpacing: "bookLineSpacing",
        \SettingsValues.bookLetterSpacing: "bookLetterSpacing", \SettingsValues.bookWordSpacing: "bookWordSpacing",
        \SettingsValues.bookMargin: "bookMargin", \SettingsValues.bookTopPad: "bookTopPad", \SettingsValues.bookBottomPad: "bookBottomPad",
        \SettingsValues.bookFont: "bookFont", \SettingsValues.bookWeight: "bookWeight", \SettingsValues.bookTheme: "bookTheme",
    ]
}
