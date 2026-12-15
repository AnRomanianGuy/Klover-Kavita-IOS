import Foundation

// How accurate the time-left estimate has been: per content kind, a histogram of actual/predicted ratios that fades old
// outcomes. It corrects a biased estimate and gives the shown range.

nonisolated struct Check: Codable, Equatable, Sendable {
    var kind: String
    var predicted: Int
    var at: Int
    var left = 0
    var done = false
}

nonisolated struct WordInfo: Codable, Equatable, Sendable { var count: Int; var learned = false }

nonisolated struct ChapterTrack: Codable, Equatable, Sendable {
    var spent = 0
    var checks: [Check] = []
    var taken = 0
}

nonisolated struct Outcomes: Codable, Equatable, Sendable {
    var n = 0
    var bins: [Int] = []
}

nonisolated struct AccuracyData: Codable, Equatable, Sendable {
    var outcomes: [String: Outcomes] = [:]
    var pending: [Int: ChapterTrack] = [:]
    // insertion order of the pending and words entries, so the oldest can go first
    var pendingOrder: [Int] = []
    var words: [Int: WordInfo] = [:]
    var wordOrder: [Int] = []
    var wordFactor: Float = 1
    var wordFactorN = 0
}

nonisolated let accurateBand: Float = 0.25
nonisolated let referenceProgress: Float = 0.35
nonisolated let defaultBand: Float = 0.4
nonisolated let minForBand = 6
nonisolated let checkSpots: [Float] = [0.15, 0.40, 0.65]
nonisolated let checkSpotSlack: Float = 0.3
nonisolated let minSectionsToLearn = 5

private nonisolated let bins = 32
private nonisolated let logMin: Float = -2
private nonisolated let logStep: Float = 0.125
private nonisolated let fade: Float = 0.97
private nonisolated let weightUnit = 100
private nonisolated let shrink: Float = 10
private nonisolated let noCorrectionBelow: Float = 0.07
private nonisolated let maxPending = 6
private nonisolated let maxWords = 12
private nonisolated let minSpan: Float = 0.2

nonisolated struct Calibration: Sendable {
    var correction: Float = 1
    var band: Float?
    var samples = 0

    func bandAt(_ progress: Float) -> Float {
        let left = (1 - min(max(progress, 0), 0.97)) / (1 - referenceProgress)
        return (band ?? defaultBand) * min(max(left, 0.05), 1.3).squareRoot()
    }

    func accurateAt(_ progress: Float) -> Bool { bandAt(progress) <= accurateBand }
    var accurate: Bool { accurateAt(referenceProgress) }

    func range(seconds: Int64, progress: Float = referenceProgress) -> ClosedRange<Int64> {
        let b = bandAt(progress)
        return Int64(Float(seconds) * (1 - b))...Int64(Float(seconds) * (1 + b))
    }
}

nonisolated func outcomeRatio(actualSeconds: Float, predictedSeconds: Float) -> Float? {
    actualSeconds <= 0 || predictedSeconds <= 0 ? nil : min(max(actualSeconds / predictedSeconds, 0.25), 4)
}

private nonisolated func binOf(_ ratio: Float) -> Int { min(max(Int((log2f(ratio) - logMin) / logStep), 0), bins - 1) }
private nonisolated func centre(_ bin: Int) -> Float { powf(2, logMin + (Float(bin) + 0.5) * logStep) }

nonisolated func addOutcome(_ outcomes: Outcomes?, _ ratio: Float) -> Outcomes {
    let old = (outcomes?.bins.count == bins ? outcomes?.bins : nil) ?? Array(repeating: 0, count: bins)
    let bin = binOf(ratio)
    let next = (0..<bins).map { Int((Float(old[$0]) * fade).rounded()) + ($0 == bin ? weightUnit : 0) }
    return Outcomes(n: min((outcomes?.n ?? 0) + 1, 100_000), bins: next)
}

private nonisolated func typicalRatio(_ b: [Int]) -> Float {
    let half = Float(b.reduce(0, +)) / 2
    var seen: Float = 0
    for i in b.indices { seen += Float(b[i]); if seen >= half { return centre(i) } }
    return 1
}

nonisolated func correction(_ outcomes: Outcomes?) -> Float {
    guard let outcomes, outcomes.n > 0, outcomes.bins.count == bins else { return 1 }
    let typical = typicalRatio(outcomes.bins)
    // close to 1 is just noise, only correct a clear lean
    if abs(typical - 1) < noCorrectionBelow { return 1 }
    let trust = Float(outcomes.n) / (Float(outcomes.n) + shrink)
    return min(max(1 + (typical - 1) * trust, 0.8), 1.5)
}

