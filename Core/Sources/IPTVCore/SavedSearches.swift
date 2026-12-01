import Foundation

/// Saved programme searches (desktop: View > Saved Programme Searches). Up to `max` title or
/// description searches; each is scoped to all channels, one channel, or a snapshot of a named
/// favourite list's channel keys. Searches run after guide imports over the next 14 days; a
/// programme is announced once, tracked by a seen identity like the desktop's.
/// JSON shape matches the Android app (id/q/d/ch), so settings exports move between them.
public enum SavedSearches {
	public static let max = 30
	public static let maxResults = 500
	public static let windowMs: Int64 = 14 * 86_400_000

	public struct Search: Codable, Hashable {
		public var id: String
		public var query: String
		public var description: Bool
		public var channelKeys: Set<String>
		public init(id: String, query: String, description: Bool, channelKeys: Set<String>) {
			self.id = id; self.query = query; self.description = description; self.channelKeys = channelKeys
		}
		enum CodingKeys: String, CodingKey { case id, q, d, ch }
		public init(from decoder: Decoder) throws {
			let c = try decoder.container(keyedBy: CodingKeys.self)
			id = try c.decode(String.self, forKey: .id)
			query = try c.decode(String.self, forKey: .q)
			description = try c.decodeIfPresent(Bool.self, forKey: .d) ?? false
			channelKeys = Set(try c.decodeIfPresent([String].self, forKey: .ch) ?? [])
		}
		public func encode(to encoder: Encoder) throws {
			var c = encoder.container(keyedBy: CodingKeys.self)
			try c.encode(id, forKey: .id)
			try c.encode(query, forKey: .q)
			try c.encode(description, forKey: .d)
			try c.encode(channelKeys.sorted(), forKey: .ch)
		}
	}

	/// Keeps valid rows only, de-duplicated by id, capped at `max` (desktop normalize).
	public static func normalize(_ list: [Search]) -> [Search] {
		var seen = Set<String>()
		return list.filter { s in
			let q = s.query.trimmingCharacters(in: .whitespaces)
			return q.count >= 2 && q.count <= 100 && seen.insert(s.id).inserted
		}.prefix(max).map { $0 }
	}

	public static func parse(_ json: String) -> [Search] {
		guard let rows = try? JSONDecoder().decode([Search].self, from: Data(json.utf8)) else { return [] }
		return normalize(rows)
	}

	public static func toJson(_ list: [Search]) -> String {
		String(decoding: (try? JSONEncoder().encode(normalize(list))) ?? Data("[]".utf8), as: UTF8.self)
	}

	/// A new search, or nil when the query is not 2 to 100 characters.
	public static func newSearch(_ query: String, description: Bool, channelKeys: Set<String> = []) -> Search? {
		let q = query.trimmingCharacters(in: .whitespaces)
		guard q.count >= 2, q.count <= 100 else { return nil }
		return Search(id: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(), query: q, description: description, channelKeys: channelKeys)
	}

	/// One programme seen under one search; the same slot is never announced twice.
	public static func identity(_ s: Search, _ p: Programme) -> String {
		Sha256.hex(Data("\(s.id)|\(p.channelKey)|\(p.start)".utf8))
	}

	public struct Outcome { public let matches: [Programme]; public let truncated: Bool }

	/// Programmes in the next 14 days whose title (and description, when asked) holds the query.
	public static func match(_ s: Search, _ programmes: [Programme], now: Int64) -> Outcome {
		let q = s.query.lowercased()
		let scoped = programmes.filter { p in
			p.start >= now && p.start <= now + windowMs && p.stop > p.start &&
				(s.channelKeys.isEmpty || s.channelKeys.contains(p.channelKey)) &&
				(p.title.lowercased().contains(q) || (s.description && p.description.lowercased().contains(q)))
		}.sorted { ($0.start, $0.channelKey, $0.title) < ($1.start, $1.channelKey, $1.title) }
		var seen = Set<String>()
		let dedup = scoped.filter { seen.insert(identity(s, $0)).inserted }
		return Outcome(matches: Array(dedup.prefix(maxResults)), truncated: dedup.count > maxResults)
	}

	/// Seen identities kept only while their programme has not ended (plus a day's slack).
	public static func normalizeSeen(_ seen: [String: Int64], now: Int64) -> [String: Int64] {
		let kept = seen.filter { $0.value > now && $0.value <= now + windowMs + 86_400_000 }
		return Dictionary(uniqueKeysWithValues: kept.sorted { $0.value < $1.value }.suffix(20_000).map { ($0.key, $0.value) })
	}

	public static func parseSeen(_ json: String) -> [String: Int64] {
		(try? JSONDecoder().decode([String: Int64].self, from: Data(json.utf8))) ?? [:]
	}

	public static func seenToJson(_ seen: [String: Int64]) -> String {
		String(decoding: (try? JSONEncoder().encode(seen)) ?? Data("{}".utf8), as: UTF8.self)
	}

	/// Runs every saved search against the freshly imported guide; returns the number of
	/// programmes not seen before, and the updated seen map for the caller to save.
	public static func newMatches(_ searches: [Search], seen: [String: Int64], programmes: [Programme], now: Int64) -> (fresh: Int, seen: [String: Int64]) {
		var seen = normalizeSeen(seen, now: now)
		var fresh = 0
		for s in searches {
			for p in match(s, programmes, now: now).matches {
				let id = identity(s, p)
				if seen[id] == nil { fresh += 1 }
				seen[id] = p.stop
			}
		}
		return (fresh, normalizeSeen(seen, now: now))
	}
}
