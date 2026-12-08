import AppKit
import Combine
import QevigoCore

/// Watches the clipboard and keeps the history. macOS sends no notice when
/// the clipboard changes, so its change count is checked a few times a second,
/// which is what every clipboard history does and costs next to nothing.
@MainActor
final class ClipboardMonitor: ObservableObject {
    static let shared = ClipboardMonitor()

    @Published private(set) var history = ClipboardHistory()

    private let store = ClipboardStore()
    private var settings: SettingsStore?
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    /// Qevigo's own clipboard use (the copy fallback for translation) is not history.
    private var suspended = 0
    private var saveWork: DispatchWorkItem?
    private var images: [UUID: NSImage] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var loaded = false
    /// Sample items for screenshots are never written to disk.
    private var isDemo = false

    private init() {}

    func configure(settings: SettingsStore) {
        self.settings = settings
        settings.$preferences
            .map { ($0.clipboardHistoryEnabled, $0.clipboardRetentionDays, $0.clipboardMaxItems) }
            .removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled, _, _ in
                guard let self else { return }
                if enabled { self.start() } else { self.stop() }
                self.applyLimits()
            }
            .store(in: &cancellables)
    }

    var isEnabled: Bool { settings?.preferences.clipboardHistoryEnabled ?? false }

    /// Reads the saved history even while recording is off, so it can be
    /// shown, counted and cleared.
    func loadIfNeeded() {
        guard !loaded else { return }
        history = ClipboardHistory(items: store.loadItems())
        loaded = true
    }

    private func start() {
        loadIfNeeded()
        guard timer == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Qevigo's own clipboard use

    func suspend() { suspended += 1 }

    /// Ends a suspension; whatever Qevigo left on the clipboard is not recorded.
    func resume() {
        suspended = max(0, suspended - 1)
        lastChangeCount = NSPasteboard.general.changeCount
    }

    /// After Qevigo writes an item back to paste it: the write is not a new
    /// copy, but the item moves to the front.
    func didWrite(_ item: ClipItem) {
        lastChangeCount = NSPasteboard.general.changeCount
        history.touch(id: item.id, at: Date())
        scheduleSave()
    }

    // MARK: Reading the clipboard

    private func poll() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        guard suspended == 0, isEnabled else { return }

        let types = (pasteboard.types ?? []).map(\.rawValue)
        guard !types.isEmpty, !ClipClassifier.shouldIgnore(types: types) else { return }
        let source = NSWorkspace.shared.frontmostApplication
        if let id = source?.bundleIdentifier, settings?.preferences.clipboardExcludedApps.contains(id) == true { return }
        let sourceID = source?.bundleIdentifier
        let sourceName = source?.localizedName

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            record(ClipItem.files(urls.map(\.path), sourceBundleID: sourceID, sourceName: sourceName))
        } else if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Very long text is kept whole up to a point, and not at all beyond it.
            guard text.utf8.count <= 2_000_000 else { return }
            record(ClipItem.text(text, sourceBundleID: sourceID, sourceName: sourceName))
        } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff),
                  let image = NSBitmapImageRep(data: data),
                  let png = image.representation(using: .png, properties: [:]), png.count <= 25_000_000 {
            let fingerprint = ClipClassifier.fingerprint(imageData: png)
            let item = ClipItem(
                kind: .image, imageWidth: image.pixelsWide, imageHeight: image.pixelsHigh,
                sourceBundleID: sourceID, sourceName: sourceName, fingerprint: fingerprint
            )
            if record(item) { store.saveImage(png, for: item.id) }
        }
    }

    /// Returns true when the item is new (not a repeat of one already kept).
    @discardableResult
    private func record(_ item: ClipItem) -> Bool {
        let isNew = history.add(item)
        applyLimits()
        return isNew
    }

    private func applyLimits() {
        // Until the saved history is read, trimming and saving would replace it with nothing.
        guard loaded, let preferences = settings?.preferences else { return }
        let days = preferences.clipboardRetentionDays
        let dropped = history.trim(
            maxItems: preferences.clipboardMaxItems,
            maxAge: days > 0 ? Double(days) * 86_400 : nil,
            now: Date()
        )
        forget(dropped)
        scheduleSave()
    }

    // MARK: Editing

    func remove(_ item: ClipItem) {
        if let removed = history.remove(id: item.id) { forget([removed]) }
        scheduleSave()
    }

    func clear() {
        loadIfNeeded()
        forget(history.clear())
        scheduleSave()
    }

    func image(for item: ClipItem) -> NSImage? {
        guard item.kind == .image else { return nil }
        if let image = images[item.id] { return image }
        guard let data = store.loadImage(for: item.id), let image = NSImage(data: data) else { return nil }
        images[item.id] = image
        return image
    }

    func imageData(for item: ClipItem) -> Data? { store.loadImage(for: item.id) }

    /// For screenshots: a few sample items, kept in memory only.
    func loadDemoItems() {
        loaded = true
        isDemo = true
        var demo = ClipboardHistory()
        demo.add(ClipItem.files(["/Applications/Safari.app"], sourceBundleID: "com.apple.finder", sourceName: "Finder",
                                date: Date().addingTimeInterval(-3600)))
        demo.add(ClipItem.text("https://github.com/mohist-club/Qevigo", sourceBundleID: "com.apple.Safari", sourceName: "Safari",
                               date: Date().addingTimeInterval(-780)))
        demo.add(ClipItem.text("The quick brown fox jumps over the lazy dog.\n\n选中文字，按一下快捷键，立即翻译。",
                               sourceBundleID: "com.apple.Notes", sourceName: "Notes", date: Date().addingTimeInterval(-420)))
        demo.add(ClipItem.text("伊莫", sourceBundleID: "com.apple.TextEdit", sourceName: "TextEdit", date: Date().addingTimeInterval(-60)))
        history = demo
    }

    private func forget(_ items: [ClipItem]) {
        let ids = items.filter { $0.kind == .image }.map(\.id)
        guard !ids.isEmpty else { return }
        ids.forEach { images[$0] = nil }
        store.removeImages(for: ids)
    }

    /// Saves a second after the last change, off the main thread.
    private func scheduleSave() {
        guard loaded, !isDemo else { return }
        saveWork?.cancel()
        let items = history.items
        let store = self.store
        let work = DispatchWorkItem { DispatchQueue.global(qos: .utility).async { store.saveItems(items) } }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}
