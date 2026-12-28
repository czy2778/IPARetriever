import SwiftUI

struct RootView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            RetrieveView().tabItem {
                Label("提取 IPA", systemImage: "arrow.down.circle.dotted")
            }.tag(0)
            HistoryView().tabItem {
                Label("历史记录", systemImage: "clock.arrow.circlepath")
            }.tag(1)
            SettingsView().tabItem {
                Label("设置", systemImage: "gearshape")
            }.tag(2)
        }
        .tint(.blue)
    }
}
