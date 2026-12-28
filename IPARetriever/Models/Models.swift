import Foundation

final class AppSettings: ObservableObject {
    @Published var owner: String
    @Published var repo: String
    @Published var branch: String
    @Published var token: String
    @Published var forceDark = false

    private let defaults = UserDefaults.standard
    private let kOwner = "ipa_owner"
    private let kRepo = "ipa_repo"
    private let kBranch = "ipa_branch"
    private let kToken = "ipa_token"
    private let kDark = "ipa_dark"

    init() {
        owner = defaults.string(forKey: kOwner) ?? "czy2778"
        repo = defaults.string(forKey: kRepo) ?? "ipa"
        branch = defaults.string(forKey: kBranch) ?? "main"
        token = defaults.string(forKey: kToken) ?? ""
        forceDark = defaults.bool(forKey: kDark)
    }

    func save() {
        defaults.set(owner.trimmingCharacters(in: .whitespacesAndNewlines), forKey: kOwner)
        defaults.set(repo.trimmingCharacters(in: .whitespacesAndNewlines), forKey: kRepo)
        defaults.set(branch.trimmingCharacters(in: .whitespacesAndNewlines), forKey: kBranch)
        defaults.set(token.trimmingCharacters(in: .whitespacesAndNewlines), forKey: kToken)
        defaults.set(forceDark, forKey: kDark)
    }

    var hasToken: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct IPARequest: Codable, Identifiable {
    let id: String
    let query: String
    let country: String
    let ipaUrl: String?
    let createdAt: String
}

struct IPAResult: Codable, Identifiable {
    let id: String
    var status: String
    var appName: String?
    var bundleId: String?
    var version: String?
    var trackId: String?
    var country: String?
    var artworkUrl: String?
    var sellerName: String?
    var fileName: String?
    var size: Int64?
    var sha256: String?
    var releaseUrl: String?
    var source: String?
    var error: String?
    var createdAt: String?
    var finishedAt: String?

    var isSucceeded: Bool { status == "succeeded" && releaseUrl != nil }
    var isFailed: Bool { status == "failed" }
}

struct AppStoreApp: Codable, Identifiable {
    let trackId: String
    let trackName: String
    let bundleId: String
    let version: String
    let sellerName: String
    let artworkUrl: String
    let country: String
    let trackViewUrl: String
    var id: String { trackId }
}

enum GitHubError: LocalizedError {
    case badStatus(Int, String)
    case invalidURL
    case noCommit

    var errorDescription: String? {
        switch self {
        case .badStatus(let code, let body): return "GitHub 返回 \(code): \(body.prefix(300))"
        case .invalidURL: return "无效 URL"
        case .noCommit: return "仓库没有最近一次提交"
        }
    }
}
