import SwiftUI

// Loads through the shared pipeline and cross-fades in. maxPixel keeps grid covers small in memory.
struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    var maxPixel: CGFloat? = 600
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .animation(.easeOut(duration: 0.18), value: image != nil)
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await ImagePipeline.shared.image(for: url, maxPixel: maxPixel)
        }
    }
}

// A book cover the way Books and TV draw one: continuous corners, a soft shadow and a hairline edge for pale art.
// A made-up cover stands in when there is none, when it is only a page of text or manga panels (if those switches are
// on), or when data saver has not been asked to load it.
struct CoverView: View {
    @Environment(AppSettings.self) private var settings
    let url: URL?
    var title: String = ""
    var radius: CGFloat?
    // the small ones in lists have a lighter shadow
    var shadow: CGFloat = 8

    @State private var image: UIImage?
    @State private var verdict = CoverVerdict(textPage: false, mangaPage: false)
    @State private var failed = false

    var body: some View {
        let corner = radius ?? settings.coverRadius
        let saving = settings.v.dataSaver && url != nil && !CoverReveal.shared.isRevealed(url)
        let useMade = url == nil || failed || saving
            || (settings.v.textCoverPlaceholder && verdict.textPage) || (settings.v.mangaPageCovers && verdict.mangaPage)
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                if useMade {
                    PlaceholderCover(title: title)
                } else if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                } else {
                    Rectangle().fill(Color(.secondarySystemFill))
                }
            }
            .animation(.easeOut(duration: 0.18), value: image != nil)
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.22), radius: shadow, y: shadow / 2)
            .accessibilityLabel(title)
            .task(id: "\(url?.absoluteString ?? "")-\(saving)") {
                image = nil
                failed = false
                verdict = CoverVerdict(textPage: false, mangaPage: false)
                guard let url, !saving else { return }
                if let result = await ImagePipeline.shared.cover(for: url, maxPixel: 600) {
                    image = result.image
                    verdict = result.verdict
                } else {
                    failed = true
                }
            }
    }
}

// A cover that fills whatever frame it is given (the big cards), with the same made-up stand-ins as CoverView.
struct CoverFill: View {
    @Environment(AppSettings.self) private var settings
    let url: URL?
    var title = ""
    @State private var image: UIImage?
    @State private var verdict = CoverVerdict(textPage: false, mangaPage: false)
    @State private var failed = false

    var body: some View {
        let saving = settings.v.dataSaver && url != nil && !CoverReveal.shared.isRevealed(url)
        let useMade = url == nil || failed || saving
            || (settings.v.textCoverPlaceholder && verdict.textPage) || (settings.v.mangaPageCovers && verdict.mangaPage)
        Group {
            if useMade { PlaceholderCover(title: title) }
            else if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Rectangle().fill(Color(.secondarySystemFill)) }
        }
        .frame(width: 220, height: 300)
        .clipped()
        .task(id: "\(url?.absoluteString ?? "")-\(saving)") {
            image = nil; failed = false
            verdict = CoverVerdict(textPage: false, mangaPage: false)
            guard let url, !saving else { return }
            if let result = await ImagePipeline.shared.cover(for: url, maxPixel: 900) { image = result.image; verdict = result.verdict } else { failed = true }
        }
    }
}
