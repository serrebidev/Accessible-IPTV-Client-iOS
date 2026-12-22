import Foundation

/// Recording connection limits per provider account (a channel's source), ported from the
/// desktop and the Android app: 0 means no limit, 1 to 64 cap the recordings running or
/// scheduled at once. Pure logic, so the tests can pin it.
public enum RecordingLimits {
	public static let max = 64

	public static func valid(_ v: Int) -> Bool { (0...max).contains(v) }

	/// The source (account) a channel key belongs to.
	public static func sourceOf(_ channelKey: String) -> String { String(channelKey.split(separator: ":", maxSplits: 1).first ?? "") }

	/// Peak number of [windows] overlapping any point of [start, end), counting the new one.
	public static func peakWith(_ windows: [(Int64, Int64)], start: Int64, end: Int64) -> Int {
		var peak = 1 // the new recording itself
		var points: Set<Int64> = [start]
		for (s, e) in windows where s < end && e > start {
			points.insert(Swift.max(s, start))
			if e > start && e < end { points.insert(e) }
		}
		for t in points {
			let n = 1 + windows.count { $0.0 <= t && $0.1 > t }
			if n > peak { peak = n }
		}
		return peak
	}

	/// True when a recording over [start, end) stays within [limit] for its account.
	public static func allowed(_ limit: Int, _ windows: [(Int64, Int64)], start: Int64, end: Int64) -> Bool {
		limit <= 0 || peakWith(windows, start: start, end: end) <= limit
	}

	/// True when one more recording may start now: fewer than [limit] already running.
	public static func allowedNow(_ limit: Int, running: Int) -> Bool { limit <= 0 || running < limit }
}

/// Programme Guide by Time input: a local date and time typed as YYYY-MM-DD and HH:MM.
public enum GuideByTime {
	public static func parse(_ date: String, _ time: String) -> Int64? {
		let d = date.trimmingCharacters(in: .whitespaces).split(separator: "-")
		let t = time.trimmingCharacters(in: .whitespaces).split(separator: ":")
		guard d.count == 3, t.count == 2,
		      let y = Int(d[0]), let mo = Int(d[1]), let da = Int(d[2]),
		      let h = Int(t[0]), let mi = Int(t[1]),
		      (1...12).contains(mo), (1...31).contains(da), (0...23).contains(h), (0...59).contains(mi) else { return nil }
		var c = DateComponents()
		c.year = y; c.month = mo; c.day = da; c.hour = h; c.minute = mi; c.second = 0
		let cal = Calendar.current
		guard let date = cal.date(from: c) else { return nil }
		// A nonexistent day (30 February) rolls over in Calendar: refuse it.
		let back = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
		guard back.year == y, back.month == mo, back.day == da, back.hour == h, back.minute == mi else { return nil }
		return Int64(date.timeIntervalSince1970 * 1000)
	}
}

/// One finished recording, kept so a series rule never schedules the same airing again.
/// JSON keys match the Android app.
public struct RecordedEntry: Codable, Hashable {
	public let channelKey: String
	public let title: String
	public let start: Int64
	public let end: Int64
	enum CodingKeys: String, CodingKey { case channelKey = "ch", title = "t", start = "s", end = "e" }
	public init(channelKey: String, title: String, start: Int64, end: Int64) {
		self.channelKey = channelKey; self.title = title; self.start = start; self.end = end
	}
}

/// Record Daily / Weekly / Series expansion, the same rules as the Android app: Daily takes
/// the same title on the same channel at the same time of day on later days, Weekly the same
/// weekday and time, Series every future airing of the same title on that channel. An airing
/// already scheduled, currently recording, or already recorded is never scheduled again.
public enum RecurringRules {
	public enum Kind { case daily, weekly, series }

	private static func sameShow(_ p: Programme, _ seed: Programme) -> Bool {
		p.channelKey == seed.channelKey &&
			p.title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(seed.title.trimmingCharacters(in: .whitespaces)) == .orderedSame
	}

	private static func timeOfDay(_ ms: Int64) -> (Int, Int) {
		let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: Double(ms) / 1000))
		return (c.hour ?? 0, c.minute ?? 0)
	}

	private static func weekDay(_ ms: Int64) -> Int {
		Calendar.current.component(.weekday, from: Date(timeIntervalSince1970: Double(ms) / 1000))
	}

	/// The airings a rule on [seed] covers, [seed] itself first, in time order.
	public static func expand(_ kind: Kind, seed: Programme, candidates: [Programme]) -> [Programme] {
		var seen: Set<Int64> = []
		return candidates.filter { p in
			guard sameShow(p, seed), p.start >= seed.start else { return false }
			switch kind {
			case .series: return true
			case .daily: return timeOfDay(p.start) == timeOfDay(seed.start)
			case .weekly: return timeOfDay(p.start) == timeOfDay(seed.start) && weekDay(p.start) == weekDay(seed.start)
			}
		}.filter { seen.insert($0.start).inserted }.sorted { $0.start < $1.start }
	}

	/// [airings] minus anything already scheduled, currently recording, or already recorded.
	public static func unseen(_ airings: [Programme], scheduled: [Recording.Scheduled], recordingChannels: Set<String>, recorded: [RecordedEntry], now: Int64, prePadMs: Int64 = 0, postPadMs: Int64 = 0) -> [Programme] {
		airings.filter { p in
			// Without its padding: a schedule's extra minutes must not hide the episode right after it.
			!scheduled.contains { $0.channelKey == p.channelKey && $0.start + prePadMs < p.stop && $0.end - postPadMs > p.start } &&
				!(recordingChannels.contains(p.channelKey) && p.start <= now && p.stop > now) &&
				!recorded.contains {
					$0.channelKey == p.channelKey &&
						$0.title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(p.title.trimmingCharacters(in: .whitespaces)) == .orderedSame &&
						$0.start < p.stop && $0.end > p.start
				}
		}
	}
}
