import SwiftUI

struct RootView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            InstalledAppsView().tabItem {
                Label("本机 App", systemImage: "apps.iphone")
            }.tag(0)
            RetrieveView().tabItem {
                Label("App Store", systemImage: "arrow.down.circle.dotted")
            }.tag(1)
            HistoryView().tabItem {
                Label("历史记录", systemImage: "clock.arrow.circlepath")
            }.tag(2)
            SettingsView().tabItem {
                Label("设置", systemImage: "gearshape")
            }.tag(3)
        }
        .tint(.blue)
    }
}
