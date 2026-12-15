import Foundation

// What the book reader reports to the reader model: where the reader is, so progress, pace, time left and the finish are
// handled in one place for every kind of content.
extension ReaderModel {
    struct BookPosition {
        var section: Int
        var sections: Int
        var offset: Int            // first character on the screen, in the section's text
        var total: Int             // characters in the section
        var charsMoved: Int        // since the last screen, forward only
        var fraction: Double
        var onLastScreen: Bool
        var scrollId: String?
    }

    func bookMoved(_ p: BookPosition, seenSizes: [Int: Int]) {
        guard let loaded else { return }
        currentIndex = p.section
        noteActivity()
        let now = Date()
        if !incognito {
            services.places.set(loaded.chapterId, section: p.section, fraction: p.fraction, speech: p.offset)
        }
        // pace: the time between two screens, over the characters they held
        let kind = paceKind(for: .epub)
        if p.charsMoved > 0, let last = lastStepAt, !incognito || true {
            notePaceExternal(kind, seconds: Float(now.timeIntervalSince(last)), units: Float(p.charsMoved))
        }
        lastStepAt = now

        // time left in the book
        let left = bookCharsLeft(textLeftInSection: max(p.total - p.offset, 0), section: p.section, sections: p.sections, seen: seenSizes, words: Int64(bookWordsEstimate))
        if let left {
            noteBookForecast(kind, charsLeft: left, progress: Float(p.section) / Float(max(p.sections, 1)))
        }

        let pages = pagesRead(lastVisibleIndex: p.section, pageCount: p.sections)
        if !finishedNoted, p.section >= p.sections - 1, p.onLastScreen { noteFinished(loaded) }
        guard !incognito, pages != lastSavedPage || p.scrollId != nil else { return }
        lastSavedPage = pages
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            // the place inside the section is sent a few seconds after the reader rests on a screen
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            await self?.sendBook(pages: pages, scrollId: p.scrollId, section: p.section)
        }
    }

    func sendBook(pages: Int, scrollId: String?, section: Int) async {
        guard let loaded else { return }
        let progress = PendingProgress(chapterId: loaded.chapterId, volumeId: loaded.info.volumeId, seriesId: loaded.info.seriesId,
                                       libraryId: loaded.info.libraryId, page: pages, scrollId: scrollId)
        if app.downloads.completed(progress.chapterId) != nil {
            app.downloads.recordProgress(progress.chapterId, pagesRead: pages, pendingSync: true)
            services.progressQueue.discard { $0.chapterId == progress.chapterId }
            let dto = ProgressDto(volumeId: progress.volumeId, chapterId: progress.chapterId, pageNum: pages, seriesId: progress.seriesId, libraryId: progress.libraryId, bookScrollId: scrollId)
            if (try? await app.reader.saveProgress(dto)) != nil {
                app.downloads.recordProgress(progress.chapterId, pagesRead: pages, pendingSync: false)
                if let scrollId { services.places.markPushed(progress.chapterId, section: section, id: scrollId) }
            }
        } else if await services.progressQueue.enqueueOrSend(progress, replacing: { $0.chapterId == progress.chapterId }) == .done, let scrollId {
            services.places.markPushed(progress.chapterId, section: section, id: scrollId)
        }
    }

    // the book's word count as the server gave it (corrected by what was learned about this reader's books)
    var bookWordsEstimate: Int { Int(Double(serverWords) * Double(services.accuracy.wordFactor)) }

    func loadBookWords() {
        guard serverWords == 0, let id = loaded?.chapterId else { return }
        if let cached = services.accuracy.words(id) { serverWords = cached; return }
        Task {
            if let chapter = try? await app.library.chapter(id), chapter.wordCount > 0 {
                serverWords = Int(chapter.wordCount)
                if !incognito { services.accuracy.setWords(id, serverWords) }
            }
        }
    }

    func noteBookSections(_ sizes: [Int], sections: Int) {
        guard !incognito, let id = loaded?.chapterId, serverWords > 0,
              let observed = observedWordFactor(sizes: sizes, sections: sections, serverWords: Int64(serverWords)) else { return }
        services.accuracy.learnWordFactor(id, observed: observed)
    }

    private func noteBookForecast(_ kind: PaceKind, charsLeft: Float, progress: Float) {
        let raw = secondsLeft(unitsLeft: charsLeft, secondsPerUnit: secondsPerUnit(for: kind) * calibration.correction)
        var jumped = false
        if let previous = lastUnitsLeft { jumped = abs(charsLeft - previous) > max(6000, previous * 0.2) }
        lastUnitsLeft = charsLeft
        if smoothKind != kind || jumped { smoother.reset(); smoothKind = kind }
        smoothedLeft = charsLeft > 0 ? Int64(smoother.next(unitsLeft: charsLeft, target: Float(raw))) : nil
        guard !incognito, let id = loaded?.chapterId else { return }
        if jumped { services.accuracy.dropChecks(id) }
        let spentNow = services.accuracy.spent(id) + liveSeconds
        if charsLeft <= kind.finishUnits { services.accuracy.finish(id, spentNow: spentNow); return }
        let taken = services.accuracy.taken(id)
        for (spot, at) in checkSpots.enumerated() where taken & (1 << spot) == 0 && progress >= at && progress < at + checkSpotSlack {
            services.accuracy.check(id, kind: kind.key, predictedSeconds: Int(raw), spentNow: spentNow, spot: spot, unitsLeft: Int(charsLeft))
        }
    }

    func notePaceExternal(_ kind: PaceKind, seconds: Float, units: Float) { notePace(kind, seconds: seconds, units: units) }
}
