import AVKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ContentView: View {
    @EnvironmentObject private var extractor: PackageExtractor
    @StateObject private var steamManager = SteamCMDManager()
    @State private var showingAlert = false
    @State private var alertMessage = ""
    @State private var showingExportPanel = false
    @State private var showingWorkshopSheet = false
    @State private var showingWorkshopManager = false
    @State private var showingAbout = false

    @State private var selectedNode: FileNode?

    var body: some View {
        HSplitView {
            // Sidebar: package contents tree
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button(action: { openPKGPicker() }) {
                        Label("打开 PKG…", systemImage: "folder")
                    }
                    .keyboardShortcut("o")

                    Button(action: { showingWorkshopSheet = true }) {
                        Label("下载", systemImage: "arrow.down.circle")
                    }
                    Button(action: { showingWorkshopManager = true }) {
                        Label("创意工坊", systemImage: "rectangle.grid.2x2")
                    }

                    Button(action: { showingExportPanel = true }) {
                        Label("导出…", systemImage: "square.and.arrow.down")
                    }
                    .disabled(!extractor.canExport)

                    Button(action: { showingAbout = true }) {
                        Label("关于", systemImage: "info.circle")
                    }

                }
                .padding(8)
                Divider()
                ScrollView {
                    if extractor.fileTree.isEmpty {
                        Text("未加载任何包")
                            .foregroundColor(.secondary)
                            .padding()
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(extractor.fileTree) { root in
                                FileTreeView(node: root, selectedPath: $selectedNode, depth: 0)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(minWidth: 580, idealWidth: 620)
            .layoutPriority(1)

            // Detail: preview and file info
            VStack(alignment: .leading) {
                if extractor.isExtracting {
                    HStack(spacing: 12) {
                        ProgressView(value: extractor.extractionProgress)
                            .frame(width: 200)
                        Text(extractor.extractionMessage)
                            .foregroundColor(.secondary)
                    }
                    .padding([.top, .horizontal])
                }
                if let node = selectedNode {
                    HStack {
                        Text(node.path)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundColor(.secondary)
                    }
                    .padding([.top, .horizontal])
                    Divider()
                    if !node.isDirectory {
                        PackageFilePreview(path: node.path)
                            .environmentObject(extractor)
                    } else {
                        Text("文件夹包含 \(node.children.count) 项")
                            .foregroundColor(.secondary)
                            .padding()
                    }
                    Spacer()
                } else {
                    VStack(spacing: 12) {
                        Text("请在左侧选择文件或文件夹")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $showingWorkshopSheet) {
            WorkshopDownloadView(steamManager: steamManager) { error in
                if let error = error {
                    alertMessage = error.localizedDescription
                    showingAlert = true
                }
            }
            .environmentObject(extractor)
        }
        .sheet(isPresented: $showingWorkshopManager) {
            WorkshopManagerView(steamManager: steamManager)
                .environmentObject(extractor)
        }
        .sheet(isPresented: $showingExportPanel) {
            ExportOptionsSheet { destination, options in
                do {
                    try extractor.export(to: destination, options: options)
                    NSWorkspace.shared.open(destination)
                } catch {
                    alertMessage = error.localizedDescription
                    showingAlert = true
                }
            }
            .environmentObject(extractor)
        }
        .sheet(isPresented: $showingAbout) {
            AboutView()
        }
        .alert("错误", isPresented: $showingAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .onChange(of: extractor.fileTree) { _, _ in
            selectedNode = nil
        }
    }

    private func openPKGPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "pkg") ?? .data, .folder]
        panel.prompt = "打开"

        // Default directory: Steam Workshop downloads for Wallpaper Engine (431960)
        let home = FileManager.default.homeDirectoryForCurrentUser
        let base =
            home
            .appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
            .appendingPathComponent("Steam")
            .appendingPathComponent("steamapps")
            .appendingPathComponent("workshop")
            .appendingPathComponent("content")
            .appendingPathComponent("431960")
        if FileManager.default.fileExists(atPath: base.path) {
            panel.directoryURL = base
        }

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task {
                do {
                    try await extractor.extractPackage(from: url)
                } catch {
                    alertMessage = error.localizedDescription
                    showingAlert = true
                }
            }
        }
    }

    private func exportAll() {}
}

private struct PackageFilePreview: View {
    let path: String
    @EnvironmentObject private var extractor: PackageExtractor
    @State private var previewContent: PackageExtractor.PreviewContent = .unsupported

    var body: some View {
        Group {
            switch previewContent {
            case .image(let image):
                ScrollView {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            case .video(let url):
                VideoPreview(url: url)
                    .padding()
            case .text(let text):
                ScrollView {
                    Text(text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding()
                }
            case .unsupported:
                Text("无法预览")
                    .foregroundColor(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .task(id: path) {
            previewContent = extractor.previewContent(for: path)
        }
    }
}

private struct VideoPreview: View {
    let url: URL
    @State private var player: AVPlayer?

    private var isWebM: Bool {
        url.pathExtension.lowercased() == "webm"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isWebM {
                WebMVideoPreview(url: url)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.9))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                NativeVideoPlayerView(player: player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.9))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            Text(url.lastPathComponent)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: url) {
            player?.pause()
            guard !isWebM else {
                player = nil
                return
            }
            let newPlayer = AVPlayer(url: url)
            newPlayer.pause()
            player = newPlayer
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

private struct NativeVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: ()) {
        nsView.player?.pause()
        nsView.player = nil
    }
}

private struct WebMVideoPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedURL != url {
            context.coordinator.loadedURL = url
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.stopLoading()
        nsView.loadHTMLString("", baseURL: nil)
        coordinator.loadedURL = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedURL: URL?
    }
}

private func byteCount(_ bytes: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: Int64(bytes))
}

extension FileNode {
    fileprivate var childrenOptional: [FileNode]? {
        children.isEmpty ? nil : children
    }
}

// Sheet view for selecting export destination and options
private struct ExportOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var extractor: PackageExtractor
    @State private var destinationURL: URL? = BookmarkStore.resolve(
        forKey: "exportDestinationBookmark")
    @AppStorage("exportIncludeImages") private var includeImages: Bool = true
    @AppStorage("exportIncludeVideos") private var includeVideos: Bool = true
    @AppStorage("exportIncludeOther") private var includeOther: Bool = true
    @AppStorage("exportFlattenFolders") private var flattenFolders: Bool = false
    @AppStorage("exportTrinityPreferred") private var trinityPreferred: Bool = false
    @AppStorage("exportMipmaps") private var exportMipmaps: Bool = false
    @AppStorage("exportNonPremultiplied") private var nonPremultipliedAlpha: Bool = false
    @AppStorage("exportLinearColorSpace") private var useLinearColorSpace: Bool = false
    @State private var showingFolderPicker: Bool = false
    let onExport: (URL, PackageExtractor.ExportOptions) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 34))
                    .foregroundColor(.accentColor)
                Text("导出选项")
                    .font(.title2).bold()
            }

            Text(
                "选择要从已加载的包中导出的内容（共 \(extractor.entriesCount) 项）。"
            )
            .foregroundColor(.secondary)

            // Scrollable content to avoid clipping in small sheets
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupBox(label: Text("导出位置")) {
                        VStack(alignment: .leading, spacing: 8) {
                            if let dest = destinationURL {
                                Text(dest.path)
                                    .font(.caption)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            } else {
                                Text("未选择文件夹")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            HStack {
                                Button("选择文件夹…") { pickFolder() }
                                if let dest = destinationURL {
                                    Button("在访达中显示") {
                                        NSWorkspace.shared.activateFileViewerSelecting([dest])
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    GroupBox(label: Text("内容类型")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("图片（PNG/JPG/TEX→PNG）", isOn: $includeImages)
                            Toggle("视频（MP4）", isOn: $includeVideos)
                            Toggle("其他文件（原始）", isOn: $includeOther)
                        }
                    }

                    GroupBox(label: Text("目录结构")) {
                        Toggle("扁平化文件夹结构（无子目录）", isOn: $flattenFolders)
                    }

                    GroupBox(label: Text("预设")) {
                        Toggle("按分类整理目录", isOn: $trinityPreferred)
                            .help(
                                "将 materials 下的图片归入「主图片」；把 effects/masks/models/xray 合并到顶层文件夹，并保留更深的子路径。"
                            )
                    }

                    GroupBox(label: Text("高级")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("导出全部 mipmap 级别", isOn: $exportMipmaps)
                            Toggle("非预乘透明度", isOn: $nonPremultipliedAlpha)
                            Toggle("线性 sRGB 色彩空间", isOn: $useLinearColorSpace)
                        }
                    }
                }
                .padding(.top, 2)
            }

            // Button row pinned after scrollable content
            HStack {
                Button("取消") { dismiss() }
                Button("打包整包为 .zip…") {
                    saveProjectAsZip()
                }
                .help("将整个创意工坊目录（含 Web / 视频 / 场景及 project.json）打包为 .zip，可直接上传到车机或安卓端 Wallpaper Engine")
                Spacer()
                Button("恢复默认") {
                    destinationURL = nil
                    BookmarkStore.remove(forKey: "exportDestinationBookmark")
                    includeImages = true
                    includeVideos = true
                    includeOther = true
                    flattenFolders = false
                    trinityPreferred = false
                }
                .help("清除已保存的导出位置并恢复初始开关状态")
                Button("导出") {
                    guard let dest = destinationURL else { return }
                    let opts = PackageExtractor.ExportOptions(
                        includeImages: includeImages,
                        includeVideos: includeVideos,
                        includeOther: includeOther,
                        flattenFolders: flattenFolders,
                        trinityPreferred: trinityPreferred,
                        exportMipmaps: exportMipmaps,
                        nonPremultipliedAlpha: nonPremultipliedAlpha,
                        useLinearColorSpace: useLinearColorSpace
                    )
                    onExport(dest, opts)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    destinationURL == nil || (!includeImages && !includeVideos && !includeOther))
            }
        }
        .padding()
        .frame(width: 480)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        panel.begin { response in
            if response == .OK { destinationURL = panel.url }
            if let url = destinationURL {
                BookmarkStore.save(url: url, forKey: "exportDestinationBookmark")
            }
        }
    }

    private func saveProjectAsZip() {
        let panel = NSSavePanel()
        let defaultStem = extractor.loadedRootURL?.lastPathComponent ?? "WorkshopWallpaper"
        panel.nameFieldStringValue = "\(defaultStem).zip"
        panel.allowedContentTypes = [.zip]
        panel.begin { response in
            guard response == .OK, let zipURL = panel.url else { return }
            do {
                try extractor.exportProjectZip(to: zipURL)
                NSWorkspace.shared.activateFileViewerSelecting([zipURL])
                dismiss()
            } catch {
                NSSound.beep()
            }
        }
    }
}

