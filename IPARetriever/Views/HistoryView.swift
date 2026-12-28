import SwiftUI
import UIKit

struct HistoryView: View {
    @EnvironmentObject var settings: AppSettings
    @StateObject private var vm = HistoryViewModel()
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                if let err = vm.errorMessage {
                    Section { Text(err).font(.footnote).foregroundStyle(.red) }
                }
                let filtered = vm.results.filter { item in
                    search.isEmpty ||
                    (item.appName ?? "").localizedCaseInsensitiveContains(search) ||
                    (item.bundleId ?? "").localizedCaseInsensitiveContains(search)
                }
                ForEach(filtered) { item in
                    ResultCard(result: item, progress: nil) {
                        if let urlStr = item.releaseUrl, let url = URL(string: urlStr) {
                            vm.download(url: url, fileName: item.fileName ?? "\(item.id).ipa")
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { Task { await vm.delete(item) } } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                if filtered.isEmpty && !vm.isLoading {
                    VStack(spacing: 8) {
                        Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
                        Text("暂无记录").font(.headline)
                        Text("提取完成的 IPA 会显示在这里").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 32)
                }
            }
            .searchable(text: $search, prompt: "搜索应用名或 Bundle ID")
            .navigationTitle("历史记录")
            .toolbar {
                Button { Task { await vm.reload() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .refreshable { await vm.reload() }
            .task { await vm.reload() }
            .alert("下载完成", isPresented: Binding(get: { vm.downloaded != nil }, set: { if !$0 { vm.downloaded = nil } })) {
                Button("分享 / 存到文件") { if let d = vm.downloaded { shareFile(d.fileURL) } }
                Button("好", role: .cancel) {}
            } message: {
                if let d = vm.downloaded { Text("\(d.fileName) · \(formatBytes(d.size))") }
            }
        }
    }
}

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published var results: [IPAResult] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var downloaded: DownloadedIPA?
    private let downloader = IPADownloader()
    private let kCache = "ipa_history_cache"

    func reload() async {
        let s = AppSettings()
        guard !s.token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "请先在「设置」填写 GitHub Token"
            return
        }
        isLoading = true; errorMessage = nil
        defer { isLoading = false }
        let svc = GitHubService(settings: s)
        do {
            results = try await svc.fetchRecentResults()
            if let data = try? JSONEncoder().encode(results) { UserDefaults.standard.set(data, forKey: kCache) }
        } catch {
            errorMessage = "加载失败: \(error.localizedDescription)"
            if let data = UserDefaults.standard.data(forKey: kCache),
               let cached = try? JSONDecoder().decode([IPAResult].self, from: data) { results = cached }
        }
    }

    func delete(_ item: IPAResult) async {
        let s = AppSettings()
        let svc = GitHubService(settings: s)
        await svc.deleteRequestCell(id: item.id)
        results.removeAll { $0.id == item.id }
    }

    func download(url: URL, fileName: String) {
        downloader.download(url: url, fileName: fileName, progress: { _ in }, completion: { [weak self] res in
            if case .success(let d) = res { self?.downloaded = d }
            else if case .failure(let e) = res { self?.errorMessage = "下载失败: \(e.localizedDescription)" }
        })
    }
}
