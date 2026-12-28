import SwiftUI
import UIKit

struct RetrieveView: View {
    @EnvironmentObject var settings: AppSettings
    @StateObject private var vm = RetrieveViewModel()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("App 名称、Bundle ID 或 App Store 链接 / ID", text: $vm.query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await vm.search() } }
                        if !vm.query.isEmpty {
                            Button { vm.query = ""; vm.matches = [] } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        Task { await vm.search() }
                    } label: {
                        HStack {
                            Image(systemName: "sparkle.magnifyingglass")
                            Text(vm.isSearching ? "搜索中…" : "搜索 App Store")
                        }.frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).disabled(vm.query.trimmingCharacters(in: .whitespaces).isEmpty || vm.isSearching)
                } header: {
                    Text("方式一：搜索并选择应用")
                }

                if !vm.matches.isEmpty {
                    Section("搜索结果") {
                        ForEach(vm.matches) { app in
                            AppRow(app: app) { Task { await vm.select(app: app) } }
                        }
                    }
                }

                if let chosen = vm.selectedApp {
                    Section {
                        AppRow(app: chosen, selected: true, action: {})
                        HStack {
                            Text("地区")
                            Spacer()
                            TextField("cn", text: $vm.country)
                                .frame(width: 70).multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("直链 / 已上传 IPA URL（可选）")
                                .font(.caption).foregroundStyle(.secondary)
                            TextField("https://... .ipa", text: $vm.directURL)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            Task { await vm.startRetrieve() }
                        } label: {
                            HStack {
                                Image(systemName: "arrow.down.to.line")
                                Text(vm.isSubmitting ? "提交中…" : "开始提取 IPA")
                            }.frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                        .disabled(vm.isSubmitting || !settings.hasToken)
                    } header: {
                        Text("已选应用")
                    }
                }

                if let active = vm.activeResult {
                    Section {
                        ResultCard(result: active, progress: vm.downloadProgress) {
                            Task { await vm.download(active) }
                        }
                    } header: {
                        Text("当前任务")
                    }
                }

                if let err = vm.errorMessage {
                    Section {
                        Text(err).font(.footnote).foregroundStyle(.red)
                        Button("复制到剪贴板") { UIPasteboard.general.string = err }
                            .font(.caption)
                    }
                }

                Section {
                    Text("填写 GitHub Token 后，提交请求由 GitHub Actions 的 macOS 运行器获取官方签名 IPA，并在仓库 Release 发布，本 App 下载到「文件」App。无需越狱，不修改系统 App。")
                        .font(.footnote).foregroundStyle(.secondary)
                    NavigationLink("如何配置 Apple 下载凭据") { GuideView() }
                } header: {
                    Text("说明")
                }
            }
            .navigationTitle("IPA 提取器")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { vm.cancelPolling() } label: {
                        Image(systemName: "square.stack.3d.up.slash")
                    }.disabled(vm.activeResult == nil || vm.activeResult?.isSucceeded == true)
                }
            }
            .refreshable { await vm.loadActiveTasks() }
            .task { await vm.loadActiveTasks() }
            .alert("下载完成", isPresented: Binding(get: { vm.downloaded != nil }, set: { if !$0 { vm.downloaded = nil } })) {
                Button("分享 / 存到文件") {
                    if let d = vm.downloaded { shareFile(d.fileURL) }
                }
                Button("好", role: .cancel) {}
            } message: {
                if let d = vm.downloaded {
                    Text("\(d.fileName)\n\(formatBytes(d.size)) 已保存到 App 文档目录，可通过分享菜单存到「文件」。")
                }
            }
        }
    }
}

struct AppRow: View {
    let app: AppStoreApp
    var selected = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AsyncImage(url: URL(string: app.artworkUrl)) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "app.badge").foregroundStyle(.secondary)
                }
                .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 3) {
                    Text(app.trackName).font(.headline).lineLimit(1)
                    Text("\(app.bundleId) · \(app.version)").font(.caption).foregroundStyle(.secondary)
                    Text(app.sellerName).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct ResultCard: View {
    let result: IPAResult
    var progress: Double?
    let onDownload: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let name = result.appName { Text(name).font(.headline) }
                Spacer()
                StatusBadge(status: result.status)
            }
            if let b = result.bundleId { Label(b, systemImage: "app.badge").font(.caption) }
            if let v = result.version { Label("版本 \(v)", systemImage: "tag").font(.caption) }
            if let f = result.fileName { Label(f, systemImage: "doc.zipper").font(.caption) }
            if let s = result.size { Label(formatBytes(s), systemImage: "externaldrive").font(.caption) }
            if let h = result.sha256 { Label("SHA256: \(h.prefix(16))…", systemImage: "checkmark.seal").font(.caption2).foregroundStyle(.secondary) }
            if let e = result.error { Text(e).font(.caption).foregroundStyle(.red) }
            if let p = progress {
                ProgressView(value: p)
                Text("下载中 \(Int(p * 100))%").font(.caption2).foregroundStyle(.secondary)
            }
            if result.isSucceeded {
                Button(action: onDownload) {
                    HStack { Image(systemName: "arrow.down.to.line"); Text("下载 IPA 到本机") }
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }
}

struct StatusBadge: View {
    let status: String
    var body: some View {
        let (text, color): (String, Color) = {
            switch status {
            case "succeeded": return ("已完成", .green)
            case "failed": return ("失败", .red)
            case "queued": return ("排队中", .orange)
            case "downloading": return ("下载中", .blue)
            default: return (status, .secondary)
            }
        }()
        return Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let units = ["B", "KB", "MB", "GB"]
    var v = Double(bytes); var i = 0
    while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
    return String(format: "%.1f %@", v, units[i])
}
