import SwiftUI

struct YearRecapSheet: View {
    @Environment(\.dismiss) private var dismiss
    let recap: YearRecap
    @State private var showSeries = true
    @State private var shareImage: Image?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    YearRecapCard(recap: recap, showSeries: showSeries)
                        .clipShape(.rect(cornerRadius: 28, style: .continuous))
                    Toggle("Show series names", isOn: $showSeries).padding(.horizontal, 4)
                    if let shareImage {
                        ShareLink(item: shareImage, message: Text("My \(String(recap.year)) in reading, made with Klover"),
                                  preview: SharePreview("Your year", image: shareImage)) {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Share your year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
            .task(id: showSeries) { render() }
        }
    }

    @MainActor
    private func render() {
        let renderer = ImageRenderer(content: YearRecapCard(recap: recap, showSeries: showSeries).frame(width: 360).environment(\.colorScheme, .dark))
        renderer.scale = 3
        if let image = renderer.uiImage { shareImage = Image(uiImage: image) }
    }
}

struct YearRecapCard: View {
    let recap: YearRecap
    let showSeries: Bool

    var body: some View {
        let hours = Int(recap.seconds / 3600)
        let big = hours > 0 ? hours : Int(recap.seconds / 60)
        VStack(alignment: .leading, spacing: 18) {
            Text("\(String(recap.year)) in reading").font(.title2.bold())
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(big)").font(.system(size: 64, weight: .bold, design: .rounded))
                Text(hours > 0 ? (big == 1 ? "hour of reading" : "hours of reading") : (big == 1 ? "minute of reading" : "minutes of reading"))
            }
            HStack(spacing: 0) {
                stat(recap.activeDays, recap.activeDays == 1 ? "day read" : "days read")
                stat(recap.chapters, recap.chapters == 1 ? "chapter" : "chapters")
                stat(recap.pages, recap.pages == 1 ? "page" : "pages")
                stat(recap.longestStreak, "longest streak (days)")
            }
            VStack(alignment: .leading, spacing: 4) {
                if let month = recap.busiestMonth {
                    Text("Busiest month: \(Calendar.current.monthSymbols[month - 1])")
                }
                if recap.bestDaySeconds > 0 { Text("Longest day: \(formatDuration(recap.bestDaySeconds))") }
                if recap.clovers > 0 {
                    Text(recap.clovers == 1 ? "1 clover" : "\(recap.clovers) clovers")
                    if recap.fourLeaf + recap.fiveLeaf > 0 { Text("\(recap.fourLeaf) four-leaf · \(recap.fiveLeaf) five-leaf") }
                }
            }
            .font(.subheadline).opacity(0.9)
            if showSeries, !recap.topSeries.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Most read").font(.footnote.weight(.semibold)).opacity(0.8)
                    ForEach(Array(recap.topSeries.enumerated()), id: \.offset) { i, s in
                        Text("\(i + 1). \(s.name)").lineLimit(1)
                    }
                }
            }
            Text("Made with Klover").font(.caption).opacity(0.7)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.10, green: 0.45, blue: 0.30), Color(red: 0.05, green: 0.22, blue: 0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func stat(_ n: Int, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.title3.bold())
            Text(label).font(.caption2).multilineTextAlignment(.center).opacity(0.85)
        }
        .frame(maxWidth: .infinity)
    }
}
