import Network
import StoreKit
import SwiftUI
import UIKit
import os

// The report as plain text for an issue, the same one the Android app makes: a heading per section, one fact per line.
nonisolated struct ReportSection: Sendable {
    var title: String
    var lines: [String]
}

nonisolated func renderReport(_ sections: [ReportSection], includesServer: Bool) -> String {
    var out = [
        "Klover diagnostic report",
        "Made on this phone when you asked for it. Klover does not send it anywhere.",
        "Check it for anything private before you share it. It is your responsibility what you post.",
    ]
    for section in sections where !section.lines.isEmpty {
        out.append("")
        out.append("## \(section.title)")
        out += section.lines
    }
    out.append("")
    out.append(includesServer
        ? "Left out on purpose: your username, password and API key, library, series and chapter names, and your reading history."
        : "Left out on purpose: the server address, your username, password and API key, library, series and chapter names, and your reading history.")
    return out.joined(separator: "\n")
}

// "3 min ago", for when a problem happened
nonisolated func ago(_ date: Date) -> String {
    let seconds = max(0, Int(Date().timeIntervalSince(date)))
    switch seconds {
    case ..<90: return "just now"
    case ..<(90 * 60): return "\((seconds + 30) / 60) min ago"
    case ..<(36 * 3600): return "\((seconds + 1800) / 3600) h ago"
    default: return "\((seconds + 43200) / 86400) days ago"
    }
}

// whether an address is on the home network (a private or link-local number, a .local name or a bare name) or on the internet.
// Only this goes in the report, not the address
nonisolated func addressKind(_ host: String) -> String {
    let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    let parts = h.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { Int($0) }
    let local: Bool
    if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".lan") || h.hasSuffix(".home") {
        local = true
    } else if numbers.count == 4, parts.count == 4 {
        let a = numbers[0], b = numbers[1]
        local = a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b))
            || (a == 169 && b == 254) || (a == 100 && (64...127).contains(b))
    } else if h.contains(":") {
        local = h.hasPrefix("fe80") || h.hasPrefix("fc") || h.hasPrefix("fd") || h == "::1"
    } else {
        local = !h.contains(".")
    }
    return local ? "home network" : "internet"
}

private extension Bool {
    nonisolated var state: String { self ? "on" : "off" }
}

// gathers what helps to find a bug, on this phone and only when the reader asks. The one request it makes is the ordinary
// "which Kavita version are you" call to the reader's own server; nothing is sent to anyone else
@MainActor
enum DiagnosticsCollector {
    static func collect(_ app: AppModel, includeServer: Bool) async -> String {
        let sections = [
            await appSection(),
            await serverSection(app, includeServer: includeServer),
            await deviceSection(app.fold),
            settingsSection(app.settings.v),
            dataSection(app),
            problemSection(app, includeServer: includeServer),
        ]
        return renderReport(sections, includesServer: includeServer)
    }

    private static func appSection() async -> ReportSection {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (build \(info?["CFBundleVersion"] as? String ?? "?"))"
        #if DEBUG
        let kind = "debug"
        #else
        let kind = "release"
        #endif
        let offset = TimeZone.current.secondsFromGMT() / 60
        let zone = String(format: "UTC%@%02d:%02d", offset < 0 ? "-" : "+", abs(offset) / 60, abs(offset) % 60)
        return ReportSection(title: "App", lines: [
            "Version: \(version)",
            "Bundle: \(Bundle.main.bundleIdentifier ?? "?"), \(kind) build",
            "Installed from: \(await installSource())",
            "Report made: \(Date().formatted(date: .abbreviated, time: .standard)) (\(zone))",
        ])
    }

    // how the app got onto the phone, in words
    private static func installSource() async -> String {
        #if targetEnvironment(simulator)
        return "the Simulator"
        #else
        if Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil { return "a developer or ad hoc build (Xcode, AltStore or a similar tool)" }
        let result: Result<VerificationResult<AppTransaction>, Error> = await withTimeout(seconds: 3) { try await AppTransaction.shared }
        guard case .success(let verified) = result else { return "unknown (the App Store did not answer)" }
        switch verified.unsafePayloadValue.environment {
        case .production: return "the App Store"
        case .sandbox: return "TestFlight"
        default: return "Xcode"
        }
        #endif
    }

