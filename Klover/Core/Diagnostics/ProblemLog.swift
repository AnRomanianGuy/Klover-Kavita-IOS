import Foundation
import MetricKit

// What went wrong lately, kept on this phone for the diagnostic report: the failed requests of this run in memory, and the
// crashes and hangs in a file, since they have to outlive the process. Nothing in here leaves the phone unless the reader
// copies the report.
nonisolated final class ProblemLog: @unchecked Sendable {
    static let shared = ProblemLog()

    struct Problem: Sendable { var text: String; var count: Int; var at: Date }
    struct Event: Codable, Sendable { var at: Double; var build: String; var kind: String; var text: String }

    private let lock = NSLock()
    private var problems: [Problem] = []
    private let file: URL = {
        let dir = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("events.json")
    }()

    // MARK: requests

    func note(_ text: String) {
        let clean = Scrub.text(text, limit: 160)
        lock.lock(); defer { lock.unlock() }
        if let last = problems.last, last.text == clean {
            problems[problems.count - 1] = Problem(text: clean, count: last.count + 1, at: Date())
            return
        }
        problems.append(Problem(text: clean, count: 1, at: Date()))
        if problems.count > 20 { problems.removeFirst() }
    }

    func recent() -> [Problem] { lock.lock(); defer { lock.unlock() }; return problems }

    // the method and the path with its numbers hidden: no host, no query (that is where an API key can be), no body
    static func describe(_ request: URLRequest) -> String {
        let path = request.url?.path ?? ""
        let hidden = path.replacingOccurrences(of: #"(?<=/)\d+(?=/|$)"#, with: "{n}", options: .regularExpression)
        return "\(request.httpMethod ?? "GET") \(hidden)"
    }

    static func name(of error: URLError) -> String {
        switch error.code {
        case .timedOut: "timed out"
        case .notConnectedToInternet: "no internet"
        case .cannotConnectToHost: "cannot connect to host"
        case .cannotFindHost: "cannot find host"
        case .networkConnectionLost: "connection lost"
        case .secureConnectionFailed: "secure connection failed"
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: "certificate not trusted"
        case .appTransportSecurityRequiresSecureConnection: "blocked by App Transport Security"
        case .dnsLookupFailed: "DNS lookup failed"
        default: "URLError \(error.code.rawValue)"
        }
    }

    // MARK: crashes

    func events() -> [Event] {
        lock.lock(); defer { lock.unlock() }
        return load()
    }

    func record(kind: String, text: String, at: Date = Date(), build: String = ProblemLog.build) {
        lock.lock(); defer { lock.unlock() }
        var all = load()
        all.append(Event(at: at.timeIntervalSince1970, build: build, kind: kind, text: text))
        all = Array(all.sorted { $0.at < $1.at }.suffix(8))
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: file, options: .atomic) }
    }

    private func load() -> [Event] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Event].self, from: data)) ?? []
    }

    static var build: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    // an uncaught exception is written down as it happens; what the system saw (crashes, hangs) arrives from MetricKit on a later launch
    func install() {
        NSSetUncaughtExceptionHandler { exception in
            var text = "\(exception.name.rawValue): \(Scrub.text(exception.reason ?? "", limit: 300))\n"
            text += exception.callStackSymbols.prefix(25).map { "    at \($0.split(separator: " ", omittingEmptySubsequences: true).dropFirst().joined(separator: " "))" }.joined(separator: "\n")
            ProblemLog.shared.record(kind: "Crash", text: text)
        }
        MXMetricManager.shared.add(SystemDiagnostics.shared)
    }
}

// crashes, hangs and runaway work as iOS itself saw them
nonisolated final class SystemDiagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = SystemDiagnostics()

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                var parts: [String] = []
                if let type = crash.exceptionType { parts.append("exception type \(type)") }
                if let signal = crash.signal { parts.append("signal \(signal)") }
                if let reason = crash.terminationReason { parts.append(Scrub.text(reason, limit: 160)) }
                ProblemLog.shared.record(kind: "Crash reported by iOS", text: parts.joined(separator: ", "), at: payload.timeStampEnd, build: crash.applicationVersion)
            }
            for hang in payload.hangDiagnostics ?? [] {
                let seconds = hang.hangDuration.converted(to: .seconds).value
                ProblemLog.shared.record(kind: "Not responding", text: "for \(String(format: "%.1f", seconds)) s", at: payload.timeStampEnd, build: hang.applicationVersion)
            }
            for cpu in payload.cpuExceptionDiagnostics ?? [] {
                ProblemLog.shared.record(kind: "Too much processor use", text: "", at: payload.timeStampEnd, build: cpu.applicationVersion)
            }
            for disk in payload.diskWriteExceptionDiagnostics ?? [] {
                ProblemLog.shared.record(kind: "Too much disk writing", text: "", at: payload.timeStampEnd, build: disk.applicationVersion)
            }
        }
    }
}

// no address survives: a message can quote the url that failed. A decoding error quotes a piece of the reply, which can hold
// a title or a summary, so everything from "JSON input" on is dropped
nonisolated enum Scrub {
    private static let ipv6 = [
        #"\[[0-9a-fA-F:.]*:[0-9a-fA-F:.]*](:\d+)?"#,
        #"(?<![\w:])(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}(?![\w:])"#,
        #"(?<![\w:])[0-9a-fA-F]{0,4}(?::[0-9a-fA-F]{1,4}){0,6}::(?:[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{1,4}){0,6})?(?![\w:])"#,
    ].joined(separator: "|")

    static func text(_ text: String, limit: Int = .max) -> String {
        var clean = text.components(separatedBy: "JSON input")[0]
        clean = clean.replacingOccurrences(of: #"https?://\S+"#, with: "<url>", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b"#, with: "<address>", options: .regularExpression)
        clean = clean.replacingOccurrences(of: ipv6, with: "<address>", options: .regularExpression)
        clean = clean.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return clean.count > limit ? String(clean.prefix(limit)) + "..." : clean
    }

    // a message that quotes the server's name is cleaned unless the address is switched on; other addresses always are
    static func server(_ text: String, host: String?, includeServer: Bool) -> String {
        var clean = text
        if !includeServer, let host, host.count >= 3 {
            clean = clean.replacingOccurrences(of: "(?<![\\w-])" + NSRegularExpression.escapedPattern(for: host) + "(?![\\w-])", with: "<server>", options: [.regularExpression, .caseInsensitive])
        }
        return clean.replacingOccurrences(of: ipv6, with: "<address>", options: .regularExpression)
    }
}