nonisolated func band(_ outcomes: Outcomes?) -> Float? {
    guard let outcomes, outcomes.n >= minForBand, outcomes.bins.count == bins else { return nil }
    let c = correction(outcomes)
    let errors = outcomes.bins.indices.filter { outcomes.bins[$0] > 0 }
        .map { (abs(centre($0) / c - 1), outcomes.bins[$0]) }.sorted { $0.0 < $1.0 }
    let target = Float(outcomes.bins.reduce(0, +)) * 0.75
    var seen: Float = 0
    for (error, weight) in errors {
        seen += Float(weight)
        if seen >= target { return min(max(error, 0.08), 0.6) }
    }
    return 0.6
}

nonisolated func calibrate(_ outcomes: Outcomes?) -> Calibration { Calibration(correction: correction(outcomes), band: band(outcomes), samples: outcomes?.n ?? 0) }

nonisolated enum Steadiness: Sendable { case steady, regular, varied, erratic }

nonisolated func steadinessOf(_ band: Float) -> Steadiness {
    band <= 0.18 ? .steady : (band <= 0.28 ? .regular : (band <= 0.40 ? .varied : .erratic))
}

nonisolated enum ReadingSpeed: Sendable { case fast, average, slow }

nonisolated func speedOf(_ kind: PaceKind, _ pace: PaceSample?) -> ReadingSpeed {
    guard let pace, pace.units > 0, pace.count >= 3 else { return .average }
    let ratio = effectivePace(pace) / kind.defaultSecondsPerUnit
    return ratio < 0.75 ? .fast : (ratio > 1.35 ? .slow : .average)
}

nonisolated struct ReaderProfile: Sendable {
    let accuracyPercent: Int
    let steadiness: Steadiness
    let speed: ReadingSpeed
    let samples: Int
}

nonisolated func readerProfile(kind: PaceKind, outcomes: Outcomes?, pace: PaceSample?) -> ReaderProfile? {
    guard let b = band(outcomes) else { return nil }
    return ReaderProfile(accuracyPercent: Int(((1 - b) * 100).rounded()), steadiness: steadinessOf(b), speed: speedOf(kind, pace), samples: outcomes?.n ?? 0)
}

nonisolated func overallProfile(_ outcomes: [String: Outcomes]) -> (Int, Steadiness)? {
    var weight: Float = 0, sum: Float = 0
    for kind in PaceKind.allCases {
        guard let o = outcomes[kind.key], let b = band(o) else { continue }
        weight += Float(o.n); sum += b * Float(o.n)
    }
    guard weight > 0 else { return nil }
    let b = sum / weight
    return (Int(((1 - b) * 100).rounded()), steadinessOf(b))
}

private nonisolated func touch(_ data: AccuracyData, _ chapterId: Int, _ track: ChapterTrack) -> AccuracyData {
    var out = data
    out.pendingOrder.removeAll { $0 == chapterId }
    out.pendingOrder.append(chapterId)
    out.pending[chapterId] = track
    while out.pendingOrder.count > maxPending { out.pending[out.pendingOrder.removeFirst()] = nil }
    return out
}

nonisolated func withSpent(_ data: AccuracyData, chapterId: Int, seconds: Int) -> AccuracyData {
    var track = data.pending[chapterId] ?? ChapterTrack()
    track.spent += seconds
    return touch(data, chapterId, track)
}

nonisolated func withCheck(_ data: AccuracyData, chapterId: Int, kind: String, predictedSeconds: Int, spentNow: Int, spot: Int, unitsLeft: Int = 0) -> AccuracyData {
    let track = data.pending[chapterId] ?? ChapterTrack()
    let bit = 1 << spot
    if track.taken & bit != 0 || predictedSeconds <= 0 { return data }
    var outcomes = data.outcomes
    let earlier: [Check] = track.checks.map { c in
        if c.done || c.left <= 0 { return c }
        let read = c.left - unitsLeft
        if Float(read) < Float(c.left) * minSpan { return c }
        let predictedForThat = Float(c.predicted) * (Float(read) / Float(c.left))
        guard let ratio = outcomeRatio(actualSeconds: Float(spentNow - c.at), predictedSeconds: predictedForThat) else { return c }
        outcomes[c.kind] = addOutcome(outcomes[c.kind], ratio)
        var done = c
        done.done = true
        return done
    }
    var next = track
    next.taken |= bit
    next.checks = earlier + [Check(kind: kind, predicted: predictedSeconds, at: spentNow, left: unitsLeft)]
    var updated = data
    updated.outcomes = outcomes
    return touch(updated, chapterId, next)
}

