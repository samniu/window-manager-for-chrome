import AppKit
import SwiftUI

/// 「账号标识设置」：给每个 Chrome 资料改名称、颜色、图标。只存在本机。
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("账号标识")
                .font(.title2.bold())
            Text("名称、颜色、图标会显示在总览面板里，也会同步到每个资料的插件角标上。留空就用 Chrome 自己的资料名和颜色。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.profiles.isEmpty {
                Text("没有读到 Chrome 资料。请确认已安装 Google Chrome 并至少打开过一次。")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            } else {
                HStack(spacing: 10) {
                    Text("图标").frame(width: 46, alignment: .leading)
                    Text("颜色").frame(width: 44, alignment: .leading)
                    Text("显示名称").frame(width: 190, alignment: .leading)
                    Text("Chrome 资料 / 账号")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(model.profiles) { p in
                            ProfileStyleRow(model: model, profile: p)
                            Divider()
                        }
                    }
                }
            }

            Divider()
            Text("小建议：在每个 Chrome 资料里，点右上角头像 → 自定义资料（或 设置 → 外观 → 主题），给每个资料选一个不同的主题颜色。这样整个窗口框都会变色，是最醒目的区分方法。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 420)
    }
}

struct ProfileStyleRow: View {
    @ObservedObject var model: AppModel
    let profile: ChromeProfile

    private var iconBinding: Binding<String> {
        Binding(
            get: { model.styles[profile.dir]?.icon ?? "" },
            set: { newValue in
                // 只保留前 2 个字符（一个表情或一两个字）
                let trimmed = String(newValue.prefix(2))
                model.updateStyle(profile.dir) { $0.icon = trimmed }
            })
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { model.styles[profile.dir]?.name ?? "" },
            set: { newValue in model.updateStyle(profile.dir) { $0.name = newValue } })
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hex: model.colorHex(profile)) ?? .gray) },
            set: { newValue in
                let hex = NSColor(newValue).hexString
                model.updateStyle(profile.dir) { $0.color = hex }
            })
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField("", text: iconBinding)
                .frame(width: 46)
                .multilineTextAlignment(.center)
            ColorPicker("", selection: colorBinding, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 44)
            TextField(profile.chromeName, text: nameBinding)
                .frame(width: 190)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(profile.chromeName)（\(profile.dir)）")
                    .lineLimit(1)
                Text(profile.email.isEmpty ? "没有登录 Chrome 账号" : profile.email)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("还原") { model.resetStyle(profile.dir) }
                .disabled(model.styles[profile.dir] == nil)
        }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        model.reloadProfiles()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "窗口管家 for Chrome · 账号标识设置"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(model: model))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
