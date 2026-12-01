import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ReleaseDownload: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published private(set) var progress: Double?
    @Published private(set) var isDownloading = false
    @Published private(set) var file: URL?
    @Published var error: String?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var requestID: String?
    nonisolated let asset: AppRelease.Asset

    init(asset: AppRelease.Asset) { self.asset = asset }

    func start() {
        guard !isDownloading else { return }
        error = nil
        file = nil
        progress = nil
        isDownloading = true
        let identifier = UUID().uuidString
        requestID = identifier
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 10 * 60
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        self.session = session
        var request = URLRequest(url: asset.browser_download_url)
        request.setValue("CarWithin-iOS", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        task.taskDescription = identifier
        self.task = task
        task.resume()
    }

    func cancel() {
        requestID = nil
        task?.cancel()
        session?.invalidateAndCancel()
        task = nil
        session = nil
        isDownloading = false
        progress = nil
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        let identifier = downloadTask.taskDescription
        if totalBytesWritten > asset.size {
            downloadTask.cancel()
            Task { @MainActor [weak self] in
                guard let self, self.requestID == identifier else { return }
                self.error = ReleaseError.fileSize.localizedDescription
                self.cancel()
            }
            return
        }
        let amount = min(1, Double(totalBytesWritten) / Double(max(1, asset.size)))
        Task { @MainActor [weak self] in
            guard let self, self.requestID == identifier else { return }
            self.progress = amount
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        let identifier = downloadTask.taskDescription
        do {
            guard let response = downloadTask.response as? HTTPURLResponse else { throw ReleaseError.invalid }
            guard response.statusCode == 200 else { throw ReleaseError.response(response.statusCode) }
            try AppReleaseService.verify(location, asset: asset)
            let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ReleaseDownloads", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(asset.name)
            try FileManager.default.moveItem(at: location, to: destination)
            Task { @MainActor [weak self] in
                guard let self, self.requestID == identifier else {
                    try? FileManager.default.removeItem(at: folder)
                    return
                }
                self.file = destination
                self.progress = 1
                self.isDownloading = false
            }
        } catch {
            let message = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.requestID == identifier else { return }
                self.error = message
                self.isDownloading = false
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        let identifier = task.taskDescription
        let message = error?.localizedDescription
        Task { @MainActor [weak self] in
            guard let self, self.requestID == identifier else { return }
            self.isDownloading = false
            self.task = nil
            self.session = nil
            if let message { self.error = message }
        }
    }
}

struct ReleaseHistoryView: View {
    private struct EvoPlayRelease: Identifiable {
        let version: String
        let notes: String
        var id: String { version }
    }

    private static let evoPlayReleases = [
        EvoPlayRelease(version: "1.2.0", notes: """
            - 原生界面新增投屏、仪表、应用和设置标签，首页显示仪表预览、连接设置和投屏进度。
            - 新增可切换的极核 6.2 寸增强方案，支持融合仪表、Apple 副屏地图、OBD 蓝牙、应用市场和自动启停。
            - 默认 EvoPlay 方案保留已实测出画的 AE3 Pro 5 寸协议及 30 FPS 上限。
            """),
        EvoPlayRelease(version: "1.1.0", notes: """
            - 首页提供按品牌分组的输出目标、Wi-Fi 预设和本机 CarPlay 连接状态。
            - 极核 6.2 寸可选 EvoPlay 与 ZYNPG_JH 投屏实现，并支持后者的车把按键配置。
            - AE3 Pro 5 寸可选 25 / 30 FPS，仪表配网支持相机与相册扫码。
            """),
        EvoPlayRelease(version: "1.0.5", notes: """
            - 极核 AE3 Pro 5 寸预设转为正式支持。
            - AE3 Pro 5 寸仪表投屏上限从 25 FPS 提高至 30 FPS，实际帧率取决于仪表取帧速度和连接状况。
            """),
        EvoPlayRelease(version: "1.0.4", notes: """
            - 新增极核 AE3 Pro 5 寸仪表输出，经实车验证可投屏。
            - 应用更名为 EvoPlay，精简设置和关于页，移除作者关注、赞赏、项目链接及更新检查入口，停用后台自动更新检查。
            - 保留版本记录和更新说明，移除版本页面的外部查看入口。
            - 修正本地 IPA 的 MFi 配件身份资源权限。
            """)
    ]

    let installed: String
    let canDownload: () -> Bool
    @State private var releases: [AppRelease] = []
    @State private var page = 1
    @State private var hasNext = true
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        List {
            Section("EvoPlay") {
                ForEach(Self.evoPlayReleases) { release in
                    NavigationLink {
                        ScrollView {
                            ReleaseNotesView(markdown: "# EvoPlay \(release.version)\n\n\(release.notes)")
                                .padding(24)
                                .frame(maxWidth: 720, alignment: .leading)
                                .frame(maxWidth: .infinity)
                        }
                        .background(Color(uiColor: .systemGroupedBackground))
                        .navigationTitle("版本更新记录")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack {
                            Text("EvoPlay \(release.version)")
                            if release.version == installed {
                                Spacer()
                                Text("当前安装").foregroundStyle(.secondary).font(.caption)
                            }
                        }
                    }
                }
            }
            Section("CarWithin 历史版本") {
                ForEach(releases) { release in
                    NavigationLink {
                        ReleaseDetailView(release: release, canDownload: canDownload)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(release.name ?? "CarWithin \(release.version)")
                                .foregroundStyle(.primary)
                            if let date = release.published_at {
                                Text(date, style: .date).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let error {
                    Text(error).foregroundStyle(.secondary)
                    Button("重试") { Task { await load() } }
                } else if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if releases.isEmpty {
                    Text("暂无公开版本").foregroundStyle(.secondary)
                } else if hasNext {
                    Button("加载更多") { Task { await load() } }
                }
            }
        }
        .navigationTitle("版本记录")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if releases.isEmpty { await load() }
        }
    }

    @MainActor
    private func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await AppReleaseService().history(page: page)
            try Task.checkCancellation()
            let ids = Set(releases.map(\.id))
            releases += result.releases.filter { !ids.contains($0.id) }
            hasNext = result.hasNext
            page += 1
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ReleaseDetailView: View {
    let release: AppRelease
    let canDownload: () -> Bool
    @State private var expandedNotes = false

    private var supportedOS: Bool {
        guard let minimum = release.update?.minimumOSVersion, let required = ReleaseVersion(minimum) else { return true }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let current = ReleaseVersion("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")!
        return required <= current
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("CarWithin \(release.version)").font(.title2.bold())
                    if let update = release.update {
                        Text("发布构建 \(update.build)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let date = release.published_at {
                        Text(date, style: .date).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ReleaseNotesView(markdown: release.update?.notes ?? release.body ?? "此版本暂无更新说明。")
                if release.update != nil, let body = release.body, !body.isEmpty {
                    DisclosureGroup("完整发布说明", isExpanded: $expandedNotes) {
                        ReleaseNotesView(markdown: body).padding(.top, 12)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if !supportedOS {
                    Text("此版本需要 iOS \(release.update?.minimumOSVersion ?? "") 或更高版本。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if let asset = release.ipa {
                    ReleaseDownloadView(asset: asset, canDownload: canDownload)
                } else {
                    Text("此版本暂无 IPA 附件。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .overlay(alignment: .top) { Divider() }
        }
        .navigationTitle("版本更新记录")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Keep all release actions consistent across OS versions and download states.
private struct ReleaseActionStyle: ButtonStyle {
    enum Kind { case primary, secondary, outline }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(kind == .primary ? Color.white : kind == .secondary ? Color.blue : Color.secondary)
            .background(kind == .primary ? Color.blue : kind == .secondary ? Color.blue.opacity(0.1) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                if kind == .outline {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.3), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

private struct ReleaseDownloadView: View {
    @StateObject private var download: ReleaseDownload
    let canDownload: () -> Bool
    @State private var sharing = false
    @State private var exporting = false

    init(asset: AppRelease.Asset, canDownload: @escaping () -> Bool) {
        _download = StateObject(wrappedValue: ReleaseDownload(asset: asset))
        self.canDownload = canDownload
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if download.isDownloading {
                if let progress = download.progress {
                    ProgressView(value: progress)
                    Text("正在下载 \(Int(progress * 100))%").font(.subheadline)
                } else { ProgressView("正在连接下载…") }
                Button("取消下载", role: .cancel) { download.cancel() }
                    .buttonStyle(ReleaseActionStyle(kind: .outline))
            } else if let file = download.file {
                Button { sharing = true } label: {
                    Label("打开或分享 IPA", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }.buttonStyle(ReleaseActionStyle(kind: .primary))
                Button { exporting = true } label: {
                    Label("保存到文件", systemImage: "folder").frame(maxWidth: .infinity)
                }.buttonStyle(ReleaseActionStyle(kind: .secondary))
                Text("下载完成 · \(file.lastPathComponent)")
                    .font(.caption).foregroundStyle(.secondary)
                if download.asset.sha256 == nil {
                    Text("此历史版本未提供 SHA-256，已核对文件大小与格式。").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Button {
                    guard canDownload() else {
                        download.error = "请先停止 CarPlay，再下载 IPA。"
                        return
                    }
                    download.start()
                } label: {
                    Label("下载此版本 · \(ByteCountFormatter.string(fromByteCount: download.asset.size, countStyle: .file))",
                          systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(ReleaseActionStyle(kind: .primary))
                Text("IPA 需自行签名安装；下载后可分享给签名工具或保存到文件。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = download.error {
                Text(error).foregroundStyle(.red).font(.footnote)
            }
        }
        .sheet(isPresented: $sharing) {
            if let file = download.file { ReleaseShareSheet(file: file) }
        }
        .sheet(isPresented: $exporting) {
            if let file = download.file { ReleaseExportSheet(file: file) }
        }
        .onChange(of: download.file) { file in
            if file != nil { sharing = true }
        }
        .onDisappear { download.cancel() }
    }
}

private struct ReleaseShareSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = controller.view
        controller.popoverPresentationController?.sourceRect = controller.view.bounds
        controller.popoverPresentationController?.permittedArrowDirections = []
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct ReleaseExportSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

/// Preserve paragraphs and code blocks while using native Markdown for inline links and emphasis.
private struct ReleaseNotesView: View {
    struct Block: Identifiable {
        let id: Int
        let text: String
        let heading: Int
        let code: Bool
    }
    let markdown: String

    private var blocks: [Block] {
        var result: [Block] = []
        var paragraph: [String] = []
        var inCode = false
        func flush() {
            guard !paragraph.isEmpty else { return }
            result.append(Block(id: result.count, text: paragraph.joined(separator: "\n"), heading: 0, code: inCode))
            paragraph = []
        }
        for line in markdown.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                flush()
                inCode.toggle()
            } else if inCode {
                paragraph.append(line)
            } else if line.isEmpty {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                let level = line.prefix(while: { $0 == "#" }).count
                if level <= 6, line.dropFirst(level).hasPrefix(" ") {
                    result.append(Block(id: result.count, text: String(line.dropFirst(level + 1)), heading: level, code: false))
                } else { paragraph.append(line) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("> ") {
                flush()
                let prefix = line.hasPrefix("> ") ? "│ " : "• "
                result.append(Block(id: result.count, text: prefix + line.dropFirst(2), heading: 0, code: false))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(blocks) { block in
                if block.code {
                    Text(block.text).font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Text(.init(block.text))
                        .font(block.heading > 0 ? .headline : .body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .textSelection(.enabled)
    }
}
