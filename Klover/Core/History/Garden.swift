import Foundation

nonisolated let chanceFour = 0.07
nonisolated let chanceFive = 0.012
// a four-leaf is certain after this many chapters without one, a five-leaf likewise
nonisolated let fourLeafGuarantee = 15
nonisolated let fiveLeafGuarantee = 55

// 0..1, fixed by the entry: same chapter and moment give the same
nonisolated func luck(_ entry: HistoryEntry) -> Double {
    // SplitMix64 of the chapter and the time: well spread, and no state to keep
    var z = (UInt64(bitPattern: Int64(entry.chapterId)) << 32) ^ UInt64(bitPattern: entry.at) ^ 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z = z ^ (z >> 31)
    return Double(z >> 11) / Double(1 << 53)
}

nonisolated func nextLeaves(sinceFour: Int, sinceFive: Int, roll: Double) -> Int {
    if sinceFive + 1 >= fiveLeafGuarantee { return 5 }
    if roll < chanceFive { return 5 }
    if sinceFour + 1 >= fourLeafGuarantee { return 4 }
    if roll < chanceFive + chanceFour { return 4 }
    return 3
}

nonisolated struct Pity { var sinceFour: Int; var sinceFive: Int }

// share of the expected time that counts as really reading
nonisolated let minReadShare = 0.3

// flicking to the last page takes a fraction of the time; nothing to judge by counts as read
nonisolated func wasReadProperly(spentSeconds: Double, expectedSeconds: Double?) -> Bool {
    guard let expectedSeconds, expectedSeconds > 0 else { return true }
    return spentSeconds >= expectedSeconds * minReadShare
}

extension Array where Element == HistoryEntry {
    nonisolated func counted() -> [HistoryEntry] { filter(\.read) }
}

nonisolated func cloverLeaves(_ entries: [HistoryEntry]) -> [Int] {
    var out: [Int] = []
    var sinceFour = 0, sinceFive = 0
    for entry in entries.counted().sorted(by: { $0.at < $1.at }) {
        let leaves = (3...5).contains(entry.leaves) ? entry.leaves : nextLeaves(sinceFour: sinceFour, sinceFive: sinceFive, roll: luck(entry))
        out.append(leaves)
        sinceFour = leaves >= 4 ? 0 : sinceFour + 1
        sinceFive = leaves >= 5 ? 0 : sinceFive + 1
    }
    return out
}

nonisolated func pityOf(_ leaves: [Int]) -> Pity {
    var p = Pity(sinceFour: 0, sinceFive: 0)
    for n in leaves {
        p.sinceFour = n >= 4 ? 0 : p.sinceFour + 1
        p.sinceFive = n >= 5 ? 0 : p.sinceFive + 1
    }
    return p
}

nonisolated func rollFor(_ entries: [HistoryEntry], _ entry: HistoryEntry) -> Int {
    let pity = pityOf(cloverLeaves(entries))
    return nextLeaves(sinceFour: pity.sinceFour, sinceFive: pity.sinceFive, roll: luck(entry))
}

nonisolated struct Garden {
    let clovers: Int
    let threeLeaf: Int
    let fourLeaf: Int
    let fiveLeaf: Int
    let untilFourGuaranteed: Int
    let untilFiveGuaranteed: Int
}

nonisolated func gardenOf(_ leaves: [Int]) -> Garden {
    let pity = pityOf(leaves)
    return Garden(
        clovers: leaves.count, threeLeaf: leaves.filter { $0 == 3 }.count, fourLeaf: leaves.filter { $0 == 4 }.count,
        fiveLeaf: leaves.filter { $0 == 5 }.count,
        untilFourGuaranteed: max(fourLeafGuarantee - pity.sinceFour, 1), untilFiveGuaranteed: max(fiveLeafGuarantee - pity.sinceFive, 1),
    )
}

nonisolated struct BadgeFacts {
    var chapters = 0
    var currentStreak = 0
    var bestStreak = 0
    var bestDaySeconds: Int64 = 0
    var totalSeconds: Int64 = 0
    var finishedAtNight = false
    var finishedEarly = false
    var goalMetWeeks = 0
}

nonisolated enum Badge: String, CaseIterable, Codable, Sendable {
    case firstChapter, tenChapters, fiftyChapters, hundredChapters, streak3, streak7, streak30
    case longDay, tenHours, nightOwl, earlyBird, goalMet

    func earned(_ f: BadgeFacts) -> Bool {
        switch self {
        case .firstChapter: f.chapters >= 1
        case .tenChapters: f.chapters >= 10
        case .fiftyChapters: f.chapters >= 50
        case .hundredChapters: f.chapters >= 100
        case .streak3: f.bestStreak >= 3
        case .streak7: f.bestStreak >= 7
        case .streak30: f.bestStreak >= 30
        case .longDay: f.bestDaySeconds >= 2 * 3600
        case .tenHours: f.totalSeconds >= 10 * 3600
        case .nightOwl: f.finishedAtNight
        case .earlyBird: f.finishedEarly
        case .goalMet: f.goalMetWeeks >= 1
        }
    }
}

nonisolated func badgeFacts(history: [HistoryEntry], summary: StatsSummary, bestDaySeconds: Int64, goalMetWeeks: Int, calendar: Calendar = .current) -> BadgeFacts {
    let counted = history.counted()
    let hours = counted.map { calendar.component(.hour, from: Date(timeIntervalSince1970: Double($0.at) / 1000)) }
    return BadgeFacts(
        chapters: counted.count, currentStreak: summary.currentStreak, bestStreak: summary.bestStreak,
        bestDaySeconds: bestDaySeconds, totalSeconds: summary.totalSeconds,
        finishedAtNight: hours.contains { (0...3).contains($0) }, finishedEarly: hours.contains { (4...6).contains($0) },
        goalMetWeeks: goalMetWeeks,
    )
}

nonisolated func newlyEarned(before: BadgeFacts, after: BadgeFacts) -> [Badge] {
    Badge.allCases.filter { !$0.earned(before) && $0.earned(after) }
}

nonisolated func goalProgress(weekSeconds: Int64, goalMinutes: Int) -> Double {
    goalMinutes <= 0 ? 0 : min(max(Double(weekSeconds) / 60 / Double(goalMinutes), 0), 1)
}

nonisolated func goalMinutesLeft(weekSeconds: Int64, goalMinutes: Int) -> Int {
    goalMinutes <= 0 ? 0 : max(goalMinutes - Int(weekSeconds / 60), 0)
}

nonisolated struct Recap {
    let minutes: Int
    let chapters: Int
    let bestDayMinutes: Int
    let topSeries: String?
    let activeDays: Int
}

nonisolated func recapOf(history: [HistoryEntry], summary: StatsSummary, now: Int64, calendar: Calendar = .current) -> Recap {
    let today = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(now) / 1000))
    let weekAgo = Int64((calendar.date(byAdding: .day, value: -6, to: today) ?? today).timeIntervalSince1970 * 1000)
    let thisWeek = history.counted().filter { $0.at >= weekAgo }
    let counts = Dictionary(grouping: thisWeek.filter { !$0.seriesName.isEmpty }, by: \.seriesName).mapValues(\.count)
    return Recap(
        minutes: Int(summary.weekSeconds / 60), chapters: thisWeek.count,
        bestDayMinutes: Int((summary.last7.map(\.seconds).max() ?? 0) / 60),
        topSeries: counts.max { $0.value < $1.value }?.key,
        activeDays: summary.last7.filter { $0.seconds >= 60 }.count,
    )
}
