import XCTest
@testable import IPTVCore

final class XtreamPanelTests: XCTestCase {
	private func source(_ url: String) -> Source {
		Source(id: "x", type: Source.typeXtream, name: "Test", url: url, username: "user", password: "pass")
	}

	// Dispatcharr apps/output/views.py _build_xc_server_info, as served on 2026-10-27.
	private let dispatcharr = Data(#"{"user_info":{"auth":1},"server_info":{"url":"tv.example","server_protocol":"https","port":"443","timezone":"UTC","timestamp_now":1793062775,"time_now":"2026-10-27 00:59:35","process":true}}"#.utf8)
	private let xui = Data(#"{"user_info":{"auth":1},"server_info":{"url":"panel.example","port":"80","https_port":"443","server_protocol":"http","rtmp_port":"8880","timezone":"Europe/London","timestamp_now":1793062775,"time_now":"2026-10-27 00:59:35","process":true}}"#.utf8)

	func testDispatcharrLoginMarksItsLiveChannels() {
		let src = source("http://tv.example")
		let p = Xtream.panel(src, body: dispatcharr, finalURL: nil)
		XCTAssertTrue(p.dispatcharr)
		XCTAssertTrue(Xtream.live(src, ["stream_id": "7", "name": "KCPQ"], [:], p).isDispatcharr)
		XCTAssertFalse(Xtream.panel(src, body: xui, finalURL: nil).dispatcharr)
		XCTAssertFalse(Xtream.live(src, ["stream_id": "7"], [:], nil).isDispatcharr)
	}

	func testPanelWithoutTsPlaysHls() {
		// teleelevidenie: the .ts address answers with an HLS playlist.
		let src = source("http://tv.example")
		let p = Xtream.panel(src, body: Data(#"{"user_info":{"allowed_output_formats":["hls","m3u8"]},"server_info":{"https_port":443}}"#.utf8), finalURL: nil)
		let ch = Xtream.live(src, ["stream_id": "7", "tv_archive": "1", "tv_archive_duration": "3"], [:], p)
		XCTAssertEqual(ch.url, "http://tv.example/live/user/pass/7.m3u8")
		XCTAssertEqual(Catchup.url(ch, 0, 1_800_000, zone: TimeZone(identifier: "UTC")!), "http://tv.example/timeshift/user/pass/30/1970-01-01:00-00/7.m3u8")
		let both = Xtream.panel(src, body: Data(#"{"user_info":{"allowed_output_formats":["m3u8","ts"]}}"#.utf8), finalURL: nil)
		XCTAssertFalse(both.hlsOnly)
	}

	func testShiftCatchupNeedsNoTemplate() {
		let ch = Channel(sourceId: "s", itemId: "1", name: "A", group: "G", url: "http://h/play/mpegts-c1", attrs: ["catchup": "shift", "catchup-days": "3"])
		XCTAssertEqual(Catchup.url(ch, 60_000, 120_000, now: 5_000), "http://h/play/mpegts-c1?utc=60&lutc=5")
	}

	func testSameHostHttpsRedirectBecomesTheStreamBase() {
		let src = source("http://tv.example")
		let final = URL(string: "https://tv.example/player_api.php?username=user&password=pass")
		let p = Xtream.panel(src, body: xui, finalURL: final)
		XCTAssertEqual(p.base, "https://tv.example")
		XCTAssertEqual(Xtream.live(src, ["stream_id": "7"], [:], p).url, "https://tv.example/live/user/pass/7.ts")
		// Another host, or no upgrade to https, keeps the login's own server.
		XCTAssertEqual(Xtream.panel(src, body: xui, finalURL: URL(string: "https://cdn.example/player_api.php")).base, "http://tv.example")
		XCTAssertEqual(Xtream.panel(src, body: xui, finalURL: URL(string: "http://tv.example/player_api.php")).base, "http://tv.example")
	}
}
