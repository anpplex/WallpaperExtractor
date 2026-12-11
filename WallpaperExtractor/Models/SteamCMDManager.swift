import AppKit
import Combine
import Foundation

@MainActor
class SteamCMDManager: ObservableObject {
    @Published var isLoggedIn: Bool = false
    @Published var username: String = ""
    @Published var isDownloading: Bool = false
    @Published var downloadProgress: String = ""
    @Published var lastDownloadedPath: URL?
    @Published var configuredSteamCMDPath: URL? {
        didSet {
            if let url = configuredSteamCMDPath {
                UserDefaults.standard.set(url.path, forKey: Self.defaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
            }
            objectWillChange.send()
        }
    }

    private static let defaultsKey = "steamcmd.path"
    private static let usernameDefaultsKey = "steamcmd.username"
    private var userSignedOutManually: Bool = false

    private var defaultSteamCMDURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Steam")
            .appendingPathComponent("steamcmd")
    }

    private var secondaryDefaultSteamCMDURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Steam")
            .appendingPathComponent("steamcmd.sh")
    }

    private var steamCMDURL: URL {
        if let set = configuredSteamCMDPath { return set }
        // Prefer 'steamcmd', fallback to 'steamcmd.sh'
        let fm = FileManager.default
        if fm.fileExists(atPath: defaultSteamCMDURL.path) { return defaultSteamCMDURL }
        if fm.fileExists(atPath: secondaryDefaultSteamCMDURL.path) {
            return secondaryDefaultSteamCMDURL
        }
        return defaultSteamCMDURL
    }

    private var steamDirectoryURL: URL { steamCMDURL.deletingLastPathComponent() }

    private var steamDataDirectoryURLs: [URL] {
        let appSupportSteam = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
            .appendingPathComponent("Steam")
        var candidates = [appSupportSteam]
        if steamDirectoryURL.standardizedFileURL != appSupportSteam.standardizedFileURL {
            candidates.append(steamDirectoryURL)
        }
        return candidates
    }

    let workshopAppID = "431960"  // Wallpaper Engine

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.defaultsKey) {
            let url = URL(fileURLWithPath: saved)
            if FileManager.default.fileExists(atPath: url.path) { configuredSteamCMDPath = url }
        }
        if let savedUser = UserDefaults.standard.string(forKey: Self.usernameDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !savedUser.isEmpty
        {
            username = savedUser
        }
        checkLoginStatus()
    }

    var isSteamCMDInstalled: Bool {
        let fm = FileManager.default
        if let set = configuredSteamCMDPath, fm.fileExists(atPath: set.path) { return true }
        if fm.fileExists(atPath: defaultSteamCMDURL.path) { return true }
        if fm.fileExists(atPath: secondaryDefaultSteamCMDURL.path) { return true }
        return false
    }

    // Expose the currently selected or detected path for UI display (show configured even if missing)
    var effectiveSteamCMDURL: URL? {
        if let set = configuredSteamCMDPath { return set }
        let fm = FileManager.default
        if fm.fileExists(atPath: defaultSteamCMDURL.path) { return defaultSteamCMDURL }
        if fm.fileExists(atPath: secondaryDefaultSteamCMDURL.path) {
            return secondaryDefaultSteamCMDURL
        }
        return nil
    }

    func checkLoginStatus() {
        let savedUser =
            UserDefaults.standard.string(forKey: Self.usernameDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var hasConnectCache = false
        var detectedAccounts: [String] = []

        for dir in steamDataDirectoryURLs {
            let configURL = dir.appendingPathComponent("config/config.vdf")
            guard let content = try? String(contentsOf: configURL, encoding: .utf8) else {
                continue
            }
            let summary = SteamVDFConfigParser.parse(content)
            if summary.hasConnectCache {
                hasConnectCache = true
            }
            if !summary.accounts.isEmpty {
                detectedAccounts = summary.accounts
            }
            if hasConnectCache {
                break
            }
        }

        let resolvedUsername: String
        if !savedUser.isEmpty,
            detectedAccounts.isEmpty
                || detectedAccounts.contains(where: {
                    $0.caseInsensitiveCompare(savedUser) == .orderedSame
                })
        {
            resolvedUsername = savedUser
        } else if let firstAccount = detectedAccounts.first, !firstAccount.isEmpty {
            resolvedUsername = firstAccount
        } else {
            resolvedUsername = savedUser
        }

        if !resolvedUsername.isEmpty {
            username = resolvedUsername
        }

        if userSignedOutManually {
            isLoggedIn = false
            return
        }

        isLoggedIn = hasConnectCache && !resolvedUsername.isEmpty
    }

    func logout() {
        userSignedOutManually = true
        isLoggedIn = false
    }

    func login(username: String, password: String, steamGuardCode: String? = nil) async throws {
        guard isSteamCMDInstalled else {
            throw SteamCMDError.notInstalled
        }

        self.username = username
        downloadProgress = "正在登录 Steam…"

        do { try prepareSteamCMD() } catch { throw error }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")

        // SteamCMD: login <user> [<pass>] [<Steam Guard code>]
        // Pass guard code as the 3rd login arg (more reliable than +set_steam_guard_code alone).
        // Shell-quote so passwords with special characters don't break the command.
        let qUser = shellQuote(username)
        let qPass = shellQuote(password)
        var command =
            "cd \(shellQuote(steamDirectoryURL.path)) && ./\(steamCMDURL.lastPathComponent)"
        if let code = steamGuardCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty
        {
            let qCode = shellQuote(code)
            command += " +set_steam_guard_code \(qCode) +login \(qUser) \(qPass) \(qCode) +quit"
        } else {
            command += " +login \(qUser) \(qPass) +quit"
        }

        process.arguments = ["-c", command]

        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        try? pipe.fileHandleForWriting.close()

        // Read output on a background thread and update UI on main thread
        var allOutput = ""
        var loginSucceeded = false
        var loginFailed = false
        var waitingForUserInfo = false

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let outputHandle = pipe.fileHandleForReading

                while process.isRunning {
                    let data = outputHandle.availableData
                    if !data.isEmpty, let output = String(data: data, encoding: .utf8) {
                        allOutput += output
                        print("[SteamCMD] \(output)", terminator: "")

                        // Parse steamcmd output for meaningful status updates
                        let lines = output.components(separatedBy: "\n").filter { !$0.isEmpty }
                        for line in lines {
                            // Check for login success/failure indicators
                            if line.contains("Waiting for user info") {
                                waitingForUserInfo = true
                            } else if waitingForUserInfo
                                && line.trimmingCharacters(in: .whitespacesAndNewlines) == "OK"
                            {
                                loginSucceeded = true
                                waitingForUserInfo = false
                            } else if line.contains("Logged in OK")
                                || line.contains("user info...OK")
                            {
                                loginSucceeded = true
                            } else if line.contains("FAILED") || line.contains("Invalid Password")
                                || line.contains("Login Failure")
                            {
                                loginFailed = true
                            }

                            Task { @MainActor in
                                if line.contains("Steam Guard mobile authenticator")
                                    || line.contains("two-factor")
                                {
                                    self.downloadProgress =
                                        "🔐 请在手机 Steam 令牌上批准 Steam Guard…"
                                } else if line.contains("Waiting for confirmation") {
                                    self.downloadProgress =
                                        "🔐 正在等待 Steam Guard 确认…"
                                } else if line.contains("Waiting for client config")
                                    || line.contains("client config")
                                {
                                    self.downloadProgress = "⏳ 正在加载 Steam 配置…"
                                } else if line.contains("Waiting for user info")
                                    || line.contains("user info")
                                {
                                    self.downloadProgress = "⏳ 正在获取用户信息…"
                                } else if line.contains("Logging in user") {
                                    self.downloadProgress = "🔄 正在验证 Steam 身份…"
                                } else if line.contains("Logged in OK") || line.contains("Success")
                                {
                                    self.downloadProgress = "✅ 登录成功！"
                                } else if line.contains("FAILED")
                                    || line.contains("Invalid Password")
                                {
                                    self.downloadProgress = "❌ 登录失败"
                                } else if !line.trimmingCharacters(in: .whitespacesAndNewlines)
                                    .isEmpty
                                {
                                    // Show any non-empty line as progress
                                    self.downloadProgress =
                                        "🔄 \(line.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))"
                                }
                            }
                        }
                    }
                    Thread.sleep(forTimeInterval: 0.1)
                }

                // Read any remaining data
                let remainingData = outputHandle.readDataToEndOfFile()
                if !remainingData.isEmpty, let output = String(data: remainingData, encoding: .utf8)
                {
                    allOutput += output
                    print("[SteamCMD] \(output)", terminator: "")

                    // Check final output for login indicators
                    let lines = output.components(separatedBy: "\n")
                    for (index, line) in lines.enumerated() {
                        if line.contains("Waiting for user info") {
                            waitingForUserInfo = true
                        } else if waitingForUserInfo
                            && line.trimmingCharacters(in: .whitespacesAndNewlines) == "OK"
                        {
                            loginSucceeded = true
                            waitingForUserInfo = false
                        } else if line.contains("Logged in OK") || line.contains("user info...OK") {
                            loginSucceeded = true
                        } else if line.contains("FAILED") || line.contains("Invalid Password")
                            || line.contains("Login Failure")
                        {
                            loginFailed = true
                        }
                    }
                }

                // Also check the complete output for the pattern
                if !loginSucceeded && allOutput.contains("Waiting for user info") {
                    let allLines = allOutput.components(separatedBy: "\n")
                    for (index, line) in allLines.enumerated() {
                        if line.contains("Waiting for user info") && index + 1 < allLines.count {
                            let nextLine = allLines[index + 1].trimmingCharacters(
                                in: .whitespacesAndNewlines)
                            if nextLine == "OK" {
                                loginSucceeded = true
                                break
                            }
                        }
                    }
                }

                print("[SteamCMD] Process completed with exit code: \(process.terminationStatus)")

                process.waitUntilExit()
                continuation.resume()
            }
        }

        // Check for explicit login success in output, not just exit code
        if loginFailed || !loginSucceeded {
            if allOutput.contains("Invalid Password") {
                throw SteamCMDError.loginFailed("用户名或密码无效")
            }
            // Steam Guard / machine not authorized (exit 5 is common)
            if allOutput.contains("not been authenticated")
                || allOutput.contains("Steam Guard")
                || allOutput.contains("two-factor")
                || allOutput.contains("SteamGuard")
            {
                throw SteamCMDError.loginFailed(
                    """
                    需要 Steam Guard 验证。请在下方填入手机令牌/邮箱里的最新验证码后重试（验证码约 30 秒过期）。\
                    也可先在终端完成一次授权：cd ~/Steam && ./steamcmd.sh +login \(username)
                    """
                )
            }
            if allOutput.contains("operation not permitted") {
                throw SteamCMDError.permissionDenied(
                    "执行被拦截。请将 steamcmd 移到 ~/Steam 并运行：chmod +x steamcmd && xattr -d com.apple.quarantine steamcmd"
                )
            }
            if loginFailed {
                throw SteamCMDError.loginFailed("登录失败：\(allOutput)")
            }
            if process.terminationStatus == 0 {
                throw SteamCMDError.loginFailed(
                    "登录流程已结束，但状态不明确。输出：\(allOutput)")
            }
            throw SteamCMDError.loginFailed(
                "进程失败，退出码 \(process.terminationStatus)。输出：\(allOutput)")
        }

        // Explicit success
        userSignedOutManually = false
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        self.username = trimmedUser
        UserDefaults.standard.set(trimmedUser, forKey: Self.usernameDefaultsKey)
        isLoggedIn = true
        downloadProgress = "✅ 已成功登录！"
    }

    /// Single-quote for safe inclusion in `zsh -c` command strings.
    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func parseWorkshopURL(_ urlString: String) throws -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.allSatisfy(\.isNumber) {
            return trimmed
        }
        // Extract workshop item ID from URL like:
        // https://steamcommunity.com/sharedfiles/filedetails/?id=2360329512
        guard let url = URL(string: trimmed),
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let queryItems = components.queryItems,
            let idItem = queryItems.first(where: { $0.name == "id" }),
            let workshopID = idItem.value,
            !workshopID.isEmpty
        else {
            throw SteamCMDError.invalidURL
        }

        return workshopID
    }

    func downloadWorkshopItem(workshopID: String) async throws -> URL {
        let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path
        let downloadPath =
            "\(homeDirectory)/Library/Application Support/Steam/steamapps/workshop/content/\(workshopAppID)/\(workshopID)"
        let cachedURL = URL(fileURLWithPath: downloadPath)
        if FileManager.default.fileExists(
            atPath: cachedURL.appendingPathComponent("project.json").path)
        {
            downloadProgress = "已从本地创意工坊缓存加载 \(workshopID)"
            lastDownloadedPath = cachedURL
            return cachedURL
        }

        guard isSteamCMDInstalled else {
            throw SteamCMDError.notInstalled
        }

        guard isLoggedIn else {
            throw SteamCMDError.notLoggedIn
        }

        let loginUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !loginUser.isEmpty else {
            isLoggedIn = false
            throw SteamCMDError.sessionExpired("未找到已登录的 Steam 用户名，请重新登录")
        }

        isDownloading = true
        downloadProgress = "正在下载创意工坊项目 \(workshopID)…"

        defer {
            isDownloading = false
        }

        do { try prepareSteamCMD() } catch { throw error }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        let cmd =
            "cd \(shellQuote(steamDirectoryURL.path)) && ./\(shellQuote(steamCMDURL.lastPathComponent)) "
            + "+login \(shellQuote(loginUser)) "
            + "+workshop_download_item \(shellQuote(workshopAppID)) \(shellQuote(workshopID)) validate +quit"
        process.arguments = ["-c", cmd]

        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        try? pipe.fileHandleForWriting.close()

        final class OutputBox: @unchecked Sendable {
            var text = ""
        }
        let outputBox = OutputBox()

        let exitCode: Int32 = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let outputHandle = pipe.fileHandleForReading
                while true {
                    let data = outputHandle.availableData
                    if data.isEmpty { break }
                    if let chunk = String(data: data, encoding: .utf8), !chunk.isEmpty {
                        outputBox.text += chunk
                        print("[SteamCMD Download] \(chunk)", terminator: "")
                        let latestLine = chunk
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .last { !$0.isEmpty }
                        if let latestLine {
                            Task { @MainActor in
                                self.downloadProgress = String(latestLine.prefix(120))
                            }
                        }
                    }
                }
                process.waitUntilExit()
                continuation.resume(returning: process.terminationStatus)
            }
        }

        let allOutput = outputBox.text
        print("[SteamCMD Download] Process completed with exit code: \(exitCode)")

        if exitCode == 0 && FileManager.default.fileExists(atPath: downloadPath) {
            downloadProgress = "下载完成！"
            lastDownloadedPath = cachedURL
            return cachedURL
        }

        if Self.isAuthFailureOutput(allOutput) {
            isLoggedIn = false
            throw SteamCMDError.sessionExpired("Steam 登录会话已失效，请重新登录")
        }

        if allOutput.contains("operation not permitted") {
            throw SteamCMDError.permissionDenied(
                "执行被拦截。请将 steamcmd 移到 ~/Steam 并运行：chmod +x steamcmd && xattr -d com.apple.quarantine steamcmd"
            )
        }

        if exitCode == 0 {
            throw SteamCMDError.downloadFailed("下载已完成，但在预期位置未找到文件")
        }

        let trimmedOutput = allOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        throw SteamCMDError.downloadFailed(
            trimmedOutput.isEmpty ? "SteamCMD 进程失败，退出码 \(exitCode)" : trimmedOutput
        )
    }

    private static func isAuthFailureOutput(_ output: String) -> Bool {
        let lower = output.lowercased()
        let indicators = [
            "cached credentials not found",
            "not been authenticated",
            "invalid password",
            "login failure",
            "account logon denied",
            "steam guard",
            "two-factor",
            "not logged on",
            "password:",
        ]
        return indicators.contains { lower.contains($0) }
    }

    func findPKGFiles(in directory: URL) throws -> [URL] {
        let fileManager = FileManager.default
        var pkgFiles: [URL] = []

        if let enumerator = fileManager.enumerator(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles])
        {
            for case let fileURL as URL in enumerator
            where fileURL.pathExtension.lowercased() == "pkg" {
                pkgFiles.append(fileURL)
            }
        }

        return pkgFiles
    }

    func setSteamCMDPath(_ url: URL) {
        print("[SteamCMDManager] Setting steamcmd path -> \(url.path)")
        configuredSteamCMDPath = url
        // Try to make it usable right away
        try? prepareSteamCMD()
    }

    func resetSteamCMDPath() {
        print("[SteamCMDManager] Resetting steamcmd path to default detection")
        configuredSteamCMDPath = nil
    }

    private func prepareSteamCMD() throws {
        guard let url = effectiveSteamCMDURL ?? configuredSteamCMDPath else { return }
        let path = url.path
        // If the file isn't executable, try to chmod +x
        if !FileManager.default.isExecutableFile(atPath: path) {
            let chmod = Process()
            chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
            chmod.arguments = ["+x", path]
            try chmod.run()
            chmod.waitUntilExit()
        }
        // Remove quarantine if present (Gatekeeper can block exec -> operation not permitted)
        let xattrList = Process()
        xattrList.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattrList.arguments = ["-p", "com.apple.quarantine", path]
        let pipe = Pipe()
        xattrList.standardOutput = pipe
        xattrList.standardError = Pipe()
        try? xattrList.run()
        xattrList.waitUntilExit()
        if xattrList.terminationStatus == 0 {  // attribute exists
            let xattrDel = Process()
            xattrDel.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            xattrDel.arguments = ["-d", "com.apple.quarantine", path]
            try? xattrDel.run()
            xattrDel.waitUntilExit()
            if xattrDel.terminationStatus != 0 {
                throw SteamCMDError.permissionDenied(
                    "无法移除 steamcmd 的隔离属性。请运行：xattr -d com.apple.quarantine \"\(path)\""
                )
            }
        }

        // Warn if inside app container; execution may be restricted in some setups
        if path.contains("/Library/Containers/") {
            // Not a hard error, but caller may show this info if subsequent exec fails
            print("[SteamCMDManager] steamcmd is inside an app container: \(path)")
        }
    }

    func installSteamCMD(to installDir: URL? = nil) async throws -> URL {
        let baseDir =
            installDir
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Steam")
        try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)

        let archiveURL = URL(
            string: "https://steamcdn-a.akamaihd.net/client/installer/steamcmd_osx.tar.gz")!
        downloadProgress = "正在下载 SteamCMD…"

        let (tmpFile, response) = try await URLSession.shared.download(from: archiveURL)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SteamCMDError.downloadFailed("下载 SteamCMD 失败")
        }

        downloadProgress = "正在安装 SteamCMD…"
        // Extract archive into baseDir
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.currentDirectoryURL = baseDir
        tar.arguments = ["-xzf", tmpFile.path]
        try tar.run()
        tar.waitUntilExit()
        if tar.terminationStatus != 0 { throw SteamCMDError.downloadFailed("解压失败") }

        // Pick the installed executable: prefer 'steamcmd', fallback to 'steamcmd.sh'
        let fm = FileManager.default
        let exe = baseDir.appendingPathComponent("steamcmd")
        let sh = baseDir.appendingPathComponent("steamcmd.sh")
        let steamcmd = fm.fileExists(atPath: exe.path) ? exe : sh

        // Ensure executable bit
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["+x", steamcmd.path]
        try? chmod.run()
        chmod.waitUntilExit()

        configuredSteamCMDPath = steamcmd
        return steamcmd
    }
}

