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

	private let rows = [PlaybackQueue.Entry(id: "u1", name: "A"), PlaybackQueue.Entry(id: "u2", name: "B")]

	func testSavedQueuesRoundTripSaveLoadDelete() throws {
		var saved = try PlaybackQueue.saveNamed([], name: "  Evening  ", entries: rows)
		XCTAssertEqual(saved.map { $0.name }, ["Evening"])
		XCTAssertEqual(PlaybackQueue.parseSaved(PlaybackQueue.toJsonSaved(saved)), saved)
		XCTAssertEqual(PlaybackQueue.loadNamed(saved, name: "Evening"), rows)
		saved = PlaybackQueue.deleteNamed(saved, name: "Evening")
		XCTAssertEqual(saved, [])
		XCTAssertNil(PlaybackQueue.loadNamed(saved, name: "Evening"))
	}

	func testSavedQueuesReplaceNeedsPermissionAndLoadReplaces() throws {
		var saved = try PlaybackQueue.saveNamed([], name: "News", entries: rows)
		XCTAssertThrowsError(try PlaybackQueue.saveNamed(saved, name: "news", entries: [PlaybackQueue.Entry(id: "u9", name: "Z")])) {
			XCTAssertEqual($0 as? PlaybackQueue.SavedError, .exists)
		}
		saved = try PlaybackQueue.saveNamed(saved, name: "NEWS", entries: [PlaybackQueue.Entry(id: "u9", name: "Z")], replace: true)
		XCTAssertEqual(saved.count, 1)
		// Loading returns exactly the saved rows: the caller replaces the live queue with them.
		XCTAssertEqual(PlaybackQueue.loadNamed(saved, name: saved[0].name)?.map { $0.id }, ["u9"])
	}

	func testSavedQueuesLimitIsThirty() throws {
		var saved: [PlaybackQueue.SavedQueue] = []
		for i in 1...PlaybackQueue.maxSaved { saved = try PlaybackQueue.saveNamed(saved, name: "Q\(i)", entries: rows) }
		XCTAssertEqual(saved.count, 30)
		XCTAssertThrowsError(try PlaybackQueue.saveNamed(saved, name: "Q31", entries: rows)) {
			XCTAssertEqual($0 as? PlaybackQueue.SavedError, .full)
		}
		// Replacing an existing name still works at the limit.
		saved = try PlaybackQueue.saveNamed(saved, name: "q1", entries: rows, replace: true)
		XCTAssertEqual(saved.count, 30)
	}

	func testSavedQueuesRejectBadNamesAndEmptyQueues() {
		for bad in ["", "   ", String(repeating: "x", count: 81)] {
			XCTAssertThrowsError(try PlaybackQueue.saveNamed([], name: bad, entries: rows)) {
				XCTAssertEqual($0 as? PlaybackQueue.SavedError, .bad)
			}
		}
		XCTAssertThrowsError(try PlaybackQueue.saveNamed([], name: "Fine", entries: [])) {
			XCTAssertEqual($0 as? PlaybackQueue.SavedError, .bad)
		}
		// Stored JSON drops invalid names, case-duplicates and empty queues. Which of a
		// case-duplicate pair survives depends on dictionary order, so only the count is fixed.
		let parsed = PlaybackQueue.parseSaved("{\"Good\":[{\"id\":\"u1\",\"name\":\"A\"}],\"good\":[{\"id\":\"u2\",\"name\":\"B\"}],\"Empty\":[]}")
		XCTAssertEqual(parsed.count, 1)
		XCTAssertEqual(parsed.first?.name.lowercased(), "good")
	}

}
