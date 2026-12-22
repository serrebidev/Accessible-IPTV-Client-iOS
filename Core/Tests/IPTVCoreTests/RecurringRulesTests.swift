import XCTest
@testable import IPTVCore

/// Record Daily / Weekly / Series expansion and its de-duplication, mirroring the Android tests.
final class RecurringRulesTests: XCTestCase {
	private let day: Int64 = 86_400_000
	/// A Monday 18:00 local seed, built from Calendar so weekday maths holds in any zone.
	private var seedStart: Int64 {
		var cal = Calendar.current
		cal.timeZone = TimeZone.current
		var c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
		c.weekday = 2 // Monday in Calendar's numbering (1 = Sunday)
		c.hour = 18; c.minute = 0; c.second = 0
		var d = cal.date(from: c)!
		if d.timeIntervalSince1970 * 1000 < Double(nowMs()) { d = cal.date(byAdding: .weekOfYear, value: 1, to: d)! }
		return Int64(d.timeIntervalSince1970 * 1000)
	}
	private func p(_ start: Int64, _ title: String = "News", _ ch: String = "s:1") -> Programme {
		Programme(channelKey: ch, start: start, stop: start + 1_800_000, title: title)
	}

	func testSeriesDailyWeekly() {
		let s = seedStart
		let seed = p(s)
		let candidates = [
			seed,
			p(s + day), p(s + 2 * day), p(s + 7 * day), p(s + 7 * day + 3_600_000),
			p(s + day, "Other"), p(s + day, "News", "s:2"),
		]
		XCTAssertEqual(RecurringRules.expand(.series, seed: seed, candidates: candidates).count, 5)
		XCTAssertEqual(RecurringRules.expand(.daily, seed: seed, candidates: candidates).map { $0.start }, [s, s + day, s + 2 * day, s + 7 * day])
		XCTAssertEqual(RecurringRules.expand(.weekly, seed: seed, candidates: candidates).map { $0.start }, [s, s + 7 * day])
	}

	func testUnseenDropsScheduledRecordingAndRecordedAirings() {
		let s = seedStart
		let seed = p(s)
		let candidates = [seed, p(s + day), p(s + 2 * day), p(s + 7 * day), p(s + 7 * day + 3_600_000)]
		let airings = RecurringRules.expand(.series, seed: seed, candidates: candidates)
		let scheduled = [Recording.Scheduled(id: 1, channelKey: "s:1", name: "Ch", title: "News", start: s + day, end: s + day + 1_800_000)]
		let recorded = [RecordedEntry(channelKey: "s:1", title: "News", start: s + 2 * day, end: s + 2 * day + 1_800_000)]
		let left = RecurringRules.unseen(airings, scheduled: scheduled, recordingChannels: ["s:1"], recorded: recorded, now: s + 60_000)
		// Seed is recording now, +1d scheduled, +2d recorded: only the two next-Monday airings remain.
		XCTAssertEqual(left.map { $0.start }, [s + 7 * day, s + 7 * day + 3_600_000])
	}

	func testPaddingDoesNotHideTheEpisodeRightAfterAScheduledOne() {
		let s = seedStart, next = p(s + 1_800_000)
		let padded = [Recording.Scheduled(id: 1, channelKey: "s:1", name: "Ch", title: "News", start: s, end: s + 1_800_000 + 120_000)]
		XCTAssertEqual(RecurringRules.unseen([p(s), next], scheduled: padded, recordingChannels: [], recorded: [], now: s - day, postPadMs: 120_000).map { $0.start }, [next.start])
	}

	func testARunningRecordingGivesUpOnlyItsPaddingToTheNextOne() {
		let min: Int64 = 60_000
		XCTAssertEqual(Recording.handoverAt(runningEnd: 102 * min, nextStart: 100 * min, prePadMs: 0, postPadMs: 2 * min), 100 * min)
		XCTAssertEqual(Recording.handoverAt(runningEnd: 102 * min, nextStart: 101 * min, prePadMs: 0, postPadMs: 2 * min), 101 * min)
		XCTAssertEqual(Recording.handoverAt(runningEnd: 102 * min, nextStart: 95 * min, prePadMs: 5 * min, postPadMs: 2 * min), 100 * min)
		XCTAssertNil(Recording.handoverAt(runningEnd: 102 * min, nextStart: 90 * min, prePadMs: 0, postPadMs: 2 * min))
		XCTAssertNil(Recording.handoverAt(runningEnd: 0, nextStart: 100 * min, prePadMs: 0, postPadMs: 2 * min))
		XCTAssertEqual(Recording.freeId(5, used: [5, 6]), 7)
	}

	func testRecordedHistoryRoundTrips() {
		UserDefaults.standard.removeObject(forKey: "recordings.done")
		Recording.noteRecorded(channelKey: "s:1", title: "News", start: seedStart, end: seedStart + 1_800_000)
		XCTAssertEqual(Recording.recorded(), [RecordedEntry(channelKey: "s:1", title: "News", start: seedStart, end: seedStart + 1_800_000)])
		UserDefaults.standard.removeObject(forKey: "recordings.done")
	}
}
