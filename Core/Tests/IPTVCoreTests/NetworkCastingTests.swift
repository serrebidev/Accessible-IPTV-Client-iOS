import XCTest
@testable import IPTVCore

/// Network casting protocols (parity batch 4): request building, SSDP and
/// description parsing, Bonjour/manual device mapping and control logic
/// against a recording fake transport — the same fixtures as Android's
/// CastingTest.
final class NetworkCastingTests: XCTestCase {
	final class Fake: @unchecked Sendable {
		var getBody = ""
		var postBody = "{}"
		var requests: [NetworkCasting.Request] = []
		var transport: NetworkCasting.Transport {
			{ [self] req in
				requests.append(req)
				return req.method == "GET" ? getBody : postBody
			}
		}
	}

	func testMSearchMatchesDesktopShape() {
		let msg = NetworkCasting.mSearch("roku:ecp")
		XCTAssertTrue(msg.hasPrefix("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n"))
		XCTAssertTrue(msg.contains("ST: roku:ecp\r\n"))
	}

	func testSsdpGrouping() {
		let dlna = NetworkCasting.parseSsdpResponse("HTTP/1.1 200 OK\r\nLOCATION: http://192.168.1.5:9197/dmr.xml\r\nST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n")
		let sonos = NetworkCasting.parseSsdpResponse("HTTP/1.1 200 OK\r\nLOCATION: http://192.168.1.6:1400/xml/device_description.xml\r\nST: urn:schemas-upnp-org:device:ZonePlayer:1\r\n\r\n")
		let roku = NetworkCasting.parseSsdpResponse("HTTP/1.1 200 OK\r\nLocation: http://192.168.1.7:8060/\r\nST: roku:ecp\r\n\r\n")
		XCTAssertTrue(NetworkCasting.parseSsdpResponse("NOTIFY * HTTP/1.1\r\nLOCATION: http://x/\r\n").isEmpty)
		let grouped = NetworkCasting.locationsByKind([(.dlna, dlna), (.sonos, sonos), (.roku, roku), (.dlna, sonos)])
		XCTAssertEqual(grouped[.dlna], ["http://192.168.1.5:9197/dmr.xml"])
		XCTAssertEqual(grouped[.sonos], ["http://192.168.1.6:1400/xml/device_description.xml"])
		XCTAssertEqual(grouped[.roku], ["http://192.168.1.7:8060/"])
	}

	private let descriptionXml = """
		<?xml version="1.0"?>
		<root><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
		<friendlyName>Living Room TV</friendlyName><manufacturer>Acme</manufacturer>
		<serviceList><service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
		<controlURL>/upnp/control/AVTransport1</controlURL></service></serviceList></device></root>
		"""

	func testDescriptionParsing() {
		let d = NetworkCasting.parseDescription(location: "http://192.168.1.5:9197/dmr.xml", xml: descriptionXml)
		XCTAssertEqual(d?.name, "Living Room TV")
		XCTAssertEqual(d?.avTransportControlUrl, "http://192.168.1.5:9197/upnp/control/AVTransport1")
		XCTAssertEqual(d?.isSonos, false)
		XCTAssertNil(NetworkCasting.parseDescription(location: "http://x/d.xml", xml: "<root><device><friendlyName>No AV</friendlyName></device></root>"))
	}

	func testBonjourAndManualMapping() {
		XCTAssertEqual(NetworkCasting.device(kind: .kodi, name: "Kodi", host: "kodi.local.", port: 8080)?.target, "http://kodi.local:8080")
		XCTAssertEqual(NetworkCasting.device(kind: .sonos, name: "Kitchen", host: "192.168.1.6", port: 1400)?.target,
			"http://192.168.1.6:1400/MediaRenderer/AVTransport/Control")
		XCTAssertEqual(NetworkCasting.manualDevice(kind: .roku, address: "192.168.1.7")?.target, "http://192.168.1.7:8060")
		XCTAssertEqual(NetworkCasting.manualDevice(kind: .kodi, address: "192.168.1.8")?.target, "http://192.168.1.8:8080")
		XCTAssertNil(NetworkCasting.manualDevice(kind: .dlna, address: "192.168.1.5"))
		XCTAssertEqual(NetworkCasting.bonjourServices[.kodi], "_xbmc-jsonrpc-h._tcp")
	}

