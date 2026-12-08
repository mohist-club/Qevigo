import AppKit
import QevigoCore
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardTab: View {
    @EnvironmentObject private var store: SettingsStore
    @ObservedObject private var monitor = ClipboardMonitor.shared

    private static let retentionChoices = [1, 7, 30, 90, 0]
    private static let sizeChoices = [100, 200, 500, 1000, 2000]

    var body: some View {
        SettingsPage {
            Form {
                LabeledContent(tr("剪贴板历史", "Clipboard History")) {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(tr("开启", "On"), isOn: $store.preferences.clipboardHistoryEnabled)
                        FormNote(tr(
                            "开启后，Qevigo 会记录你复制的文字、链接、图片和文件，按快捷键从屏幕底部呼出，选中即粘贴到当前应用。密码管理器标记为隐藏的内容不会记录。",
                            "Qevigo keeps what you copy — text, links, images and files. Press the shortcut to bring the history up from the bottom of the screen and paste an item into the app in front. Items password managers mark as concealed are never kept."
                        ))
                    }
                }

                LabeledContent(tr("呼出快捷键", "Shortcut")) {
                    VStack(alignment: .leading, spacing: 4) {
                        ShortcutField(name: .clipboardHistory, width: 200)
                        FormNote(tr("也可以在菜单栏下拉里打开。", "Also available from the menu bar."))
                    }
                }

                Divider().padding(.vertical, 6)

                LabeledContent(tr("保留时长", "Keep For")) {
                    Picker("", selection: $store.preferences.clipboardRetentionDays) {
                        ForEach(Self.retentionChoices, id: \.self) { days in Text(Self.retentionName(days)).tag(days) }
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.fieldWidth)
                }

                LabeledContent(tr("最多保留", "Keep At Most")) {
                    Picker("", selection: $store.preferences.clipboardMaxItems) {
                        ForEach(Self.sizeChoices, id: \.self) { count in Text(tr("\(count) 条", "\(count) items")).tag(count) }
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.fieldWidth)
                }

                LabeledContent(tr("忽略的应用", "Ignored Apps")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.preferences.clipboardExcludedApps, id: \.self) { id in
                            HStack(spacing: 8) {
                                appIcon(id).frame(width: 18, height: 18)
                                Text(appName(id)).lineLimit(1)
                                Spacer(minLength: 8)
                                Button { remove(id) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                                    .buttonStyle(.plain)
                                    .help(tr("移除", "Remove"))
                            }
                            .frame(width: SettingsMetrics.fieldWidth)
                        }
                        Button(tr("添加应用…", "Add App…")) { addApp() }
                        FormNote(tr("在这些应用里复制的内容不会记录。", "What you copy in these apps is not kept."))
                    }
                }

                Divider().padding(.vertical, 6)

                LabeledContent(tr("历史记录", "History")) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text(tr("共 \(monitor.history.items.count) 条", "\(monitor.history.items.count) items"))
                            Button(tr("清空历史…", "Clear History…")) { confirmClear() }
                                .disabled(monitor.history.items.isEmpty)
                        }
                        FormNote(tr(
                            "历史只保存在这台 Mac 上，并加密存储，不会上传。",
                            "History stays on this Mac, encrypted, and is never uploaded."
                        ))
                    }
                }
            }
            .formStyle(.columns)
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(width: 640)
        }
        .onAppear { monitor.loadIfNeeded() }
    }

    private static func retentionName(_ days: Int) -> String {
        switch days {
        case 0: return tr("一直保留", "Forever")
        case 1: return tr("1 天", "1 day")
        default: return tr("\(days) 天", "\(days) days")
        }
    }

    private func appURL(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    private func appName(_ id: String) -> String {
        guard let url = appURL(id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    @ViewBuilder
    private func appIcon(_ id: String) -> some View {
        if let url = appURL(id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = tr("忽略", "Ignore")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, !store.preferences.clipboardExcludedApps.contains(id) else { continue }
            store.preferences.clipboardExcludedApps.append(id)
        }
    }

    private func remove(_ id: String) {
        store.preferences.clipboardExcludedApps.removeAll { $0 == id }
    }

    private func confirmClear() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tr("清空全部剪贴板历史？", "Clear all clipboard history?")
        alert.informativeText = tr("此操作不能撤销。", "This cannot be undone.")
        alert.addButton(withTitle: tr("清空", "Clear"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        monitor.clear()
    }
}
