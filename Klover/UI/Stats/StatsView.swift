import Charts
import SwiftUI

func formatDuration(_ seconds: Int64) -> String {
    let (h, m) = durationParts(seconds)
    if h > 0 { return String(localized: "\(h) h \(m) min") }
    if m > 0 { return String(localized: "\(m) min") }
    return String(localized: "< 1 min")
}

func pagesText(_ n: Int) -> String { n == 1 ? String(localized: "1 page") : String(localized: "\(n) pages") }
func daysText(_ n: Int) -> String { n == 1 ? String(localized: "1 day") : String(localized: "\(n) days") }

struct StatsView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmReset = false
    @State private var showYear = false

    var body: some View {
        let stats = app.services.stats
        let summary = stats.summary()
        let year = yearRecapOf(days: stats.days, history: app.services.history.entries, year: recapYear(days: stats.days, today: .now))
        ScrollView {
            VStack(spacing: 12) {
                if !summary.hasData {
                    ContentUnavailableView("Nothing Counted Yet", systemImage: "flame",
                                           description: Text("Your reading time, pages and streak show up here as you read. It all stays on this device."))
                        .padding(.top, 40)
                } else {
                    weekCard(summary)
                    HStack(spacing: 12) {
                        tile("Today", formatDuration(summary.todaySeconds))
                        tile("Last 30 days", formatDuration(summary.monthSeconds))
                    }
                    HStack(spacing: 12) {
                        streakTile("Current streak", summary.currentStreak, highlight: summary.currentStreak > 0)
                        streakTile("Best streak", summary.bestStreak, highlight: false)
                    }
                    allTime(summary)
                    if year.hasData { yearEntry(year) }
                    AccuracyCard()
                    Button("Reset stats", role: .destructive) { confirmReset = true }
                        .buttonStyle(.bordered).padding(.top, 8)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Reading stats")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: HomeRoute.history) { Label("History", systemImage: "clock.arrow.circlepath") }
            }
        }
        .sheet(isPresented: $showYear) { YearRecapSheet(recap: year) }
        .confirmationDialog("Reset your reading stats?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset stats", role: .destructive) { stats.reset() }
        } message: { Text("Time, pages and streaks are cleared. This cannot be undone.") }
    }

    private func weekCard(_ s: StatsSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This week").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            Text(formatDuration(s.weekSeconds)).font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text(pagesText(s.weekPages)).foregroundStyle(.secondary)
            WeekChart(days: s.last7, height: 130)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.14), in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold))
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func streakTile(_ title: LocalizedStringKey, _ days: Int, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(highlight ? .white.opacity(0.85) : .secondary)
            Label(days == 1 ? String(localized: "1 day streak") : String(localized: "\(days) day streak"), systemImage: "flame.fill")
                .font(.title3.weight(.semibold))
        }
        .foregroundStyle(highlight ? .white : .primary)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(highlight ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)), in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func allTime(_ s: StatsSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("All time").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            line("Time reading", formatDuration(s.totalSeconds))
            line("Pages", pagesText(s.totalPages))
            line("Chapters finished", "\(s.totalChapters)")
            line("Days you read", daysText(s.activeDays))
            line("Average on a reading day", formatDuration(s.averageSecondsPerActiveDay))
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func line(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary) }
    }

    private func yearEntry(_ y: YearRecap) -> some View {
        Button { showYear = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your \(String(y.year)) in reading").font(.headline)
                    Text("A card to keep or share").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(20).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct WeekChart: View {
    let days: [DayBar]
    var height: CGFloat = 80
    var labels = true

    var body: some View {
        Chart(days, id: \.date) { day in
            BarMark(x: .value("Day", day.date, unit: .day), y: .value("Minutes", Double(day.seconds) / 60))
                .foregroundStyle(.tint)
                .clipShape(.rect(cornerRadius: 4))
        }
        .chartXAxis {
            if labels { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
        }
        .chartYAxis(.hidden)
        .frame(height: height)
        .accessibilityLabel("Minutes read each day this week")
    }
}

private struct AccuracyCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let data = app.services.accuracy.data
        let kinds = PaceKind.allCases.filter { (data.outcomes[$0.key]?.n ?? 0) > 0 }
        VStack(alignment: .leading, spacing: 10) {
            Text("Time-left accuracy").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            if kinds.isEmpty {
                Text("Finish a few chapters and Klover will show how close its estimates are for you. It learns from every one.")
                    .foregroundStyle(.secondary)
            }
            ForEach(kinds, id: \.self) { kind in
                let cal = calibrate(data.outcomes[kind.key])
                HStack {
                    Text(label(kind)); Spacer()
                    if let band = cal.band {
                        Text("within ±\(Int((band * 100).rounded()))% · \(cal.samples) checked").foregroundStyle(.secondary)
                    } else {
                        Text("learning · \(cal.samples) of \(minForBand) checked").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func label(_ kind: PaceKind) -> String {
        switch kind {
        case .manga: String(localized: "Manga")
        case .pages: String(localized: "Comics")
        case .strips: String(localized: "Webtoons")
        case .pdf: String(localized: "PDFs")
        case .text: String(localized: "Books")
        case .novel: String(localized: "Light novels")
        }
    }
}
