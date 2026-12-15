import Foundation

// [group] is what a profile's choice belongs to: Christmas and Christmas with New Year are one season
nonisolated enum SeasonalEvent: String, CaseIterable, Sendable {
    case halloween, stPatricks = "st-patricks", christmas, christmasNewYear = "christmas-newyear"

    var group: String { self == .christmasNewYear ? "christmas" : rawValue }

    var name: String {
        switch self {
        case .halloween: String(localized: "Halloween")
        case .stPatricks: String(localized: "St. Patrick's Day")
        case .christmas: String(localized: "Christmas")
        case .christmasNewYear: String(localized: "Christmas and New Year")
        }
    }
}

// [year] is the year its season starts in
nonisolated struct ActiveEvent: Equatable, Sendable {
    let event: SeasonalEvent
    let year: Int
    let peak: Date
    var id: String { "\(event.group)-\(year)" }
}

nonisolated enum SeasonalEvents {
    // Christmas starts two weeks before its day, Halloween and St. Patrick's Day a week before; all stay a week after
    static let lead = 14, shortLead = 7, tail = 7
    private static let cal = Calendar(identifier: .gregorian)

    static func leadDays(_ e: SeasonalEvent) -> Int { (e == .halloween || e == .stPatricks) ? shortLead : lead }

    private static func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }

    // Christmas and New Year share one stretch: Christmas until Dec 25, then both until a week after New Year's Day
    static func peak(_ e: SeasonalEvent, _ year: Int) -> Date {
        switch e {
        case .halloween: date(year, 10, 31)
        case .stPatricks: date(year, 3, 17)
        case .christmas: date(year, 12, 25)
        case .christmasNewYear: date(year + 1, 1, 1)
        }
    }

    static func start(_ e: SeasonalEvent, _ year: Int) -> Date {
        e == .christmasNewYear ? cal.date(byAdding: .day, value: 1, to: peak(.christmas, year))! : cal.date(byAdding: .day, value: -leadDays(e), to: peak(e, year))!
    }

    static func end(_ e: SeasonalEvent, _ year: Int) -> Date {
        e == .christmas ? peak(e, year) : cal.date(byAdding: .day, value: tail, to: peak(e, year))!
    }

    static func active(_ now: Date) -> ActiveEvent? {
        let today = cal.startOfDay(for: now)
        let year = cal.component(.year, from: today)
        // a window can run into the next year, so last year's and next year's days are checked too
        for y in (year - 1)...(year + 1) {
            for e in SeasonalEvent.allCases where today >= start(e, y) && today <= end(e, y) { return ActiveEvent(event: e, year: y, peak: peak(e, y)) }
        }
        return nil
    }
}
