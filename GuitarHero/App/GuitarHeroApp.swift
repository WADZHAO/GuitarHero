import SwiftUI

@main
struct GuitarHeroApp: App {
    init() {
        _ = AppDatabase.shared
        RecordingsCleanup.runAtLaunch()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
