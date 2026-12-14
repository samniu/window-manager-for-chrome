import AppKit
import Carbon
import CWMShared

@main
enum ChromeWindowManagerMain {
    private static var delegate: AppDelegate?

    @MainActor
    static func main() {
        let app = NSApplication.shared
        let d = AppDelegate()
        delegate = d
        app.delegate = d
        app.setActivationPolicy(.accessory) // 只在菜单栏出现，不占 Dock
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var model: AppModel!
    private var switcher: SwitcherController!
    private var settings: SettingsWindowController!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?

    /// 全局快捷键：⌥ Space。想换的话改这里（键码见 Carbon 的 kVK_ 常量）。
    private let hotKeyCode = UInt32(kVK_Space)
    private let hotKeyModifiers = UInt32(controlKey | optionKey)
    private let hotKeyLabel = "⌃⌥Space"

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)

        if Hub.anotherInstanceIsRunning() {
            let alert = NSAlert()
            alert.messageText = "窗口管家 for Chrome已经在运行了"
            alert.informativeText = "看一下屏幕右上角的菜单栏。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        model = AppModel()
        switcher = SwitcherController(model: model)
        settings = SettingsWindowController(model: model)

        do {
            try model.hub.start()
        } catch {
            let alert = NSAlert()
            alert.messageText = "本地通信启动失败"
            alert.informativeText = "\(error)"
            alert.runModal()
        }

        setUpStatusItem()

        hotKey = HotKey(keyCode: hotKeyCode, modifiers: hotKeyModifiers) { [weak self] in
            self?.switcher.toggle()
        }
        if hotKey == nil {
            let alert = NSAlert()
            alert.messageText = "快捷键 \(hotKeyLabel) 注册失败"
            alert.informativeText = "可能被别的程序占用了。仍然可以点菜单栏图标使用。"
            alert.runModal()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.hub.stop()
    }

    // MARK: - 菜单栏

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // 自己画的菜单栏图标（模板图，跟随浅色/深色菜单栏）；找不到时用系统图标。
            let image: NSImage?
            if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
               let custom = NSImage(contentsOf: url) {
                custom.size = NSSize(width: 18, height: 18)
                image = custom
            } else {
                image = NSImage(systemSymbolName: "macwindow.on.rectangle",
                                accessibilityDescription: "窗口管家 for Chrome")
            }
            image?.isTemplate = true
            image?.accessibilityDescription = "窗口管家 for Chrome"
            button.image = image
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// 每次点开菜单都重建：上面是所有窗口（点一下就切过去），下面是功能。
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        model.reloadProfiles()

        let versionItem = NSMenuItem(title: "窗口管家 for Chrome v\(AppInfo.version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        let overview = NSMenuItem(title: "打开总览面板（\(hotKeyLabel)）", action: #selector(openSwitcher), keyEquivalent: "")
        overview.target = self
        menu.addItem(overview)
        menu.addItem(.separator())

        let rows = model.allRows
        if rows.isEmpty {
            let empty = NSMenuItem(title: "没有读到 Chrome 资料", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for row in rows.prefix(40) {
            let title: String
            switch row.kind {
            case .window:
                let t = row.titleText
                let shortTitle = t.count > 40 ? String(t.prefix(40)) + "…" : t
                title = "\(row.name) — \(shortTitle)（\(row.window?.tabCount ?? 0)）"
            case .noWindow:
                title = "\(row.name) — 没有窗口，点击新开"
            case .notRunning:
                title = "\(row.name) — 未打开，点击打开"
            case .noExtension:
                title = "\(row.name) — 还没装插件，点击会新开窗口"
            }
            let item = NSMenuItem(title: title, action: #selector(menuRowClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = row.id
            item.image = (NSColor(hex: row.colorHex) ?? .gray).dotImage()
            if row.window?.focused == true { item.state = .on }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "账号标识设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quit = NSMenuItem(title: "退出 窗口管家 for Chrome", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func openSwitcher() {
        // 等菜单收起后再弹面板，否则面板会立刻失去焦点。
        DispatchQueue.main.async { [weak self] in self?.switcher.show() }
    }

    @objc private func menuRowClicked(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let row = model.allRows.first(where: { $0.id == id }) else { return }
        model.perform(row)
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
