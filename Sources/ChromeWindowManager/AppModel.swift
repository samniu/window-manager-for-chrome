import AppKit
import SwiftUI
import CWMShared

/// 插件报告的一个窗口。
struct ChromeWindowInfo: Equatable {
    let id: Int
    let focused: Bool
    let state: String
    let tabCount: Int
    let title: String
    let host: String
    let lastFocused: Double

    init?(_ dict: [String: Any]) {
        guard let id = (dict["id"] as? NSNumber)?.intValue else { return nil }
        self.id = id
        focused = (dict["focused"] as? Bool) ?? false
        state = (dict["state"] as? String) ?? "normal"
        tabCount = (dict["tabCount"] as? NSNumber)?.intValue ?? 0
        title = (dict["title"] as? String) ?? ""
        host = (dict["host"] as? String) ?? ""
        lastFocused = (dict["lastFocused"] as? NSNumber)?.doubleValue ?? 0
    }
}

/// 一个插件连接（= 一个正在运行的 Chrome 资料）。
struct ExtensionConnection {
    let id: Int
    var email = ""
    var gaiaId = ""
    var manualProfileDir = ""
    var profileDir: String?        // 识别出来的资料文件夹
    var windows: [ChromeWindowInfo] = []
    var lastWelcomeKey = ""        // 避免重复发同样的 welcome
}

