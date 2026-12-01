import XCTest
@testable import IPTVCore

final class FavouriteListsTests2: XCTestCase {
	private func ch(_ id: String, _ name: String, _ tvg: String = "") -> Channel {
		Channel(sourceId: "src1", itemId: id, name: name, group: "Group", url: "http://example.invalid/\(id)", tvgId: tvg, logo: "", attrs: [:], kind: Channel.kindLive)
	}

	// MARK: favourite lists

	func testCreateValidates() throws {
		let one = try FavouriteLists.create([], name: "Films")
		XCTAssertEqual(one.count, 1)
		XCTAssertThrowsError(try FavouriteLists.create(one, name: "films"))
		XCTAssertThrowsError(try FavouriteLists.create(one, name: "  "))
	}

	func testAddMoveResolveRelink() throws {
		var lists = try FavouriteLists.create([], name: "Films")
		let id = lists[0].id
		lists = try FavouriteLists.add(lists, id: id, ch: ch("a", "Alpha"))
		lists = try FavouriteLists.add(lists, id: id, ch: ch("b", "Beta"))
		lists = try FavouriteLists.add(lists, id: id, ch: ch("a", "Alpha"))
		XCTAssertEqual(lists[0].entries.count, 2)
		lists = FavouriteLists.move(lists, id: id, key: lists[0].entries[1].key, delta: -1)
		XCTAssertEqual(lists[0].entries[0].name, "Beta")
		let resolved = FavouriteLists.resolve(lists[0], channels: [ch("b", "Beta")])
		XCTAssertEqual(resolved.count, 2)
		XCTAssertNotNil(resolved[0].1)
		XCTAssertNil(resolved[1].1)
		lists = try FavouriteLists.relink(lists, id: id, oldKey: lists[0].entries[1].key, ch: ch("new", "New"))
		XCTAssertEqual(lists[0].entries.map { $0.name }, ["Beta", "New"])
	}

	func testExportHasNoUrlsAndImportMatches() throws {
		var lists = try FavouriteLists.create([], name: "Films")
		let id = lists[0].id
		lists = try FavouriteLists.add(lists, id: id, ch: ch("a", "Alpha", "alpha.tv"))
		let json = FavouriteLists.exportJson(lists[0], channels: [ch("a", "Alpha", "alpha.tv")])
		XCTAssertTrue(json.contains(FavouriteLists.format))
		XCTAssertFalse(json.contains("example.invalid"))
		XCTAssertFalse(json.contains("alpha.tv"))
		let parsed = try FavouriteLists.parseExport(json)
		XCTAssertEqual(parsed.name, "Films")
		// Import on a device whose channels differ: guide hash match wins, ghost stays.
		let foreign = try FavouriteLists.parseExport("""
		{"format":"\(FavouriteLists.format)","name":"X","entries":[
		{"name":"Alpha","key":"\(String(repeating: "0", count: 64))","guide":"\(FavouriteLists.guideKey(ch("z", "Zed", "alpha.tv")))"},
		{"name":"Ghost","key":"\(String(repeating: "2", count: 64))","guide":""}]}
		""")
		let matched = FavouriteLists.matchImported(foreign.entries, channels: [ch("a", "Alpha", "alpha.tv")])
		XCTAssertEqual(matched.count, 2)
		XCTAssertEqual(matched[0].key, GuideAssign.key(ch("a", "Alpha", "alpha.tv")))
		XCTAssertEqual(matched[1].key, String(repeating: "2", count: 64))
		_ = parsed
	}

	func testParseExportRejectsForeign() {
		XCTAssertThrowsError(try FavouriteLists.parseExport("{\"format\":\"other\",\"name\":\"X\",\"entries\":[]}"))
	}
}
}
