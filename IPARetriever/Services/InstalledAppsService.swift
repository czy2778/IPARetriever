import Foundation
import UIKit

struct InstalledApp: Identifiable {
    let bundleId: String
    let name: String
    let version: String
    let shortVersion: String
    let icon: UIImage?
    let bundleURL: URL?
    let isSystemApp: Bool

    var id: String { bundleId }
    var displayVersion: String { shortVersion.isEmpty ? version : shortVersion }
    var isUserApp: Bool { !isSystemApp && !bundleId.hasPrefix("com.apple.") }
}

/// 通过 LSApplicationWorkspace（私有 API）枚举本机已安装 App。
/// 仅读取元数据（Bundle ID / 名称 / 版本 / 图标），不越权访问其它 App 沙盒。
final class InstalledAppsService {
    static let shared = InstalledAppsService()

    private let workspace: AnyObject? = {
        let cls = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type
        return cls?.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue()
    }()

    func installedApps() -> [InstalledApp] {
        guard let workspace = workspace,
              let apps = workspace.perform(NSSelectorFromString("allApplications"))?.takeUnretainedValue() as? [AnyObject] else {
            return []
        }
        var result: [InstalledApp] = []
        for proxy in apps {
            guard let bid = proxy.perform(NSSelectorFromString("bundleIdentifier"))?.takeUnretainedValue() as? String,
                  !bid.isEmpty else { continue }
            let info = proxy.perform(NSSelectorFromString("localizedName"))?.takeUnretainedValue() as? String
            let version = proxy.perform(NSSelectorFromString("bundleVersion"))?.takeUnretainedValue() as? String ?? ""
            let short = proxy.perform(NSSelectorFromString("shortVersionString"))?.takeUnretainedValue() as? String ?? ""
            let url = proxy.perform(NSSelectorFromString("bundleURL"))?.takeUnretainedValue() as? URL
            let icon = proxy.perform(NSSelectorFromString("applicationIcon"))?.takeUnretainedValue() as? UIImage
            let system = (proxy.perform(NSSelectorFromString("isSystemApplication"))?.takeUnretainedValue() as? Bool) ?? false
            result.append(InstalledApp(bundleId: bid,
                                       name: info ?? bid,
                                       version: version,
                                       shortVersion: short,
                                       icon: icon,
                                       bundleURL: url,
                                       isSystemApp: system))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// 检测是否具备越狱/提权环境（可直读 /var/containers/Bundle/Application 拼装 IPA）
enum LocalExtractEnvironment {
    case jailbroken
    case sandbox

    static func detect() -> LocalExtractEnvironment {
        let fm = FileManager.default
        let paths = [
            "/var/containers/Bundle/Application",
            "/private/var/containers/Bundle/Application",
            "/Applications",
            "/var/jb/usr/bin"
        ]
        for p in paths where fm.isReadableFile(atPath: p) {
            do {
                let items = try fm.contentsOfDirectory(atPath: p)
                if !items.isEmpty { return .jailbroken }
            } catch { }
        }
        return .sandbox
    }
}

/// 越狱环境下把目标 App 的 Bundle 直接打包为 IPA（zip: Payload/*.app）
final class LocalIPAPacker {
    static func pack(app: InstalledApp, progress: ((Double) -> Void)? = nil) throws -> URL {
        guard let bundleURL = app.bundleURL, FileManager.default.fileExists(atPath: bundleURL.path) else {
            throw NSError(domain: "LocalIPAPacker", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "无法读取该 App 的 Bundle 目录（非越狱环境受沙盒限制）"])
        }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("ipa-\(UUID().uuidString)", isDirectory: true)
        let payload = tmp.appendingPathComponent("Payload", isDirectory: true)
        try fm.createDirectory(at: payload, withIntermediateDirectories: true)
        let destApp = payload.appendingPathComponent(bundleURL.lastPathComponent)
        try fm.copyItem(at: bundleURL, to: destApp)

        let ipaURL = fm.documentsDirectory.appendingPathComponent("Exported")
            .appendingPathComponent("\(app.name.replacingOccurrences(of: " ", with: "-"))-\(app.displayVersion).ipa")
        try fm.createDirectory(at: ipaURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.removeItem(at: ipaURL)

        let coord = NSFileCoordinator()
        var innerError: NSError?
        coord.coordinate(writingItemAt: ipaURL, options: .forReplacing, error: &innerError) { outURL in
            try? FileManager.default.removeItem(at: outURL)
            let ok = SSZipArchiveCompat.createZip(at: outURL, from: payload, progress: progress)
            if !ok {
                innerError = NSError(domain: "LocalIPAPacker", code: 2,
                                     userInfo: [NSLocalizedDescriptionKey: "IPA 打包失败"])
            }
        }
        try fm.removeItem(at: tmp)
        if let e = innerError { throw e }
        return ipaURL
    }
}

/// 越狱环境下调用系统 /usr/bin/zip 打包（iOS 无 Process 类，使用 posix_spawn）
enum SSZipArchiveCompat {
    static func createZip(at dest: URL, from payloadDir: URL, progress: ((Double) -> Void)?) -> Bool {
        let zipPaths = ["/usr/bin/zip", "/var/jb/usr/bin/zip", "/bin/zip"]
        guard let zip = zipPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return false }
        let argv: [String] = [zip, "-q", "-r", dest.path, "Payload"]
        var cArgs = argv.map { strdup($0)! } + [nil]
        var pid: pid_t = 0
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        let rc = posix_spawn(&pid, zip, &fileActions, &attr, &cArgs, environ)
        for i in 0..<argv.count { free(cArgs[i]) }
        guard rc == 0 else { return false }
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        progress?(1)
        return status == 0
    }
}

extension FileManager {
    var documentsDirectory: URL { urls(for: .documentDirectory, in: .userDomainMask)[0] }
}
