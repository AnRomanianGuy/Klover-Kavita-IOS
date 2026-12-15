import BackgroundTasks
import SwiftUI
import Foundation
import UserNotifications

// Looks at the Want to Read shelf a few times a day and says so, quietly, when a series gets a new chapter: one notice for
// each, with its cover, and a tap opens the series. Silent, never pops up, and shows only a short line on a locked screen.
@MainActor
final class NewChapterJob: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NewChapterJob()
    nonisolated static let taskId = "com.AnRomanianGuy.Klover.newChapters"
    private weak var app: AppModel?
    // when each series on the shelf last had a chapter, as the server said, per account
    private var seen: AccountStore<[Int: String]>?

    func attach(_ app: AppModel) {
        self.app = app
        seen = AccountStore(app.services.storage, file: "new-chapters.json", initial: [:])
        UNUserNotificationCenter.current().delegate = self
        let category = UNNotificationCategory(identifier: "chapter", actions: [], intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: String(localized: "A series has a new chapter"), options: [.hiddenPreviewsShowTitle])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    nonisolated static func register(_ job: NewChapterJob) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            Task { @MainActor in
                job.schedule()
                let work = Task { await job.run() }
                task.expirationHandler = { work.cancel() }
                await work.value
                task.setTaskCompleted(success: true)
            }
        }
    }

    // a few times a day, as the system sees fit
    func schedule() {
        guard let app, app.settings.v.notifyNewChapters else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    func run() async {
        guard let app, app.settings.v.notifyNewChapters, app.session != nil, let seen else { return }
        seen.sync()
        var shelf: [SeriesDto] = []
        var page = 1
        while let result = try? await app.library.series(libraryId: nil, page: page, pageSize: 100, wantToRead: true) {
            shelf += result.items
            guard result.hasMore, page < 5 else { break }
            page += 1
        }
        let first = seen.value.isEmpty
        var fresh: [SeriesDto] = []
        var next = seen.value
        for series in shelf {
            let stamp = series.lastChapterAddedUtc ?? series.lastChapterAdded ?? ""
            if let before = next[series.id], !stamp.isEmpty, stamp > before { fresh.append(series) }
            next[series.id] = stamp
        }
        seen.set(next)
        // the first look only records what is there
        guard !first else { return }
        for series in fresh { await notify(series, app: app) }
    }

    private func notify(_ series: SeriesDto, app: AppModel) async {
        let content = UNMutableNotificationContent()
        content.title = series.title
        content.body = await chapterLine(series, app: app)
        content.categoryIdentifier = "chapter"
        content.interruptionLevel = .passive
        content.sound = nil
        content.threadIdentifier = "new-chapters"
        content.userInfo = ["seriesId": series.id, "title": series.title]
        if let url = app.urls?.seriesCover(series.id), let (data, _) = try? await URLSession.shared.data(from: url) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("cover-\(series.id).jpg")
            if (try? data.write(to: file)) != nil, let attachment = try? UNNotificationAttachment(identifier: "cover", url: file) { content.attachments = [attachment] }
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "chapter-\(series.id)", content: content, trigger: nil))
    }

    // "Chapter 45 was added" when the series page can be read at that moment, else that a chapter came in
    private func chapterLine(_ series: SeriesDto, app: AppModel) async -> String {
        if let detail = try? await app.library.seriesDetail(series.id) {
            let newest = (detail.chapters + detail.storylineChapters).max { $0.sortOrder < $1.sortOrder }
            if let number = newest?.number?.nonEmpty, number != "-100000", number != "0" { return String(localized: "Chapter \(number) was added") }
            if let volume = detail.volumes.max(by: { $0.minNumber < $1.minNumber }), let name = volume.name?.nonEmpty { return String(localized: "Volume \(name) was added") }
        }
        return String(localized: "A new chapter was added")
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = info["seriesId"] as? Int else { return }
        let title = info["title"] as? String ?? ""
        await MainActor.run {
            app?.tab = .home
            app?.homePath.append(SeriesRoute(id: id, title: title))
        }
    }

    // shown even while the app is open, but still quietly
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.list] }
}
