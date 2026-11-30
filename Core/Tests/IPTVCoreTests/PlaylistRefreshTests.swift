import XCTest
@testable import IPTVCore

/// Automatic playlist refresh timing: on start, then every three hours.
final class PlaylistRefreshTests: XCTestCase {
	private let h: Int64 = 3_600_000

	func testIntervalIsThreeHours() { XCTAssertEqual(PlaylistRefresh.intervalMs, 3 * h) }

	func testNeverRefreshedIsDue() {
		XCTAssertTrue(PlaylistRefresh.isDue(lastMs: 0, nowMs: 1_000))
		XCTAssertEqual(PlaylistRefresh.delayMs(lastMs: 0, nowMs: 1_000), 0)
	}

	func testDueExactlyAtThreeHours() {
		XCTAssertFalse(PlaylistRefresh.isDue(lastMs: 1_000, nowMs: 1_000 + 3 * h - 1))
		XCTAssertTrue(PlaylistRefresh.isDue(lastMs: 1_000, nowMs: 1_000 + 3 * h))
	}

	func testDelayCountsDownToTheNextRefresh() {
		XCTAssertEqual(PlaylistRefresh.delayMs(lastMs: 1_000, nowMs: 1_000 + h), 2 * h)
		XCTAssertEqual(PlaylistRefresh.delayMs(lastMs: 1_000, nowMs: 1_000 + 4 * h), 0)
	}
}
