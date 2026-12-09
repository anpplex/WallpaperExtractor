import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 10) {
            // App Icon and Title
            Image(systemName: "photo.stack")
                .font(.system(size: 60))
                .foregroundColor(.blue)

            Text("壁纸提取器")
                .font(.title)
                .fontWeight(.bold)

            Text("版本 1.0")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Divider()
                .padding(.horizontal)

            // Description
            VStack(alignment: .leading, spacing: 12) {
                Text("从 Steam 创意工坊下载并提取 Wallpaper Engine 项目")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Text("功能：")
                    .font(.headline)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 6) {
                    FeatureRow(icon: "photo", text: "将 .tex 纹理转换为 PNG")
                    FeatureRow(icon: "play.rectangle", text: "提取 MP4 视频")
                    FeatureRow(icon: "arrow.down.circle", text: "从 Steam 创意工坊下载")
                    FeatureRow(icon: "folder", text: "导出完整资源包")
                }
                .padding(.horizontal)
            }

            Divider()
                .padding(.horizontal)

            // Credits
            VStack(spacing: 8) {
                Text("作者")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Link("TrinityHades", destination: URL(string: "https://github.com/TrinityHades")!)
                    .font(.body)

                Text("灵感来源")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Link("RePKG by notscuffed", destination: URL(string: "https://github.com/notscuffed/repkg")!)
                    .font(.body)
            }

            // Support Button
            VStack(spacing: 8) {
                Text("支持开发")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Link(destination: URL(string: "https://buymeacoffee.com/trinityhades")!) {
                    HStack {
                        Image(systemName: "cup.and.saucer.fill")
                        Text("请我喝杯咖啡")
                    }
                    .font(.body)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.yellow)
                    .foregroundColor(.black)
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)


            // Close Button
            Button("关闭") {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .padding(.bottom)
        }
        .frame(width: 450, height: 600)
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
