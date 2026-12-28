import Foundation

final class GitHubService {
    let settings: AppSettings
    init(settings: AppSettings) { self.settings = settings }

    private var apiBase: String { "https://api.github.com/repos/\(settings.owner)/\(settings.repo)" }
    private var branch: String { settings.branch.isEmpty ? "main" : settings.branch }

    private func makeRequest(_ urlString: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let url = URL(string: urlString) else { throw GitHubError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("IPARetriever/1.0", forHTTPHeaderField: "User-Agent")
        if settings.hasToken {
            req.setValue("Bearer \(settings.token.trimmingCharacters(in: .whitespacesAndNewlines))",
                         forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            req.httpBody = body
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func send(_ urlString: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        let req = try makeRequest(urlString, method: method, body: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw GitHubError.badStatus(status, text)
        }
        return data
    }

    func searchApps(_ query: String, country: String) async throws -> [AppStoreApp] {
        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "limit", value: "12")
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let obj = try JSONDecoder().decode([String: [AppStoreApp]].self, from: data)
        return obj["results"] ?? []
    }

    func lookupApp(trackId: String, country: String) async throws -> AppStoreApp? {
        let url = "https://itunes.apple.com/lookup?id=\(trackId)&country=\(country)&entity=software"
        let (data, _) = try await URLSession.shared.data(from: URL(string: url)!)
        let obj = try JSONDecoder().decode([String: [AppStoreApp]].self, from: data)
        return obj["results"]?.first
    }

    func submit(request: IPARequest, ipaUrl: String? = nil) async throws {
        let payload: [String: Any] = [
            "id": request.id,
            "query": request.query,
            "country": request.country,
            "ipaUrl": ipaUrl ?? "",
            "createdAt": request.createdAt
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let path = "contents/ipa-requests/cells/\(request.id).json?ref=\(branch)"
        _ = try await send("\(apiBase)/\(path)", method: "PUT", body: body)
    }

    func fetchResult(id: String) async throws -> IPAResult? {
        let path = "contents/ipa-requests/results/\(id).json?ref=\(branch)"
        do {
            let data = try await send("\(apiBase)/\(path)")
            let obj = try JSONDecoder().decode([String: AnyCodable].self, from: data)
            guard let b64 = obj["content"]?.value as? String,
                  let content = Data(base64Encoded: b64.replacingOccurrences(of: "\n", with: "")) else { return nil }
            return try JSONDecoder().decode(IPAResult.self, from: content)
        } catch GitHubError.badStatus(let code, _) where code == 404 {
            return nil
        }
    }

    func fetchRecentResults(limit: Int = 40) async throws -> [IPAResult] {
        let path = "contents/ipa-requests/results?ref=\(branch)"
        let data = try await send("\(apiBase)/\(path)")
        let items = try JSONDecoder().decode([[String: AnyCodable]].self, from: data)
        var out: [IPAResult] = []
        for item in items where (item["name"]?.value as? String)?.hasSuffix(".json") == true {
            guard let b64 = item["content"]?.value as? String,
                  let content = Data(base64Encoded: b64.replacingOccurrences(of: "\n", with: "")) else { continue }
            if let r = try? JSONDecoder().decode(IPAResult.self, from: content) { out.append(r) }
        }
        return out.sorted { ($0.finishedAt ?? "") > ($1.finishedAt ?? "") }.prefix(limit).map { $0 }
    }

    func deleteRequestCell(id: String) async {
        do {
            let meta = try await send("\(apiBase)/contents/ipa-requests/cells/\(id).json?ref=\(branch)")
            let obj = try JSONDecoder().decode([String: AnyCodable].self, from: meta)
            guard let sha = obj["sha"]?.value as? String else { return }
            let body = try JSONSerialization.data(withJSONObject: [
                "message": "chore: cleanup cell \(id)",
                "sha": sha,
                "branch": branch
            ])
            _ = try await send("\(apiBase)/contents/ipa-requests/cells/\(id).json", method: "DELETE", body: body)
        } catch { /* 清理失败不影响主流程 */ }
    }

    func verifyRepo() async throws -> String {
        let data = try await send("\(apiBase)")
        let obj = try JSONDecoder().decode([String: AnyCodable].self, from: data)
        return obj["full_name"]?.value as? String ?? "\(settings.owner)/\(settings.repo)"
    }
}

struct AnyCodable: Codable {
    let value: Any
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = i }
        else if let d = try? c.decode(Double.self) { value = d }
        else if let b = try? c.decode(Bool.self) { value = b }
        else if let arr = try? c.decode([AnyCodable].self) { value = arr.map(\.value) }
        else if let dict = try? c.decode([String: AnyCodable].self) { value = dict.mapValues(\.value) }
        else { value = NSNull() }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let s = value as? String { try c.encode(s) }
        else if let i = value as? Int { try c.encode(i) }
        else if let d = value as? Double { try c.encode(d) }
        else if let b = value as? Bool { try c.encode(b) }
        else { try c.encodeNil() }
    }
}
