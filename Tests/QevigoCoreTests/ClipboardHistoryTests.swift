import XCTest
@testable import QevigoCore

final class ClipboardHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testLinksAreRecognisedOnlyWhenTheWholeTextIsOneWebAddress() {
        XCTAssertTrue(ClipClassifier.isLink("https://pasteapp.io"))
        XCTAssertTrue(ClipClassifier.isLink("  http://example.com/a?b=c  \n"))
        XCTAssertFalse(ClipClassifier.isLink("see https://example.com"))
        XCTAssertFalse(ClipClassifier.isLink("ftp://example.com"))
        XCTAssertFalse(ClipClassifier.isLink("example.com"))
        XCTAssertFalse(ClipClassifier.isLink(""))
        XCTAssertEqual(ClipItem.text("https://example.com").kind, .link)
        XCTAssertEqual(ClipItem.text("hello").kind, .text)
    }

    func testPasswordManagerTypesAreIgnored() {
        XCTAssertTrue(ClipClassifier.shouldIgnore(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertTrue(ClipClassifier.shouldIgnore(types: ["com.agilebits.onepassword"]))
        XCTAssertFalse(ClipClassifier.shouldIgnore(types: ["public.utf8-plain-text", "public.html"]))
    }

    func testAddingNewestFirstAndCopyingAgainMovesToFront() {
        var history = ClipboardHistory()
        let a = ClipItem.text("a", sourceName: "Notes", date: now)
        let b = ClipItem.text("b", date: now.addingTimeInterval(1))
        XCTAssertTrue(history.add(a))
        XCTAssertTrue(history.add(b))
        XCTAssertEqual(history.items.map(\.text), ["b", "a"])

        let again = ClipItem.text("a", sourceName: "Safari", date: now.addingTimeInterval(2))
        XCTAssertFalse(history.add(again))
        XCTAssertEqual(history.items.map(\.text), ["a", "b"])
        XCTAssertEqual(history.items[0].id, a.id, "the earlier item is kept")
        XCTAssertEqual(history.items[0].sourceName, "Safari")
        XCTAssertEqual(history.items[0].date, again.date)
    }

    func testTrimByAgeAndCount() {
        var history = ClipboardHistory()
        for day in 0..<5 {
            history.add(ClipItem.text("day \(day)", date: now.addingTimeInterval(-Double(4 - day) * 86_400)))
        }
        // Newest first: day 4 (today) ... day 0 (4 days ago).
        var dropped = history.trim(maxItems: 100, maxAge: 2.5 * 86_400, now: now)
        XCTAssertEqual(Set(dropped.compactMap(\.text)), ["day 0", "day 1"])
        XCTAssertEqual(history.items.map(\.text), ["day 4", "day 3", "day 2"])

        dropped = history.trim(maxItems: 2, maxAge: nil, now: now)
        XCTAssertEqual(dropped.compactMap(\.text), ["day 2"])
        XCTAssertEqual(history.items.count, 2)
    }

    func testTouchRemoveAndClear() {
        var history = ClipboardHistory()
        let a = ClipItem.text("a", date: now)
        let b = ClipItem.text("b", date: now)
        history.add(a)
        history.add(b)
        history.touch(id: a.id, at: now.addingTimeInterval(5))
        XCTAssertEqual(history.items.map(\.text), ["a", "b"])
        XCTAssertEqual(history.remove(id: b.id)?.text, "b")
        XCTAssertNil(history.remove(id: b.id))
        XCTAssertEqual(history.clear().count, 1)
        XCTAssertTrue(history.items.isEmpty)
    }

    func testFilterByKindAndSearch() {
        var history = ClipboardHistory()
        history.add(ClipItem.text("Hello World", sourceName: "Notes"))
        history.add(ClipItem.text("https://example.com/page"))
        history.add(ClipItem.files(["/Users/me/Desktop/Report.pdf"], sourceName: "Finder"))
        XCTAssertEqual(history.filtered(kind: nil, query: "").count, 3)
        XCTAssertEqual(history.filtered(kind: .link, query: "").count, 1)
        XCTAssertEqual(history.filtered(kind: nil, query: "hello").map(\.text), ["Hello World"])
        XCTAssertEqual(history.filtered(kind: nil, query: "report").first?.kind, .file)
        XCTAssertEqual(history.filtered(kind: nil, query: "notes").count, 1, "the source app counts")
        XCTAssertEqual(history.filtered(kind: .text, query: "example").count, 0)
    }

    func testDetailAndPlainText() {
        XCTAssertEqual(ClipItem.files(["/a/x.txt", "/a/y.txt"]).plainText, "/a/x.txt\n/a/y.txt")
        let image = ClipItem(kind: .image, imageWidth: 640, imageHeight: 480, fingerprint: ClipClassifier.fingerprint(imageData: Data([1, 2])))
        XCTAssertEqual(image.detail, "640 × 480")
        XCTAssertEqual(image.plainText, "")
        XCTAssertNotEqual(ClipClassifier.fingerprint(text: "a"), ClipClassifier.fingerprint(text: "b"))
    }

    func testStoreRoundTripsEncrypted() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qevigo-clip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        let items = [ClipItem.text("secret note", date: now), ClipItem.files(["/tmp/a"], date: now)]
        store.saveItems(items)
        XCTAssertEqual(store.loadItems(), items)

        let raw = try Data(contentsOf: directory.appendingPathComponent("history.q1"))
        XCTAssertNil(String(data: raw, encoding: .utf8).flatMap { $0.contains("secret note") ? $0 : nil }, "not stored as plain text")

        let id = UUID()
        store.saveImage(Data([9, 8, 7]), for: id)
        XCTAssertEqual(store.loadImage(for: id), Data([9, 8, 7]))
        store.removeImages(for: [id])
        XCTAssertNil(store.loadImage(for: id))
    }

    func testPreferencesDefaultToOffAndClampLimits() throws {
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        XCTAssertFalse(decoded.clipboardHistoryEnabled)
        XCTAssertEqual(decoded.clipboardRetentionDays, 30)
        XCTAssertEqual(decoded.clipboardMaxItems, 500)
        let odd = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"clipboardMaxItems": 1, "clipboardRetentionDays": -3}"#.utf8))
        XCTAssertEqual(odd.clipboardMaxItems, 10)
        XCTAssertEqual(odd.clipboardRetentionDays, 0)
    }
}
