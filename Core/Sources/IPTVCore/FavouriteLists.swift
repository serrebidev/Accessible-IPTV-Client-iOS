import Foundation

/// Named favourite lists (desktop: View > Favourite Lists), separate from the plain favourites.
/// Up to `maxLists` ordered lists of `maxChannels` channels each. An entry keys on
/// `GuideAssign.key` — a hash of the source id and the channel's stable identity, never a stream
/// address or login — so a channel that vanishes from its source stays in the list, shown
/// unavailable, until it comes back or is relinked. Export uses the desktop's
/// `accessible-iptv-favourites-v1` format: name, key and a hash of the guide id only.
/// JSON shape matches the Android app, so settings exports move between them.
public enum FavouriteLists {
	public static let maxLists = 50
	public static let maxChannels = 2000
	public static let format = "accessible-iptv-favourites-v1"

	public struct Entry: Codable, Hashable {
		public var key: String
		public var name: String
		public var guide: String
		public init(key: String, name: String, guide: String = "") { self.key = key; self.name = name; self.guide = guide }
	}

	public struct FavList: Codable, Hashable {
		public var id: String
		public var name: String
		public var entries: [Entry]
		public init(id: String, name: String, entries: [Entry]) { self.id = id; self.name = name; self.entries = entries }
	}

	public enum ListError: Error { case badName, nameExists, limit, full, gone }

	private static let hex32 = try! NSRegularExpression(pattern: "^[a-f0-9]{32}$")
	private static let hex64 = try! NSRegularExpression(pattern: "^[a-f0-9]{64}$")
	private static func isHex(_ s: String, _ re: NSRegularExpression) -> Bool {
		re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
	}

	/// A list name of 1 to 80 characters, no control characters (desktop clean_name).
	public static func cleanName(_ value: String) throws -> String {
		let t = value.trimmingCharacters(in: .whitespaces)
		guard !t.isEmpty, t.count <= 80, !t.unicodeScalars.contains(where: { $0.value < 32 }) else { throw ListError.badName }
		return t
	}

	/// Names that carry no web address or login details (desktop public_name).
	public static func safeName(_ value: String) -> String {
		let t = String(value.trimmingCharacters(in: .whitespaces).prefix(240))
		if t.contains("://") || t.lowercased().contains("www.") || t.unicodeScalars.contains(where: { $0.value < 32 }) { return "" }
		if t.range(of: "(password|token|cookie|authorization)\\s*:", options: [.regularExpression, .caseInsensitive]) != nil { return "" }
		return t
	}

	public static func normalize(_ lists: [FavList]) -> [FavList] {
		var ids = Set<String>()
		var names = Set<String>()
		return lists.filter { l in
			isHex(l.id, hex32) && ids.insert(l.id).inserted && names.insert(l.name.lowercased()).inserted
		}.prefix(maxLists).map { l in
			var seen = Set<String>()
			return FavList(id: l.id, name: l.name, entries: l.entries.filter { isHex($0.key, hex64) && seen.insert($0.key).inserted }.prefix(maxChannels).map { $0 })
		}
	}

	public static func parse(_ json: String) -> [FavList] {
		guard let rows = try? JSONDecoder().decode([FavList].self, from: Data(json.utf8)) else { return [] }
		return normalize(rows)
	}

	public static func toJson(_ lists: [FavList]) -> String {
		String(decoding: (try? JSONEncoder().encode(normalize(lists))) ?? Data("[]".utf8), as: UTF8.self)
	}

	/// Creates a list; throws on a bad or duplicate name or when the limit is reached.
	public static func create(_ lists: [FavList], name: String) throws -> [FavList] {
		let rows = normalize(lists)
		guard rows.count < maxLists else { throw ListError.limit }
		let n = try cleanName(name)
		guard !rows.contains(where: { $0.name.lowercased() == n.lowercased() }) else { throw ListError.nameExists }
		return rows + [FavList(id: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(), name: n, entries: [])]
	}

	public static func sha256(_ s: String) -> String { Sha256.hex(Data(s.utf8)) }

	/// The export guide reference: a hash of the channel's guide id, never the id itself.
	public static func guideKey(_ ch: Channel) -> String {
		let g = ch.tvgId.trimmingCharacters(in: .whitespaces).lowercased()
		return g.isEmpty ? "" : sha256(g)
	}

	/// The entry for a channel: its source-safe key, its safe name and its guide hash.
	public static func entryFor(_ ch: Channel) -> Entry {
		Entry(key: GuideAssign.key(ch), name: safeName(ch.name), guide: guideKey(ch))
	}

