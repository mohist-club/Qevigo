import AppKit
import QevigoCore
import SwiftUI

/// The clipboard history: a floating glass bar that rises from the bottom of
/// the screen under the pointer, with copied items as cards in a row.
/// Choosing one puts it back on the clipboard and pastes it into the app
/// that was in front.
@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    static let shared = ClipboardPanelController()

    let model = ClipboardPanelModel()
    var onTranslate: (String) -> Void = { _ in }
    var onOpenSettings: () -> Void = {}
    /// For the screenshot tool, which may not own the key window.
    var staysOpenWhenInactive = false

    private var panel: LauncherPanel?
    private var monitor: Any?
    private var previousApp: NSRunningApplication?
    private var isHiding = false
    private var shownFrame = NSRect.zero

    static let barHeight: CGFloat = 330
    private static let margin: CGFloat = 12

    var isShown: Bool { panel?.isVisible == true && !isHiding }
    var contentView: NSView? { panel?.contentView }

    private override init() {
        super.init()
        model.onPaste = { [weak self] item, plain in self?.paste(item, plainText: plain) }
        model.onTranslate = { [weak self] text in
            self?.hide()
            self?.onTranslate(text)
        }
        model.onOpenSettings = { [weak self] in
            self?.hide()
            self?.onOpenSettings()
        }
        model.onDismiss = { [weak self] in self?.hide() }
    }

    func toggle() {
        if isShown { hide() } else { show() }
    }

    func show() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
            ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        ClipboardMonitor.shared.loadIfNeeded()
        let panel = panel ?? makePanel()
        self.panel = panel
        isHiding = false
        model.reset()

        let frame = screen.frame
        shownFrame = NSRect(
            x: frame.minX + Self.margin, y: frame.minY + Self.margin,
            width: frame.width - Self.margin * 2, height: Self.barHeight
        )
        panel.setFrame(shownFrame.offsetBy(dx: 0, dy: -40), display: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        installMonitor()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(shownFrame, display: true)
            panel.animator().alphaValue = 1
        }
        Task { @MainActor [weak self] in self?.model.focusRequest += 1 }
    }

    func hide() {
        guard let panel, panel.isVisible, !isHiding else { return }
        isHiding = true
        removeMonitor()
        let target = shownFrame.offsetBy(dx: 0, dy: -30)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isHiding else { return }
                panel.orderOut(nil)
                self.isHiding = false
            }
        })
    }

    func windowDidResignKey(_ notification: Notification) {
        if isShown, !staysOpenWhenInactive { hide() }
    }

    // MARK: Pasting

    /// Puts the item on the clipboard, brings back the app that was in front
    /// and sends it Command-V. Without Accessibility the item is only copied.
    private func paste(_ item: ClipItem, plainText: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if plainText, item.kind != .image {
            pasteboard.setString(item.plainText, forType: .string)
        } else {
            switch item.kind {
            case .text:
                pasteboard.setString(item.text ?? "", forType: .string)
            case .link:
                let text = item.text ?? ""
                pasteboard.declareTypes([.string, .URL], owner: nil)
                pasteboard.setString(text, forType: .string)
                pasteboard.setString(text.trimmingCharacters(in: .whitespacesAndNewlines), forType: .URL)
            case .image:
                guard let data = ClipboardMonitor.shared.imageData(for: item) else { return }
                pasteboard.declareTypes([.png, .tiff], owner: nil)
                pasteboard.setData(data, forType: .png)
                if let tiff = NSImage(data: data)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
            case .file:
                pasteboard.writeObjects((item.files ?? []).map { URL(fileURLWithPath: $0) as NSURL })
            }
        }
        ClipboardMonitor.shared.didWrite(item)
        hide()

        previousApp?.activate()
        guard PermissionService.isAccessibilityTrusted else {
            ShortcutHUD.shared.show(symbol: "doc.on.clipboard", title: tr("已复制", "Copied"), subtitle: tr("按 ⌘V 粘贴", "Press ⌘V to paste"))
            return
        }
        // Give the app a moment to take focus back before the keystroke.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Self.sendCommandV() }
    }

    private static func sendCommandV() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let keyV: CGKeyCode = 0x09
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Window

    private func makePanel() -> LauncherPanel {
        let frame = NSRect(x: 0, y: 0, width: 1200, height: Self.barHeight)
        let panel = LauncherPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the Dock, which it covers while open.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isMovable = false
        panel.delegate = self

        let blur = NSVisualEffectView(frame: frame)
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 24
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true

        let hosting = NSHostingView(rootView: ClipboardView(model: model))
        hosting.sizingOptions = []
        hosting.frame = frame
        hosting.autoresizingMask = [.width, .height]
        blur.addSubview(hosting)
        panel.contentView = blur
        return panel
    }

    // MARK: Keys

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, event.window === panel else { return event }
                return self.handle(event) ? nil : event
            }
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        // Leave keys to an input method while it is composing.
        if let editor = panel?.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            // ⌘1–⌘9 paste that card; ⌘⌫ deletes the selected one.
            if let characters = event.charactersIgnoringModifiers, let digit = Int(characters), (1...9).contains(digit) {
                model.paste(at: digit - 1, plainText: flags.contains(.shift))
                return true
            }
            if event.keyCode == 51 {
                model.deleteSelected()
                return true
            }
            return false
        }
        switch event.keyCode {
        case 53:
            if model.query.isEmpty { hide() } else { model.query = "" }
        case 36, 76:
            model.paste(at: model.selection, plainText: flags.contains(.shift))
        case 123: model.move(-1)
        case 124: model.move(1)
        case 48: model.cycleKind(backwards: flags.contains(.shift))
        default:
            guard !(panel?.firstResponder is NSTextView), let characters = event.characters, !characters.isEmpty,
                  characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
            else { return false }
            model.query += characters
            model.focusRequest += 1
        }
        return true
    }
}

@MainActor
final class ClipboardPanelModel: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { selection = 0 } }
    }
    @Published var kind: ClipKind? {
        didSet { if kind != oldValue { selection = 0 } }
    }
    @Published var selection = 0
    @Published var focusRequest = 0

    var onPaste: (ClipItem, Bool) -> Void = { _, _ in }
    var onTranslate: (String) -> Void = { _ in }
    var onOpenSettings: () -> Void = {}
    var onDismiss: () -> Void = {}

    var items: [ClipItem] { ClipboardMonitor.shared.history.filtered(kind: kind, query: query) }

    func reset() {
        query = ""
        kind = nil
        selection = 0
    }

    func move(_ delta: Int) {
        let count = items.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    func cycleKind(backwards: Bool) {
        let all: [ClipKind?] = [nil] + ClipKind.allCases.map { Optional($0) }
        let index = all.firstIndex(of: kind) ?? 0
        kind = all[(index + (backwards ? all.count - 1 : 1)) % all.count]
    }

    func paste(at index: Int, plainText: Bool) {
        let items = items
        guard items.indices.contains(index) else { return }
        onPaste(items[index], plainText)
    }

    func deleteSelected() {
        let items = items
        guard items.indices.contains(selection) else { return }
        ClipboardMonitor.shared.remove(items[selection])
        selection = min(selection, max(0, items.count - 2))
    }

    func delete(_ item: ClipItem) {
        ClipboardMonitor.shared.remove(item)
        selection = min(selection, max(0, items.count - 1))
    }
}
