import Foundation

/// The raw parts of an absolute URL, as java.net.URI gives them (still percent-encoded).
struct RawURL {
	let scheme: String
	let authority: String
	let path: String
	let query: String?

	init?(_ s: String) {
		guard let sep = s.range(of: "://") else { return nil }
		let scheme = String(s[..<sep.lowerBound])
		guard !scheme.isEmpty, scheme.allSatisfy({ $0.isLetter || $0.isNumber || "+-.".contains($0) }) else { return nil }
		var rest = Substring(s[sep.upperBound...])
		if let hash = rest.firstIndex(of: "#") { rest = rest[..<hash] }
		let authEnd = rest.firstIndex(where: { $0 == "/" || $0 == "?" }) ?? rest.endIndex
		let authority = String(rest[..<authEnd])
		guard !authority.isEmpty, !authority.contains(" ") else { return nil }
		let tail = rest[authEnd...]
		if let q = tail.firstIndex(of: "?") {
			path = String(tail[..<q]); query = String(tail[tail.index(after: q)...])
		} else {
			path = String(tail); query = nil
		}
		guard !path.contains(" ") else { return nil }
		self.scheme = scheme
		self.authority = authority
	}
}

/// Catch-up (archive) URLs, ported from the desktop client's rules.
public enum Catchup {
	private static let tokens: [(String, String)] = [
		("${start}", "start"), ("${timestamp}", "lutc"), ("${duration}", "duration"), ("${end}", "end"),
		("{utc}", "start"), ("{lutc}", "lutc"), ("{utcstart}", "start"), ("{utcend}", "end"),
		("{duration}", "duration"), ("{S}", "start"), ("{E}", "end"), ("{L}", "lutc"), ("{D}", "duration"),
		("{Y}", "Y"), ("{m}", "m"), ("{d}", "d"), ("{H}", "H"), ("{M}", "M"),
		("{y}", "eY"), ("{e}", "ed"), ("{h}", "eH"), ("{i}", "eM"),
	]
	private static let xtreamLive = try! NSRegularExpression(pattern: #"^/(?:live/)?([^/]+)/([^/]+)/(\d+)(?:\.[A-Za-z0-9]+)?$"#)

	/// The largest archive window Python's `timedelta.max.days` allows.
	public static let maxArchiveDays: Int64 = 999_999_999

	/// Port of `_archive_window_days` (Python PR #54): a plain number of days, or nil when
	/// the value is unusable — absent, non-numeric, non-finite (`inf`/`nan`), or too large
	/// for the integer range. Negative counts clamp to 0 (outside for any past programme).
	public static func archiveWindowDays(_ value: String?) -> Int64? {
		guard let v = value?.trimmingCharacters(in: .whitespaces), let parsed = Double(v), parsed.isFinite else { return nil }
		guard (-9_223_372_036_854_775_808.0..<9_223_372_036_854_775_808.0).contains(parsed) else { return nil }
		return min(max(Int64(parsed), 0), maxArchiveDays)
	}

	/// True when [startMs] is inside the channel's archive window (no window = allowed).
	/// `catchup-days` wins over `timeshift`; either one present but unusable means no
	/// limit, while a present "0" means no archive at all (Python PR #54).
	public static func withinWindow(_ ch: Channel, _ startMs: Int64, now: Int64 = nowMs()) -> Bool {
		guard let days = archiveWindowDays(ch.attrs["catchup-days"]) ?? archiveWindowDays(ch.attrs["timeshift"]) else { return true }
		return startMs >= now - days * 86_400_000
	}

	/// The window shifted by the archive offset (Python PR #56): the offset applies to
	/// BOTH endpoints or not at all — a non-finite offset, one whose millisecond shift
	/// leaves the Int64 range (converting it would trap), or a shift that overflows
	/// either endpoint keeps the entire original window.
	public static func shiftedWindow(_ startMs: Int64, _ endMs: Int64, _ offsetHours: Double) -> (Int64, Int64) {
		guard offsetHours.isFinite else { return (startMs, endMs) }
		let offsetDouble = offsetHours * 3_600_000.0
		guard offsetDouble > -9_223_372_036_854_775_808.0, offsetDouble < 9_223_372_036_854_775_808.0 else { return (startMs, endMs) }
		let offsetMs = Int64(offsetDouble)
		let start = startMs.subtractingReportingOverflow(offsetMs)
		let end = endMs.subtractingReportingOverflow(offsetMs)
		guard !start.overflow, !end.overflow else { return (startMs, endMs) }
		return (start.partialValue, end.partialValue)
	}

	/// The archive URL for a past programme, or nil when the channel cannot provide one.
	public static func url(_ ch: Channel, _ startMs: Int64, _ endMs: Int64, zone: TimeZone = .current, now: Int64 = nowMs()) -> String? {
		let (start, end) = shiftedWindow(startMs, endMs, Double(ch.attrs["catchup-offset"] ?? "") ?? 0)
		let durationMin = max(1, (endMs - startMs) / 60_000)
		var source = (ch.attrs["catchup-source"] ?? "").trimmingCharacters(in: .whitespaces)
		if source.isEmpty { source = implicitSource(ch) }
		let base: String
		let headerTail: String
		if let bar = ch.url.firstIndex(of: "|") { base = String(ch.url[..<bar]); headerTail = String(ch.url[bar...]) } else { base = ch.url; headerTail = "" }

		if source.isEmpty {
			guard (ch.attrs["catchup"] ?? "").caseInsensitiveCompare("xc") == .orderedSame, let uri = RawURL(base) else { return nil }
			let path = uri.path as NSString
			guard let m = xtreamLive.firstMatch(in: uri.path, range: NSRange(location: 0, length: path.length)) else { return nil }
			let user = path.substring(with: m.range(at: 1)), pass = path.substring(with: m.range(at: 2)), id = path.substring(with: m.range(at: 3))
			let token = tokenFormat(wallClock(start, ch, zone))
			let query = uri.query.map { "?\($0)" } ?? ""
			return "\(uri.scheme)://\(uri.authority)/timeshift/\(user)/\(pass)/\(durationMin)/\(token)/\(id).\(ch.attrs[Channel.catchupExt] ?? "ts")\(query)\(headerTail)"
		}

		if tokens.contains(where: { source.contains($0.0) }) {
			var expanded = source
			for (t, kind) in tokens { expanded = expanded.replacingOccurrences(of: t, with: value(kind, start, end, now, wallClock(start, ch, zone), wallClock(end, ch, zone))) }
			// catchup="default": the template is the whole archive URL, not a tail for the live one.
			if expanded.hasPrefixCI("http://") || expanded.hasPrefixCI("https://") { return expanded + headerTail }
			if base.contains("?") && expanded.hasPrefix("?") { expanded = "&" + expanded.dropFirst() }
			return base + expanded + headerTail
		}

		// Path style: <source>/<stream id>/<start>/<duration>/.
		var src = source.trimmingSuffix("/")
		if !src.afterLast("/").allSatisfy(\.isNumber) {
			let id = base.trimmingSuffix("/").afterLast("/").before(".")
			if id.isEmpty { return nil }
			src = "\(src)/\(id)"
		}
		let startLocal = wallClock(start, ch, zone)
		let type = (ch.attrs["catchup-type"] ?? ch.attrs["catchup"] ?? "xc").lowercased()
		let u: String
		if type == "flussonic" {
			let p = startLocal
			u = "\(src)/" + String(format: "%04d%02d%02d%02d%02d%02d", p.year, p.month, p.day, p.hour, p.minute, p.second) + "-\(durationMin).m3u8"
		} else {
			u = "\(src)/\(tokenFormat(startLocal))/\(durationMin)/"
		}
		return u + headerTail
	}

	struct Wall { let year, month, day, hour, minute, second: Int }

	static func wall(_ ms: Int64, _ tz: TimeZone) -> Wall {
		var cal = Calendar(identifier: .gregorian)
		cal.timeZone = tz
		let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: TimeInterval(ms) / 1000))
		return Wall(year: c.year!, month: c.month!, day: c.day!, hour: c.hour!, minute: c.minute!, second: c.second!)
	}

	private static func tokenFormat(_ w: Wall) -> String {
		String(format: "%04d-%02d-%02d:%02d-%02d", w.year, w.month, w.day, w.hour, w.minute)
	}

	/// `catchup="shift"` names this template (Kodi), as teleelevidenie's OTT Navigator playlist does.
	/// Also the template of a known provider that only sends `timeshift` (Python
	/// `_implicit_catchup_source`): teleelevidenie leaves catchup-source out of its newer playlists.
	private static func implicitSource(_ ch: Channel) -> String {
		let shift = "?utc=${start}&lutc=${timestamp}"
		if (ch.attrs["catchup"] ?? "").caseInsensitiveCompare("shift") == .orderedSame { return shift }
		guard (ch.attrs["catchup"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty, (archiveWindowDays(ch.attrs["timeshift"]) ?? 0) > 0 else { return "" }
		let host = (URLComponents(string: ch.url.before("|").trimmingCharacters(in: .whitespaces))?.host ?? "").lowercased().trimmingSuffix(".")
		return host == "teleelevidenie.com" || host.hasSuffix(".teleelevidenie.com") ? shift : ""
	}

	/// Archive start on the provider's clock: "UTC" (Dispatcharr), an IANA zone, else local.
	private static func wallClock(_ ms: Int64, _ ch: Channel, _ zone: TimeZone) -> Wall {
		let tz = (ch.attrs["catchup-timezone"] ?? "").trimmingCharacters(in: .whitespaces)
		let z: TimeZone
		switch tz {
		case "": z = zone
		case "UTC", "GMT", "Z", "Etc/UTC": z = TimeZone(identifier: "UTC")!
		default: z = TimeZone(identifier: tz) ?? zone
		}
		return wall(ms, z)
	}

	private static func value(_ kind: String, _ start: Int64, _ end: Int64, _ now: Int64, _ s: Wall, _ e: Wall) -> String {
		switch kind {
		case "start": return String(start / 1000)
		case "end": return String(end / 1000)
		case "lutc": return String(now / 1000)
		case "duration": return String(max(1, (end - start) / 1000))
		case "Y": return String(format: "%04d", s.year)
		case "m": return String(format: "%02d", s.month)
		case "d": return String(format: "%02d", s.day)
		case "H": return String(format: "%02d", s.hour)
		case "M": return String(format: "%02d", s.minute)
		case "eY": return String(format: "%04d", e.year)
		case "ed": return String(format: "%02d", e.day)
		case "eH": return String(format: "%02d", e.hour)
		case "eM": return String(format: "%02d", e.minute)
		default: return ""
		}
	}
}
