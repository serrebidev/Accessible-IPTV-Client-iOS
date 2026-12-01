import XCTest
@testable import IPTVCore

final class SavedSearchesTests: XCTestCase {
	private let now: Int64 = 1_800_000_000_000
	private func prog(_ key: String, _ title: String, _ start: Int64, _ desc: String = "") -> Programme {
		Programme(channelKey: key, start: start, stop: start + 1_800_000, title: title, description: desc, channelName: "Channel")
	}

	// MARK: saved searches

	func testNewSearchValidatesLength() {
		XCTAssertNil(SavedSearches.newSearch("a", description: false))
		XCTAssertNil(SavedSearches.newSearch(String(repeating: "x", count: 101), description: false))
		XCTAssertNotNil(SavedSearches.newSearch("ab", description: false))
	}

	func testMatchTitleDescriptionScopeAndWindow() {
		let s = SavedSearches.Search(id: String(repeating: "a", count: 32), query: "news", description: false, channelKeys: [])
		let progs = [
			prog("k1", "Evening News", now + 3_600_000),
			prog("k1", "Cooking", now + 3_600_000, "with the newsreader"),
			prog("k1", "Old News", now - 7_200_000),
			prog("k1", "Far News", now + 15 * 86_400_000),
		]
		XCTAssertEqual(SavedSearches.match(s, progs, now: now).matches.map { $0.title }, ["Evening News"])
		var withDesc = s
		withDesc.description = true
		XCTAssertEqual(SavedSearches.match(withDesc, progs, now: now).matches.count, 2)
		var scoped = s
		scoped.channelKeys = ["k2"]
		XCTAssertTrue(SavedSearches.match(scoped, progs, now: now).matches.isEmpty)
	}

	func testMatchCapsAndTruncates() {
		let s = SavedSearches.Search(id: String(repeating: "c", count: 32), query: "show", description: false, channelKeys: [])
		let progs = (1...600).map { prog("k\($0)", "Show \($0)", now + Int64($0) * 60_000) }
		let out = SavedSearches.match(s, progs, now: now)
		XCTAssertEqual(out.matches.count, 500)
		XCTAssertTrue(out.truncated)
	}

	func testNewMatchesCountsOnlyOnce() {
		let s = SavedSearches.Search(id: String(repeating: "d", count: 32), query: "show", description: false, channelKeys: [])
		let progs = [prog("k1", "Show", now + 1000)]
		let first = SavedSearches.newMatches([s], seen: [:], programmes: progs, now: now)
		XCTAssertEqual(first.fresh, 1)
		let second = SavedSearches.newMatches([s], seen: first.seen, programmes: progs, now: now)
		XCTAssertEqual(second.fresh, 0)
	}

	func testSearchJsonRoundTripMatchesAndroidShape() {
		let s = SavedSearches.Search(id: String(repeating: "e", count: 32), query: "News", description: true, channelKeys: ["k1"])
		let json = SavedSearches.toJson([s])
		XCTAssertTrue(json.contains("\"q\":\"News\""))
		XCTAssertEqual(SavedSearches.parse(json), [s])
	}

}
