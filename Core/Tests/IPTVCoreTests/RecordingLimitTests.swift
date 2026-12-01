import XCTest
@testable import IPTVCore

/// Recording connection limits: the pure peak rule and the Prefs storage.
final class RecordingLimitTests: XCTestCase {
	private let now: Int64 = 1_800_000_000_000
	private let h: Int64 = 3_600_000

	func testLimitsAreZeroToSixtyFour() {
		XCTAssertTrue(RecordingLimits.valid(0)); XCTAssertTrue(RecordingLimits.valid(64))
		XCTAssertFalse(RecordingLimits.valid(65)); XCTAssertFalse(RecordingLimits.valid(-1))
	}

	func testPeakCountsOnlyOverlaps() {
		let w: [(Int64, Int64)] = [(now, now + h), (now + h, now + 2 * h)] // back to back
		XCTAssertEqual(RecordingLimits.peakWith(w, start: now, end: now + 2 * h), 2)
		XCTAssertEqual(RecordingLimits.peakWith(w, start: now + 2 * h, end: now + 3 * h), 1)
		let stacked: [(Int64, Int64)] = [(now, now + 2 * h), (now, now + 2 * h)]
		XCTAssertEqual(RecordingLimits.peakWith(stacked, start: now, end: now + 2 * h), 3)
	}

	func testZeroMeansNoLimit() {
		let w: [(Int64, Int64)] = (0..<70).map { _ in (now, now + h) }
		XCTAssertTrue(RecordingLimits.allowed(0, w, start: now, end: now + h))
		XCTAssertFalse(RecordingLimits.allowed(2, w, start: now, end: now + h))
		XCTAssertTrue(RecordingLimits.allowedNow(0, running: 99))
		XCTAssertFalse(RecordingLimits.allowedNow(1, running: 1))
		XCTAssertTrue(RecordingLimits.allowedNow(1, running: 0))
	}

	func testPrefsRoundTripAndSourceOf() {
		let defaults = UserDefaults(suiteName: "RecordingLimitTests")!
		defaults.removePersistentDomain(forName: "RecordingLimitTests")
		let prefs = Prefs(defaults)
		XCTAssertEqual(prefs.recordingLimit("a"), 0)
		prefs.setRecordingLimit("a", 3)
		XCTAssertEqual(prefs.recordingLimit("a"), 3)
		prefs.setRecordingLimit("a", 65) // out of range: ignored
		XCTAssertEqual(prefs.recordingLimit("a"), 3)
		prefs.setRecordingLimit("a", 0)
		XCTAssertEqual(prefs.recordingLimit("a"), 0)
		XCTAssertEqual(RecordingLimits.sourceOf("abc:ch1"), "abc")
	}
}
