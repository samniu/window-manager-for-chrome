import AppKit
import CWMShared

/// 从 Chrome 的 Local State 读出来的一个资料。
struct ChromeProfile: Identifiable, Equatable {
    var id: String { dir }
    let dir: String          // 资料文件夹名，比如 "Default"、"Profile 2"
    let chromeName: String   // Chrome 里显示的资料名
    let email: String        // 登录 Chrome 的 Google 账号（没登录则为空）
    let gaiaId: String
    let chromeColorHex: String?
    let avatarPath: String?  // Google 头像图片（如果有）
    let order: Int
}

enum ChromeLocalState {
    /// 读 ~/Library/Application Support/Google/Chrome/Local State。
    /// 只读资料名、账号邮箱、颜色这些显示信息，不碰任何密码或 Cookie。
    static func loadProfiles() -> [ChromeProfile] {
        let url = CWMPaths.chromeDir.appendingPathComponent("Local State")
        guard let data = try? Data(contentsOf: url),
              let root = CWMJSON.decode(data),
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any]
        else { return [] }

        let orderList = (profile["profiles_order"] as? [String]) ?? []
        var result: [ChromeProfile] = []
        for (dir, value) in cache {
            guard let info = value as? [String: Any] else { continue }
            let name = (info["name"] as? String) ?? dir
            let email = (info["user_name"] as? String) ?? ""
            let gaia = (info["gaia_id"] as? String) ?? ""

            var colorHex: String?
            for key in ["profile_highlight_color", "default_avatar_fill_color"] {
                if let n = info[key] as? NSNumber {
                    colorHex = NSColor.fromSkColor(n.int64Value).hexString
                    break
                }
            }

            let avatar = CWMPaths.chromeDir
                .appendingPathComponent(dir)
                .appendingPathComponent("Google Profile Picture.png").path
            let avatarPath = FileManager.default.fileExists(atPath: avatar) ? avatar : nil

            let order = orderList.firstIndex(of: dir) ?? (1000 + result.count)
            result.append(ChromeProfile(dir: dir, chromeName: name, email: email, gaiaId: gaia,
                                        chromeColorHex: colorHex, avatarPath: avatarPath, order: order))
        }
        return result.sorted { a, b in
            a.order != b.order ? a.order < b.order : a.dir.localizedStandardCompare(b.dir) == .orderedAscending
        }
    }
}

/// 用户给资料设的名称、颜色、图标（存在本机 profile-styles.json）。
struct ProfileStyle: Codable, Equatable {
    var name: String?
    var color: String?   // "#RRGGBB"
    var icon: String?    // 一个表情或字，比如 "💼"
}

enum StyleStore {
    static func load() -> [String: ProfileStyle] {
        guard let data = try? Data(contentsOf: CWMPaths.stylesFile),
              let styles = try? JSONDecoder().decode([String: ProfileStyle].self, from: data)
        else { return [:] }
        return styles
    }

    static func save(_ styles: [String: ProfileStyle]) {
        do {
            try CWMPaths.ensureSupportDir()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(styles)
            try data.write(to: CWMPaths.stylesFile, options: .atomic)
        } catch {
            NSLog("ChromeWindowManager: 保存资料样式失败 \(error)")
        }
    }
}

/// 小程序版本号（来自 Info.plist，由 VERSION 文件决定）。
enum AppInfo {
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "开发版"
    }
    /// 「请我喝杯咖啡」的付款页，和插件 extension/config.js 里的 COFFEE_URL 一样。
    static let coffeeURL = URL(string: "https://buy.stripe.com/7sY14n4Jg0GVfhWbvW7AI04")
}

/// 记住哪些资料装过插件（只存资料文件夹名）。
enum KnownProfilesStore {
    private static var file: URL { CWMPaths.supportDir.appendingPathComponent("known-profiles.json") }

    static func load() -> Set<String> {
        guard let data = try? Data(contentsOf: file),
              let list = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return Set(list)
    }

    static func save(_ dirs: Set<String>) {
        do {
            try CWMPaths.ensureSupportDir()
            let data = try JSONEncoder().encode(dirs.sorted())
            try data.write(to: file, options: .atomic)
        } catch {
            NSLog("ChromeWindowManager: 保存资料记录失败 \(error)")
        }
    }
}

@MainActor
enum ChromeLauncher {
    static let bundleID = "com.google.Chrome"

    /// 打开指定资料的一个新窗口：open -na "Google Chrome" --args --profile-directory=<dir>
    static func openProfile(_ dir: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-na", "Google Chrome", "--args", "--profile-directory=\(dir)"]
        do {
            try process.run()
        } catch {
            NSLog("ChromeWindowManager: 打开资料失败 \(error)")
        }
    }

    /// 把 Chrome 切到前台：先取消隐藏（⌘H），再激活，盖过其他程序。
    /// 如果 0.25 秒后 Chrome 还没到前台，再通过系统的「打开程序」激活一次。
    static func activateChrome() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        if app.isHidden { app.unhide() }
        if #available(macOS 14.0, *) {
            NSApp.yieldActivation(to: app)
        }
        app.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard !app.isActive, let url = app.bundleURL else { return }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
    }
}