nonisolated func withoutChecks(_ data: AccuracyData, chapterId: Int) -> AccuracyData {
    guard var track = data.pending[chapterId], !track.checks.isEmpty else { return data }
    track.checks = []
    return touch(data, chapterId, track)
}

nonisolated func withFinished(_ data: AccuracyData, chapterId: Int, spentNow: Int) -> AccuracyData {
    guard let track = data.pending[chapterId] else { return data }
    var outcomes = data.outcomes
    for check in track.checks where !check.done {
        guard let ratio = outcomeRatio(actualSeconds: Float(spentNow - check.at), predictedSeconds: Float(check.predicted)) else { continue }
        outcomes[check.kind] = addOutcome(outcomes[check.kind], ratio)
    }
    var out = data
    out.outcomes = outcomes
    out.pending[chapterId] = nil
    out.pendingOrder.removeAll { $0 == chapterId }
    return out
}

nonisolated func withWords(_ data: AccuracyData, chapterId: Int, count: Int) -> AccuracyData {
    guard count > 0 else { return data }
    var out = data
    let old = out.words[chapterId]
    out.wordOrder.removeAll { $0 == chapterId }
    out.wordOrder.append(chapterId)
    out.words[chapterId] = WordInfo(count: count, learned: old?.learned ?? false)
    while out.wordOrder.count > maxWords { out.words[out.wordOrder.removeFirst()] = nil }
    return out
}

nonisolated func withLearnedFactor(_ data: AccuracyData, chapterId: Int, observed: Float) -> AccuracyData {
    guard let info = data.words[chapterId], !info.learned else { return data }
    let weight = max(0.25, 1 / Float(data.wordFactorN + 2))
    var out = data
    out.wordFactor = data.wordFactor * (1 - weight) + min(max(observed, 0.4), 2.5) * weight
    out.words[chapterId] = WordInfo(count: info.count, learned: true)
    out.wordFactorN = min(data.wordFactorN + 1, 1_000)
    return out
}

nonisolated func observedWordFactor(sizes: [Int], sections: Int, serverWords: Int64) -> Float? {
    guard serverWords > 0, sections > 0, sizes.count >= minSectionsToLearn else { return nil }
    return Float(sizes.reduce(0, +)) / Float(sizes.count) * Float(sections) / (Float(serverWords) * charsPerWord)
}

@MainActor
final class ReadingAccuracy {
    let store: AccountStore<AccuracyData>
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "accuracy.json", initial: AccuracyData()) }

    var data: AccuracyData { store.value }
    func spent(_ chapterId: Int) -> Int { data.pending[chapterId]?.spent ?? 0 }
    func addSpent(_ chapterId: Int, seconds: Int) { if seconds > 0 { store.update { $0 = withSpent($0, chapterId: chapterId, seconds: seconds) } } }
    func check(_ chapterId: Int, kind: String, predictedSeconds: Int, spentNow: Int, spot: Int, unitsLeft: Int) {
        store.update { $0 = withCheck($0, chapterId: chapterId, kind: kind, predictedSeconds: predictedSeconds, spentNow: spentNow, spot: spot, unitsLeft: unitsLeft) }
    }
    func dropChecks(_ chapterId: Int) { store.update { $0 = withoutChecks($0, chapterId: chapterId) } }
    func words(_ chapterId: Int) -> Int? { data.words[chapterId]?.count }
    func setWords(_ chapterId: Int, _ count: Int) { store.update { $0 = withWords($0, chapterId: chapterId, count: count) } }
    var wordFactor: Float { data.wordFactor }
    func learnWordFactor(_ chapterId: Int, observed: Float) { store.update { $0 = withLearnedFactor($0, chapterId: chapterId, observed: observed) } }
    func finish(_ chapterId: Int, spentNow: Int) { store.update { $0 = withFinished($0, chapterId: chapterId, spentNow: spentNow) } }
    func taken(_ chapterId: Int) -> Int { data.pending[chapterId]?.taken ?? 0 }
    func reset() { store.set(AccuracyData()) }
}
