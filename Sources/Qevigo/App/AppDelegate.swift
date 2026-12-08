import AppKit
import Combine
import SwiftUI
import KeyboardShortcuts
import QevigoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let env = AppEnvironment.shared
    private lazy var coordinator = TranslationCoordinator(store: env.settings, service: env.translation)
    private let hotkeys = HotkeyService()
    private var statusItem: NSStatusItem?
    private let vpnStatus = VPNStatusModel()
    private var settingsController: SettingsWindowController?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setUpStatusItem()
        rebuildMenus()

        env.settings.onBindingsChanged = { [weak self] in
            self?.syncHotkeys()
            self?.rebuildMenus()
        }
        env.settings.$preferences
            .map { ($0.interfaceLanguage, $0.translateShortcutEnabled, $0.appLauncherShortcutEnabled, $0.clipboardHistoryEnabled) }
            .removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildMenus()
                self?.syncHotkeys()
            }
            .store(in: &cancellables)

        ClipboardMonitor.shared.configure(settings: env.settings)
        ClipboardPanelController.shared.onTranslate = { [weak self] text in self?.coordinator.translate(text: text) }
        ClipboardPanelController.shared.onOpenSettings = { [weak self] in self?.openSettings(tab: .clipboard) }

        NotificationCenter.default.addObserver(forName: .qevigoShortcutRecording, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                if note.object as? Bool == true { self?.hotkeys.suspend() } else { self?.syncHotkeys() }
            }
        }

        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), arguments.indices.contains(index + 1) {
            if arguments.contains("--english") { env.settings.preferences.interfaceLanguage = .english }
            if arguments.contains("--dark") { env.settings.preferences.appearance = .dark }
            if arguments.contains("--light") { env.settings.preferences.appearance = .light }
            let controller = SettingsWindowController(env: env)
            settingsController = controller
            let directory = URL(fileURLWithPath: arguments[index + 1])
            Task { await SnapshotTool.run(directory: directory, controller: controller) }
            return
        }
        if let index = arguments.firstIndex(of: "--demo-clipboard"), arguments.indices.contains(index + 1) {
            if arguments.contains("--english") { env.settings.preferences.interfaceLanguage = .english }
            let output = URL(fileURLWithPath: arguments[index + 1])
            Task { await SnapshotTool.clipboard(to: output) }
            return
        }
        if let index = arguments.firstIndex(of: "--demo-launcher"), arguments.indices.contains(index + 1) {
            if arguments.contains("--english") { env.settings.preferences.interfaceLanguage = .english }
            let output = URL(fileURLWithPath: arguments[index + 1])
            let query = arguments.firstIndex(of: "--query").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            Task { await SnapshotTool.launcher(to: output, query: query) }
            return
        }
        if let index = arguments.firstIndex(of: "--demo-panel"), arguments.indices.contains(index + 2) {
            if arguments.contains("--english") { env.settings.preferences.interfaceLanguage = .english }
            if arguments.contains("--dark") { env.settings.preferences.appearance = .dark }
            let text = arguments[index + 1]
            let output = URL(fileURLWithPath: arguments[index + 2])
            if let panel = coordinator.openDemo(text: text) {
                Task { await SnapshotTool.panel(panel, to: output, delay: 3.0) }
            }
            return
        }
        env.updates.isBusy = { [weak self] in self?.coordinator.isPanelVisible ?? false }
        env.updates.start()
        if arguments.contains("--settings") { openSettings() }
        if let index = CommandLine.arguments.firstIndex(of: "--tab"),
           CommandLine.arguments.indices.contains(index + 1),
           let raw = Int(CommandLine.arguments[index + 1]), let tab = SettingsTab(rawValue: raw) {
            openSettings(tab: tab)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        env.settings.flush()
    }

    /// Launching the app again from Finder or Spotlight opens Settings, since
    /// a menu-bar-only app has no Dock icon to click.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    private func syncHotkeys() {
        hotkeys.sync(
            translateEnabled: env.settings.preferences.translateShortcutEnabled,
            launcherEnabled: env.settings.preferences.appLauncherShortcutEnabled,
            clipboardEnabled: env.settings.preferences.clipboardHistoryEnabled,
            bindings: env.settings.bindings,
            onTranslate: { [weak self] in self?.coordinator.trigger() },
            onLauncher: { AppLauncher.shared.toggle() },
            onClipboard: { ClipboardPanelController.shared.toggle() }
        )
    }

    // MARK: Menus

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = BrandMark.templateImage(size: 18)
        item.button?.imagePosition = .imageOnly
        statusItem = item
    }

    private func rebuildMenus() {
        let statusMenu = NSMenu()
        statusMenu.delegate = self
        addVPNStatus(to: statusMenu)
        addBindingItems(to: statusMenu)
        statusMenu.addItem(.separator())
        statusMenu.addItem(item(tr("设置…", "Settings…"), #selector(openSettingsAction), key: ","))
        if env.updates.isAvailable {
            statusMenu.addItem(item(tr("检查更新…", "Check for Updates…"), #selector(checkForUpdates)))
        }
        statusMenu.addItem(.separator())
        statusMenu.addItem(item(tr("退出 Qevigo", "Quit Qevigo"), #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        statusItem?.menu = statusMenu

        // An accessory app has no visible menu bar, but its main menu still
        // routes the standard editing shortcuts (⌘C, ⌘V, ⌘A, ⌘Z) to text fields.
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(item(tr("设置…", "Settings…"), #selector(openSettingsAction), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(item(tr("退出 Qevigo", "Quit Qevigo"), #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        main.addItem(submenu(appMenu, title: "Qevigo"))

        let edit = NSMenu(title: tr("编辑", "Edit"))
        edit.addItem(item(tr("撤销", "Undo"), Selector(("undo:")), key: "z", target: nil))
        edit.addItem(item(tr("重做", "Redo"), Selector(("redo:")), key: "Z", target: nil))
        edit.addItem(.separator())
        edit.addItem(item(tr("剪切", "Cut"), #selector(NSText.cut(_:)), key: "x", target: nil))
        edit.addItem(item(tr("拷贝", "Copy"), #selector(NSText.copy(_:)), key: "c", target: nil))
        edit.addItem(item(tr("粘贴", "Paste"), #selector(NSText.paste(_:)), key: "v", target: nil))
        edit.addItem(item(tr("全选", "Select All"), #selector(NSText.selectAll(_:)), key: "a", target: nil))
        main.addItem(submenu(edit, title: tr("编辑", "Edit")))

        let window = NSMenu(title: tr("窗口", "Window"))
        window.addItem(item(tr("最小化", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), key: "m", target: nil))
        window.addItem(item(tr("关闭", "Close"), #selector(NSWindow.performClose(_:)), key: "w", target: nil))
        main.addItem(submenu(window, title: tr("窗口", "Window")))
        NSApp.mainMenu = main
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.target = target ?? ([#selector(openSettingsAction), #selector(checkForUpdates)].contains(action) ? self : nil)
        return menuItem
    }

    private func submenu(_ menu: NSMenu, title: String) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    /// A live summary of the VPN above the shortcut list, when there is one.
    private func addVPNStatus(to menu: NSMenu) {
        guard let binding = env.settings.bindings.first(where: { $0.kind == .vpn && $0.isEnabled }) else { return }
        vpnStatus.start(binding: binding)
        let view = NSHostingView(rootView: VPNStatusView(model: vpnStatus) { [weak self] in
            self?.statusItem?.menu?.cancelTracking()
            ActionLauncher.execute(binding)
        })
        view.frame = NSRect(x: 0, y: 0, width: 260, height: view.fittingSize.height)
        let item = NSMenuItem()
        item.view = view
        menu.addItem(item)
        menu.addItem(.separator())
    }

    /// One item per enabled binding, showing its key combination on the right.
    /// The built-in All Apps grid comes first whenever it is switched on, with
    /// or without a key recorded.
    private func addBindingItems(to menu: NSMenu) {
        if env.settings.preferences.appLauncherShortcutEnabled {
            let launcher = NSMenuItem(title: tr("所有应用", "All Apps"), action: #selector(showAllApps), keyEquivalent: "")
            launcher.target = self
            let image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: nil)
            image?.size = NSSize(width: 16, height: 16)
            launcher.image = image
            launcher.setShortcut(for: .showAllApplications)
            menu.addItem(launcher)
        }
        if env.settings.preferences.clipboardHistoryEnabled {
            let clipboard = NSMenuItem(title: tr("剪贴板历史", "Clipboard History"), action: #selector(showClipboard), keyEquivalent: "")
            clipboard.target = self
            let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
            image?.size = NSSize(width: 16, height: 16)
            clipboard.image = image
            clipboard.setShortcut(for: .clipboardHistory)
            menu.addItem(clipboard)
        }
        let bindings = env.settings.bindings.filter(\.isEnabled)
        guard !bindings.isEmpty else {
            // A built-in item is already listed, so the menu is not empty.
            guard !env.settings.preferences.appLauncherShortcutEnabled,
                  !env.settings.preferences.clipboardHistoryEnabled else { return }
            let empty = NSMenuItem(title: tr("尚未设置快捷键", "No Shortcuts Yet"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            let add = NSMenuItem(title: tr("添加快捷键…", "Add Shortcut…"), action: #selector(openShortcutsSettings), keyEquivalent: "")
            add.target = self
            menu.addItem(add)
            return
        }
        for binding in bindings {
            let menuItem = NSMenuItem(title: binding.name, action: #selector(runBinding(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = binding.id
            menuItem.image = Self.menuIcon(for: binding)
            menuItem.setShortcut(for: KeyboardShortcuts.Name(binding.hotkeyName))
            menu.addItem(menuItem)
        }
    }

    private static func menuIcon(for binding: LaunchBinding) -> NSImage? {
        let image: NSImage?
        switch binding.kind {
        case .application: image = NSWorkspace.shared.icon(forFile: binding.payload).copy() as? NSImage
        case .shortcut: image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: nil)
        case .system: image = NSImage(systemSymbolName: "gearshape.2", accessibilityDescription: nil)
        case .script: image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
        case .ssh: image = NSImage(systemSymbolName: "server.rack", accessibilityDescription: nil)
        case .vpn: image = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil)
        }
        image?.size = NSSize(width: 16, height: 16)
        return image
    }

    @objc private func runBinding(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let binding = env.settings.bindings.first(where: { $0.id == id }) else { return }
        ActionLauncher.execute(binding)
    }

    @objc private func openShortcutsSettings() { openSettings(tab: .shortcuts) }

    @objc private func showAllApps() { AppLauncher.shared.show() }

    @objc private func showClipboard() { ClipboardPanelController.shared.show() }

    // Global hotkeys would be buffered while the menu tracks events and fire
    // after it closes, so pause them while the menu is open.
    func menuWillOpen(_ menu: NSMenu) {
        hotkeys.suspend()
        if let binding = env.settings.bindings.first(where: { $0.kind == .vpn && $0.isEnabled }) {
            vpnStatus.start(binding: binding)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        syncHotkeys()
        vpnStatus.stop()
    }

    @objc private func openSettingsAction() { openSettings() }

    @objc private func checkForUpdates() { env.updates.checkForUpdates() }

    func openSettings(tab: SettingsTab? = nil) {
        if settingsController == nil { settingsController = SettingsWindowController(env: env) }
        settingsController?.show(tab: tab)
    }

}
