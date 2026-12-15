import Foundation

nonisolated enum PaceKind: String, CaseIterable, Codable, Sendable {
    case manga, pages, strips, pdf, text, novel

    var key: String { rawValue }
    var defaultSecondsPerUnit: Float { switch self { case .manga: 8; case .pages: 15; case .strips: 9; case .pdf: 45; case .text: 0.05; case .novel: 0.042 } }
    var minSecondsPerUnit: Float { switch self { case .manga: 1.5; case .pages: 2; case .strips: 1; case .pdf: 5; case .text: 0.015; case .novel: 0.012 } }
    var maxSecondsPerUnit: Float { switch self { case .manga: 120; case .pages: 180; case .strips: 150; case .pdf: 400; case .text: 0.3; case .novel: 0.25 } }
    var minUnits: Float { switch self { case .text, .novel: 60; default: 1 } }
    var finishUnits: Float { switch self { case .text, .novel: 2500; default: 0.75 } }
    // how much reading the starting guess is worth at first, in the unit of the kind: about three pages
    var priorUnits: Float { switch self { case .text, .novel: 4500; default: 3 } }
}

nonisolated struct PaceSample: Codable, Equatable, Sendable {
    var seconds: Float = 0
    var units: Float = 0
    var count = 0
    var at: Int64 = 0
    var odd = 0
    var fastSeconds: Float = 0
    var fastUnits: Float = 0
}

private nonisolated let longDecay: Float = 0.95
private nonisolated let fastDecay: Float = 0.7
// the starting guess is worth half as much after this many readings
private nonisolated let priorHalfLife: Float = 6
private nonisolated let maxCount = 1_000
private nonisolated let deviationLow: Float = 0.15
private nonisolated let deviationHigh: Float = 0.5
private nonisolated let slowLimit: Float = 2.5
private nonisolated let fastLimit: Float = 0.4
private nonisolated let readingsBeforeLimit = 3
private nonisolated let hardSlowLimit: Float = 6
private nonisolated let hardFastLimit: Float = 0.2
private nonisolated let trustedSeriesCount = 3
private nonisolated let maxSessionWeight: Float = 0.85
private nonisolated let trustedSessionCount = 3
private nonisolated let maxSeriesEntries = 60

nonisolated func effectivePace(_ sample: PaceSample) -> Float {
    let long = sample.seconds / sample.units
    if sample.fastUnits <= 0 { return long }
    let fast = sample.fastSeconds / sample.fastUnits
    let shift = min(max((abs(fast - long) / long - deviationLow) / (deviationHigh - deviationLow), 0), 1)
    return long * (1 - shift) + fast * shift
}

nonisolated func addPace(kind: PaceKind, sample: PaceSample?, seconds: Float, units: Float, now: Int64 = 0, confirmed: Bool = false) -> PaceSample? {
    if units < kind.minUnits || seconds <= 0 { return sample }
    let perUnit = seconds / units
    if perUnit < kind.minSecondsPerUnit || perUnit > kind.maxSecondsPerUnit { return sample }
    let old = sample ?? PaceSample()
    var taken = seconds
    var odd = 0
    if old.count >= readingsBeforeLimit, old.units > 0 {
        let usual = old.seconds / old.units
        let direction = perUnit > usual * slowLimit ? 1 : (perUnit < usual * fastLimit ? -1 : 0)
        if direction != 0, direction != old.odd, !confirmed {
            // the first outlier is capped
            taken = (direction > 0 ? usual * slowLimit : usual * fastLimit) * units
            odd = direction
        } else if direction != 0 {
            // a second one the same way, or an active reader, is believed (still capped)
            taken = min(max(seconds, usual * hardFastLimit * units), usual * hardSlowLimit * units)
        }
    }
    return PaceSample(
        seconds: old.seconds * longDecay + taken, units: old.units * longDecay + units, count: min(maxCount, old.count + 1),
        at: now, odd: odd, fastSeconds: old.fastSeconds * fastDecay + taken, fastUnits: old.fastUnits * fastDecay + units,
    )
}

private nonisolated func blend(_ prior: Float, _ sample: PaceSample?, trusted: Int, maxWeight: Float = 1) -> Float {
    guard let sample, sample.units > 0, sample.count > 0 else { return prior }
    let weight = min(maxWeight, maxWeight * Float(sample.count) / Float(trusted))
    return prior * (1 - weight) + effectivePace(sample) * weight
}

nonisolated func estimatePace(kind: PaceKind, global: PaceSample?, series: PaceSample?, session: PaceSample?) -> Float {
    let usual = secondsPerUnit(kind, global)
    return blend(blend(usual, series, trusted: trustedSeriesCount), session, trusted: trustedSessionCount, maxWeight: maxSessionWeight)
}

