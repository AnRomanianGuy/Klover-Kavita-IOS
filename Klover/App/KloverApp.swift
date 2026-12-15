import CoreText
import SwiftUI

@main
struct KloverApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() {
        URLProtocol.registerClass(DemoURLProtocol.self)
        NewChapterJob.register(NewChapterJob.shared)
        // OpenDyslexic ships with the app; the settings previews use it by name
        for url in Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.settings)
                .appStyle(model.settings)
                .task { NewChapterJob.shared.attach(model); NewChapterJob.shared.schedule() }
                .onChange(of: phase) { _, new in
                    if new == .background { NewChapterJob.shared.schedule(); model.services.flush() }
                    if new == .active { model.services.progressQueue.nudge(); model.services.markQueue.nudge(); model.services.tracker.nudge() }
                }
        }
    }
}
