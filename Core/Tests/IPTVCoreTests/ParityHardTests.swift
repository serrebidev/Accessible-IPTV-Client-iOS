import XCTest
@testable import IPTVCore

/// Desktop parity: previous / next episode and saved resume positions (Continue Watching).
final class ParityHardTests: XCTestCase {
	private func ep(_ n: Int) -> Channel {
		Channel(sourceId: "s", itemId: "e\(n)", name: "Season 1, Episode \(n)", group: "Show", url: "http://x/\(n).mp4", kind: Channel.kindEpisode)
	}

	func testEpisodeNeighboursFollowSeasonOrderAndStopAtTheEnds() {
		let list = [ep(1), ep(2), ep(3)]
		XCTAssertEqual(Episodes.neighbour(list, of: "s:e2", step: 1)?.key, "s:e3")
		XCTAssertEqual(Episodes.neighbour(list, of: "s:e2", step: -1)?.key, "s:e1")
		XCTAssertNil(Episodes.neighbour(list, of: "s:e3", step: 1))
		XCTAssertNil(Episodes.neighbour(list, of: "s:e1", step: -1))
		XCTAssertNil(Episodes.neighbour(list, of: "s:e9", step: 1))
	}

	func testResumeKeepsNewestFirstAndForgetsAFinishedFilm() {
		let prefs = Prefs(UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
		prefs.saveResume("a", positionMs: 60_000, durationMs: 3_600_000)
		prefs.saveResume("b", positionMs: 120_000, durationMs: 0)
		prefs.saveResume("c", positionMs: 3_000, durationMs: 0) // too early to be worth it
		XCTAssertEqual(prefs.resume.map(\.key), ["b", "a"])
		XCTAssertEqual(prefs.resume.first?.ms, 120_000)
		prefs.saveResume("a", positionMs: 3_590_000, durationMs: 3_600_000)
		XCTAssertEqual(prefs.resume.map(\.key), ["b"])
	}

	func testResumeReadsTheAndroidShape() {
		let d = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
		d.set(#"{"old":{"p":9000,"t":1},"new":{"p":8000,"t":2},"bad":{"p":0,"t":3}}"#, forKey: "resumePositions")
		XCTAssertEqual(Prefs(d).resume.map(\.key), ["new", "old"])
	}
}
