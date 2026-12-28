import Foundation
import SwiftUI

@MainActor
final class RetrieveViewModel: ObservableObject {
    @Published var query = ""
    @Published var country = "cn"
    @Published var directURL = ""
    @Published var matches: [AppStoreApp] = []
    @Published var selectedApp: AppStoreApp?
    @Published var isSearching = false
    @Published var isSubmitting = false
    @Published var activeResult: IPAResult?
    @Published var errorMessage: String?
    @Published var downloadProgress: Double?
    @Published var downloaded: DownloadedIPA?

    private var settings = AppSettings()
    private var service: GitHubService?
    private let downloader = IPADownloader()
    private var pollTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private let kActiveID = "ipa_active_id"

    private func ensureService() -> GitHubService? {
        let s = GitHubService(settings: settings)
        service = s
        return s
    }

    func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true; errorMessage = nil
        defer { isSearching = false }
        guard let svc = ensureService() else { return }
        do {
            if let id = extractTrackID(q), let app = try await svc.lookupApp(trackId: id, country: country) {
                matches = [app]; selectedApp = app
            } else {
                matches = try await svc.searchApps(q, country: country)
                if matches.count == 1 { selectedApp = matches[0] }
            }
            if matches.isEmpty { errorMessage = "没有找到匹配的 App Store 应用" }
        } catch {
            errorMessage = "搜索失败: \(error.localizedDescription)"
        }
    }

    func select(app: AppStoreApp) {
        selectedApp = app
        query = app.trackName
        errorMessage = nil
    }

    func selectByBundleId(_ bundleId: String, name: String, version: String) {
        selectedApp = AppStoreApp(trackId: "", trackName: name, bundleId: bundleId,
                                  version: version, sellerName: "", artworkUrl: "",
                                  country: country, trackViewUrl: "")
        query = bundleId
        errorMessage = nil
    }

    func startRetrieve() async {
        guard let app = selectedApp else { return }
        guard !settings.hasToken else {
            await submit(app: app)
            return
        }
        errorMessage = "请先在「设置」中填写具有 repo 权限的 GitHub Token"
    }

    private func submit(app: AppStoreApp) async {
        isSubmitting = true; errorMessage = nil; downloadProgress = nil
        defer { isSubmitting = false }
        guard let svc = ensureService() else { return }
        let id = String(UUID().uuidString.prefix(8).uppercased())
        let req = IPARequest(
            id: id,
            query: app.trackId.isEmpty ? app.bundleId : app.trackId,
            country: country.lowercased(),
            ipaUrl: directURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : directURL.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
        do {
            try await svc.submit(request: req, ipaUrl: req.ipaUrl)
            defaults.set(id, forKey: kActiveID)
            activeResult = IPAResult(
                id: id, status: "queued", appName: app.trackName, bundleId: app.bundleId,
                version: app.version, trackId: app.trackId, country: country,
                artworkUrl: app.artworkUrl, sellerName: app.sellerName, createdAt: req.createdAt
            )
            startPolling(id: id)
        } catch {
            errorMessage = "提交失败: \(error.localizedDescription)"
        }
    }

    func loadActiveTasks() async {
        guard let svc = ensureService(), settings.hasToken else { return }
        if let id = defaults.string(forKey: kActiveID) {
            if let r = try? await svc.fetchResult(id: id) {
                activeResult = r
                if !r.isSucceeded && !r.isFailed { startPolling(id: id) }
                return
            }
            startPolling(id: id)
        }
    }

    private func startPolling(id: String) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self = self, let svc = self.service else { return }
            for _ in 0..<90 {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled { return }
                if let r = try? await svc.fetchResult(id: id) {
                    await MainActor.run {
                        self.activeResult = r
                        if r.isSucceeded || r.isFailed {
                            self.pollTask?.cancel()
                            if !r.isSucceeded { self.errorMessage = r.error ?? "提取失败" }
                        }
                    }
                    if r.isSucceeded || r.isFailed { return }
                }
            }
        }
    }

    func cancelPolling() {
        pollTask?.cancel()
        if let id = defaults.string(forKey: kActiveID) {
            defaults.removeObject(forKey: kActiveID)
            Task { await service?.deleteRequestCell(id: id) }
        }
        activeResult = nil
        errorMessage = nil
    }

    func download(_ result: IPAResult) {
        guard let urlStr = result.releaseUrl, let url = URL(string: urlStr) else { return }
        downloadProgress = 0
        let name = result.fileName ?? "\((result.appName ?? "App").replacingOccurrences(of: " ", with: "-"))-\(result.version ?? "1.0").ipa"
        downloader.download(url: url, fileName: name, progress: { [weak self] p in
            self?.downloadProgress = p
        }, completion: { [weak self] res in
            switch res {
            case .success(let d): self?.downloaded = d; self?.downloadProgress = nil
            case .failure(let e): self?.errorMessage = "下载失败: \(e.localizedDescription)"; self?.downloadProgress = nil
            }
        })
    }
}

func extractTrackID(_ text: String) -> String? {
    if text.allSatisfy({ $0.isNumber }), text.count >= 4 { return text }
    let pattern = #"(?:id|/id)(\d{4,12})"#
    if let r = try? NSRegularExpression(pattern: pattern),
       let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
       let range = Range(m.range(at: 1), in: text) {
        return String(text[range])
    }
    return nil
}