private struct FileTreeView: View {
    let node: FileNode
    @Binding var selectedPath: FileNode?
    let depth: Int
    @State private var isExpanded: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FileRow(node: node, selectedPath: $selectedPath, depth: depth, isExpanded: $isExpanded)
                .onTapGesture {
                    if node.isDirectory {
                        isExpanded.toggle()
                    }
                    selectedPath = node
                }

            if isExpanded && !node.children.isEmpty {
                ForEach(node.children) { child in
                    FileTreeView(node: child, selectedPath: $selectedPath, depth: depth + 1)
                }
            }
        }
    }
}

private struct FileRow: View {
    let node: FileNode
    @Binding var selectedPath: FileNode?
    let depth: Int
    @Binding var isExpanded: Bool
    @EnvironmentObject private var extractor: PackageExtractor

    var body: some View {
        HStack(spacing: 8) {
            if node.isDirectory {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 12)
            } else {
                Spacer()
                    .frame(width: 12)
            }

            Image(systemName: node.isDirectory ? "folder.fill" : "doc")
                .foregroundColor(node.isDirectory ? .accentColor : .secondary)
            Text(node.name)
            Spacer()
            if !node.isDirectory {
                Text(byteCount(node.size))
                    .foregroundColor(.secondary)
                    .font(.caption)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .padding(.leading, CGFloat(depth * 16))
        .background((selectedPath?.id == node.id) ? Color.accentColor.opacity(0.15) : Color.clear)
        .cornerRadius(6)
        .onDrag {
            guard !node.isDirectory else { return NSItemProvider() }
            if let url = try? extractor.temporaryRawFileURL(for: node.path) {
                if let provider = NSItemProvider(contentsOf: url) { return provider }
                return NSItemProvider(object: url as NSURL)
            }
            return NSItemProvider()
        }
    }
}

struct ImageCard: View {
    let image: NSImage
    let name: String

