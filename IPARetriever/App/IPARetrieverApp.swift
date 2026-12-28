import SwiftUI

@main
struct IPARetrieverApp: App {
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .preferredColorScheme(settings.forceDark ? .dark : nil)
        }
    }
}
