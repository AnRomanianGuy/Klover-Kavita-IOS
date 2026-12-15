import Foundation

nonisolated struct DayStat: Codable, Equatable, Sendable {
    var seconds: Int64 = 0
    var pages = 0
    var chapters = 0
}

nonisolated let activeDaySeconds: Int64 = 60

nonisolated struct DayBar: Sendable { let date: Date; let seconds: Int64 }

nonisolated struct StatsSummary: Sendable {
    var todaySeconds: Int64 = 0
    var weekSeconds: Int64 = 0
    var monthSeconds: Int64 = 0
    var totalSeconds: Int64 = 0
    var todayPages = 0
    var weekPages = 0
    var totalPages = 0
    var totalChapters = 0
    var activeDays = 0
    var currentStreak = 0
    var bestStreak = 0
    var last7: [DayBar] = []
    var averageSecondsPerActiveDay: Int64 = 0

    var hasData: Bool { totalSeconds > 0 || totalPages > 0 }
}

nonisolated func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}

nonisolated func summarize(_ days: [String: DayStat], today: Date, calendar: Calendar = .current) -> StatsSummary {
    let todayStart = calendar.startOfDay(for: today)
    func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
    var byDate: [Date: DayStat] = [:]
    for (key, stat) in days { if let d = date(key) { byDate[d] = stat } }
    func offset(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: todayStart) ?? todayStart }
    func seconds(from: Date, to: Date) -> Int64 { byDate.filter { $0.key >= from && $0.key <= to }.values.reduce(0) { $0 + $1.seconds } }
    func pages(from: Date, to: Date) -> Int { byDate.filter { $0.key >= from && $0.key <= to }.values.reduce(0) { $0 + $1.pages } }

    let active = Set(byDate.filter { $0.value.seconds >= activeDaySeconds }.keys)
    let total = byDate.values.reduce(0) { $0 + $1.seconds }

    // current streak: consecutive reading days ending today - or yesterday, so the streak is not lost until the day is over
    var streak = 0
    var day = active.contains(todayStart) ? todayStart : offset(1)
    while active.contains(day) {
        streak += 1
        day = calendar.date(byAdding: .day, value: -1, to: day) ?? day.addingTimeInterval(-86_400)
    }

    var out = StatsSummary()
    out.todaySeconds = byDate[todayStart]?.seconds ?? 0
    out.weekSeconds = seconds(from: offset(6), to: todayStart)
    out.monthSeconds = seconds(from: offset(29), to: todayStart)
    out.totalSeconds = total
    out.todayPages = byDate[todayStart]?.pages ?? 0
    out.weekPages = pages(from: offset(6), to: todayStart)
    out.totalPages = byDate.values.reduce(0) { $0 + $1.pages }
    out.totalChapters = byDate.values.reduce(0) { $0 + $1.chapters }
    out.activeDays = active.count
    out.currentStreak = streak
    out.bestStreak = longestRun(active, calendar: calendar)
    out.last7 = (0...6).reversed().map { back in let d = offset(back); return DayBar(date: d, seconds: byDate[d]?.seconds ?? 0) }
    out.averageSecondsPerActiveDay = active.isEmpty ? 0 : total / Int64(active.count)
    return out
}

nonisolated func longestRun(_ dates: Set<Date>, calendar: Calendar = .current) -> Int {
    var best = 0, run = 0
    var previous: Date?
    for date in dates.sorted() {
        if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == date { run += 1 } else { run = 1 }
        best = max(best, run)
        previous = date
    }
    return best
}

nonisolated func durationParts(_ seconds: Int64) -> (hours: Int, minutes: Int) {
    let minutes = Int(seconds / 60)
    return (minutes / 60, minutes % 60)
}

@MainActor
final class ReadingStats {
    // one set of days per account: signing in as someone else shows their statistics, and streaks, instead
    let store: AccountStore<[String: DayStat]>
    private static let keepDays = 400

    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "stats.json", initial: [:]) }

    var days: [String: DayStat] { store.value }

    // The summary walks every day with calendar maths; it is done once per change, not once per frame or per second.
    private var cache: (stamp: Int, day: String, summary: StatsSummary)?

    func summary(today: Date = .now) -> StatsSummary {
        let day = dayKey(today)
        if let c = cache, c.stamp == store.revisionStamp, c.day == day { return c.summary }
        let fresh = summarize(store.value, today: today)
        cache = (store.revisionStamp, day, fresh)
        return fresh
    }

    // the streak with the seconds of this sitting counted in, from the cached summary
    func streak(liveSeconds: Int64, today: Date = .now) -> StreakStatus {
        let base = summary(today: today)
        let stored = store.value[dayKey(today)]?.seconds ?? 0
        let wasActive = stored >= activeDaySeconds
        let total = stored + max(liveSeconds, 0)
        let done = total >= activeDaySeconds
        let days = done && !wasActive ? base.currentStreak + 1 : base.currentStreak
        return StreakStatus(days: days, todayDone: done, secondsToKeep: done ? 0 : activeDaySeconds - total)
    }

    func addSeconds(_ seconds: Int64) { if seconds > 0 { update { $0.seconds += seconds } } }
    func addPages(_ pages: Int) { if pages > 0 { update { $0.pages += pages } } }
    func addChapter() { update { $0.chapters += 1 } }
    func reset() { store.set([:]) }

    private func update(_ change: (inout DayStat) -> Void) {
        let key = dayKey(.now)
        store.update { map in
            if map.count > Self.keepDays {
                let keep = map.keys.sorted().suffix(Self.keepDays)
                map = map.filter { keep.contains($0.key) }
            }
            var stat = map[key] ?? DayStat()
            change(&stat)
            map[key] = stat
        }
    }
}
