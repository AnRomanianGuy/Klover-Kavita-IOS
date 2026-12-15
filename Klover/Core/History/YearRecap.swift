import Foundation

nonisolated struct SeriesShare: Sendable { let name: String; let chapters: Int }

nonisolated struct YearRecap: Sendable {
    let year: Int
    let seconds: Int64
    let activeDays: Int
    let pages: Int
    let chapters: Int
    let longestStreak: Int
    let bestDaySeconds: Int64
    let busiestMonth: Int?
    let topSeries: [SeriesShare]
    let clovers: Int
    let fourLeaf: Int
    let fiveLeaf: Int
    var hasData: Bool { seconds > 0 || pages > 0 || chapters > 0 }
}

// this year, or the one just finished while January lasts and it has something to show
nonisolated func recapYear(days: [String: DayStat], today: Date, calendar: Calendar = .current) -> Int {
    let c = calendar.dateComponents([.year, .month], from: today)
    let last = (c.year ?? 0) - 1
    return c.month == 1 && days.keys.contains(where: { $0.hasPrefix("\(last)-") }) ? last : (c.year ?? 0)
}

nonisolated func yearRecapOf(days: [String: DayStat], history: [HistoryEntry], year: Int, calendar: Calendar = .current) -> YearRecap {
    var inYear: [Date: DayStat] = [:]
    for (key, stat) in days {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, p[0] == year, let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { continue }
        inYear[d] = stat
    }
    let active = Set(inYear.filter { $0.value.seconds >= activeDaySeconds }.keys)
    var monthSeconds: [Int: Int64] = [:]
    for (d, s) in inYear { monthSeconds[calendar.component(.month, from: d), default: 0] += s.seconds }

    // the clovers come in the order of the counted chapters, so they pair up with them
    let counted = history.counted().sorted { $0.at < $1.at }
    let leaves = cloverLeaves(history)
    let read = zip(counted, leaves).filter { calendar.component(.year, from: Date(timeIntervalSince1970: Double($0.0.at) / 1000)) == year }
    let counts = Dictionary(grouping: read.map(\.0).filter { !$0.seriesName.isEmpty }, by: \.seriesName).mapValues(\.count)
    let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map { SeriesShare(name: $0.key, chapters: $0.value) }
    return YearRecap(
        year: year, seconds: inYear.values.reduce(0) { $0 + $1.seconds }, activeDays: active.count, pages: inYear.values.reduce(0) { $0 + $1.pages },
        chapters: max(inYear.values.reduce(0) { $0 + $1.chapters }, read.count), longestStreak: longestRun(active, calendar: calendar),
        bestDaySeconds: inYear.values.map(\.seconds).max() ?? 0, busiestMonth: monthSeconds.filter { $0.value > 0 }.max { $0.value < $1.value }?.key,
        topSeries: top, clovers: read.count, fourLeaf: read.filter { $0.1 == 4 }.count, fiveLeaf: read.filter { $0.1 == 5 }.count,
    )
}

// the weeks when the year's recap is announced: from Dec 20 through January
nonisolated func recapSeason(_ today: Date, calendar: Calendar = .current) -> Bool {
    let c = calendar.dateComponents([.month, .day], from: today)
    return c.month == 1 || (c.month == 12 && (c.day ?? 0) >= 20)
}

nonisolated let noticeMillis: Int64 = 24 * 60 * 60 * 1000

// shown from the first time it is seen until a day later
nonisolated func noticeOpen(firstSeen: Int64?, now: Int64) -> Bool { firstSeen == nil || now - firstSeen! < noticeMillis }

// A badge is celebrated once, and only if celebrating is allowed; the first look records everything silently.
nonisolated func updateBadges(seen: [String], earnedNow: Set<Badge>, celebrate: Bool) -> (seen: [String], celebrate: [Badge])? {
    let initialised = "_init"
    let firstLook = !seen.contains(initialised)
    let fresh = Badge.allCases.filter { earnedNow.contains($0) && !seen.contains($0.rawValue) }
    var kept = seen
    for name in [initialised] + fresh.map(\.rawValue) where !kept.contains(name) { kept.append(name) }
    if kept.count == seen.count { return nil }
    return (kept, firstLook || !celebrate ? [] : fresh)
}

nonisolated func goalMet(weekSeconds: Int64, goalMinutes: Int) -> Bool { goalMinutes > 0 && weekSeconds >= Int64(goalMinutes) * 60 }

@MainActor
@Observable
final class BadgeTracker {
    let seen: AccountStore<[String]>
    let recapNotice: AccountStore<[Int: Int64]>
    // badges waiting to be celebrated, one at a time
    var celebrating: [Badge] = []
    private unowned let services: Services
    private let settings: AppSettings

    init(storage: AccountStorage, services: Services, settings: AppSettings) {
        seen = AccountStore(storage, file: "badges.json", initial: [])
        recapNotice = AccountStore(storage, file: "year-recap.json", initial: [:])
        self.services = services
        self.settings = settings
    }

    var earned: Set<Badge> { Set(Badge.allCases.filter { seen.value.contains($0.rawValue) }) }

    func facts() -> BadgeFacts {
        let days = services.stats.days
        let summary = summarize(days, today: .now)
        return badgeFacts(history: services.history.entries, summary: summary, bestDaySeconds: days.values.map(\.seconds).max() ?? 0,
                          goalMetWeeks: goalMet(weekSeconds: summary.weekSeconds, goalMinutes: settings.v.weeklyGoalMinutes) ? 1 : 0)
    }

    // looks at what has been earned and queues a celebration for each new badge
    func check() {
        guard services.storage.key != nil else { return }
        let f = facts()
        let now = Set(Badge.allCases.filter { $0.earned(f) })
        guard let update = updateBadges(seen: seen.value, earnedNow: now, celebrate: settings.v.garden) else { return }
        seen.set(update.seen)
        celebrating += update.celebrate
    }

    func markRecapSeen(_ year: Int) { recapNotice.update { if $0[year] == nil { $0[year] = Int64(Date().timeIntervalSince1970 * 1000) } } }
}