	/// Adds a channel to the list; returns the lists unchanged when it is already there.
	public static func add(_ lists: [FavList], id: String, ch: Channel) throws -> [FavList] {
		let e = entryFor(ch)
		guard lists.contains(where: { $0.id == id }) else { throw ListError.gone }
		return try lists.map { l in
			guard l.id == id else { return l }
			if l.entries.contains(where: { $0.key == e.key }) { return l }
			guard l.entries.count < maxChannels else { throw ListError.full }
			return FavList(id: l.id, name: l.name, entries: l.entries + [e])
		}
	}

	public static func removeEntry(_ lists: [FavList], id: String, key: String) -> [FavList] {
		lists.map { $0.id == id ? FavList(id: $0.id, name: $0.name, entries: $0.entries.filter { $0.key != key }) : $0 }
	}

	/// Moves one entry one step; at either end the list is unchanged.
	public static func move(_ lists: [FavList], id: String, key: String, delta: Int) -> [FavList] {
		guard delta == -1 || delta == 1 else { return lists }
		return lists.map { l in
			guard l.id == id, let i = l.entries.firstIndex(where: { $0.key == key }) else { return l }
			let j = i + delta
			guard l.entries.indices.contains(j) else { return l }
			var entries = l.entries
			entries.swapAt(i, j)
			return FavList(id: l.id, name: l.name, entries: entries)
		}
	}

	/// Replaces a missing entry in place, keeping its position (desktop relink).
	public static func relink(_ lists: [FavList], id: String, oldKey: String, ch: Channel) throws -> [FavList] {
		let e = entryFor(ch)
		return lists.map { l in
			guard l.id == id else { return l }
			return FavList(id: l.id, name: l.name, entries: l.entries.map { $0.key == oldKey ? e : $0 })
		}
	}

	/// Each entry paired with the live channel it resolves to, or nil when it is missing.
	public static func resolve(_ list: FavList, channels: [Channel]) -> [(Entry, Channel?)] {
		var byKey: [String: Channel] = [:]
		for ch in channels where ch.isLive { byKey[GuideAssign.key(ch)] = ch }
		return list.entries.map { ($0, byKey[$0.key]) }
	}

	/// The desktop export document: format, list name and entries of name/key/guide only.
	public static func exportJson(_ list: FavList, channels: [Channel]) -> String {
		var byKey: [String: Channel] = [:]
		for ch in channels where ch.isLive { byKey[GuideAssign.key(ch)] = ch }
		let entries: [[String: String]] = list.entries.map { e in
			["name": safeName(e.name), "key": e.key, "guide": byKey[e.key].map { guideKey($0) } ?? e.guide]
		}
		let o: [String: Any] = ["format": format, "name": safeName(list.name), "entries": entries]
		return String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8), as: UTF8.self)
	}

	public struct Imported { public let name: String; public let entries: [Entry] }

	/// Parses an export document; throws on anything that is not one.
	public static func parseExport(_ text: String) throws -> Imported {
		guard let o = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
		      o["format"] as? String == format,
		      let name = o["name"] as? String, safeName(name) == name, !name.isEmpty,
		      let raw = o["entries"] as? [[String: Any]], raw.count <= maxChannels
		else { throw ListError.badName }
		_ = try cleanName(name)
		var seen = Set<String>()
		var entries: [Entry] = []
		for item in raw {
			guard let key = item["key"] as? String, isHex(key, hex64), seen.insert(key).inserted,
			      let n = item["name"] as? String,
			      let g = item["guide"] as? String, g.isEmpty || isHex(g, hex64)
			else { throw ListError.badName }
			entries.append(Entry(key: key, name: n, guide: g))
		}
		return Imported(name: name, entries: entries)
	}

	/// Matches imported entries against this device's channels: by key first, then by guide
	/// hash, then by name (desktop match). A matched entry takes the local channel's key;
	/// an unmatched one keeps its imported key and stays in the list, unavailable.
	public static func matchImported(_ entries: [Entry], channels: [Channel]) -> [Entry] {
		let live = channels.filter { $0.isLive }
		var byKey: [String: Channel] = [:]
		for ch in live { byKey[GuideAssign.key(ch)] = ch }
		// An empty guide means "no guide reference": it is never a match key, or every
		// guide-less entry would collapse onto the one guide-less local channel.
		var byGuide: [String: [Channel]] = [:]
		for ch in live where !guideKey(ch).isEmpty { byGuide[guideKey(ch), default: []].append(ch) }
		var byName: [String: [Channel]] = [:]
		for ch in live { byName[safeName(ch.name).lowercased(), default: []].append(ch) }
		var seen = Set<String>()
		return entries.compactMap { e in
			let ch = byKey[e.key] ?? (e.guide.isEmpty ? nil : byGuide[e.guide]?.only) ?? byName[e.name.lowercased()]?.only
			let out = ch.map { Entry(key: GuideAssign.key($0), name: safeName($0.name), guide: guideKey($0)) } ?? e
			return seen.insert(out.key).inserted ? out : nil
		}
	}
}

private extension Array {
	var only: Element? { count == 1 ? first : nil }
}