/// 面板和菜单里的一行。
struct SwitcherRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case window        // 已打开的窗口，回车切过去
        case noWindow      // 资料在运行但没有窗口，回车新开一个
        case notRunning    // 装过插件、现在没打开，回车用命令行打开
        case noExtension   // 这个资料从没连上过插件，看不到它的窗口，回车只能新开
    }

    let id: String
    let kind: Kind
    let profileDir: String?
    let name: String
    let email: String
    let colorHex: String
    let icon: String?
    let avatarPath: String?
    let window: ChromeWindowInfo?
    let connectionID: Int?

    var color: Color { Color(nsColor: NSColor(hex: colorHex) ?? .gray) }

    var titleText: String {
        switch kind {
        case .window:
            let t = window?.title ?? ""
            return t.isEmpty ? "新标签页" : t
        case .noWindow: return "没有打开的窗口 · 回车新开一个"
        case .notRunning: return "未打开 · 回车打开这个账号"
        case .noExtension: return "未装插件 · 回车新开窗口"
        }
    }

    var detailText: String {
        guard kind == .window, let w = window else { return "" }
        var parts = ["\(w.tabCount) 个标签页"]
        if !w.host.isEmpty { parts.append(w.host) }
        if w.state == "minimized" { parts.append("已最小化") }
        if w.focused { parts.append("当前窗口") }
        return parts.joined(separator: " · ")
    }

    /// 搜索时匹配的文字。
    var searchText: String {
        [name, email, profileDir ?? "", window?.title ?? "", window?.host ?? ""]
            .joined(separator: " ").lowercased()
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var profiles: [ChromeProfile] = []
    @Published private(set) var styles: [String: ProfileStyle] = [:]
    @Published private(set) var connections: [Int: ExtensionConnection] = [:]
    @Published var query: String = "" { didSet { selection = 0 } }
    @Published var selection: Int = 0

    let hub = Hub()
    /// 连上过插件的资料（存在本机），用来区分「没打开」和「还没装插件」。
    private var knownProfiles: Set<String> = KnownProfilesStore.load()
    private var closedConnections = Set<Int>()
    private var avatarCache: [String: NSImage] = [:]
    /// 发给插件弹出窗口的小头像（data URL），按图片路径缓存。
    private var avatarDataCache: [String: String] = [:]

    /// 面板选中一行后的动作由控制器处理（先收起面板再切换）。
    var onActivateRow: ((SwitcherRow) -> Void)?
    /// 面板底栏点了「请我喝杯咖啡」（先收起面板再打开付款页）。
    var onOpenCoffee: (() -> Void)?

    init() {
        styles = StyleStore.load()
        reloadProfiles()
        hub.onMessage = { [weak self] id, message in self?.handle(id, message) }
        hub.onDisconnect = { [weak self] id in self?.disconnect(id) }
    }

    // MARK: - 资料和样式

    func reloadProfiles() {
        let fresh = ChromeLocalState.loadProfiles()
        if fresh != profiles {
            profiles = fresh
            avatarCache.removeAll()
            avatarDataCache.removeAll()
            for id in connections.keys { resolveAndWelcome(id) }
        }
    }

    func profile(_ dir: String?) -> ChromeProfile? {
        guard let dir else { return nil }
        return profiles.first { $0.dir == dir }
    }

    func displayName(_ p: ChromeProfile) -> String {
        if let n = styles[p.dir]?.name?.trimmingCharacters(in: .whitespaces), !n.isEmpty { return n }
        return p.chromeName
    }

    func colorHex(_ p: ChromeProfile) -> String {
        if let c = styles[p.dir]?.color, NSColor(hex: c) != nil { return c }
        if let c = p.chromeColorHex { return c }
        let index = profiles.firstIndex(of: p) ?? 0
        return defaultPalette[index % defaultPalette.count]
    }

    func icon(_ p: ChromeProfile) -> String? {
        if let i = styles[p.dir]?.icon?.trimmingCharacters(in: .whitespaces), !i.isEmpty { return i }
        return nil
    }

    func avatar(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        if let cached = avatarCache[path] { return cached }
        let image = NSImage(contentsOfFile: path)
        avatarCache[path] = image
        return image
    }

    /// 把头像缩成 64×64 的 PNG，转成 data URL 给插件弹出窗口用，和面板显示同一张图。
    func avatarDataURL(_ path: String?) -> String? {
        guard let path else { return nil }
        if let cached = avatarDataCache[path] { return cached }
        guard let image = avatar(path), image.size.width > 0, image.size.height > 0 else { return nil }
        let side = 64
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let edge = CGFloat(side)
        let scale = max(edge / image.size.width, edge / image.size.height)
        let w = image.size.width * scale
        let h = image.size.height * scale
        image.draw(in: NSRect(x: (edge - w) / 2, y: (edge - h) / 2, width: w, height: h),
                   from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let url = "data:image/png;base64," + png.base64EncodedString()
        avatarDataCache[path] = url
        return url
    }

    func updateStyle(_ dir: String, _ change: (inout ProfileStyle) -> Void) {
        var style = styles[dir] ?? ProfileStyle()
        change(&style)
        if style.name?.isEmpty == true { style.name = nil }
        if style.icon?.isEmpty == true { style.icon = nil }
        styles[dir] = (style == ProfileStyle()) ? nil : style
        StyleStore.save(styles)
        pushStyle(to: dir)
    }

    func resetStyle(_ dir: String) {
        styles[dir] = nil
        StyleStore.save(styles)
        pushStyle(to: dir)
    }

    private func pushStyle(to dir: String) {
        guard let p = profile(dir) else { return }
        for conn in connections.values where conn.profileDir == dir {
            hub.send(conn.id, ["type": "style", "label": displayName(p), "color": colorHex(p)])
        }
    }

    // MARK: - 插件消息

    private func handle(_ id: Int, _ message: [String: Any]) {
        guard !closedConnections.contains(id) else { return }
        var conn = connections[id] ?? ExtensionConnection(id: id)
        switch message["type"] as? String {
        case "hello":
            conn.email = (message["email"] as? String) ?? ""
            conn.gaiaId = (message["gaiaId"] as? String) ?? ""
            conn.manualProfileDir = (message["manualProfileDir"] as? String) ?? ""
            conn.lastWelcomeKey = ""
            connections[id] = conn
            // 新登录的资料可能还不在我们读到的列表里，重新读一次。
            reloadProfiles()
            resolveAndWelcome(id)
        case "state":
            let list = (message["windows"] as? [[String: Any]]) ?? []
            conn.windows = list.compactMap(ChromeWindowInfo.init)
            connections[id] = conn
        case "listRequest":
            // 插件弹出窗口要全部资料的窗口列表。
            connections[id] = conn
            reloadProfiles()
            let reqId = (message["reqId"] as? NSNumber)?.intValue ?? 0
            let myDir = conn.profileDir
            let rows: [[String: Any]] = allRows.map { row in
                let mine = row.connectionID == id || (myDir != nil && row.profileDir == myDir)
                return rowDictionary(row, isThisProfile: mine)
            }
            // 头像按资料目录只发一份；Chrome 规定一条消息不能超过 1MB，总量留足余量。
            var avatars: [String: String] = [:]
            var avatarBytes = 0
            for row in allRows {
                guard row.icon == nil, let dir = row.profileDir, avatars[dir] == nil,
                      let url = avatarDataURL(row.avatarPath) else { continue }
                if avatarBytes + url.utf8.count > 600_000 { break }
                avatars[dir] = url
                avatarBytes += url.utf8.count
            }
            hub.send(id, ["type": "list", "reqId": reqId, "rows": rows, "avatars": avatars])
        case "activate":
            // 插件弹出窗口里点了某一行。
            connections[id] = conn
            if let rowId = message["rowId"] as? String,
               let row = allRows.first(where: { $0.id == rowId }) {
                perform(row)
            }
        default:
            break
        }
    }

    /// 发给插件弹出窗口的一行（文字和颜色；头像另外按资料目录发）。
    private func rowDictionary(_ row: SwitcherRow, isThisProfile: Bool) -> [String: Any] {
        let kind: String
        switch row.kind {
        case .window: kind = "window"
        case .noWindow: kind = "noWindow"
        case .notRunning: kind = "notRunning"
        case .noExtension: kind = "noExtension"
        }
        return [
            "id": row.id,
            "kind": kind,
            "name": row.name,
            "email": row.email,
            "color": row.colorHex,
            "icon": row.icon ?? "",
            "title": row.titleText,
            "detail": row.detailText,
            "profileDir": row.profileDir ?? "",
            "isThisProfile": isThisProfile,
        ]
    }

    private func disconnect(_ id: Int) {
        closedConnections.insert(id)
        connections[id] = nil
    }

    /// 判断插件属于哪个资料：手动指定 > Google 账号 id > 邮箱。
    private func resolve(_ conn: ExtensionConnection) -> String? {
        if !conn.manualProfileDir.isEmpty { return conn.manualProfileDir }
        if !conn.gaiaId.isEmpty, let p = profiles.first(where: { $0.gaiaId == conn.gaiaId }) { return p.dir }
        if !conn.email.isEmpty,
           let p = profiles.first(where: { $0.email.caseInsensitiveCompare(conn.email) == .orderedSame }) {
            return p.dir
        }
        return nil
    }

    private func resolveAndWelcome(_ id: Int) {
        guard var conn = connections[id] else { return }
        conn.profileDir = resolve(conn)
        if let dir = conn.profileDir, !knownProfiles.contains(dir) {
            knownProfiles.insert(dir)
            KnownProfilesStore.save(knownProfiles)
        }
        let p = profile(conn.profileDir)
        let label = p.map { displayName($0) } ?? (conn.email.isEmpty ? "未识别" : conn.email)
        let color = p.map { colorHex($0) } ?? "#888888"
        let list: [[String: Any]] = profiles.map { ["dir": $0.dir, "name": displayName($0), "email": $0.email] }
        let key = "\(conn.profileDir ?? "")|\(label)|\(color)|\(profiles.map(\.dir).joined(separator: ","))"
        if key != conn.lastWelcomeKey {
            conn.lastWelcomeKey = key
            hub.send(id, ["type": "welcome", "profileDir": conn.profileDir ?? "",
                          "label": label, "color": color, "profiles": list,
                          "appVersion": AppInfo.version])
        }
        connections[id] = conn
    }

    // MARK: - 行列表

    var allRows: [SwitcherRow] {
        var rows: [SwitcherRow] = []
        let conns = connections.values.sorted { $0.id < $1.id }

        for p in profiles {
            let mine = conns.filter { $0.profileDir == p.dir }
            let name = displayName(p)
            let hex = colorHex(p)
            let ic = icon(p)
            let windows = mine.flatMap { c in c.windows.map { (c.id, $0) } }
                .sorted { a, b in
                    // 最近用过的窗口排前面，回车默认就回到它
                    a.1.lastFocused != b.1.lastFocused ? a.1.lastFocused > b.1.lastFocused : a.1.id < b.1.id
                }
            if !windows.isEmpty {
                for (cid, w) in windows {
                    rows.append(SwitcherRow(id: "\(p.dir)#\(cid)#\(w.id)", kind: .window, profileDir: p.dir,
                                            name: name, email: p.email, colorHex: hex, icon: ic,
                                            avatarPath: p.avatarPath, window: w, connectionID: cid))
                }
            } else {
                let kind: SwitcherRow.Kind = !mine.isEmpty ? .noWindow
                    : (knownProfiles.contains(p.dir) ? .notRunning : .noExtension)
                rows.append(SwitcherRow(id: p.dir, kind: kind,
                                        profileDir: p.dir, name: name, email: p.email, colorHex: hex,
                                        icon: ic, avatarPath: p.avatarPath, window: nil,
                                        connectionID: mine.first?.id))
            }
        }

        // 识别不出资料的插件，也照样列出来，至少能切换。
        for c in conns where c.profileDir == nil || profile(c.profileDir) == nil {
            let name = c.email.isEmpty ? "未识别的资料" : c.email
            for w in c.windows.sorted(by: { $0.id < $1.id }) {
                rows.append(SwitcherRow(id: "unknown#\(c.id)#\(w.id)", kind: .window, profileDir: c.profileDir,
                                        name: name, email: "到插件设置里选一下它属于哪个资料",
                                        colorHex: "#888888", icon: "?", avatarPath: nil,
                                        window: w, connectionID: c.id))
            }
        }
        return rows
    }

    var filteredRows: [SwitcherRow] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let rows = allRows
        guard !q.isEmpty else { return rows }
        let words = q.split(separator: " ").map(String.init)
        return rows.filter { row in words.allSatisfy { row.searchText.contains($0) } }
    }

    func moveSelection(_ delta: Int) {
        let count = filteredRows.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    func activateSelected() {
        let rows = filteredRows
        guard rows.indices.contains(selection) else { return }
        onActivateRow?(rows[selection])
    }

    func activate(index: Int) {
        let rows = filteredRows
        guard rows.indices.contains(index) else { return }
        onActivateRow?(rows[index])
    }

    /// 真正执行切换。
    func perform(_ row: SwitcherRow) {
        switch row.kind {
        case .window:
            guard let cid = row.connectionID, let w = row.window else { return }
            // 1. 先让插件还原并聚焦目标窗口（最小化的会先还原）。
            // 2. 再把 Chrome 切到前台（隐藏的会先取消隐藏）。
            // 3. 稍后再聚焦两次，防止被 Chrome 原来的前台窗口盖住，或切桌面的动画还没结束。
            hub.send(cid, ["type": "focus", "windowId": w.id])
            ChromeLauncher.activateChrome()
            for delay in [0.15, 0.45] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [hub] in
                    hub.send(cid, ["type": "focus", "windowId": w.id])
                }
            }
        case .noWindow:
            if let cid = row.connectionID {
                ChromeLauncher.activateChrome()
                hub.send(cid, ["type": "newWindow"])
            } else if let dir = row.profileDir {
                ChromeLauncher.openProfile(dir)
            }
        case .notRunning, .noExtension:
            // 这个资料没有连着的插件 = 小程序看不到它有窗口，只能让 Chrome 打开它（会开新窗口）。
            if let dir = row.profileDir { ChromeLauncher.openProfile(dir) }
        }
    }
}
