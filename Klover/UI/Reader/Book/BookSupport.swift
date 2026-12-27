import SwiftUI

enum BookPosition {
    case start, end
    case fraction(Double)
    case offset(Int)
    case anchor(String)
    case scrollId(String)
}

struct SearchHit: Identifiable, Equatable {
    let id = UUID()
    let section: Int
    let index: Int        // the n-th match in its section
    let snippet: String
    let query: String
}

struct SelectionInfo: Equatable {
    var from: Int
    var until: Int
    var text: String
    var rect: CGRect
}

// What the pages look like: the reader's settings and the room the bars and the screen's corners take.
struct BookStyle: Equatable {
    var values: SettingsValues
    var insets: UIEdgeInsets
    // what the "App" theme resolved to, so a switch between Light and Dark counts as a change of style
    var appearance: UIUserInterfaceStyle

    init(values: SettingsValues, insets: UIEdgeInsets) {
        self.values = values
        self.insets = insets
        appearance = BookPalette.appearance(values.themeMode)
    }
    var palette: BookPalette { BookPalette(values: values) }
}

// fonts the reader added to the app, by file name
nonisolated enum CustomFonts {
    static var directory: URL {
        let d = URL.applicationSupportDirectory.appendingPathComponent("fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func url(for name: String) -> URL? {
        let u = directory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    static var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted() }
}

func mimeForBookFile(_ file: String) -> String {
    switch (file as NSString).pathExtension.lowercased() {
    case "png": "image/png"
    case "jpg", "jpeg": "image/jpeg"
    case "gif": "image/gif"
    case "webp": "image/webp"
    case "svg": "image/svg+xml"
    case "css": "text/css"
    case "ttf": "font/ttf"
    case "otf": "font/otf"
    case "woff": "font/woff"
    case "woff2": "font/woff2"
    case "xhtml", "html", "htm": "text/html"
    default: "application/octet-stream"
    }
}
