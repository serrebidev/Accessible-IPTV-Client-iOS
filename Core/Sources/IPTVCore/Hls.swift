import Foundation

/// HLS (m3u8) recordings: the playlist is read, then its segments are fetched in order, one
/// request at a time, and a live playlist is followed until the reader stops. Port of the
/// Android Hls. No EXT-X-BYTERANGE support; IPTV providers serve whole segments.
public enum Hls {
	/// Failed requests in a row before a recording gives up; the live copy loop allows as many.
	static let maxMisses = 10

	public static func isPlaylist(_ url: String) -> Bool { url.before("?").hasSuffixCI(".m3u8") }

	/// Hands every segment to [write] in order, each once. [fetch] also gives the address it ended
	/// at after redirects: a playlist's relative addresses belong to that one, not to the one asked for.
	public static func follow(
		_ url: String,
		fetch: (String) async throws -> (Data, String),
		write: (Data) -> Void,
		sleep: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0 * 1_000_000) }
	) async throws {
		var media = url, variant = false, initialised = false
		var next: Int64 = 0
		var misses = 0
		// A dropped request is asked again: one network blip must not end an evening's recording.
		func get(_ uri: String) async throws -> (Data, String)? {
			do { return try await fetch(uri) } catch {
				try Task.checkCancellation()
				misses += 1
				if misses >= maxMisses { throw error }
				try await sleep(2_000)
				return nil
			}
		}
		while true {
			try Task.checkCancellation()
			guard let (data, base) = try await get(media) else { continue }
			let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
			if !variant, let info = lines.firstIndex(where: { $0.hasPrefixCI("#EXT-X-STREAM-INF") }) {
				// A master playlist names its renditions; the first one carries the segments.
				guard let first = lines[info...].first(where: { !$0.isEmpty && !$0.hasPrefix("#") }) else { return }
				media = resolve(base, first)
				variant = true
				continue
			}
			if !initialised {
				// A fragmented MP4 stream needs its initialisation segment before its media.
				if let map = lines.first(where: { $0.hasPrefixCI("#EXT-X-MAP") }), let uri = M3U.attributes(map)["uri"] {
					guard let (bytes, _) = try await get(resolve(base, uri)) else { continue }
					write(bytes)
				}
				initialised = true
			}
			func tag(_ name: String) -> String? { lines.first { $0.hasPrefixCI(name) }.map { String($0.dropFirst(name.count)).trimmingCharacters(in: .whitespaces) } }
			let segments = lines.filter { !$0.isEmpty && !$0.hasPrefix("#") }
			let sequence = tag("#EXT-X-MEDIA-SEQUENCE:").flatMap { Int64($0) } ?? 0
			let count = Int64(segments.count)
			// The server restarted its numbering: everything it lists now is new.
			if next - (sequence + count) > count { next = sequence }
			var added = false
			for (i, segment) in segments.enumerated() where sequence + Int64(i) >= next {
				guard let (bytes, _) = try await get(resolve(base, segment)) else { break }
				write(bytes)
				next = sequence + Int64(i) + 1
				misses = 0 // only a segment is progress: a playlist can answer while its media is gone
				added = true
			}
			if tag("#EXT-X-ENDLIST") != nil && next >= sequence + count { return }
			// A live playlist: wait for it to have something new before asking again.
			if !added {
				let target = tag("#EXT-X-TARGETDURATION:").flatMap { Double($0) } ?? 4
				try await sleep(UInt64(min(max(target * 500, 1_000), 30_000)))
			}
		}
	}

	private static func resolve(_ base: String, _ uri: String) -> String {
		guard let b = try? Net.url(base), let u = URL(string: uri, relativeTo: b) else { return uri }
		return u.absoluteString
	}
}
