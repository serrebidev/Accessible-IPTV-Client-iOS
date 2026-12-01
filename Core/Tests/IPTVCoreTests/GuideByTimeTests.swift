#if canImport(SQLite3)
import XCTest
@testable import IPTVCore

/// Programme Guide by Time: the typed date/time parse, and Epg.atTime filtering.
final class GuideByTimeTests: XCTestCase {
	var dir: URL!
	var epg: Epg!
	let now = nowMs() / 60_000 * 60_000
	let h: Int64 = 3_600_000

	override func setUpWithError() throws {
		dir = FileManager.default.temporaryDirectory.appendingPathComponent("bytime-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		epg = try Epg(path: dir.appendingPathComponent("epg.db").path)
	}

	override func tearDown() {
		epg = nil
		try? FileManager.default.removeItem(at: dir)
	}

	func testParseAcceptsTypedDateAndTimeOnly() {
		var c = DateComponents()
		c.year = 2026; c.month = 12; c.day = 25; c.hour = 18; c.minute = 30; c.second = 0
		XCTAssertEqual(GuideByTime.parse("2026-12-25", "18:30"), Int64(Calendar.current.date(from: c)!.timeIntervalSince1970 * 1000))
		XCTAssertNil(GuideByTime.parse("25/12/2026", "18:30"))
		XCTAssertNil(GuideByTime.parse("2026-02-30", "18:30"))
		XCTAssertNil(GuideByTime.parse("2026-12-25", "25:00"))
		XCTAssertNil(GuideByTime.parse("", ""))
	}

	func testAtTimeListsWhatIsOnThenAndCanKeepFavouritesOnly() async throws {
		func t(_ ms: Int64) -> String {
			let w = Catchup.wall(ms, TimeZone(identifier: "UTC")!)
			return String(format: "%04d%02d%02d%02d%02d%02d +0000", w.year, w.month, w.day, w.hour, w.minute, w.second)
		}
		let bbc = Channel(sourceId: "s", itemId: "BBC One", name: "BBC One", group: "G", url: "http://h/1.ts", tvgId: "bbc1.uk")
		let itv = Channel(sourceId: "s", itemId: "ITV", name: "ITV", group: "G", url: "http://h/2.ts", tvgId: "itv.uk")
		let doc = """
		<?xml version="1.0"?><tv>
		<channel id="bbc1.uk"><display-name>BBC One</display-name></channel>
		<channel id="itv.uk"><display-name>ITV</display-name></channel>
		<programme start="\(t(now - h))" stop="\(t(now + h))" channel="bbc1.uk"><title>Morning</title></programme>
		<programme start="\(t(now + 2 * h))" stop="\(t(now + 3 * h))" channel="bbc1.uk"><title>Evening</title></programme>
		<programme start="\(t(now + 2 * h))" stop="\(t(now + 3 * h))" channel="itv.uk"><title>Film</title></programme>
		</tv>
		"""
		_ = try await epg.importGuide([{ try sniffGzip(DataSource(Data(doc.utf8), chunk: 4096)) }], channels: [bbc, itv], fromMs: now - 24 * h, toMs: now + 48 * h)
		XCTAssertEqual(epg.atTime([bbc, itv], at: now).map { $0.0.title }, ["Morning"])
		XCTAssertEqual(epg.atTime([bbc, itv], at: now + 2 * h).map { $0.0.title }, ["Evening", "Film"])
		XCTAssertEqual(epg.atTime([bbc, itv], at: now + 2 * h, favouritesOnly: true, favourites: [bbc.key]).map { $0.0.title }, ["Evening"])
		XCTAssertTrue(epg.atTime([bbc, itv], at: now + 5 * h).isEmpty)
	}
}
#endif