    private static func serverSection(_ app: AppModel, includeServer: Bool) async -> ReportSection {
        guard let session = app.session else { return ReportSection(title: "Server", lines: ["Signed in: no"]) }
        let url = session.serverUrl
        let host = URL(string: url)?.host
        let kind = host.map(addressKind) ?? "unknown address"
        var lines = ["Signed in: yes", "Connection: \(url.lowercased().hasPrefix("https") ? "https" : "http"), \(kind)"]
        if host == DemoLibrary.host { lines.append("Server: the demo library built into the app") }
        if includeServer { lines.append("Address: \(url)") }

        let start = Date()
        let outcome: Result<ServerInfoDto, Error> = await withTimeout(seconds: 6) {
            try await app.client.get("api/Server/server-info-slim")
        }
        switch outcome {
        case .failure(let error):
            lines.append("Kavita: not reached (\(failureName(error)))")
        case .success(let info):
            let millis = Int(Date().timeIntervalSince(start) * 1000)
            lines.append("Kavita version: \(info.kavitaVersion ?? "not reported"), answered in \(millis) ms")
            if let libraries = try? await app.library.libraries() {
                let kinds = Dictionary(grouping: libraries) { String(describing: $0.kind) }
                let detail = kinds.keys.sorted().map { "\($0) \(kinds[$0]?.count ?? 0)" }.joined(separator: ", ")
                lines.append("Libraries: \(libraries.count) (\(detail))")
            }
        }
        return ReportSection(title: "Server", lines: lines)
    }

    private static func failureName(_ error: Error) -> String {
        if error is TimeoutError { return "no answer in 6 s" }
        if case KavitaError.transport(let underlying) = error { return ProblemLog.name(of: underlying) }
        if case KavitaError.http(let code) = error { return "answered \(code)" }
        return String(describing: type(of: error))
    }

