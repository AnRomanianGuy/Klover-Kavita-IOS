import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var app
    @State private var page = 0
    @State private var confirmClear = false

    var body: some View {
        let entries = app.services.history.entries
        let flags = app.services.bookmarks.items.sorted { $0.at > $1.at }
        List {
            Section {
                Picker("History", selection: $page) { Text("Read").tag(0); Text("Flags").tag(1) }
                    .pickerStyle(.segmented).labelsHidden()
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())

            if page == 0 {
                if entries.isEmpty {
                    ContentUnavailableView("Nothing read to the end yet", systemImage: "clock",
                                           description: Text("Chapters you finish show up here, a day at a time, so you can find them again."))
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(groupByDay(entries), id: \.day) { group in
                        Section {
                            ForEach(group.entries) { entry in
                                Button { app.reading = ReaderTarget(chapterId: entry.chapterId) } label: {
                                    HStack(spacing: 12) {
                                        CoverView(url: app.urls?.seriesCover(entry.seriesId), title: entry.seriesName, radius: 6, shadow: 3)
                                            .frame(width: 40)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.seriesName.isEmpty ? entry.title : entry.seriesName).foregroundStyle(.primary).lineLimit(1)
                                            if !entry.title.isEmpty, entry.title != entry.seriesName { Text(entry.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                                        }
                                        Spacer()
                                        if !entry.read { Text("Skimmed").font(.caption2).padding(.horizontal, 8).padding(.vertical, 3).background(.quaternary, in: .capsule) }
                                        Text(Date(timeIntervalSince1970: Double(entry.at) / 1000).formatted(date: .omitted, time: .shortened))
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                                .swipeActions { Button("Remove", role: .destructive) { app.services.history.remove(entry) } }
                            }
                        } header: {
                            HStack {
                                Text(dayTitle(group.day))
                                Spacer()
                                Text(group.entries.count == 1 ? String(localized: "1 chapter") : String(localized: "\(group.entries.count) chapters"))
                            }
                        }
                    }
                }
            } else {
                if flags.isEmpty {
                    ContentUnavailableView("No flags yet", systemImage: "bookmark",
                                           description: Text("Tap the bookmark in the reader to flag a page."))
                        .listRowBackground(Color.clear)
                }
                ForEach(flags, id: \.self) { mark in
                    Button { app.reading = ReaderTarget(chapterId: mark.chapterId, startPage: mark.page) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mark.seriesName).foregroundStyle(.primary)
                            Text("\(mark.title) · Page \(mark.page + 1)").font(.footnote).foregroundStyle(.secondary)
                            if !mark.note.isEmpty { Text(mark.note).font(.footnote) }
                        }
                    }
                    .swipeActions { Button("Remove", role: .destructive) { app.services.bookmarks.remove(mark) } }
                }
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if page == 0, !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { Button("Clear history", systemImage: "trash") { confirmClear = true } }
            }
        }
        .confirmationDialog("Clear the history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear history", role: .destructive) { app.services.history.clear() }
        } message: { Text("The list of chapters you finished is emptied. Your reading statistics and progress are not touched.") }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return String(localized: "Today") }
        if Calendar.current.isDateInYesterday(day) { return String(localized: "Yesterday") }
        return day.formatted(date: .complete, time: .omitted)
    }
}
