import Foundation

nonisolated enum MarkKind: String, Codable, Sendable { case series, volume, chapter }

nonisolated struct PendingMark: Codable, Equatable, Sendable {
    var kind: MarkKind
    var seriesId: Int
    var id = 0
    var read: Bool
    var at: Double = 0
}

nonisolated struct PendingProgress: Codable, Equatable, Sendable {
    var chapterId: Int
    var volumeId: Int
    var seriesId: Int
    var libraryId: Int
    var page: Int
    var scrollId: String?
}

// Series details as they will be once the queued marks go through, so a refresh does not undo them on screen.
nonisolated func applyPending(_ detail: SeriesDetailDto, seriesId: Int, pending: [PendingMark]) -> SeriesDetailDto {
    let mine = pending.filter { $0.seriesId == seriesId }
    guard !mine.isEmpty else { return detail }

    func after(_ chapter: ChapterDto, volumeId: Int) -> ChapterDto {
        var read: Bool?
        for m in mine {
            switch m.kind {
            case .series: read = m.read
            case .volume: if m.id == volumeId { read = m.read }
            case .chapter: if m.id == chapter.id { read = m.read }
            }
        }
        var out = chapter
        if let read { out.pagesRead = read ? chapter.pages : 0 }
        return out
    }

    var out = detail
    out.specials = detail.specials.map { after($0, volumeId: $0.volumeId) }
    out.chapters = detail.chapters.map { after($0, volumeId: $0.volumeId) }
    out.storylineChapters = detail.storylineChapters.map { after($0, volumeId: $0.volumeId) }
    out.volumes = detail.volumes.map { volume in
        var v = volume
        v.chapters = volume.chapters.map { after($0, volumeId: volume.id) }
        v.pagesRead = v.chapters.reduce(0) { $0 + $1.pagesRead }
        return v
    }
    return out
}