nonisolated func paceKey(_ kind: PaceKind, seriesId: Int) -> String { "\(kind.key)#\(seriesId)" }

// the starting guess counts as a few pages of evidence that fade as the reader's own readings pile up: two noisy pages
// do not push it out at once, and with a history it is gone, so the long-run pace is the reader's own
nonisolated func secondsPerUnit(_ kind: PaceKind, _ sample: PaceSample?) -> Float {
    guard let sample, sample.units > 0, sample.count > 0 else { return kind.defaultSecondsPerUnit }
    let prior = kind.priorUnits * powf(0.5, Float(sample.count) / priorHalfLife)
    let weight = sample.units / (sample.units + prior)
    return kind.defaultSecondsPerUnit * (1 - weight) + effectivePace(sample) * weight
}

nonisolated func chapterPace(startUnits: Float, endUnits: Float, startProgress: Float, seconds: Float, usualSecondsPerUnit: Float?) -> (seconds: Float, pages: Float)? {
    let pages = startUnits - endUnits
    if startUnits <= 0 || startProgress > 0.2 || pages < 4 || pages < 0.7 * startUnits || seconds <= 0 { return nil }
    let perPage = seconds / pages
    if let usual = usualSecondsPerUnit, perPage > 2.5 * usual || perPage < 0.4 * usual { return nil }
    return (seconds, pages)
}

// A webtoon piece counts by its length, not as one: a pace learned on short pieces would otherwise be wrong on long ones
// from the first page. One unit is a piece of the usual length.
nonisolated let usualStripAspect: Float = 2.25
private nonisolated let leastAspect: Float = 0.3
private nonisolated let mostAspect: Float = 20

nonisolated func stripAspects(_ dimensions: [FileDimensionDto]?) -> [Int: Float] {
    var out: [Int: Float] = [:]
    for d in dimensions ?? [] where d.width > 0 && d.height > 0 {
        out[d.pageNumber] = min(max(Float(d.height) / Float(d.width), leastAspect), mostAspect)
    }
    return out
}

nonisolated func stripUnits(_ aspects: [Int: Float], from: Int, until: Int) -> Float {
    var units: Float = 0
    for piece in from..<max(until, from) { units += (aspects[piece] ?? usualStripAspect) / usualStripAspect }
    return units
}

nonisolated func secondsLeft(unitsLeft: Float, secondsPerUnit: Float) -> Int64 { Int64((max(unitsLeft, 0) * secondsPerUnit).rounded()) }

nonisolated let charsPerWord: Float = 6
private nonisolated let sectionsToTrust: Float = 3
private nonisolated let totalFadesBy: Float = 0.5
private nonisolated let agreementSlack: Float = 0.1
private nonisolated let agreementRange: Float = 0.3

// blends the rest of the sections with the whole book by word count; exact when every size is known
nonisolated func bookCharsLeft(textLeftInSection: Int, section: Int, sections: Int, seen: [Int: Int], words: Int64) -> Float? {
    if sections <= 1 { return Float(textLeftInSection) }
    let fromWords: Float? = words > 0 ? Float(words) * charsPerWord / Float(sections) : nil
    let fromSeen: Float? = seen.isEmpty ? nil : Float(seen.values.reduce(0, +)) / Float(seen.count)
    let average: Float
    if let fw = fromWords, let fs = fromSeen {
        // once a few sections are seen they say more than the word count
        let trust = min(1, Float(seen.count) / sectionsToTrust)
        average = fw * (1 - trust) + fs * trust
    } else if let fw = fromWords { average = fw }
    else if let fs = fromSeen { average = fs }
    else { return nil }

    var byAverage = Float(textLeftInSection)
    if section + 1 < sections { for s in (section + 1)..<sections { byAverage += seen[s].map(Float.init) ?? average } }
    if (0..<sections).allSatisfy({ seen[$0] != nil }) { return byAverage }
    if words <= 0 { return byAverage }

    let total = Float(words) * charsPerWord
    let current = seen[section] ?? textLeftInSection
    var before: Float = 0
    for s in 0..<section { before += seen[s].map(Float.init) ?? average }
    let read = before + Float(max(current - textLeftInSection, 0))
    let byTotal = max(total - read, Float(textLeftInSection))
    var weight = min(max(1 - read / total / totalFadesBy, 0), 1)
    if seen.count >= Int(sectionsToTrust), let fs = fromSeen {
        let disagreement = abs(fs * Float(sections) / total - 1)
        weight *= min(max(1 - (disagreement - agreementSlack) / agreementRange, 0), 1)
    }
    return byTotal * weight + byAverage * (1 - weight)
}

