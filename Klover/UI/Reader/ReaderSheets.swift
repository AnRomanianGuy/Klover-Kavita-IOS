import SwiftUI

// What this series reads like, and the touch-up of its pages. Choices made here belong to the series; the general ones stay
// as they were.
struct ReaderSettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let reader: ReaderModel

    var body: some View {
        let p = reader.prefs
        let mine = reader.seriesPrefs
        NavigationStack {
            Form {
                Section {
                    Picker("Direction", selection: Binding(get: { p.readingDirection }, set: { v in reader.remember { $0.direction = v } })) {
                        ForEach(PageDirection.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Style", selection: Binding(get: { p.readingStyle }, set: { v in reader.remember { $0.style = v } })) {
                        ForEach(ReadingStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Pages on screen", selection: Binding(get: { p.pageMode }, set: { v in reader.remember { $0.pageMode = v } })) {
                        ForEach(PageMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Double-tap zoom", selection: Binding(get: { p.doubleTapZoom }, set: { v in reader.remember { $0.zoom = v } })) {
                        ForEach(DoubleTapZoom.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } header: { Text("This series") } footer: { Text("These choices are kept for this series only.") }

                Section("Image") {
                    Toggle("Trim white borders", isOn: Binding(get: { p.imageTrim }, set: { v in reader.remember { $0.trim = v } }))
                    Toggle("Auto contrast", isOn: Binding(get: { p.imageAutoContrast }, set: { v in reader.remember { $0.autoContrast = v } }))
                    stepSlider("Contrast", value: p.imageContrast, range: contrastRange) { v in reader.remember { $0.contrast = v } }
                    stepSlider("Brightness", value: p.imageBrightness, range: brightnessRange) { v in reader.remember { $0.brightness = v } }
                    Button("Reset the image") { reader.remember { $0 = $0.withoutImage() } }
                        .disabled(mine.trim == nil && mine.autoContrast == nil && mine.contrast == nil && mine.brightness == nil)
                }

                Section("Screen") {
                    @Bindable var s = app.settings
                    SliderRow(title: "Brightness", value: $s.v.readerBrightness, range: 0...1) { $0 < 0.05 ? String(localized: "System") : "\(Int($0 * 100))%" }
                    SliderRow(title: "Warm tint", value: $s.v.readerWarmth, range: 0...1) { "\(Int($0 * 100))%" }
                }

                Section("Info bar") {
                    let kind: InfoBarKind = reader.layout == .webtoon ? .webtoon : (reader.loaded?.format == .pdf ? .pdf : .pages)
                    let bar = app.settings.infoBar(kind)
                    Toggle("Title", isOn: Binding(get: { bar.title }, set: { var b = bar; b.title = $0; app.settings.setInfoBar(kind, b) }))
                    Toggle("Progress", isOn: Binding(get: { bar.progress }, set: { var b = bar; b.progress = $0; app.settings.setInfoBar(kind, b) }))
                    Toggle("Battery", isOn: Binding(get: { bar.battery }, set: { var b = bar; b.battery = $0; app.settings.setInfoBar(kind, b) }))
                    Toggle("Clock", isOn: Binding(get: { bar.clock }, set: { var b = bar; b.clock = $0; app.settings.setInfoBar(kind, b) }))
                }

                if !mine.isEmpty {
                    Section { Button("Use the general settings for this series", role: .destructive) { reader.forgetSeriesPrefs() } }
                }
            }
            .navigationTitle("Reader")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    // in steps of five percent, so dragging saves a handful of times and not on every pixel
    private func stepSlider(_ title: LocalizedStringKey, value: Int, range: Int, set: @escaping (Int) -> Void) -> some View {
        SliderRow(title: title, value: Binding(get: { Double(value) }, set: { set(Int(($0 / 5).rounded()) * 5) }),
                  range: -Double(range)...Double(range), step: 5) { $0 > 0 ? "+\(Int($0))%" : "\(Int($0))%" }
    }
}

struct ReaderToolsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let reader: ReaderModel
    @Binding var autoScroll: Bool
    let isWebtoon: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Status") { Text(status).foregroundStyle(.secondary) }
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        Button("\(minutes) minutes") { reader.startSleep(minutes: minutes); dismiss() }
                    }
                    Button("End of the chapter") { reader.sleepAtEndOfChapter(); dismiss() }
                    if reader.sleepLeft != nil || reader.sleepAtChapterEnd { Button("Turn off", role: .destructive) { reader.cancelSleep() } }
                } header: { Text("Sleep timer") }

                if isWebtoon {
                    Section {
                        @Bindable var s = app.settings
                        Toggle("Auto-scroll", isOn: Binding(get: { autoScroll }, set: { autoScroll = $0; if $0 { dismiss() } }))
                        Picker("Speed", selection: $s.v.autoScrollSpeed) {
                            Text("Slow").tag(1); Text("Medium").tag(2); Text("Fast").tag(3)
                        }
                        .pickerStyle(.segmented)
                    } header: { Text("Auto-scroll") } footer: { Text("The strip scrolls by itself. Touch the screen to stop.") }
                }
            }
            .navigationTitle("Reader tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
        }
        .presentationDetents([.medium])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private var status: String {
        if let left = reader.sleepLeft { return String(localized: "\(Int(left) / 60):\(String(format: "%02d", Int(left) % 60)) left") }
        if reader.sleepAtChapterEnd { return String(localized: "Stops at the end of the chapter") }
        return String(localized: "Off")
    }
}

// The chapter's bookmarks, and the way to the chapters before and after it.
struct ChaptersSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let reader: ReaderModel
    let loaded: ReaderModel.Loaded
    let onJump: (Int?) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let prev = loaded.previousChapterId {
                        Button("Previous Chapter", systemImage: "chevron.left.2") { dismiss(); app.reading = ReaderTarget(chapterId: prev) }
                    }
                    if let next = loaded.nextChapterId {
                        Button("Next Chapter", systemImage: "chevron.right.2") { dismiss(); app.reading = ReaderTarget(chapterId: next) }
                    }
                }
                if !reader.innerChapters.isEmpty {
                    Section {
                        ForEach(reader.innerChapters) { chapter in
                            let here = innerChapter(at: reader.currentIndex, in: reader.innerChapters)?.id == chapter.id
                            Button { onJump(chapter.start) } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(chapter.title).foregroundStyle(here ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)).fontWeight(here ? .semibold : .regular)
                                        if let name = chapter.name { Text(name).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                                        Text("Pages \(chapter.start + 1)–\(chapter.endExclusive)").font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if here { Image(systemName: "bookmark.fill").foregroundStyle(.tint).imageScale(.small) }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: { Text("In this file") } footer: {
                        if reader.innerChapters.contains(where: \.estimated) { Text("Where a chapter starts is estimated from the page counts MangaDex has, so it may be a page or two off.") }
                    }
                }
                let marks = reader.bookmarksHere.sorted { $0.page < $1.page }
                Section("Bookmarks") {
                    if marks.isEmpty { Text("No bookmarks in this chapter.").foregroundStyle(.secondary) }
                    ForEach(marks, id: \.self) { mark in
                        Button { onJump(mark.page) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Page \(mark.page + 1)").foregroundStyle(.primary)
                                if !mark.note.isEmpty { Text(mark.note).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }
                        .swipeActions { Button("Delete", role: .destructive) { app.services.bookmarks.remove(mark) } }
                    }
                }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}