    var body: some View {
        VStack {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 150)
                .cornerRadius(8)

            Text(name)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .contextMenu {
            Button("复制图片") {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.writeObjects([image])
            }
            Button("保存图片…") {
                saveImage(image, name: name)
            }
        }
    }

    private func saveImage(_ image: NSImage, name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name.replacingOccurrences(of: ".tex", with: ".png")
        panel.allowedContentTypes = [.png]
        panel.begin { response in
            if response == .OK, let url = panel.url {
                if let tiffData = image.tiffRepresentation,
                    let bitmap = NSBitmapImageRep(data: tiffData),
                    let pngData = bitmap.representation(using: .png, properties: [:])
                {
                    try? pngData.write(to: url)
                }
            }
        }
    }
}

struct ExtractedImage: Identifiable {
    let id = UUID()
    let image: NSImage
    let name: String
}

struct WorkshopDownloadView: View {
    @ObservedObject var steamManager: SteamCMDManager
    let onError: (Error?) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var extractor: PackageExtractor
    @State private var workshopURL: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var steamGuardCode: String = ""
    @State private var isProcessing: Bool = false
    @State private var foundPKGFiles: [URL] = []
    @State private var showingPKGPicker: Bool = false
    @State private var showingSteamCMDPicker: Bool = false
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 20) {
            // Header
            HStack {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.blue)
                Text("Steam 创意工坊下载器")
                    .font(.title)
            }
            .padding(.top)

