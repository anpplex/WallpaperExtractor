<div align="center">
  <img src="WallpaperExtractor/new_icon.icon/Assets/WallpaperExtractorIcon.svg" alt="壁纸提取器图标" width="180"/>

  # 壁纸提取器 (Wallpaper Extractor)

**简体中文** | [English](#english)

[![macOS](https://img.shields.io/badge/macOS-15.6%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-FA7343?logo=swift&logoColor=white)](https://swift.org)
[![Xcode](https://img.shields.io/badge/Xcode-15.0%2B-147EFB?logo=xcode&logoColor=white)](https://developer.apple.com/xcode/)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE.md)
[![GitHub release](https://img.shields.io/github/v/release/anpplex/WallpaperExtractor?display_name=tag)](https://github.com/anpplex/WallpaperExtractor/releases)
[![GitHub last commit](https://img.shields.io/github/last-commit/anpplex/WallpaperExtractor)](https://github.com/anpplex/WallpaperExtractor)

专为 **macOS** 打造的 Wallpaper Engine 资源解包与 Steam 创意工坊下载工具，基于 SwiftUI 原生开发。

</div>

## ✨ 核心特性

- **简体中文原生界面**：全界面中文化，覆盖本地 `.pkg` 打开、创意工坊管理、右侧文件预览与导出选项全流程。
- **`.pkg` 解包与纹理转换**：
  - 树形浏览 `.pkg` 内部完整目录与文件大小，支持直接拖拽任意原始文件到访达。
  - 自动将 `.tex` 解码转换为 PNG（支持 `RGBA8888`、`DXT1`、`DXT3`、`DXT5`、`RG88`、`R8` 与 `TEXB0001–0004` 容器及 mipmap 导出）。
  - 自动识别并提取 `.tex` 内嵌 MP4 视频，支持应用内直接播放预览。
- **无 `.pkg` 的 Web / 视频创意工坊项目直读（v2.1.0）**：
  - 直接加载仅含 `project.json`、`index.html`、`.webm` / `.mp4` / `.webp` 的 Web 互动与视频壁纸目录，不再要求目录内必须包含 `.pkg`。
  - 支持 `.webm` 视频、常见图片与 `JSON / HTML / JS / CSS / 着色器` 文本原生预览。
  - **一键打包为 `.zip`**：导出面板支持「打包整包为 .zip…」，可直接上传至移动端或车机端 Wallpaper Engine 导入运行。
- **SteamCMD 创意工坊集成**：
  - 支持 Steam 账号密码与 Steam Guard 手机/邮箱令牌登录验证。
  - 输入创意工坊链接或纯数字 ID 即可下载并自动载入；本机已下载的缓存项目支持本地秒开，无需重复联网校验。
- **灵活导出**：支持按图片 / 视频 / 原始文件分类导出、目录扁平化，以及「按分类整理目录」预设（自动归整 `materials`、`effects`、`masks`、`models`、`xray`）。

## 📦 安装与构建

### 下载发布版

前往 [Releases](https://github.com/anpplex/WallpaperExtractor/releases) 下载最新版本压缩包，解压后将 `WallpaperExtractor.app` 拖入「应用程序」目录即可使用。

### 从源码编译

1. 克隆仓库：
```bash
git clone https://github.com/anpplex/WallpaperExtractor.git
cd WallpaperExtractor
```

2. 使用命令行或 Xcode 编译 Release 版：
```bash
xcodebuild -project WallpaperExtractor.xcodeproj \
  -scheme WallpaperExtractor \
  -configuration Release \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=YES \
  build
```

### 安装 SteamCMD（用于下载创意工坊项目）

```bash
mkdir -p ~/Steam && cd ~/Steam
curl -sqL "https://steamcdn-a.akamaihd.net/client/installer/steamcmd_osx.tar.gz" | tar zxvf -
```

也可直接在应用内「下载」弹窗中点击「安装 SteamCMD」自动下载解压配置。

## 💻 运行环境

- macOS 15.6 或更高版本（Apple Silicon）
- SteamCMD（仅从 Steam 创意工坊下载新项目时需要）
- Xcode 15.0+（仅从源码编译时需要）

## 📃 开源协议

本项目基于 [Apache License 2.0](LICENSE.md) 协议开源。

## ⚠️ 免责声明

本工具与 Wallpaper Engine 或 Valve Corporation 无任何关联或背书关系。请尊重原作者版权，仅在获得合法授权的范围内使用提取的资源内容。

---

## English

A native **macOS** (SwiftUI) application for unpacking Wallpaper Engine `.pkg` files and downloading/previewing Steam Workshop items.

### Key Highlights (v2.1.0)
- **Simplified Chinese UI** across package browsing, SteamCMD downloads, Workshop library management, preview, and export sheets.
- **PKG & TEX Extraction**: Browse hierarchical `.pkg` entries, drag out raw files, decode `.tex` textures (`RGBA8888`, `DXT1/3/5`, `RG88`, `R8`, `TEXB0001–0004`, optional mipmaps) to PNG, and extract embedded MP4 videos.
- **Non-PKG Web & Video Workshop Support**: Directly load and export uncompressed Workshop folders (`project.json`, `index.html`, `.webm`, `.mp4`, `.webp`), with built-in `.webm` and text previews plus one-click `.zip` packaging (`打包整包为 .zip…`).
- **SteamCMD Workshop Integration**: Login with Steam Guard support, download by Workshop URL or numeric ID, and instant cache loading for already downloaded items.

### Build & Download
- Prebuilt releases: [GitHub Releases](https://github.com/anpplex/WallpaperExtractor/releases)
- Clone & build:
  ```bash
  git clone https://github.com/anpplex/WallpaperExtractor.git
  cd WallpaperExtractor
  xcodebuild -project WallpaperExtractor.xcodeproj -scheme WallpaperExtractor -configuration Release CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES build
  ```
- Requirements: macOS 15.6+, SteamCMD (for Workshop downloads), Xcode 15.0+ (for building from source). Licensed under [Apache License 2.0](LICENSE.md).
