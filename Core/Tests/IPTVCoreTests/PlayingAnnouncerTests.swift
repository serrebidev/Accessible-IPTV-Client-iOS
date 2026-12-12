import XCTest
@testable import IPTVCore

/// Python PR #123's rule: the first Playing of a request is announced at the
/// important level (2, the default Announcements setting), later Playing
/// transitions in the same request stay detailed (3) so recoveries do not spam.
final class PlayingAnnouncerTests: XCTestCase {
	func testFirstPlayingIsImportantAndRepeatsAreDetailed() {
		var a = PlayingAnnouncer()
		XCTAssertEqual(a.priorityForPlayingTransition(), PlayingAnnouncer.firstPriority)
		XCTAssertEqual(PlayingAnnouncer.firstPriority, 2)
		XCTAssertEqual(a.priorityForPlayingTransition(), PlayingAnnouncer.repeatPriority)
		XCTAssertEqual(a.priorityForPlayingTransition(), 3)
	}

	func testANewRequestAnnouncesPlayingAtTheImportantLevelAgain() {
		var a = PlayingAnnouncer()
		_ = a.priorityForPlayingTransition()
		_ = a.priorityForPlayingTransition()
		var fresh = PlayingAnnouncer()
		XCTAssertEqual(fresh.priorityForPlayingTransition(), 2)
	}
}