	func testDlnaPlaySendsSetUriThenPlay() throws {
		let fake = Fake()
		let tv = NetworkCasting.Device(kind: .dlna, name: "TV", target: "http://192.168.1.5:9197/upnp/control/AVTransport1")
		try NetworkCasting.play(fake.transport, device: tv, url: "http://provider.example/live.m3u8", title: "News & Weather")
		XCTAssertEqual(fake.requests.count, 2)
		XCTAssertEqual(fake.requests[0].headers["SOAPACTION"], "\"urn:schemas-upnp-org:service:AVTransport:1#SetAVTransportURI\"")
		XCTAssertTrue(fake.requests[0].body.contains("<CurrentURI>http://provider.example/live.m3u8</CurrentURI>"))
		XCTAssertTrue(fake.requests[0].body.contains("News &amp;amp; Weather")) // DIDL escaped, then the whole DIDL escaped again
		XCTAssertTrue(fake.requests[1].body.contains("<u:Play"))
		try NetworkCasting.pause(fake.transport, device: tv)
		NetworkCasting.stop(fake.transport, device: tv)
		XCTAssertTrue(fake.requests[2].body.contains("<u:Pause"))
		XCTAssertTrue(fake.requests[3].body.contains("<u:Stop"))
	}

	func testManualDlnaResolvesDescriptionFirst() throws {
		let fake = Fake()
		fake.getBody = descriptionXml
		let manual = NetworkCasting.manualDevice(kind: .dlna, address: "http://192.168.1.5:9197/dmr.xml")!
		try NetworkCasting.play(fake.transport, device: manual, url: "http://provider.example/a.mp4", title: "Film")
		XCTAssertEqual(fake.requests.first?.method, "GET")
		XCTAssertEqual(fake.requests[1].url, "http://192.168.1.5:9197/upnp/control/AVTransport1")
	}

	func testSonosDidlIsMusicTrack() {
		XCTAssertTrue(NetworkCasting.didl(url: "http://x/a.mp3", title: "Radio", mime: "audio/mpeg", sonos: true)
			.contains("object.item.audioItem.musicTrack"))
		XCTAssertTrue(NetworkCasting.didl(url: "http://x/v", title: "TV", mime: "video/mp2t", sonos: false)
			.contains("object.item.videoItem"))
	}

	func testRokuLaunchAndTsRefusal() throws {
		let fake = Fake()
		let roku = NetworkCasting.Device(kind: .roku, name: "Roku", target: "http://192.168.1.7:8060")
		XCTAssertEqual(NetworkCasting.rokuBase("http://192.168.1.7:8060/"), "http://192.168.1.7:8060")
		try NetworkCasting.play(fake.transport, device: roku, url: "http://provider.example/film.mp4", title: "Film")
		XCTAssertTrue(fake.requests[0].url.hasPrefix("http://192.168.1.7:8060/launch/2213?t=v&u="))
		XCTAssertTrue(fake.requests[0].url.contains("videoFormat=mp4"))
		XCTAssertThrowsError(try NetworkCasting.play(fake.transport, device: roku, url: "http://provider.example/live.ts", title: "Live")) {
			XCTAssertEqual($0 as? NetworkCasting.CastError, .rokuTS)
		}
		NetworkCasting.stop(fake.transport, device: roku)
		XCTAssertEqual(fake.requests.last?.url, "http://192.168.1.7:8060/keypress/Home")
		XCTAssertEqual(NetworkCasting.rokuName("<device-info><friendly-device-name>Bedroom</friendly-device-name></device-info>"), "Bedroom")
	}

	func testKodiRpcFlow() throws {
		let fake = Fake()
		fake.postBody = "{\"result\":[{\"playerid\":0}]}"
		let kodi = NetworkCasting.Device(kind: .kodi, name: "Kodi", target: "http://192.168.1.8:8080")
		try NetworkCasting.play(fake.transport, device: kodi, url: "http://provider.example/live.ts", title: "Live")
		XCTAssertTrue(fake.requests[0].body.contains("Player.Open"))
		// Foundation's JSONSerialization escapes "/" in string values; unescape before comparing.
		XCTAssertTrue(fake.requests[0].body.replacingOccurrences(of: "\\/", with: "/").contains("http://provider.example/live.ts"))
		NetworkCasting.stop(fake.transport, device: kodi)
		XCTAssertTrue(fake.requests.contains { $0.body.contains("Player.GetActivePlayers") })
		XCTAssertTrue(fake.requests.contains { $0.body.contains("Player.Stop") })
		XCTAssertEqual(try NetworkCasting.kodiPlayerIds("{\"result\":[{\"playerid\":0}]}"), [0])
		XCTAssertThrowsError(try NetworkCasting.kodiPlayerIds("{\"error\":{\"message\":\"refused\"}}"))
	}

	func testMimeGuessing() {
		XCTAssertEqual(NetworkCasting.mimeFor("http://x/a.m3u8?token=1"), "application/vnd.apple.mpegurl")
		XCTAssertEqual(NetworkCasting.mimeFor("http://x/a.mp4"), "video/mp4")
		XCTAssertEqual(NetworkCasting.mimeFor("http://x/live/123.ts"), "video/mp2t")
	}
}
