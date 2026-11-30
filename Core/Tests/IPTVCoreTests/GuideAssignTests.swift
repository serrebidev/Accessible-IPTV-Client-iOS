import XCTest
@testable import IPTVCore

/// Assign Programme Guide: keying and filtering. Port of the Android GuideAssignTest.
/// The Epg-level tests are in GuideAssignEpgTests (SQLite only).
final class GuideAssignTests: XCTestCase {
	func ch(_ name: String, _ tvg: String = "", source: String = "s") -> Channel {
		Channel(sourceId: source, itemId: name, name: name, group: "G", url: "http://h/\(name).ts", tvgId: tvg)
	}

	func testSha256KnownVectors() {
		XCTAssertEqual(Sha256.hex(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
		XCTAssertEqual(Sha256.hex(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
	}

	/// The key must match the Android app's exactly, so a settings export carries
	/// assignments across: SHA-256 of ["s", "BBC One|bbc1.uk|BBC One"].
	func testKeyMatchesAndroid() {
		XCTAssertEqual(GuideAssign.key(ch("BBC One", "bbc1.uk")), "6473e6852eb92cf3e93065ffbe3a3ec1996feaa26f0ef8981d17f640a5131a39")
	}

	func testKeyIsStablePerSourceAndChannel() {
		let a = ch("BBC One", "bbc1.uk")
		XCTAssertEqual(GuideAssign.key(a).count, 64)
		let moved = Channel(sourceId: "s", itemId: "BBC One", name: "BBC One", group: "G", url: "http://other/x.ts", tvgId: "bbc1.uk")
		XCTAssertEqual(GuideAssign.key(a), GuideAssign.key(moved))
		XCTAssertNotEqual(GuideAssign.key(a), GuideAssign.key(ch("BBC One", "bbc1.uk", source: "other")))
		XCTAssertNotEqual(GuideAssign.key(a), GuideAssign.key(ch("BBC Two", "bbc2.uk")))
	}

	func testFilterMatchesNameOrIdByWords() {
		let all: [(id: String, name: String)] = [("bbc1.uk", "BBC One"), ("itv.uk", "ITV"), ("bbc2.uk", "BBC Two")]
		XCTAssertEqual(GuideAssign.filter(all, "").map(\.id), ["bbc1.uk", "itv.uk", "bbc2.uk"])
		XCTAssertEqual(GuideAssign.filter(all, "bbc").map(\.id), ["bbc1.uk", "bbc2.uk"])
		XCTAssertEqual(GuideAssign.filter(all, "bbc two").map(\.id), ["bbc2.uk"])
		XCTAssertEqual(GuideAssign.filter(all, "itv.uk").map(\.id), ["itv.uk"])
	}

	func testAssignedReadsPrefsShape() {
		let prefs = Prefs(UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
		let bbc = ch("BBC One", "bbc1.uk")
		XCTAssertNil(GuideAssign.assigned(prefs.epgOverrides, bbc))
		prefs.setEpgOverride(bbc, "itv.uk")
		XCTAssertEqual(GuideAssign.assigned(prefs.epgOverrides, bbc), "itv.uk")
		prefs.setEpgOverride(bbc, "")
		XCTAssertTrue(prefs.epgOverrides.isEmpty)
		XCTAssertNil(GuideAssign.assigned(prefs.epgOverrides, bbc))
	}
}

#if canImport(SQLite3)
/// Assign Programme Guide against the SQLite guide: the assignment wins over
/// automatic matching, is kept on import, and a missing guide means no programmes.
final class GuideAssignEpgTests: XCTestCase {
	var dir: URL!
	var epg: Epg!
	var prefs: Prefs!
	let now = nowMs() / 60_000 * 60_000
	let h: Int64 = 3_600_000

	override func setUpWithError() throws {
		dir = FileManager.default.temporaryDirectory.appendingPathComponent("assign-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		epg = try Epg(path: dir.appendingPathComponent("epg.db").path)
		prefs = Prefs(UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
		epg.overrides = { [prefs] in prefs!.epgOverrides }
	}

	override func tearDown() {
		epg = nil
		try? FileManager.default.removeItem(at: dir)
	}

	func t(_ ms: Int64) -> String {
		let w = Catchup.wall(ms, TimeZone(identifier: "UTC")!)
		return String(format: "%04d%02d%02d%02d%02d%02d +0000", w.year, w.month, w.day, w.hour, w.minute, w.second)
	}

	func xml(_ channels: [(String, String)], _ progs: [(String, Int64, String)]) -> String {
		var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<tv>\n"
		for (id, name) in channels { s += "<channel id=\"\(id)\"><display-name>\(name)</display-name></channel>\n" }
		for (ch, start, title) in progs { s += "<programme start=\"\(t(start))\" stop=\"\(t(start + h))\" channel=\"\(ch)\"><title>\(title)</title><desc></desc></programme>\n" }
		return s + "</tv>\n"
	}

	func ch(_ name: String, _ tvg: String = "") -> Channel { Channel(sourceId: "s", itemId: name, name: name, group: "G", url: "http://h/\(name).ts", tvgId: tvg) }

	@discardableResult
	func load(_ doc: String, channels: [Channel]) async throws -> Int {
		try await epg.importGuide([{ try sniffGzip(DataSource(Data(doc.utf8), chunk: 4096)) }], channels: channels, fromMs: now - 24 * h, toMs: now + 48 * h)
	}

	/// Mirrors Library.assignGuide: save, then forget remembered matches.
	func assign(_ ch: Channel, _ guideId: String) {
		prefs.setEpgOverride(ch, guideId)
		epg.invalidateMatches()
	}

	func testAssignedGuideWinsAndAutomaticRestores() async throws {
		let bbc = ch("BBC One", "bbc1.uk")
		try await load(xml([("bbc1.uk", "BBC One"), ("itv.uk", "ITV")],
			[("bbc1.uk", now - h / 2, "Auto"), ("itv.uk", now - h / 2, "Assigned")]), channels: [bbc, ch("ITV", "itv.uk")])
		XCTAssertEqual(epg.nowNext(bbc, now: now).now?.title, "Auto")
		assign(bbc, "itv.uk")
		XCTAssertEqual(epg.nowNext(bbc, now: now).now?.title, "Assigned")
		XCTAssertEqual(epg.guideChannels().map(\.id), ["bbc1.uk", "itv.uk"])
		XCTAssertEqual(epg.guideChannels().map(\.name), ["BBC One", "ITV"])
		assign(bbc, "")
		XCTAssertTrue(prefs.epgOverrides.isEmpty())
		XCTAssertEqual(epg.nowNext(bbc, now: now).now?.title, "Auto")
	}

	func testAssignedGuideIsKeptOnImportEvenWhenNothingMatchesIt() async throws {
		let odd = ch("Odd Name", "odd.tv")
		assign(odd, "guide.only")
		let n = try await load(xml([("guide.only", "Guide Only")], [("guide.only", now - h / 2, "Kept")]), channels: [odd])
		XCTAssertEqual(n, 1)
		XCTAssertEqual(epg.nowNext(odd, now: now).now?.title, "Kept")
	}

	func testMissingAssignedGuideMeansNoProgrammes() async throws {
		let bbc = ch("BBC One", "bbc1.uk")
		assign(bbc, "gone.uk")
		try await load(xml([("bbc1.uk", "BBC One")], [("bbc1.uk", now - h / 2, "Auto")]), channels: [bbc])
		XCTAssertNil(epg.nowNext(bbc, now: now).now)
	}
}
#endif