            // SteamCMD quick settings row (always available)
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver")
                    .foregroundColor(.secondary)
                Text("SteamCMD：")
                    .foregroundColor(.secondary)
                Text(steamManager.effectiveSteamCMDURL?.path ?? "未找到")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let eff = steamManager.effectiveSteamCMDURL {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([eff]) }
                }
                Button("更改…") { showingSteamCMDPicker = true }
                Button("重置") {
                    steamManager.resetSteamCMDPath()
                }
            }
            .padding(.horizontal)

            if !steamManager.isSteamCMDInstalled {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 50))
                        .foregroundColor(.orange)
                    Text("未找到 SteamCMD")
                        .font(.headline)
                    Text("请安装 SteamCMD，或选择已有的 steamcmd 可执行文件")
                        .foregroundColor(.secondary)
                    Text(
                        "期望路径：\(FileManager.default.homeDirectoryForCurrentUser.path)/Steam/steamcmd 或 steamcmd.sh"
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)
                    HStack(spacing: 12) {
                        Button("安装 SteamCMD") {
                            Task {
                                do {
                                    _ = try await steamManager.installSteamCMD()
                                } catch {
                                    onError(error)
                                }
                            }
                        }
                        Button("选择 steamcmd…") { showingSteamCMDPicker = true }
                    }
                    Button("安装说明") {
                        NSWorkspace.shared.open(
                            URL(string: "https://developer.valvesoftware.com/wiki/SteamCMD")!)
                    }
                }
                .padding()
            } else if !steamManager.isLoggedIn {
                // Login form
                VStack(alignment: .leading, spacing: 16) {
                    Text("登录 Steam")
                        .font(.headline)

                    Text(
                        "首次使用 Steam Guard 成功登录后，SteamCMD 会在本地缓存登录会话，下次打开无需重新输入密码。"
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)

                    if let error = loginError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(8)
                    }

                    if !isProcessing {
                        // Input fields
                        TextField("Steam 用户名", text: $username)
                            .textFieldStyle(.roundedBorder)
                            .textContentType(.username)
                            .autocorrectionDisabled(true)
                            .privacySensitive()

                        SecureField("密码", text: $password)
                            .textFieldStyle(.roundedBorder)
                            .textContentType(.password)
                            .privacySensitive()

                        TextField("Steam Guard 验证码（可选）", text: $steamGuardCode)
                            .textFieldStyle(.roundedBorder)
                            .textContentType(.oneTimeCode)
                            .autocorrectionDisabled(true)
                            .privacySensitive()
                            .onSubmit { submitLogin() }

                        // Action row
                        HStack {
                            Button("取消") { dismiss() }
                            Spacer()
                            Button("登录") { submitLogin() }
                                .buttonStyle(.borderedProminent)
                                .disabled(username.isEmpty || password.isEmpty)
                        }
                    } else {
                        VStack(spacing: 12) {
                            ProgressView()
                                .scaleEffect(1.5)
                                .padding()

                            Text(steamManager.downloadProgress)
                                .font(.body)
                                .multilineTextAlignment(.center)
                                .foregroundColor(.primary)
                                .padding(.horizontal)

                            if steamManager.downloadProgress.contains("Steam Guard") {
                                Text(
                                    "请查看 Steam 手机令牌，或在上方输入邮箱 / 一次性验证码。"
                                )
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.horizontal)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }
                }
                .onAppear { prefillUsername() }
                .padding()
                .frame(width: 450)
            } else if showingPKGPicker {
                // PKG file picker (multiple PKG files found in workshop item)
                VStack(alignment: .leading, spacing: 16) {
                    Text("找到 \(foundPKGFiles.count) 个 PKG 文件")
                        .font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(foundPKGFiles, id: \.self) { pkgURL in
                                HStack {
                                    Image(systemName: "doc.zipper")
                                        .foregroundColor(.blue)
                                    Text(pkgURL.lastPathComponent)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button("提取") {
                                        Task {
                                            do {
                                                try await extractor.extractPackage(from: pkgURL)
                                                dismiss()
                                            } catch {
                                                onError(error)
                                            }
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                                .padding(8)
                                .background(Color.secondary.opacity(0.1))
                                .cornerRadius(8)
                            }
                        }
                    }
                    .frame(maxHeight: 300)
                    HStack {
                        Button("关闭") { showingPKGPicker = false }
                        Spacer()
                    }
                }
                .padding()
                .frame(width: 500)
            } else {
                // Workshop URL input
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("已登录：\(steamManager.username)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("切换账号") {
                            loginError = nil
                            password = ""
                            steamGuardCode = ""
                            steamManager.logout()
                            prefillUsername()
                        }
                        .disabled(isProcessing)
                    }

                    Text("输入创意工坊链接")
                        .font(.headline)

                    TextField(
                        "https://steamcommunity.com/sharedfiles/filedetails/?id=...",
                        text: $workshopURL
                    )
                    .textFieldStyle(.roundedBorder)

                    if isProcessing {
                        ProgressView()
                        Text(steamManager.downloadProgress)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Button("取消") {
                            dismiss()
                        }

                        Spacer()

                        Button("下载并提取") {
                            Task {
                                isProcessing = true
                                do {
                                    let workshopID = try steamManager.parseWorkshopURL(workshopURL)
                                    let downloadPath = try await steamManager.downloadWorkshopItem(
                                        workshopID: workshopID)

                                    // Find PKG files in the downloaded directory
                                    foundPKGFiles = try steamManager.findPKGFiles(in: downloadPath)

                                    if foundPKGFiles.isEmpty {
                                        // Web / Video / Image Workshop items do not contain a .pkg archive;
                                        // load the downloaded Workshop project folder directly!
                                        try await extractor.loadDirectory(from: downloadPath)
                                        NotificationCenter.default.post(
                                            name: .workshopItemsChanged, object: nil)
                                        dismiss()
                                    } else if foundPKGFiles.count == 1 {
                                        // Auto-extract if only one PKG file
                                        try await extractor.extractPackage(from: foundPKGFiles[0])
                                        NotificationCenter.default.post(
                                            name: .workshopItemsChanged, object: nil)
                                        dismiss()
                                    } else {
                                        // Show picker if multiple PKG files
                                        showingPKGPicker = true
                                    }
                                } catch let error as SteamCMDError {
                                    if case .sessionExpired(let message) = error {
                                        loginError = message
                                        password = ""
                                        steamGuardCode = ""
                                        prefillUsername()
                                    } else {
                                        onError(error)
                                        dismiss()
                                    }
                                } catch {
                                    onError(error)
                                    dismiss()
                                }
                                isProcessing = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(workshopURL.isEmpty || isProcessing)
                    }
                }
                .padding()
                .frame(width: 500)
            }

            Spacer()
        }
        .frame(minWidth: 500, minHeight: 400)
        .onAppear {
            steamManager.checkLoginStatus()
        }
        .fileImporter(
            isPresented: $showingSteamCMDPicker, allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                print("[WorkshopDownloadView] Picked steamcmd path -> \(url.path)")
                steamManager.setSteamCMDPath(url)
            case .failure(let error):
                onError(error)
            }
        }
    }
}

// MARK: - WorkshopDownloadView Helpers
extension WorkshopDownloadView {
    fileprivate func submitLogin() {
        guard !username.isEmpty, !password.isEmpty, !isProcessing else { return }
        loginError = nil
        isProcessing = true
        let code = steamGuardCode.isEmpty ? nil : steamGuardCode
        Task {
            do {
                try await steamManager.login(
                    username: username, password: password, steamGuardCode: code)
                await MainActor.run {
                    password = ""
                    steamGuardCode = ""
                }
            } catch {
                await MainActor.run { loginError = error.localizedDescription }
            }
            await MainActor.run { isProcessing = false }
        }
    }

    fileprivate func prefillUsername() {
        if username.isEmpty, !steamManager.username.isEmpty {
            username = steamManager.username
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(PackageExtractor())
}
