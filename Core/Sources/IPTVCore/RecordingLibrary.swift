import Foundation

/// Recording library tools (desktop: Recordings > Recording Library). Saved recordings can be
/// renamed (display title only — the file, its resume position and bookmarks are untouched),
/// searched, sorted, moved to a trash list and restored, or deleted permanently. The trash is a
/// marker on this device, not a file move: a trashed recording is hidden until restored or
/// deleted for good. Item identity is the file name, unique inside the recordings folder.
public enum RecordingLibrary {
	public struct Item: Hashable {
		public var id: String
		public var name: String
		public var added: Int64
		public var size: Int64
		public var trashed: Bool
		public init(id: String, name: String, added: Int64, size: Int64, trashed: Bool = false) {
			self.id = id; self.name = name; self.added = added; self.size = size; self.trashed = trashed
		}
	}

	public enum Sort { case date, title, size }

	/// The display title: the rename when one is saved, else the file name.
	public static func displayTitle(_ item: Item, titles: [String: String]) -> String {
		titles[item.id].flatMap { $0.isEmpty ? nil : $0 } ?? item.name
	}

	public enum TitleError: Error { case bad }

	/// A rename of 1 to 240 characters, no control characters (desktop rename_title).
	public static func cleanTitle(_ value: String) throws -> String {
		let t = value.trimmingCharacters(in: .whitespaces)
		guard !t.isEmpty, t.count <= 240, !t.unicodeScalars.contains(where: { $0.value < 32 }) else { throw TitleError.bad }
		return t
	}

	/// Title or file name holds the query, case-insensitively.
	public static func search(_ items: [Item], titles: [String: String], query: String) -> [Item] {
		let q = query.trimmingCharacters(in: .whitespaces).lowercased()
		guard !q.isEmpty else { return items }
		return items.filter { displayTitle($0, titles: titles).lowercased().contains(q) || $0.name.lowercased().contains(q) }
	}

	public static func sort(_ items: [Item], titles: [String: String], by sort: Sort, descending: Bool = true) -> [Item] {
		let sorted = items.sorted { a, b in
			switch sort {
			case .date: return a.added != b.added ? a.added < b.added : a.id < b.id
			case .title: return displayTitle(a, titles: titles).lowercased() != displayTitle(b, titles: titles).lowercased()
				? displayTitle(a, titles: titles).lowercased() < displayTitle(b, titles: titles).lowercased() : a.id < b.id
			case .size: return a.size != b.size ? a.size < b.size : a.id < b.id
			}
		}
		return descending ? sorted.reversed() : sorted
	}

	public static func visible(_ items: [Item], showTrashed: Bool) -> [Item] {
		items.filter { $0.trashed == showTrashed }
	}
}

/// The recording playback queue (desktop: Recording Playback Queue). An ordered list of saved
/// recordings played one after another from the beginning. A manual stop or play in the player
/// cancels automatic advancement; Stop after Current Recording lets the current file finish.
/// Entry JSON shape matches the Android app.
public enum PlaybackQueue {
	public struct Entry: Codable, Hashable {
		public var id: String
		public var name: String
		public init(id: String, name: String) { self.id = id; self.name = name }
	}

	public static let maxEntries = 500

	public static func parse(_ json: String) -> [Entry] {
		((try? JSONDecoder().decode([Entry].self, from: Data(json.utf8))) ?? []).prefix(maxEntries).map { $0 }
	}

	public static func toJson(_ entries: [Entry]) -> String {
		String(decoding: (try? JSONEncoder().encode(entries)) ?? Data("[]".utf8), as: UTF8.self)
	}

	/// Adds recordings not already queued (desktop queue add).
	public static func add(_ entries: [Entry], more: [Entry]) -> [Entry] {
		var known = Set(entries.map { $0.id })
		return (entries + more.filter { known.insert($0.id).inserted }).prefix(maxEntries).map { $0 }
	}

	/// Removes one entry (delta nil), or moves it one step.
	public static func edit(_ entries: [Entry], index: Int, delta: Int?) -> [Entry] {
		guard entries.indices.contains(index) else { return entries }
		guard let delta else { return entries.enumerated().filter { $0.offset != index }.map { $0.element } }
		guard delta == -1 || delta == 1 else { return entries }
		let j = index + delta
		guard entries.indices.contains(j) else { return entries }
		var out = entries
		out.swapAt(index, j)
		return out
	}

