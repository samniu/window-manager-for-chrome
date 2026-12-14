import AppKit
import SwiftUI

/// 像 Spotlight 一样的浮动面板：不会把小程序切到前台，但能接收键盘输入。
final class SwitcherPanel: NSPanel {
    /// 返回 true 表示这个按键已经处理了。
    var keyHandler: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let keyHandler {
            // 正在用中文输入法打字（有未上屏的拼音）时，方向键和回车交给输入法。
            let composing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
            if !composing, keyHandler(event) { return }
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        orderOut(nil) // 点到别处就收起
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

@MainActor
final class SwitcherController {
    private let model: AppModel
    private let panel: SwitcherPanel
    private weak var searchField: NSTextField?

    init(model: AppModel) {
        self.model = model
        panel = SwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        let root = SwitcherView(model: model, onSearchFieldReady: { [weak self] field in
            self?.searchField = field
        })
        let hosting = NSHostingView(rootView: root)
        hosting.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = hosting

        panel.keyHandler = { [weak self] event in
            guard let self else { return false }
            return self.handleKey(event)
        }

        model.onActivateRow = { [weak self] row in
            self?.hide()
            self?.model.perform(row)
        }

        model.onOpenCoffee = { [weak self] in
            self?.hide()
            if let url = AppInfo.coffeeURL {
                NSWorkspace.shared.open(url)
            }
        }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        model.reloadProfiles()
        model.query = ""
        model.selection = 0
        positionOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        if let searchField {
            searchField.stringValue = ""
            panel.makeFirstResponder(searchField)
        }
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { panel.center(); return }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.minY + visible.height * 0.62 - size.height / 2
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 125: model.moveSelection(1); return true            // ↓
        case 126: model.moveSelection(-1); return true           // ↑
        case 36, 76: model.activateSelected(); return true       // 回车
        case 53: hide(); return true                             // esc
        case 48:                                                 // tab / shift-tab
            model.moveSelection(flags.contains(.shift) ? -1 : 1); return true
        default: break
        }
        // ⌘1 … ⌘9 直接切换到第几行
        if flags.contains(.command), let ch = event.charactersIgnoringModifiers, let n = Int(ch), (1...9).contains(n) {
            model.activate(index: n - 1)
            return true
        }
        return false
    }
}

// MARK: - SwiftUI 视图

struct SwitcherView: View {
    @ObservedObject var model: AppModel
    var onSearchFieldReady: (NSTextField) -> Void

    var body: some View {
        let rows = model.filteredRows
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                SearchField(text: $model.query, placeholder: "搜索账号、资料名或页面标题", onCreate: onSearchFieldReady)
                    .frame(height: 28)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()

            if rows.isEmpty {
                VStack(spacing: 6) {
                    Text(model.profiles.isEmpty ? "没有读到 Chrome 资料" : "没有匹配的账号")
                        .foregroundStyle(.secondary)
                    if model.profiles.isEmpty {
                        Text("请确认已安装 Google Chrome 并至少打开过一次。")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                SwitcherRowView(row: row, index: index, selected: index == model.selection,
                                                avatar: model.avatar(row.avatarPath))
                                    .id(row.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { model.onActivateRow?(row) }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selection) { newValue in
                        let current = model.filteredRows
                        if current.indices.contains(newValue) {
                            proxy.scrollTo(current[newValue].id)
                        }
                    }
                }
            }

            Divider()
            // 底栏：左边按键提示，中间「请我喝杯咖啡」，右边版本号（和插件弹出窗口一样）。
            HStack(spacing: 12) {
                Text("↑↓ 选择　回车 切换　⌘1–9 直接切换　esc 关闭")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if AppInfo.coffeeURL != nil {
                    Button {
                        model.onOpenCoffee?()
                    } label: {
                        Text("☕ 请我喝杯咖啡")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("打开付款页，请作者喝杯咖啡")
                }
                Text("v\(AppInfo.version)")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
        }
        .frame(width: 760, height: 520)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SwitcherRowView: View {
    let row: SwitcherRow
    let index: Int
    let selected: Bool
    let avatar: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(row.color)
                .frame(width: 4)
                .frame(minHeight: 36)

            ProfileBadge(color: row.color, icon: row.icon, name: row.name, avatar: avatar)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if !row.email.isEmpty {
                    // 长邮箱换行显示，最多两行，不再截成「…」。
                    Text(row.email)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 190, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.titleText)
                    .font(.system(size: 13))
                    .foregroundStyle(row.kind == .window ? Color.primary : Color.secondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                if !row.detailText.isEmpty {
                    Text(row.detailText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.22) : Color.clear)
        )
    }
}

/// 账号图标：自定义表情 > Google 头像 > 首字。外圈是账号颜色。
struct ProfileBadge: View {
    let color: Color
    let icon: String?
    let name: String
    let avatar: NSImage?
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.18))
            if let icon {
                Text(icon).font(.system(size: size * 0.55))
            } else if let avatar {
                Image(nsImage: avatar)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size - 4, height: size - 4)
                    .clipShape(Circle())
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(color)
            }
            Circle().stroke(color, lineWidth: 2)
        }
        .frame(width: size, height: size)
    }
}

/// 毛玻璃背景。
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// 用 AppKit 文本框做搜索框，这样面板每次弹出都能可靠地把光标放进去。
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onCreate: (NSTextField) -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.placeholderString = placeholder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20)
        field.delegate = context.coordinator
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        onCreate(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text && field.currentEditor()?.hasMarkedTextSafe != true {
            field.stringValue = text
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }
    }
}

private extension NSText {
    var hasMarkedTextSafe: Bool { (self as? NSTextView)?.hasMarkedText() ?? false }
}
