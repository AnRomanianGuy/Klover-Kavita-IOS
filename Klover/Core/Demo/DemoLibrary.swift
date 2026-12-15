import UIKit

// A small Kavita that lives inside the app, for trying Klover without a server (and for App Review). It answers the same
// requests, with the same shapes, as a real one, and draws its own covers, pages, PDF and book. Ported from the fake server
// used to test the Android app.
nonisolated enum DemoLibrary {
    static let host = "demo.klover.app"
    static let apiKey = "demo-key"
    static let username = "demo"
    static let password = "demo"

    struct Reply { var status = 200; var body = Data(); var type = "application/json"; var headers: [String: String] = [:] }

    // MARK: data

    private static let names = [
        "Clover Fields", "Moonlit Archive", "Paper Lanterns", "The Last Lighthouse", "Ink & Ember",
        "Northern Rails", "Glass Orchard", "Tidewater", "Saffron Skies", "Quiet Machines",
        "The Cartographer's Dog", "Violet Hours", "Hollow Crown", "Salt & Thread", "Neon Parish",
        "Fox Mountain", "Dust Choir", "Cinder Atlas", "Kitchen Gods", "Orbit Cafe",
        "Winter Telegraph", "Bright Machinery", "Lost Property", "Paper Moons", "Harbor Lights",
        "Velvet Static", "The Long Thaw", "Wildflower Protocol", "Iron Garden", "Blue Hour",
    ]
    private static let libraries: [[String: Any]] = [["id": 1, "name": "Manga", "type": 0], ["id": 2, "name": "Comics", "type": 1], ["id": 3, "name": "Books", "type": 2]]
    private static let palette: [(CGFloat, CGFloat, CGFloat)] = [(46, 125, 80), (36, 99, 140), (150, 70, 90), (190, 120, 40), (95, 80, 160), (40, 130, 130)]
    private static let genres: [(Int, String)] = [(1, "Slice of Life"), (2, "Drama"), (3, "Fantasy"), (4, "Mystery"), (5, "Sci-Fi"), (6, "Comedy")]
    private static let tags: [(Int, String)] = [(1, "Cozy"), (2, "Farming"), (3, "Found Family"), (4, "Winter")]
    private static let people: [(Int, String, Int)] = [(1, "A. Fieldhouse", 3), (2, "M. Clover", 3), (3, "R. Vale", 8)]
    private static let personFields = [3: 17, 8: 12]

    private static let pdfSeries = 31, epubSeries = 32, webtoon = 33, omnibus = 34, styleTest = 35
    private static let volumes = 3, chaptersPerVolume = 2
    // each volume of the omnibus is one file holding three chapters, whose pages are named like ch001_001.png
    private static let omnibusChapterPages = 4
    private static func perVolume(_ s: Int) -> Int { s == omnibus || s == styleTest ? 1 : chaptersPerVolume }

    private struct Series { var id: Int; var name: String; var format: Int; var library: Int }

    private static let series: [Series] = {
        var out = names.enumerated().map { Series(id: $0.offset + 1, name: $0.element, format: 1, library: ($0.offset + 1) % 3 != 0 ? 1 : 2) }
        out.append(Series(id: pdfSeries, name: "Field Notes", format: 4, library: 3))
        out.append(Series(id: epubSeries, name: "The Clover Almanac", format: 3, library: 3))
        out.append(Series(id: webtoon, name: "Tower of Dawn", format: 1, library: 2))
        out.append(Series(id: omnibus, name: "Lantern Festival", format: 1, library: 1))
        out.append(Series(id: styleTest, name: "Style Test (EPUB)", format: 3, library: 3))
        return out
    }()

    private static func find(_ id: Int) -> Series { series.first { $0.id == id } ?? series[0] }
    private static func libraryName(_ id: Int) -> String { ["Manga", "Comics", "Books"][min(max(id, 1), 3) - 1] }
    private static func pages(for s: Int) -> Int { s == styleTest ? StyleTestBook.titles.count : s == webtoon || s == omnibus ? 12 : (find(s).format == 4 ? 8 : (find(s).format == 3 ? 6 : 10)) }
    private static func chapterId(_ s: Int, _ v: Int, _ c: Int) -> Int { 10000 + s * 100 + v * 10 + c }
    private static func decode(_ cid: Int) -> (Int, Int, Int) { let n = cid - 10000; return (n / 100, (n % 100) / 10, n % 10) }

    // MARK: what the reader has done (kept between launches)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var progress: [Int: Int] = load("demo.progress")
    nonisolated(unsafe) private static var scroll: [Int: String] = [:]
    nonisolated(unsafe) private static var want: Set<Int> = Set((UserDefaults.standard.array(forKey: "demo.want") as? [Int]) ?? [5, 12])

    private static func load(_ key: String) -> [Int: Int] {
        ((UserDefaults.standard.dictionary(forKey: key) as? [String: Int]) ?? [:]).reduce(into: [:]) { if let k = Int($1.key) { $0[k] = $1.value } }
    }

    private static func save() {
        UserDefaults.standard.set(progress.reduce(into: [String: Int]()) { $0[String($1.key)] = $1.value }, forKey: "demo.progress")
        UserDefaults.standard.set(Array(want), forKey: "demo.want")
    }

    private static func read(_ cid: Int) -> Int { lock.lock(); defer { lock.unlock() }; return progress[cid] ?? 0 }
    private static func setRead(_ cid: Int, _ page: Int?) {
        lock.lock(); defer { lock.unlock() }
        if let page { progress[cid] = page } else { progress[cid] = nil }
        save()
    }

    // MARK: shapes

    private static func genreSet(_ s: Int) -> Set<Int> { [1 + s % 6, 1 + (s * 2) % 6] }
    private static func tagSet(_ s: Int) -> Set<Int> { [1 + s % 4] }
    private static func peopleSet(_ s: Int) -> Set<Int> { s % 3 == 0 ? [1 + s % 2, 3] : [1 + s % 2] }
    private static func rating(_ s: Int) -> Int { s % 6 }
    private static func status(_ s: Int) -> Int { s % 3 }

    private static func seriesDto(_ s: Series) -> [String: Any] {
        let read = (1...volumes).flatMap { v in (1...perVolume(s.id)).map { read(chapterId(s.id, v, $0)) } }.reduce(0, +)
        return ["id": s.id, "name": s.name, "originalName": s.name, "localizedName": s.name, "sortName": s.name,
                "pages": pages(for: s.id) * volumes * perVolume(s.id), "pagesRead": read, "format": s.format, "libraryId": s.library,
                "libraryName": libraryName(s.library), "userRating": 0, "lastChapterAddedUtc": "2026-10-20T10:00:00Z"]
    }

    private static func chapterDto(_ s: Int, _ v: Int, _ c: Int) -> [String: Any] {
        let cid = chapterId(s, v, c), n = v * perVolume(s) + c
        return ["id": cid, "range": "\(n)", "number": "\(n)", "minNumber": n, "maxNumber": n, "pages": pages(for: s), "pagesRead": read(cid),
                "isSpecial": false, "title": "Chapter \(n)", "titleName": "", "summary": "", "volumeId": s * 100 + v,
                "files": [["id": cid, "filePath": "/library/\(find(s).name)/v\(v).cbz", "pages": pages(for: s), "bytes": 1, "format": find(s).format]]]
    }

    private static func detail(_ s: Int) -> [String: Any] {
        let vols: [[String: Any]] = (1...volumes).map { v in
            let chs = (1...perVolume(s)).map { chapterDto(s, v, $0) }
            return ["id": s * 100 + v, "minNumber": v, "maxNumber": v, "name": "\(v)", "number": v, "pages": pages(for: s) * perVolume(s),
                    "pagesRead": chs.reduce(0) { $0 + (($1["pagesRead"] as? Int) ?? 0) }, "seriesId": s, "chapters": chs]
        }
        return ["specials": [], "chapters": [], "volumes": vols, "storylineChapters": [], "libraryType": 0, "unreadCount": 0, "totalCount": volumes * perVolume(s)]
    }

    private static func continuePoint(_ s: Int) -> [String: Any] {
        for v in 1...volumes { for c in 1...perVolume(s) where read(chapterId(s, v, c)) < pages(for: s) - 1 { return chapterDto(s, v, c) } }
        return chapterDto(s, 1, 1)
    }

    private static func matches(_ item: Series, _ st: [String: Any]) -> Bool {
        let field = (st["field"] as? Int) ?? 0, value = (st["value"] as? String) ?? ""
        let ids = Set(value.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
        let s = item.id
        switch field {
        case 19: return String(item.library) == value
        case 1: return item.name.lowercased().contains(value.lowercased())
        case 2: return ids.contains(status(s))
        case 18: return !genreSet(s).isDisjoint(with: ids)
        case 6: return !tagSet(s).isDisjoint(with: ids)
        case 17, 12:
            let roles = personFields.filter { $0.value == field }.map(\.key)
            return peopleSet(s).contains { ids.contains($0) && roles.contains(people[$0 - 1].2) }
        case 20: return value == "0" ? ((seriesDto(item)["pagesRead"] as? Int) ?? 0) == 0 : true
        case 5: return rating(s) >= (Int(value) ?? 0)
        default: return true
        }
    }

    private static func paged(_ items: [[String: Any]], _ q: [String: String]) -> Reply {
        let page = Int(q["pageNumber"] ?? "1") ?? 1, size = max(Int(q["pageSize"] ?? "30") ?? 30, 1)
        let pages = max(1, (items.count + size - 1) / size)
        let chunk = Array(items.dropFirst((page - 1) * size).prefix(size))
        let header = json(["currentPage": page, "itemsPerPage": size, "totalItems": items.count, "totalPages": pages])
        return json(chunk, headers: ["Pagination": String(data: header.body, encoding: .utf8) ?? ""])
    }

    private static func json(_ object: Any, status: Int = 200, headers: [String: String] = [:]) -> Reply {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed])) ?? Data("null".utf8)
        return Reply(status: status, body: data, type: "application/json", headers: headers)
    }

    private static func text(_ s: String, type: String = "text/plain; charset=utf-8") -> Reply { Reply(body: Data(s.utf8), type: type) }

    private static func user() -> [String: Any] {
        ["id": 1, "username": username, "email": "demo@example.com", "token": "demo-token", "refreshToken": "demo-refresh", "apiKey": apiKey, "kavitaVersion": "0.8.7.0"]
    }

    // MARK: routing

    static func respond(method: String, path: String, query q: [String: String], body: Data?) -> Reply {
        let b = (body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        let g = { (k: String) in Int(q[k] ?? "0") ?? 0 }
        let p = path
        if method == "POST" {
            switch p {
            case "/api/Account/login":
                let ok = (b["apiKey"] as? String) == apiKey || ((b["username"] as? String)?.lowercased() == username && (b["password"] as? String) == password)
                return ok ? json(user()) : text("Invalid username or password", type: "text/plain")
            case "/api/Plugin/authenticate": return q["apiKey"] == apiKey ? json(user()) : Reply(status: 401)
            case "/api/Account/refresh-token": return json(["token": "demo-token", "refreshToken": "demo-refresh"])
            case "/api/Series/on-deck":
                let items = [3, 7, 1, 12, 5].map { seriesDto(find($0)) }
                return paged(items, q)
            case "/api/Series/recently-updated-series":
                return json([9, 4, 15, 2, 21, 8].map { s in
                    ["seriesName": find(s).name, "seriesId": s, "libraryId": find(s).library, "libraryType": 0, "chapterId": chapterId(s, 3, 2), "volumeId": s * 100 + 3, "id": s, "format": 1, "count": 1 + s % 3] as [String: Any]
                })
            case "/api/Series/recently-added-v2": return paged(stride(from: 33, to: 23, by: -1).map { seriesDto(find($0)) }, q)
            case "/api/want-to-read/v2", "/api/Series/all-v2":
                var items = (p.contains("want") ? series.filter { want.contains($0.id) } : series)
                for st in (b["statements"] as? [[String: Any]]) ?? [] { items = items.filter { matches($0, st) } }
                let so = b["sortOptions"] as? [String: Any]
                let ascending = (so?["isAscending"] as? Bool) ?? true
                if ((so?["sortField"] as? Int) ?? 1) == 1 { items.sort { ascending ? $0.name < $1.name : $0.name > $1.name } }
                else { items.sort { ascending ? $0.id < $1.id : $0.id > $1.id } }
                return paged(items.map(seriesDto), q)
            case "/api/want-to-read/add-series", "/api/want-to-read/remove-series":
                lock.lock()
                for id in (b["seriesIds"] as? [Int]) ?? [] { if p.hasSuffix("add-series") { want.insert(id) } else { want.remove(id) } }
                save(); lock.unlock()
                return Reply()
            case "/api/Reader/mark-read", "/api/Reader/mark-unread":
                let s = (b["seriesId"] as? Int) ?? 0
                for v in 1...volumes { for c in 1...perVolume(s) { setRead(chapterId(s, v, c), p.hasSuffix("mark-read") ? pages(for: s) : nil) } }
                return Reply()
            case "/api/Reader/mark-volume-read", "/api/Reader/mark-volume-unread":
                let s = (b["seriesId"] as? Int) ?? 0, v = ((b["volumeId"] as? Int) ?? 0) % 100
                for c in 1...perVolume(s) { setRead(chapterId(s, v, c), p.hasSuffix("-read") ? pages(for: s) : nil) }
                return Reply()
            case "/api/Reader/mark-chapter-read": setRead((b["chapterId"] as? Int) ?? 0, pages(for: (b["seriesId"] as? Int) ?? 1)); return Reply()
            case "/api/Reader/mark-multiple-unread": for id in (b["chapterIds"] as? [Int]) ?? [] { setRead(id, nil) }; return Reply()
            case "/api/Reader/progress":
                let cid = (b["chapterId"] as? Int) ?? 0
                setRead(cid, (b["pageNum"] as? Int) ?? 0)
                lock.lock(); scroll[cid] = b["bookScrollId"] as? String; lock.unlock()
                return Reply()
            default: return Reply(status: 404)
            }
        }
        switch p {
        case "/api/want-to-read": return text(want.contains(g("seriesId")) ? "true" : "false")
        case "/api/Server/server-info-slim": return json(["kavitaVersion": "0.8.7.0", "installId": "demo-install"])
        case "/api/Metadata/genres": return json(genres.map { ["id": $0.0, "title": $0.1] as [String: Any] })
        case "/api/Metadata/tags": return json(tags.map { ["id": $0.0, "title": $0.1] as [String: Any] })
        case "/api/Search/search":
            let needle = (q["queryString"] ?? "").lowercased()
            return json([
                "series": series.filter { $0.name.lowercased().contains(needle) }.prefix(6).map { ["seriesId": $0.id, "name": $0.name, "libraryId": $0.library, "libraryName": libraryName($0.library)] as [String: Any] },
                "genres": genres.filter { $0.1.lowercased().contains(needle) }.map { ["id": $0.0, "title": $0.1] as [String: Any] },
                "tags": tags.filter { $0.1.lowercased().contains(needle) }.map { ["id": $0.0, "title": $0.1] as [String: Any] },
                "persons": people.filter { $0.1.lowercased().contains(needle) }.map { ["id": $0.0, "name": $0.1, "role": $0.2] as [String: Any] },
                "collections": [], "readingLists": [], "libraries": [], "files": [], "chapters": [], "bookmarks": [],
            ])
        case "/api/Library/libraries": return json(libraries)
        case "/api/Series/metadata":
            let s = g("seriesId")
            return json(["summary": "<p>A quiet story about <b>patience</b>, soil and the plants nobody notices.</p><p>Spread over six volumes, it follows a family of farmers through four seasons &amp; one very long winter. Critics call it <i>gentle but devastating</i>.</p>",
                         "genres": genres.filter { genreSet(s).contains($0.0) }.map { ["id": $0.0, "title": $0.1] as [String: Any] },
                         "tags": tags.filter { tagSet(s).contains($0.0) }.map { ["id": $0.0, "title": $0.1] as [String: Any] },
                         "writers": people.filter { peopleSet(s).contains($0.0) && $0.2 == 3 }.map { ["id": $0.0, "name": $0.1] as [String: Any] },
                         "releaseYear": 2019 + s % 6, "publicationStatus": status(s), "seriesId": s, "language": ""] as [String: Any])
        case "/api/Series/series-detail": return json(detail(g("seriesId")))
        case "/api/Series/chapter": return json(["id": g("chapterId"), "pages": pages(for: decode(g("chapterId")).0), "wordCount": 4200])
        case "/api/Reader/continue-point": return json(continuePoint(g("seriesId")))
        case "/api/Reader/get-progress":
            let cid = g("chapterId"), (s, v, _) = decode(cid)
            lock.lock(); let place = scroll[cid]; lock.unlock()
            var out: [String: Any] = ["volumeId": s * 100 + v, "chapterId": cid, "pageNum": read(cid), "seriesId": s, "libraryId": find(s).library]
            if let place { out["bookScrollId"] = place }
            return json(out)
        case "/api/Reader/next-chapter", "/api/Reader/prev-chapter":
            let (s, v, c) = decode(g("currentChapterId"))
            if p.hasSuffix("next-chapter") {
                return text(String(c < perVolume(s) ? chapterId(s, v, c + 1) : (v < volumes ? chapterId(s, v + 1, 1) : -1)))
            }
            return text(String(c > 1 ? chapterId(s, v, c - 1) : (v > 1 ? chapterId(s, v - 1, perVolume(s)) : -1)))
        case "/api/Reader/chapter-info":
            let cid = g("chapterId"), (s, v, c) = decode(cid)
            let dims: [[String: Any]] = (0..<pages(for: s)).map { i in
                ["width": 800, "height": s == webtoon ? 2400 : 1200, "pageNumber": i, "fileName": s == omnibus ? String(format: "ch%03d_%03d.png", (v - 1) * 3 + i / omnibusChapterPages + 1, i + 1) : "\(i).png", "isWide": false]
            }
            return json(["chapterNumber": "\(v * perVolume(s) + c)", "volumeNumber": "\(v)", "volumeId": s * 100 + v, "seriesName": find(s).name,
                         "seriesFormat": find(s).format, "seriesId": s, "libraryId": find(s).library, "libraryType": [0, 1, 2][find(s).library - 1],
                         "chapterTitle": "", "pages": pages(for: s), "fileName": "v\(v).cbz", "isSpecial": false, "title": "Chapter \(v * perVolume(s) + c)",
                         "pageDimensions": dims, "doublePairs": [String: Any]()] as [String: Any])
        case "/api/Image/series-cover": return png(cover(seed: g("seriesId"), label: find(g("seriesId")).name))
        case "/api/Image/volume-cover": return png(cover(seed: g("volumeId"), label: "Vol \(g("volumeId") % 100)"))
        case "/api/Image/chapter-cover": return png(cover(seed: g("chapterId"), label: "Ch \(g("chapterId") % 100)"))
        case "/api/Reader/pdf": return Reply(body: pdf(title: find(decode(g("chapterId")).0).name), type: "application/pdf")
        case "/api/Reader/image":
            let (s, v, c) = decode(g("chapterId"))
            return png(s == webtoon ? strip(page: g("page")) : comicPage(series: s, v: v, c: c, page: g("page")))
        default: break
        }
        if let m = p.range(of: #"^/api/Series/(\d+)$"#, options: .regularExpression) { return json(seriesDto(find(Int(p[m].split(separator: "/").last ?? "1") ?? 1))) }
        let lower = p.lowercased()
        if lower.hasSuffix("/book-page"), let id = bookId(lower) {
            if decode(id).0 == styleTest { return text(StyleTestBook.html(cid: id, page: g("page"), host: host, key: apiKey)) }
            return text(bookHTML(cid: id, page: g("page")))
        }
        if lower.hasSuffix("/chapters"), let id = bookId(lower) {
            let titles = decode(id).0 == styleTest ? StyleTestBook.titles : (0..<6).map(sectionTitle)
            return json(titles.enumerated().map { ["title": $0.element, "part": "", "page": $0.offset, "children": []] as [String: Any] })
        }
        if lower.hasSuffix("/book-resources") {
            let file = q["file"] ?? ""
            if file == "logo.svg" { return Reply(body: Data(StyleTestBook.logoSVG.utf8), type: "image/svg+xml") }
            let n = Int(file.filter(\.isNumber)) ?? 0
            return png(cover(seed: n + 2, label: "Figure \(n + 1)", size: CGSize(width: 900, height: 520)))
        }
        return Reply(status: 404)
    }

    private static func bookId(_ lowerPath: String) -> Int? {
        let parts = lowerPath.split(separator: "/")
        guard parts.count >= 3, parts[1] == "book" else { return nil }
        return Int(parts[2])
    }

    // MARK: the book

    private static func sectionTitle(_ i: Int) -> String { ["The Patient Plant", "Soil and Season", "What the Roots Know", "Winter Fields", "Spring Again", "The Long Harvest"][i % 6] }

    private static func bookHTML(cid: Int, page: Int) -> String {
        let lorem = "Clover grows low and spreads wide, taking whatever light the taller plants leave behind. Farmers once sowed it between rows of wheat, not for the harvest but for the soil it gave back. Every season the roots drew nitrogen from the air and left it in the ground, quietly, without being asked. "
        func paras(_ n: Int) -> String { (0..<n).map { "<p>\(lorem)\($0 % 2 == 0 ? lorem : "")</p>" }.joined() }
        let next = page < 5 ? "<a kavita-page=\"\(page + 1)\" href=\"javascript:void(0)\">Continue to section \(page + 2)</a>" : "The end."
        return """
        <style>.reading-section p{margin:0 0 1em 0;text-align:justify} .reading-section h1{font-size:1.6em;margin:.2em 0 .6em} .reading-section .cap{font-style:italic;opacity:.7;text-align:center}</style>
        <div class="chapter"><h1>Section \(page + 1): \(sectionTitle(page))</h1>
        \(paras(4))
        <h2>What grows here</h2>
        <ul><li>White clover, for the bees</li><li>Red clover, for the soil</li><li>Crimson clover, for the colour</li></ul>
        <blockquote><p>A field is a patient thing; it keeps what it is given.</p></blockquote>
        <p><img src="/api/book/\(cid)/book-resources?file=fig\(page).png" alt="figure"></p><p class="cap">Figure \(page + 1). A clover field at dusk.</p>
        \(paras(3))
        <p>The old farmers wrote notes in margins.<a href="#note\(page)" epub:type="noteref"><sup>1</sup></a></p>
        \(paras(2))
        <p id="note\(page)">Note: a rotation of clover every third year restored a field better than any purchased feed.</p>
        <p>\(next)</p></div>
        """
    }

    // MARK: drawing

    private static func png(_ data: Data) -> Reply { Reply(body: data, type: "image/png") }

    private static func colour(_ c: (CGFloat, CGFloat, CGFloat), _ k: CGFloat = 1) -> UIColor { UIColor(red: c.0 * k / 255, green: c.1 * k / 255, blue: c.2 * k / 255, alpha: 1) }

    private static func renderer(_ size: CGSize) -> UIGraphicsImageRenderer {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f)
    }

    private static func gradient(_ ctx: CGContext, _ a: UIColor, _ b: UIColor, in rect: CGRect) {
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
    }

    private static func centred(_ s: String, in rect: CGRect, size: CGFloat, color: UIColor, weight: UIFont.Weight = .semibold) {
        let style = NSMutableParagraphStyle(); style.alignment = .center
        (s as NSString).draw(in: rect, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
    }

    private static func cover(seed: Int, label: String, size: CGSize = CGSize(width: 400, height: 600)) -> Data {
        let base = palette[seed % palette.count]
        return renderer(size).pngData { rc in
            let ctx = rc.cgContext, r = CGRect(origin: .zero, size: size)
            gradient(ctx, colour(base), colour(base, 0.45), in: r)
            UIColor.white.setStroke()
            ctx.setLineWidth(6)
            ctx.strokeEllipse(in: CGRect(x: size.width * 0.15, y: size.height * 0.12, width: size.width * 0.7, height: size.height * 0.4))
            centred(label, in: CGRect(x: 24, y: size.height * 0.6, width: size.width - 48, height: size.height * 0.35), size: size.width * 0.11, color: .white)
        }
    }

    private static func comicPage(series s: Int, v: Int, c: Int, page: Int) -> Data {
        let size = CGSize(width: 800, height: 1200)
        return renderer(size).pngData { rc in
            let shade: CGFloat = page % 2 == 0 ? 245 : 236
            UIColor(red: shade / 255, green: shade / 255, blue: (shade - 6) / 255, alpha: 1).setFill()
            rc.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.12, alpha: 1).setStroke()
            rc.cgContext.setLineWidth(4)
            rc.cgContext.stroke(CGRect(x: 20, y: 20, width: size.width - 40, height: size.height - 40))
            ("\(find(s).name)  v\(v) c\(c)" as NSString).draw(at: CGPoint(x: 60, y: 50), withAttributes: [.font: UIFont.systemFont(ofSize: 36), .foregroundColor: UIColor(white: 0.25, alpha: 1)])
            centred("\(page + 1)", in: CGRect(x: 0, y: 330, width: size.width, height: 460), size: 360, color: colour(palette[(s + page) % palette.count]), weight: .bold)
            ((page % 2 == 1 ? "left" : "right") as NSString).draw(at: CGPoint(x: 60, y: size.height - 100), withAttributes: [.font: UIFont.systemFont(ofSize: 44), .foregroundColor: UIColor(white: 0.35, alpha: 1)])
        }
    }

    // one piece of a webtoon: its colour runs into the next piece's, so no seam shows
    private static func strip(page: Int) -> Data {
        let size = CGSize(width: 800, height: 2400)
        return renderer(size).pngData { rc in
            gradient(rc.cgContext, colour(palette[page % palette.count]), colour(palette[(page + 1) % palette.count]), in: CGRect(origin: .zero, size: size))
            centred("\(page + 1)", in: CGRect(x: 0, y: 900, width: size.width, height: 500), size: 420, color: UIColor.white.withAlphaComponent(0.55), weight: .bold)
        }
    }

    private static func pdf(title: String) -> Data {
        let portrait = CGRect(x: 0, y: 0, width: 595, height: 842), landscape = CGRect(x: 0, y: 0, width: 842, height: 595)
        return UIGraphicsPDFRenderer(bounds: portrait).pdfData { ctx in
            for i in 0..<8 {
                let r = i == 3 ? landscape : portrait
                ctx.beginPage(withBounds: r, pageInfo: [:])
                UIColor(white: 0.1, alpha: 1).setStroke()
                ctx.cgContext.stroke(r.insetBy(dx: 20, dy: 20))
                ("\(title) · page \(i + 1)" as NSString).draw(at: CGPoint(x: 42, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 24), .foregroundColor: UIColor(white: 0.3, alpha: 1)])
                centred("\(i + 1)", in: CGRect(x: 0, y: r.height / 2 - 150, width: r.width, height: 300), size: 260, color: colour(palette[i % palette.count]), weight: .bold)
            }
        }
    }
}

// Answers requests for the demo host inside the app: no network is used.
nonisolated final class DemoURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == DemoLibrary.host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return }
        var query: [String: String] = [:]
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.forEach { query[$0.name] = $0.value ?? "" }
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(); var buffer = [UInt8](repeating: 0, count: 8192)
            while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
            body = data
        }
        let reply = DemoLibrary.respond(method: request.httpMethod ?? "GET", path: url.path, query: query, body: body)
        var headers = reply.headers
        headers["Content-Type"] = reply.type
        headers["Content-Length"] = String(reply.body.count)
        if let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: headers) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    // every session the app makes answers for the demo host; the shared one is registered at launch
    static func install(in config: URLSessionConfiguration) {
        config.protocolClasses = [DemoURLProtocol.self] + (config.protocolClasses ?? [])
    }
}