	/// The queue left after the current entry ends: the current entry is dropped.
	public static func afterEnd(_ entries: [Entry]) -> [Entry] { Array(entries.dropFirst()) }

	// MARK: Named saved queues (desktop saved_recording_queues)

	public static let maxSaved = 30

	/// A named saved queue. Stored, like the desktop, as a JSON object mapping each name to
	/// its entries in play order; the same shape as the Android app.
	public struct SavedQueue: Hashable {
		public var name: String
		public var entries: [Entry]
		public init(name: String, entries: [Entry]) { self.name = name; self.entries = entries }
	}

	public enum SavedError: Error { case bad, exists, full }

	/// A queue name of 1 to 80 characters, trimmed, no control characters (desktop saved_queues).
	public static func cleanSavedName(_ value: String) -> String? {
		let t = value.trimmingCharacters(in: .whitespaces)
		guard t.count >= 1, t.count <= 80, !t.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return nil }
		return t
	}

	/// Keeps valid saved queues only: bad names, case-duplicates and empty queues are dropped.
	public static func normalizeSaved(_ list: [SavedQueue]) -> [SavedQueue] {
		var names = Set<String>()
		let kept: [SavedQueue] = list.compactMap { q in
			guard let name = cleanSavedName(q.name), names.insert(name.lowercased()).inserted else { return nil }
			let rows = Array(q.entries.filter { !$0.id.isEmpty }.prefix(maxEntries))
			return rows.isEmpty ? nil : SavedQueue(name: name, entries: rows)
		}
		return Array(kept.prefix(maxSaved)).sorted { $0.name.lowercased() < $1.name.lowercased() }
	}

	public static func parseSaved(_ json: String) -> [SavedQueue] {
		guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return [] }
		var out: [SavedQueue] = []
		for (name, value) in o {
			let rows = (value as? [[String: Any]] ?? []).compactMap { e -> Entry? in
				guard let id = e["id"] as? String, !id.isEmpty else { return nil }
				return Entry(id: id, name: e["name"] as? String ?? "")
			}
			out.append(SavedQueue(name: name, entries: rows))
		}
		return normalizeSaved(out)
	}

	public static func toJsonSaved(_ list: [SavedQueue]) -> String {
		var o: [String: Any] = [:]
		for q in normalizeSaved(list) { o[q.name] = q.entries.map { ["id": $0.id, "name": $0.name] } }
		return String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data("{}".utf8), as: UTF8.self)
	}

	/// Saves `entries` under `name` (desktop save_named). Throws `.bad` (bad name, or no valid
	/// recording), `.exists` (name taken and `replace` is false) or `.full` (a new name would
	/// pass `maxSaved`; replacing an existing name is always allowed).
	public static func saveNamed(_ saved: [SavedQueue], name: String, entries: [Entry], replace: Bool = false) throws -> [SavedQueue] {
		let rows = Array(entries.filter { !$0.id.isEmpty }.prefix(maxEntries))
		guard let n = cleanSavedName(name), rows.count == entries.count, !rows.isEmpty else { throw SavedError.bad }
		let queues = normalizeSaved(saved)
		if let existing = queues.first(where: { $0.name.lowercased() == n.lowercased() }) {
			guard replace else { throw SavedError.exists }
			return normalizeSaved(queues.filter { $0 != existing } + [SavedQueue(name: n, entries: rows)])
		}
		guard queues.count < maxSaved else { throw SavedError.full }
		return normalizeSaved(queues + [SavedQueue(name: n, entries: rows)])
	}

	/// The entries saved under `name`, or nil when there is no such queue. Loading replaces the live queue.
	public static func loadNamed(_ saved: [SavedQueue], name: String) -> [Entry]? {
		normalizeSaved(saved).first { $0.name == name }?.entries
	}

	public static func deleteNamed(_ saved: [SavedQueue], name: String) -> [SavedQueue] {
		normalizeSaved(saved).filter { $0.name != name }
	}

	public static var playing = false
	public static var stopAfterCurrent = false
	/// Set just before the queue itself opens the next player, so that play does not read as a manual one.
	public static var expectingNext = false

	public static func stop() { playing = false; stopAfterCurrent = false }
}