    private static func deviceSection(_ fold: FoldState) async -> ReportSection {
        let device = UIDevice.current
        let screen = UIScreen.main
        let bounds = screen.bounds.size
        let traits = UITraitCollection.current
        let process = ProcessInfo.processInfo
        let free = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage).map { Int($0) / MB } ?? 0
        let available = Int(os_proc_available_memory()) / MB
        let thermal: String
        switch process.thermalState {
        case .nominal: thermal = "normal"
        case .fair: thermal = "fair"
        case .serious: thermal = "serious"
        case .critical: thermal = "critical"
        @unknown default: thermal = "unknown"
        }
        return ReportSection(title: "Device", lines: [
            "Phone: \(device.model) (\(machine()))",
            "iOS: \(device.systemVersion) (\(osBuild()))",
            "Processor: \(cpu()), \(process.activeProcessorCount) cores",
            "Screen: \(Int(bounds.width)) x \(Int(bounds.height)) pt, \(Int(screen.scale))x, shortest side \(Int(min(bounds.width, bounds.height))) pt",
            "System: \(traits.userInterfaceStyle == .dark ? "dark" : "light") mode, text size \(device.preferredContentSizeName)",
            "Language: \(Locale.preferredLanguages.joined(separator: ", "))",
            "Memory: \(Int(process.physicalMemory / UInt64(MB))) MB in all\(available > 0 ? "; the app may still use about \(available) MB" : "")",
            "Free storage: \(free) MB",
            "Low Power Mode: \(process.isLowPowerModeEnabled.state), thermal state \(thermal)",
            "Reduce motion: \(UIAccessibility.isReduceMotionEnabled.state), bold text \(UIAccessibility.isBoldTextEnabled.state), VoiceOver \(UIAccessibility.isVoiceOverRunning.state)",
            "Network: \(await networkKind())",
            "Foldable: " + (fold.available ? "yes, hinge at \(Int((fold.angle * 180 / .pi).rounded())) degrees, \(fold.bent ? "bent" : "straight")" : "no"),
        ])
    }

    private static let MB = 1024 * 1024

    private static func machine() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return "\(simulated), Simulator" }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }

    private static func osBuild() -> String {
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("kern.osversion", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    private static func cpu() -> String {
        #if arch(arm64)
        "arm64"
        #else
        "x86_64"
        #endif
    }

    private static func networkKind() async -> String {
        let monitor = NWPathMonitor()
        let path: NWPath? = await withCheckedContinuation { continuation in
            let once = OSAllocatedUnfairLock(initialState: false)
            monitor.pathUpdateHandler = { path in
                if once.withLock({ let was = $0; $0 = true; return was }) { return }
                continuation.resume(returning: path)
            }
            monitor.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
                if once.withLock({ let was = $0; $0 = true; return was }) { return }
                continuation.resume(returning: nil)
            }
        }
        monitor.cancel()
        guard let path, path.status == .satisfied else { return "offline" }
        let kinds = [(NWInterface.InterfaceType.wifi, "Wi-Fi"), (.cellular, "mobile data"), (.wiredEthernet, "ethernet")]
            .filter { path.usesInterfaceType($0.0) }.map(\.1)
        let notes = [path.isExpensive ? "metered" : "not metered"] + (path.isConstrained ? ["Low Data Mode"] : [])
        return "\((kinds.isEmpty ? ["other"] : kinds).joined(separator: " + ")), \(notes.joined(separator: ", "))"
    }

    private static func settingsSection(_ s: SettingsValues) -> ReportSection {
        let vertical: String
        switch s.verticalText {
        case .off: vertical = "vertical text off"
        case .books: vertical = "vertical text on for books that ask for it, English \(s.verticalEnglish.rawValue)"
        case .all: vertical = "vertical text on for all text, English \(s.verticalEnglish.rawValue)"
        }
        let guided = s.guidedView ? "guided view on\(s.outlinePanels ? " with outlines" : "")" : "guided view off"
        let anyOn = s.verticalText != .off || s.guidedView
        return ReportSection(title: "Settings", lines: [
            "Look: \(s.themeMode), accent \(s.accent), true black \(s.amoled.state), corners \(s.cornerStyle), font \(s.appFont), motion \(s.motionStyle), haptics \(s.haptics.state)",
            "Comics: \(s.readingDirection), \(s.readingStyle), detect \(s.autoDirection.state), pages \(s.pageMode), background \(s.readerBackground), "
                + "turn \(s.pageTurn), orientation \(s.readerOrientation), preload \(s.preloadScreens), trim \(s.imageTrim.state), auto contrast \(s.imageAutoContrast.state)",
            "Books: \(s.bookFont)\(s.bookFontFile.isEmpty ? "" : " (imported font)") \(s.bookFontScale)x, weight \(s.bookWeight), theme \(s.bookTheme), "
                + "spacing \(s.bookLineSpacing), margins \(s.bookMargin), justify \(s.bookJustify.state), hyphenate \(s.bookHyphenate.state), "
                + "book styles \(s.bookStyles.state), tabletop \(s.tabletopMode.state), read aloud \(s.ttsSpeed)x",
            "Experimental: \(anyOn ? "ON, " : "none on, ")\(vertical), \(guided)",
            "Other: downloads wifi only \(s.downloadWifiOnly.state), \(s.downloadParallel) at once, smart downloads \(s.smartDownloads.state), "
                + "data saver \(s.dataSaver.state), incognito \(s.incognito.state), queue marks \(s.queueMarks.state), chapter lookup \(s.chapterLookup.state), "
                + "mangadex covers \(s.mangaDexCovers), events \(s.seasonalEvents.state), new chapter notices \(s.notifyNewChapters.state), "
                + "finished download notices \(s.notifyDownloads.state)",
        ])
    }

    private static func dataSection(_ app: AppModel) -> ReportSection {
        let entries = app.downloads.entries
        let done = entries.filter { $0.state == .completed }
        let failed = entries.filter { $0.state == .failed }
        var lines = [
            "Downloads: \(done.count) done (\(Int(done.reduce(Int64(0)) { $0 + $1.bytes }) / MB) MB), "
                + "\(entries.count - done.count - failed.count) waiting or running, \(failed.count) failed",
        ]
        var seen = Set<String>()
        for error in failed.compactMap(\.error).map({ Scrub.text($0, limit: 120) }) where seen.insert(error).inserted && seen.count <= 3 {
            lines.append("Download error: \(error)")
        }
        let outcomes = app.services.accuracy.data.outcomes
        let checked = outcomes.values.reduce(0) { $0 + $1.n }
        if let overall = overallProfile(outcomes) {
            lines.append("Time left: off by about \(overall.0)% (\(overall.1)), \(checked) checked")
        } else {
            lines.append("Time left: still learning (\(checked) checked)")
        }
        lines.append("Waiting to send: \(app.services.markQueue.pending.count) marks, \(app.services.progressQueue.pending.count) reading positions")
        return ReportSection(title: "Data", lines: lines)
    }

    private static func problemSection(_ app: AppModel, includeServer: Bool) -> ReportSection {
        let host = app.session.flatMap { URL(string: $0.serverUrl)?.host }
        func clean(_ text: String) -> String { Scrub.server(text, host: host, includeServer: includeServer) }
        var lines: [String] = []
        for event in ProblemLog.shared.events().reversed() {
            let when = Date(timeIntervalSince1970: event.at)
            lines.append("\(event.kind): \(ago(when)), in version \(event.build)")
            for line in event.text.split(separator: "\n", omittingEmptySubsequences: true) {
                lines.append("    " + clean(Scrub.text(String(line), limit: 300)))
            }
        }
        for problem in ProblemLog.shared.recent().reversed() {
            let times = problem.count > 1 ? " (x\(problem.count))" : ""
            lines.append("Request problem: \(clean(problem.text))\(times), \(ago(problem.at))")
        }
        if lines.isEmpty { lines.append("Nothing recorded: no crash and no failed request since the app started. (iOS reports its own crash records a day or so after they happen.)") }
        return ReportSection(title: "Problems", lines: lines)
    }
}

struct TimeoutError: Error {}

// the result of a call, or a failure if it has not answered in time
func withTimeout<T: Sendable>(seconds: Double, _ work: @escaping @Sendable () async throws -> T) async -> Result<T, Error> {
    await withTaskGroup(of: Result<T, Error>.self) { group in
        group.addTask { do { return .success(try await work()) } catch { return .failure(error) } }
        group.addTask { try? await Task.sleep(for: .seconds(seconds)); return .failure(TimeoutError()) }
        let first = await group.next() ?? .failure(TimeoutError())
        group.cancelAll()
        return first
    }
}

private extension UIDevice {
    var preferredContentSizeName: String {
        let name = UIApplication.shared.preferredContentSizeCategory.rawValue
        return name.replacingOccurrences(of: "UICTContentSizeCategory", with: "")
    }
}
