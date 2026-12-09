import AppKit
import SwiftUI

struct WorkshopManagerView: View {
    @ObservedObject var steamManager: SteamCMDManager
    @EnvironmentObject private var extractor: PackageExtractor
    @Environment(\.dismiss) private var dismiss
    @State private var items: [WorkshopItem] = []
    @State private var search: String = ""
    @State private var sortMode: SortMode = .downloadNewest

    enum SortMode: String, CaseIterable, Identifiable {
        case downloadNewest = "下载日期（新→旧）"
        case downloadOldest = "下载日期（旧→新）"
        case titleAZ = "标题 A–Z"
        case titleZA = "标题 Z–A"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "rectangle.grid.2x2.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.accentColor)
                Text("创意工坊项目")
                    .font(.title2).bold()
                Spacer()
                Button("关闭") { dismiss() }
            }

            HStack(spacing: 12) {
                TextField("搜索标题或标签", text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker("排序", selection: $sortMode) {
                    ForEach(SortMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                Button("刷新") { loadItems() }
            }

            if items.isEmpty {
                VStack(spacing: 8) {
                    Text("未找到创意工坊项目")
                        .foregroundColor(.secondary)
                    Text(
                        "期望路径：~/Library/Application Support/Steam/steamapps/workshop/content/431960"
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    let filtered = applyFiltersAndSorting()
                    LazyVGrid(
                        columns: [
                            GridItem(.adaptive(minimum: 230, maximum: 280), spacing: 16)
                        ],
                        alignment: .leading,
                        spacing: 16
                    ) {
                        ForEach(filtered) { item in
                            WorkshopItemCard(item: item, steamManager: steamManager)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
        .padding()
        .frame(width: 800, height: 520)
        .onAppear { loadItems() }
        .onReceive(NotificationCenter.default.publisher(for: .workshopItemsChanged)) { _ in
            loadItems()
        }
    }

    private func loadItems() {
        items = steamManager.scanDownloadedWorkshopItems()
    }

    private func applyFiltersAndSorting() -> [WorkshopItem] {
        var result = items
        if !search.isEmpty {
            result = result.filter { item in
                let title = item.metadata.title ?? ""
                let tags = (item.metadata.tags ?? []).joined(separator: ", ")
                return title.localizedCaseInsensitiveContains(search)
                    || tags.localizedCaseInsensitiveContains(search)
            }
        }
        switch sortMode {
        case .downloadNewest:
            result.sort { ($0.downloadDate ?? .distantPast) > ($1.downloadDate ?? .distantPast) }
        case .downloadOldest:
            result.sort { ($0.downloadDate ?? .distantPast) < ($1.downloadDate ?? .distantPast) }
        case .titleAZ:
            result.sort {
                ($0.metadata.title ?? $0.folderURL.lastPathComponent)
                    .localizedCaseInsensitiveCompare(
                        $1.metadata.title ?? $1.folderURL.lastPathComponent) == .orderedAscending
            }
        case .titleZA:
            result.sort {
                ($0.metadata.title ?? $0.folderURL.lastPathComponent)
                    .localizedCaseInsensitiveCompare(
                        $1.metadata.title ?? $1.folderURL.lastPathComponent) == .orderedDescending
            }
        }
        return result
    }
}

private struct WorkshopItemCard: View {
    let item: WorkshopItem
    @ObservedObject var steamManager: SteamCMDManager
    @EnvironmentObject private var extractor: PackageExtractor
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete: Bool = false
    @State private var opening: Bool = false
    @State private var errorMessage: String?
    @State private var showingError: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Fixed-size preview so wide Workshop images cannot spill into neighbor cards.
            preview
                .frame(maxWidth: .infinity)
                .frame(height: 140)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .allowsHitTesting(false)

            // Reserve 2 lines so cards in a row share a stable title height.
            Text(item.metadata.title ?? item.folderURL.lastPathComponent)
                .font(.headline)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)

            // Always reserve tag-row height (even when empty) for even grid rows.
            Group {
                if let tags = item.metadata.tags, !tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.15))
                                    .cornerRadius(6)
                            }
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    Color.clear
                }
            }
            .frame(height: 24)

            HStack {
                Button(opening ? "打开中…" : "打开") {
                    guard !opening else { return }
                    opening = true
                    let targetURL = item.pkgFiles.first ?? item.folderURL
                    Task {
                        do {
                            if let firstPKG = item.pkgFiles.first {
                                try await extractor.extractPackage(from: firstPKG)
                            } else {
                                try await extractor.loadDirectory(from: item.folderURL)
                            }
                            await MainActor.run {
                                dismiss()
                            }
                        } catch {
                            print(
                                "[WorkshopManager] Open failed (\(targetURL.path)): \(error.localizedDescription)"
                            )
                            await MainActor.run {
                                opening = false
                                errorMessage = error.localizedDescription
                                showingError = true
                            }
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(opening)
                .alert("提取失败", isPresented: $showingError) {
                    Button("好", role: .cancel) {}
                } message: {
                    Text(errorMessage ?? "未知错误")
                }

                if item.pkgFiles.isEmpty, let wpType = item.metadata.type, !wpType.isEmpty {
                    Text(wpType.uppercased())
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(4)
                }
                Spacer(minLength: 4)
                Button("在访达中显示") {
                    print("[WorkshopManager] Reveal button clicked for: \(item.folderURL.path)")
                    NSWorkspace.shared.activateFileViewerSelecting([item.folderURL])
                }
                Button(role: .destructive) {
                    print(
                        "[WorkshopManager] Delete button clicked for: \(item.folderURL.lastPathComponent)"
                    )
                    confirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                }
                .help("删除此创意工坊项目（尽可能移到废纸篓）")
                .alert("删除创意工坊项目？", isPresented: $confirmingDelete) {
                    Button("取消", role: .cancel) {}
                    Button("删除", role: .destructive) {
                        do {
                            print("[WorkshopManager] Deleting item: \(item.folderURL.path)")
                            try steamManager.deleteWorkshopItem(at: item.folderURL)
                            NotificationCenter.default.post(
                                name: .workshopItemsChanged, object: nil)
                            print("[WorkshopManager] Successfully deleted item")
                        } catch {
                            print("[WorkshopManager] Delete failed: \(error.localizedDescription)")
                            NSSound.beep()
                        }
                    }
                } message: {
                    Text(
                        "这将删除文件夹 \(item.folderURL.lastPathComponent) 及其内容。"
                    )
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 250, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.2))
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var preview: some View {
        if item.isAnimatedPreview, let url = item.previewURL {
            AnimatedImageView(url: url)
        } else if let img = item.previewImage {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        } else {
            ZStack {
                Color.secondary.opacity(0.1)
                Image(systemName: "photo")
                    .font(.system(size: 40))
                    .foregroundColor(.secondary)
            }
        }
    }
}

extension Notification.Name {
    static let workshopItemsChanged = Notification.Name("WorkshopItemsChanged")
}

// MARK: - AnimatedImageView for GIF playback
private struct AnimatedImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.masksToBounds = true

        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.animates = true
        imageView.wantsLayer = true
        imageView.layer?.masksToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        context.coordinator.imageView = imageView
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let imageView = context.coordinator.imageView else { return }
        if imageView.tag != url.hashValue {
            imageView.tag = url.hashValue
            imageView.image = NSImage(contentsOf: url)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var imageView: NSImageView?
    }
}
