import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var status: String?
    @State private var isChecking = false
    @State private var owner: String = ""
    @State private var repo: String = ""
    @State private var branch: String = ""
    @State private var token: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("GitHub 仓库") {
                    LabeledContent("Owner") {
                        TextField("czy2778", text: $owner).multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    LabeledContent("Repo") {
                        TextField("ipa", text: $repo).multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    LabeledContent("分支") {
                        TextField("main", text: $branch).multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }

                Section {
                    SecureField("ghp_...", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("需要 repo 与 workflow 权限的 Personal Access Token，仅保存在本机 UserDefaults，用于提交请求与读取结果。")
                        .font(.caption).foregroundStyle(.secondary)
                    if let status = status {
                        Text(status).font(.caption).foregroundStyle(status.hasPrefix("✓") ? .green : .red)
                    }
                    Button {
                        Task { await verify() }
                    } label: {
                        HStack { Image(systemName: "checkmark.shield"); Text(isChecking ? "验证中…" : "验证仓库与 Token") }
                    }.disabled(isChecking)
                } header: {
                    Text("GitHub Token")
                }

                Section("外观") {
                    Toggle("强制深色模式", isOn: Binding(
                        get: { settings.forceDark },
                        set: { settings.forceDark = $0; settings.save() }))
                }

                Section {
                    NavigationLink("配置 Apple 下载凭据 / 常见问题") { GuideView() }
                    Link("打开 GitHub 仓库", destination: URL(string: "https://github.com/\(owner.isEmpty ? settings.owner : owner)/\(repo.isEmpty ? settings.repo : repo)")!)
                }

                Section {
                    Button("保存设置") {
                        settings.owner = owner
                        settings.repo = repo
                        settings.branch = branch
                        settings.token = token
                        settings.save()
                        status = "✓ 已保存"
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("设置")
            .onAppear {
                owner = settings.owner
                repo = settings.repo
                branch = settings.branch
                token = settings.token
            }
        }
    }

    private func verify() async {
        isChecking = true; status = nil
        defer { isChecking = false }
        settings.owner = owner
        settings.repo = repo
        settings.branch = branch
        settings.token = token
        settings.save()
        do {
            let name = try await GitHubService(settings: settings).verifyRepo()
            status = "✓ 连接成功：\(name)"
        } catch {
            status = "✗ \(error.localizedDescription)"
        }
    }
}

struct GuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Group {
                    Text("工作原理").font(.title2.weight(.bold))
                    Text("""
                    1. 本 App 通过 iTunes Search API 搜索 App Store 应用，获取 trackId / Bundle ID / 版本与图标。
                    2. 提交请求 JSON 到 GitHub 仓库 ipa-requests/cells/。
                    3. GitHub Actions 的 macos-14 运行器处理请求，获取官方签名 IPA，校验 zip 内的 Payload/*.app/Info.plist，计算 SHA-256。
                    4. IPA 发布为 Release 资产，结果写入 ipa-requests/results/<id>.json。
                    5. 本 App 轮询结果并下载 IPA 到文档目录，通过分享菜单存到「文件」App。
                    """)
                    Text("Apple 下载凭据").font(.title2.weight(.bold))
                    Text("""
                    Apple 官方签名 IPA 直链需要已登录 Apple ID 的会话 cookie（该 Apple ID 需已购买/下载过目标应用）。
                    获取方式：在 macOS Safari 登录 appleid.apple.com / apps.apple.com，导出 apps.apple.com 与 itunes.apple.com 的 Netscape 格式 cookie。

                    在 GitHub 仓库 Settings → Secrets and variables → Actions 新增 Secret：
                    APPLE_COOKIES = cookie 文件全文
                    """)
                    Text("免凭据方式").font(.title2.weight(.bold))
                    Text("""
                    如果已有官方签名 IPA 的直链，可在「开始提取」前填入「直链 / 已上传 IPA URL」，由 runner 直接下载校验并发布，无需 APPLE_COOKIES。

                    完整令牌流程：appstorelogin → download 生成 .ipa；也可用 ipa.app / Decrypt 等服务的直链。
                    """)
                    Text("Token 权限").font(.title2.weight(.bold))
                    Text("""
                    GitHub PAT 勾选 repo 与 workflow 权限。Token 仅保存在本机 UserDefaults，不会上传到其它服务器（除用于访问你自己的 GitHub 仓库）。
                    """)
                    Text("限制").font(.title2.weight(.bold))
                    Text("""
                    iOS 无法在未登录 Apple ID 会话的情况下直接匿名下载任意 App Store 应用的官方 IPA；所有获取都在你自有 GitHub 账号的 Actions 中完成，产出为 Apple 原始签名包，未做解密或重签名。
                    """)
                }
                .font(.body)
            }
            .padding()
        }
        .navigationTitle("配置说明")
    }
}
