import XCTest
@testable import IPTVCore

final class HlsTests: XCTestCase {
	private func follow(_ files: @escaping (String) throws -> String) async throws -> String {
		var out = ""
		try await Hls.follow("http://h/live/index.m3u8", fetch: { Data(try files($0).utf8) }, write: { out += String(decoding: $0, as: UTF8.self) }, sleep: { _ in })
		return out
	}

	func testSegmentsAreJoinedNotThePlaylistText() async throws {
		let files = ["http://h/live/index.m3u8": "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nlow/a.m3u8\n",
			"http://h/live/low/a.m3u8": "#EXTM3U\n#EXT-X-MAP:URI=\"i.mp4\"\n#EXTINF:4,\n1.ts\n#EXTINF:4,\nhttp://o/2.ts\n#EXT-X-ENDLIST\n",
			"http://h/live/low/i.mp4": "I", "http://h/live/low/1.ts": "A", "http://o/2.ts": "B"]
		let out = try await follow { files[$0]! }
		XCTAssertEqual(out, "IAB")
	}

	func testADroppedRequestIsAskedAgainAndARestartedNumberingIsFollowed() async throws {
		let lists = ["#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:900\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n",
			"#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:900\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n",
			"#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:0\n#EXTINF:4,\nc.ts\n#EXT-X-ENDLIST\n"]
		var asked = 0, dropped = false
		let out = try await follow { url in
			if url.hasSuffix("m3u8") { defer { asked += 1 }; return lists[min(asked, 2)] }
			if url.hasSuffix("b.ts") && !dropped { dropped = true; throw NetError.status(502) }
			return String(url.suffix(4))
		}
		XCTAssertEqual(out, "a.tsb.tsc.ts")
	}

	func testMediaThatNeverComesEndsTheRecording() async {
		do {
			_ = try await follow { if $0.hasSuffix("m3u8") { return "#EXTM3U\n#EXTINF:4,\ngone.ts\n#EXT-X-ENDLIST\n" }; throw NetError.status(404) }
			XCTFail("ended without its media")
		} catch {}
	}

	func testOnlyPlaylistAddressesAreFollowed() {
		XCTAssertTrue(Hls.isPlaylist("http://h/1.M3U8?token=x"))
		XCTAssertFalse(Hls.isPlaylist("http://h/1.ts?next=a.m3u8"))
	}
}
