import Foundation

nonisolated enum PersonRoles {
    static let writer = 3, penciller = 4, inker = 5, colorist = 6, letterer = 7, coverArtist = 8
    static let editor = 9, publisher = 10, character = 11, translator = 12

    static func field(_ role: Int) -> Int {
        switch role {
        case penciller: SeriesFilterField.penciller
        case inker: SeriesFilterField.inker
        case colorist: SeriesFilterField.colorist
        case letterer: SeriesFilterField.letterer
        case coverArtist: SeriesFilterField.coverArtist
        case editor: SeriesFilterField.editor
        case publisher: SeriesFilterField.publisher
        case character: SeriesFilterField.characters
        case translator: SeriesFilterField.translators
        default: SeriesFilterField.writers
        }
    }
}

nonisolated struct FilterRef: Hashable, Sendable, Identifiable {
    let field: Int
    let id: Int
    let label: String

    static func genre(_ id: Int, _ title: String) -> FilterRef { FilterRef(field: SeriesFilterField.genres, id: id, label: title) }
    static func tag(_ id: Int, _ title: String) -> FilterRef { FilterRef(field: SeriesFilterField.tags, id: id, label: title) }
    static func person(role: Int, id: Int, name: String) -> FilterRef { FilterRef(field: PersonRoles.field(role), id: id, label: name) }

    var kindLabel: String {
        switch field {
        case SeriesFilterField.genres: String(localized: "Genre")
        case SeriesFilterField.tags: String(localized: "Tag")
        case SeriesFilterField.writers: String(localized: "Writer")
        case SeriesFilterField.penciller, SeriesFilterField.inker, SeriesFilterField.colorist,
             SeriesFilterField.letterer, SeriesFilterField.coverArtist: String(localized: "Artist")
        default: String(localized: "Person")
        }
    }
}

// Kavita's publication statuses, as the raw ints on the wire
nonisolated let publicationStatuses: [(id: Int, label: String)] = [
    (0, String(localized: "Ongoing")), (1, String(localized: "On hiatus")), (2, String(localized: "Completed")),
    (3, String(localized: "Cancelled")), (4, String(localized: "Ended")),
]

nonisolated let ratingSteps = [0, 3, 4, 5]

nonisolated struct LibraryFilters: Equatable, Sendable {
    var refs: Set<FilterRef> = []
    var statuses: Set<Int> = []
    var unreadOnly = false
    var minRating = 0

    var activeCount: Int { refs.count + statuses.count + (unreadOnly ? 1 : 0) + (minRating > 0 ? 1 : 0) }
    var isEmpty: Bool { activeCount == 0 }

    mutating func toggle(_ ref: FilterRef) { if refs.contains(ref) { refs.remove(ref) } else { refs.insert(ref) } }
    mutating func toggleStatus(_ status: Int) { if statuses.contains(status) { statuses.remove(status) } else { statuses.insert(status) } }

    // several of one kind mean any of them, different kinds all have to hold
    func toStatements() -> [FilterStatement] {
        var out: [FilterStatement] = []
        for (field, group) in Dictionary(grouping: refs, by: \.field).sorted(by: { $0.key < $1.key }) {
            out.append(FilterStatement(comparison: FilterComparison.contains, field: field, value: group.map { String($0.id) }.sorted().joined(separator: ",")))
        }
        if !statuses.isEmpty {
            out.append(FilterStatement(comparison: FilterComparison.contains, field: SeriesFilterField.publicationStatus, value: statuses.sorted().map(String.init).joined(separator: ",")))
        }
        if unreadOnly { out.append(FilterStatement(comparison: FilterComparison.equal, field: SeriesFilterField.readProgress, value: "0")) }
        if minRating > 0 { out.append(FilterStatement(comparison: FilterComparison.greaterThanEqual, field: SeriesFilterField.userRating, value: String(minRating))) }
        return out
    }
}
