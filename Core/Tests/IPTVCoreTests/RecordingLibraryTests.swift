import XCTest
@testable import IPTVCore

final class RecordingLibraryTests: XCTestCase {
	private func item(_ id: String, _ name: String, _ added: Int64, _ size: Int64, _ trashed: Bool = false) -> RecordingLibrary.Item {
		RecordingLibrary.Item(id: id, name: name, added: added, size: size, trashed: trashed)
	}

	// MARK: recording library

	func testRenameDisplayOnlyAndValidated() throws {
		XCTAssertEqual(try RecordingLibrary.cleanTitle("  New Title "), "New Title")
		XCTAssertThrowsError(try RecordingLibrary.cleanTitle(""))
		XCTAssertThrowsError(try RecordingLibrary.cleanTitle(String(repeating: "x", count: 241)))
		let it = item("file.ts", "file.ts", 100, 10)
		XCTAssertEqual(RecordingLibrary.displayTitle(it, titles: ["file.ts": "New Title"]), "New Title")
		XCTAssertEqual(RecordingLibrary.displayTitle(it, titles: [:]), "file.ts")
	}

	func testLibrarySearchSortTrash() {
		let items = [item("u1", "b.ts", 100, 30), item("u2", "a.ts", 300, 10), item("u3", "c.ts", 200, 20, true)]
		XCTAssertEqual(RecordingLibrary.search(items, titles: ["u2": "Evening News"], query: "evening").map { $0.id }, ["u2"])
		XCTAssertEqual(RecordingLibrary.sort(items, titles: [:], by: .date).map { $0.id }, ["u2", "u3", "u1"])
		XCTAssertEqual(RecordingLibrary.sort(items, titles: [:], by: .title, descending: false).map { $0.id }, ["u2", "u1", "u3"])
		XCTAssertEqual(RecordingLibrary.sort(items, titles: [:], by: .size).map { $0.id }, ["u1", "u3", "u2"])
		XCTAssertEqual(RecordingLibrary.visible(items, showTrashed: false).map { $0.id }, ["u1", "u2"])
		XCTAssertEqual(RecordingLibrary.visible(items, showTrashed: true).map { $0.id }, ["u3"])
	}

	func testQueueAddEditAfterEnd() {
		var q = PlaybackQueue.add([], more: [PlaybackQueue.Entry(id: "u1", name: "A"), PlaybackQueue.Entry(id: "u2", name: "B")])
		q = PlaybackQueue.add(q, more: [PlaybackQueue.Entry(id: "u1", name: "A"), PlaybackQueue.Entry(id: "u3", name: "C")])
		XCTAssertEqual(q.map { $0.id }, ["u1", "u2", "u3"])
		q = PlaybackQueue.edit(q, index: 2, delta: -1)
		XCTAssertEqual(q.map { $0.id }, ["u1", "u3", "u2"])
		q = PlaybackQueue.edit(q, index: 0, delta: nil)
		XCTAssertEqual(q.map { $0.id }, ["u3", "u2"])
		XCTAssertEqual(PlaybackQueue.afterEnd(q).map { $0.id }, ["u2"])
		XCTAssertEqual(PlaybackQueue.parse(PlaybackQueue.toJson(q)), q)
	}

}