nonisolated enum LeftText: Equatable, Sendable {
    case underAMinute
    case minutes(Int)
    case hoursMinutes(Int, Int)

    var text: String {
        switch self {
        case .underAMinute: String(localized: "Less than a minute left")
        case .minutes(let m): String(localized: "\(m) min left")
        case .hoursMinutes(let h, let m): String(localized: "\(h) h \(m) min left")
        }
    }
}

nonisolated func leftText(_ seconds: Int64) -> LeftText {
    if seconds < 30 { return .underAMinute }
    let minutes = Int((seconds + 30) / 60)
    return minutes >= 60 ? .hoursMinutes(minutes / 60, minutes % 60) : .minutes(minutes)
}

nonisolated struct StreakStatus: Sendable {
    let days: Int
    let todayDone: Bool
    let secondsToKeep: Int64
    var atRisk: Bool { days > 0 && !todayDone }
}

nonisolated func streakStatus(days: [String: DayStat], today: Date, liveSeconds: Int64) -> StreakStatus {
    let key = dayKey(today)
    let stored = days[key] ?? DayStat()
    let todaySeconds = stored.seconds + max(liveSeconds, 0)
    var all = days
    var updated = stored
    updated.seconds = todaySeconds
    all[key] = updated
    let summary = summarize(all, today: today)
    let done = todaySeconds >= activeDaySeconds
    return StreakStatus(days: summary.currentStreak, todayDone: done, secondsToKeep: done ? 0 : activeDaySeconds - todaySeconds)
}

// the pace for a kind of pages; nil for books, whose time is in characters and needs the word count
nonisolated func paceKindForSeries(format: ContentFormat, library: LibraryKind?) -> PaceKind? {
    if format == .epub { return nil }
    if format == .pdf {
        switch library {
        case .manga: return .manga
        case .comic, .comicVine: return .pages
        default: return .pdf
        }
    }
    return library == .manga ? .manga : .pages
}

// nil when nothing is left or there's no pace; a half read chapter has half its pages left
nonisolated func volumeSecondsLeft(unreadPages: Float, secondsPerPage: Float?) -> Int64? {
    guard let secondsPerPage, unreadPages >= 0.5 else { return nil }
    return secondsLeft(unitsLeft: unreadPages, secondsPerUnit: secondsPerPage)
}

// keeps the shown time left steady: it counts down with the reading and the raw estimate only nudges it (at most STEP per
// update, nothing inside DEADBAND); a change of BREAK or more is real and taken at once
nonisolated final class LeftSmoother {
    private var shown: Float = 0
    private var units: Float = 0
    private var started = false
    private let deadband: Float = 0.06, step: Float = 0.05, breakAt: Float = 0.35

    func reset() { started = false }

    func next(unitsLeft: Float, target: Float) -> Float {
        if !started || shown <= 0 || units <= 0 || unitsLeft <= 0 {
            started = true; shown = target; units = unitsLeft
            return shown
        }
        let expected = shown * (unitsLeft / units)
        let ratio = expected > 0 ? target / expected : 1
        let change = abs(ratio - 1)
        let applied: Float = change < deadband ? 1 : (change >= breakAt ? ratio : min(max(ratio, 1 - step), 1 + step))
        shown = expected * applied
        units = unitsLeft
        return shown
    }

    // carries the shown time on without a new estimate, for things that update many times a second like speech
    func scaled(unitsLeft: Float, fallback: Float) -> Float { !started || units <= 0 ? fallback : shown * (unitsLeft / units) }
}

@MainActor
final class ReadingPace {
    let store: AccountStore<[String: PaceSample]>
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "pace.json", initial: [:]) }

    var samples: [String: PaceSample] { store.value }

    func record(kind: PaceKind, seconds: Float, units: Float, seriesId: Int? = nil, confirmed: Bool = false) {
        let now = Int64(Date().timeIntervalSince1970)
        store.update { map in
            if let all = addPace(kind: kind, sample: map[kind.key], seconds: seconds, units: units, now: now, confirmed: confirmed), all != map[kind.key] {
                map[kind.key] = all
            }
            if let seriesId {
                let key = paceKey(kind, seriesId: seriesId)
                if let one = addPace(kind: kind, sample: map[key], seconds: seconds, units: units, now: now, confirmed: confirmed), one != map[key] {
                    map[key] = one
                }
            }
            let series = map.filter { $0.key.contains("#") }
            if series.count > maxSeriesEntries {
                for key in series.sorted(by: { $0.value.at < $1.value.at }).prefix(series.count - maxSeriesEntries).map(\.key) { map[key] = nil }
            }
        }
    }

    func reset() { store.set([:]) }
}