enum SteamCMDError: LocalizedError {
    case notInstalled
    case notLoggedIn
    case sessionExpired(String)
    case invalidURL
    case loginFailed(String)
    case downloadFailed(String)
    case permissionDenied(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            let expected1 = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                "Steam/steamcmd"
            ).path
            let expected2 = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                "Steam/steamcmd.sh"
            ).path
            return
                "未找到 SteamCMD。请安装或选择已有可执行文件（期望路径：\(expected1) 或 \(expected2)）。"
        case .notLoggedIn:
            return "必须先登录才能下载创意工坊项目"
        case .sessionExpired(let message):
            return message
        case .invalidURL:
            return
                "无效的 Steam 创意工坊链接。期望格式：https://steamcommunity.com/sharedfiles/filedetails/?id=XXXXXXXXX"
        case .loginFailed(let message):
            return "登录失败：\(message)"
        case .downloadFailed(let message):
            return "下载失败：\(message)"
        case .permissionDenied(let message):
            return "权限问题：\(message)"
        }
    }
}

nonisolated struct SteamVDFConfigSummary: Equatable, Sendable {
    let hasConnectCache: Bool
    let accounts: [String]
}

nonisolated enum SteamVDFConfigParser {
    static func parse(_ content: String) -> SteamVDFConfigSummary {
        var hasConnectCache = false
        var accounts: [String] = []
        var seenAccounts = Set<String>()

        let tokens = tokenize(content)
        var sectionStack: [String] = []
        var pendingKey: String?

        for token in tokens {
            switch token {
            case .openBrace:
                let sectionName = pendingKey ?? ""
                sectionStack.append(sectionName)
                pendingKey = nil
                if sectionStack.count >= 2,
                    sectionStack[sectionStack.count - 2].caseInsensitiveCompare("Accounts")
                        == .orderedSame,
                    !sectionName.isEmpty
                {
                    let lower = sectionName.lowercased()
                    if seenAccounts.insert(lower).inserted {
                        accounts.append(sectionName)
                    }
                }
            case .closeBrace:
                if !sectionStack.isEmpty {
                    sectionStack.removeLast()
                }
                pendingKey = nil
            case .string(let value):
                if let key = pendingKey {
                    if let currentSection = sectionStack.last,
                        currentSection.caseInsensitiveCompare("ConnectCache") == .orderedSame,
                        !key.isEmpty,
                        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    {
                        hasConnectCache = true
                    }
                    pendingKey = nil
                } else {
                    pendingKey = value
                }
            }
        }

        return SteamVDFConfigSummary(hasConnectCache: hasConnectCache, accounts: accounts)
    }

    private enum Token {
        case openBrace
        case closeBrace
        case string(String)
    }

    private static func tokenize(_ content: String) -> [Token] {
        var tokens: [Token] = []
        let scalars = Array(content.unicodeScalars)
        let count = scalars.count
        var i = 0

        while i < count {
            let c = scalars[i]
            if c == " " || c == "\t" || c == "\r" || c == "\n" {
                i += 1
                continue
            }
            if c == "/" && i + 1 < count && scalars[i + 1] == "/" {
                i += 2
                while i < count && scalars[i] != "\n" { i += 1 }
                continue
            }
            if c == "{" {
                tokens.append(.openBrace)
                i += 1
                continue
            }
            if c == "}" {
                tokens.append(.closeBrace)
                i += 1
                continue
            }
            if c == "\"" {
                i += 1
                var value = String.UnicodeScalarView()
                while i < count {
                    let ch = scalars[i]
                    if ch == "\\" && i + 1 < count {
                        i += 1
                        value.append(scalars[i])
                        i += 1
                        continue
                    }
                    if ch == "\"" {
                        i += 1
                        break
                    }
                    value.append(ch)
                    i += 1
                }
                tokens.append(.string(String(value)))
                continue
            }
            var value = String.UnicodeScalarView()
            while i < count {
                let ch = scalars[i]
                if ch == " " || ch == "\t" || ch == "\r" || ch == "\n" || ch == "{" || ch == "}"
                    || ch == "\""
                {
                    break
                }
                value.append(ch)
                i += 1
            }
            if !value.isEmpty {
                tokens.append(.string(String(value)))
            }
        }

        return tokens
    }
}
