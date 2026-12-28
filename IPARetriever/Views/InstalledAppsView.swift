import SwiftUI
import UIKit

struct InstalledAppsView: View {
    @EnvironmentObject var settings: AppSettings
    @StateObject private var vm = InstalledAppsViewModel()
    @State private var search = ""
    @State private var showSystem = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    let env = vm.environment
                    Label(env == .jailbroken ? "检测到可读取 App Bundle 的环境，可直接本机打包 IPA" : "当前为 iOS 沙盒：系统禁止读取其它 App 的 Bundle 目录",
                          systemImage: env == .jailbroken ? "checkmark.seal.fill" : "lock.shield")
                        .font(.caption)
                        .foregroundStyle(env == .jailbroken ? .green : .orange)
                }

                if let err = vm.errorMessage {
                    Section { Text(err).font(.footnote).foregroundStyle(.red) }
                }

                let items = vm.apps.filter { app in
                    (showSystem || app.isUserApp) &&
                    (search.isEmpty || app.name.localizedCaseInsensitiveContains(search) || app.bundleId.localizedCaseInsensitiveContains(search))
                }
                ForEach(items) { app in
                    HStack(spacing: 12) {
                        if let icon = app.icon {
                            Image(uiImage: icon).resizable().scaledToFill()
                                .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 10))
                        } else {
                            Image(systemName: "app.badge").frame(width: 46, height: 46)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.headline).lineLimit(1)
                            Text("\(app.bundleId) · \(app.displayVersion)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if vm.exportingID == app.bundleId {
                            ProgressView()
                        } else if vm.environment == .jailbroken {
                            Button("打包") { vm.export(app: app) }.buttonStyle(.bordered).font(.caption)
                        } else {
                            Button("云端提取") { Task { await vm.cloudExtract(app: app) } }
                                .buttonStyle(.bordered).font(.caption)
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "搜索已安装 App")
            .navigationTitle("本机已装 App")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(showSystem ? "仅用户 App" : "含系统 App") { showSystem.toggle() }.font(.caption)
                }
            }
            .refreshable { vm.reload() }
            .task { vm.reload() }
            .alert("IPA 已就绪", isPresented: Binding(get: { vm.exported != nil }, set: { if !$0 { vm.exported = nil } })) {
                Button("分享 / 存到文件") { if let u = vm.exported { shareFile(u) } }
                Button("好", role: .cancel) {}
            } message: {
                if let u = vm.exported { Text(u.lastPathComponent) }
            }
        }
    }
}

@MainActor
final class InstalledAppsViewModel: ObservableObject {
    @Published var apps: [InstalledApp] = []
    @Published var environment: LocalExtractEnvironment = .sandbox
    @Published var exportingID: String?
    @Published var errorMessage: String?
    @Published var exported: URL?
    private var cloudTask: RetrieveViewModel?

    func reload() {
        apps = InstalledAppsService.shared.installedApps()
        environment = LocalExtractEnvironment.detect()
    }

    func export(app: InstalledApp) {
        exportingID = app.bundleId; errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let url = try LocalIPAPacker.pack(app: app)
                Task { @MainActor in
                    self?.exported = url
                    self?.exportingID = nil
                }
            } catch {
                Task { @MainActor in
                    self?.errorMessage = error.localizedDescription
                    self?.exportingID = nil
                }
            }
        }
    }

    func cloudExtract(app: InstalledApp) async {
        let vm = RetrieveViewModel()
        cloudTask = vm
        vm.selectByBundleId(app.bundleId, name: app.name, version: app.displayVersion)
        await vm.startRetrieve()
        if let e = vm.errorMessage { errorMessage = e }
    }
}
