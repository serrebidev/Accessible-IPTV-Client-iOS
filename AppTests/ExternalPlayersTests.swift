import XCTest
@testable import AccessibleIPTV

/// External-player discovery (Python PR #124's iOS form): every player offered
/// must be probeable, so the scheme its link starts with has to be declared in
/// LSApplicationQueriesSchemes, or canOpenURL always answers no and an installed
/// player is never offered.
final class ExternalPlayersTests: XCTestCase {
	func testVidHubAndSenPlayerAreOfferedWithDocumentedSchemes() {
		let byName = Dictionary(uniqueKeysWithValues: ExternalPlayers.apps.map { ($0.name, $0) })
		for name in ["VLC", "Infuse", "nPlayer", "Outplayer", "VidHub", "SenPlayer"] {
			XCTAssertNotNil(byName[name], "missing external player \(name)")
		}
		let stream = "https://example.test/live/1.ts"
		XCTAssertEqual(byName["VidHub"]?.link(stream),
			"open-vidhub://x-callback-url/play?url=https%3A%2F%2Fexample%2Etest%2Flive%2F1%2Ets")
		XCTAssertEqual(byName["SenPlayer"]?.link(stream),
			"senplayer://x-callback-url/play?url=https%3A%2F%2Fexample%2Etest%2Flive%2F1%2Ets")
	}

	func testEveryOfferedPlayersSchemeIsDeclaredForProbing() {
		let declared = Set(Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String] ?? [])
		XCTAssertFalse(declared.isEmpty)
		for app in ExternalPlayers.apps {
			guard let link = app.link("https://example.test/live/1.ts"), let url = URL(string: link),
			      let scheme = url.scheme else {
				XCTFail("no link for \(app.name)")
				continue
			}
			XCTAssertTrue(declared.contains(scheme), "\(app.name) probes \(scheme), not in LSApplicationQueriesSchemes")
		}
	}
}
