import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1.0"
    }

    var body: some View {
        VStack(spacing: 12) {
            // App Icon and Title
            Image(systemName: "photo.stack")
                .font(.system(size: 56))
                .foregroundColor(.blue)

            Text("壁纸提取器")
                .font(.title)
                .fontWeight(.bold)

            Text("版本 \(appVersion)")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Divider()
                .padding(.horizontal)

            // Description & Features
            VStack(alignment: .leading, spacing: 10) {
                Text("从 Steam 创意工坊下载并提取 Wallpaper Engine 项目")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                Text("功能：")
                    .font(.headline)
                    .padding(.top, 4)

                VStack(alignment: .leading, spacing: 6) {
                    FeatureRow(icon: "photo", text: "将 .tex 纹理转换为 PNG")
                    FeatureRow(icon: "play.rectangle", text: "提取并预览 MP4 / WebM 视频")
                    FeatureRow(icon: "arrow.down.circle", text: "从 Steam 创意工坊下载（支持 Web / 视频 / 场景目录）")
                    FeatureRow(icon: "doc.zipper", text: "导出完整资源包或一键打包为 .zip")
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal)

            Divider()
                .padding(.horizontal)

            // Repository Link
            VStack(spacing: 6) {
                Text("开源仓库")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Link(
                    "github.com/anpplex/WallpaperExtractor",
                    destination: URL(string: "https://github.com/anpplex/WallpaperExtractor")!
                )
                .font(.body)
            }

            Spacer(minLength: 4)

            // Close Button
            Button("关闭") {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .padding(.bottom, 4)
        }
        .frame(width: 440, height: 480)
        .padding()
    }
}

struct FeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(.blue)
                .frame(width: 20)
            Text(text)
                .font(.body)
        }
    }
}

#Preview {
    AboutView()
}
