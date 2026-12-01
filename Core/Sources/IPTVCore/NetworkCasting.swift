import Foundation

/// Network casting beyond Chromecast/AirPlay, ported from the desktop client's
/// caster_extras.py / caster_devices.py: DLNA/UPnP and Sonos speak AVTransport
/// SOAP, Roku speaks ECP HTTP, Kodi speaks JSON-RPC HTTP. The renderer fetches
/// the provider's own stream URL itself, so casting opens no second provider
/// connection on this device.
///
/// Platform note: SSDP discovery needs multicast networking, which iOS only
/// allows with an Apple-granted multicast entitlement this app does not have.
/// Discovery here is therefore Bonjour (Kodi `_xbmc-jsonrpc-h`, Sonos
/// `_sonos`), which needs no entitlement; DLNA renderers and Roku — SSDP-only
/// on the desktop — are reached by entering their address by hand. The SSDP
/// builders/parsers are kept (and tested) so the protocol code is shared.
public enum NetworkCasting {
	public enum Kind: String, CaseIterable, Sendable {
		case dlna, sonos, roku, kodi
	}

	/// One renderer. `target` is the AVTransport control URL (DLNA/Sonos) or
	/// the base URL (Roku/Kodi).
	public struct Device: Equatable, Sendable {
		public var kind: Kind
		public var name: String
		public var target: String
		public init(kind: Kind, name: String, target: String) {
			self.kind = kind; self.name = name; self.target = target
		}
	}

	public enum CastError: Error, Equatable {
		case rokuTS
		case refused(String)
	}

	/// HTTP seam so control logic is unit-testable without a network.
	public struct Request: Equatable, Sendable {
		public var url: String
		public var method: String
		public var body: String
		public var headers: [String: String]
		public init(url: String, method: String, body: String = "", headers: [String: String] = [:]) {
			self.url = url; self.method = method; self.body = body; self.headers = headers
		}
	}
	public typealias Transport = (Request) throws -> String

	// MARK: SSDP (protocol parity; discovery itself is Bonjour on iOS, above)

	public static func mSearch(_ searchTarget: String) -> String {
		"M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 3\r\nST: \(searchTarget)\r\n\r\n"
	}

	public static let searchTargets: [Kind: String] = [
		.dlna: "urn:schemas-upnp-org:device:MediaRenderer:1",
		.sonos: "urn:schemas-upnp-org:device:ZonePlayer:1",
		.roku: "roku:ecp",
	]

	public static func parseSsdpResponse(_ text: String) -> [String: String] {
		guard text.hasPrefix("HTTP/1.1 200") else { return [:] }
		var out: [String: String] = [:]
		for line in text.components(separatedBy: "\r\n").dropFirst() {
			guard let i = line.firstIndex(of: ":") else { continue }
			out[line[..<i].trimmingCharacters(in: .whitespaces).uppercased()] =
				line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
		}
		return out
	}

	public static func locationsByKind(_ replies: [(Kind, [String: String])]) -> [Kind: [String]] {
		var out: [Kind: [String]] = [:]
		for (kind, headers) in replies {
			guard let loc = headers["LOCATION"], !loc.isEmpty else { continue }
			let st = headers["ST"] ?? ""
			let real: Kind
			if st.contains("ZonePlayer") { real = .sonos }
			else if st == "roku:ecp" { real = .roku }
			else if kind == .roku { continue }
			else { real = kind }
			if real != .sonos, out[.sonos]?.contains(loc) == true { continue }
			if real == .sonos { out[.dlna]?.removeAll { $0 == loc } }
			if out[real]?.contains(loc) != true { out[real, default: []].append(loc) }
		}
		return out
	}

	// MARK: UPnP device description

	public struct Description: Equatable, Sendable {
		public var name: String
		public var manufacturer: String
		public var avTransportControlUrl: String
		public var isSonos: Bool
	}

	static func tag(_ xml: String, _ name: String) -> String {
		guard let r = xml.range(of: "<\(name)", options: []),
			let open = xml[r.upperBound...].firstIndex(of: ">"),
			let close = xml.range(of: "</\(name)>", range: open..<xml.endIndex) else { return "" }
		return String(xml[xml.index(after: open)..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
	}

	public static func parseDescription(location: String, xml: String) -> Description? {
		var control = ""
		for match in xml.components(separatedBy: "<service>") {
			guard let end = match.range(of: "</service>") else { continue }
			let service = String(match[..<end.lowerBound])
			if tag(service, "serviceType").contains("AVTransport") { control = tag(service, "controlURL"); break }
		}
		guard !control.isEmpty else { return nil }
		let resolved = URL(string: control, relativeTo: URL(string: location))?.absoluteString ?? control
		let deviceType = tag(xml, "deviceType")
		let maker = tag(xml, "manufacturer")
		let sonos = deviceType.contains("ZonePlayer") || maker.localizedCaseInsensitiveContains("Sonos")
		return Description(name: tag(xml, "friendlyName").isEmpty ? "Renderer" : tag(xml, "friendlyName"),
			manufacturer: maker, avTransportControlUrl: resolved, isSonos: sonos)
	}

	public static func sonosControlUrl(ip: String) -> String { "http://\(ip):1400/MediaRenderer/AVTransport/Control" }

	// MARK: Bonjour discovery mapping

	/// The Bonjour service types iOS can browse without an entitlement.
	public static let bonjourServices: [Kind: String] = [
		.kodi: "_xbmc-jsonrpc-h._tcp",
		.sonos: "_sonos._tcp",
	]

	/// A resolved Bonjour service becomes a device: Kodi's web server lives at
	/// the advertised host/port; a Sonos speaker's AVTransport endpoint is the
	/// well-known port 1400 path on its address.
	public static func device(kind: Kind, name: String, host: String, port: Int) -> Device? {
		let cleanHost = host.hasSuffix(".") ? String(host.dropLast()) : host
		guard !cleanHost.isEmpty else { return nil }
		switch kind {
		case .kodi: return Device(kind: .kodi, name: name, target: "http://\(cleanHost):\(port)")
		case .sonos: return Device(kind: .sonos, name: name, target: sonosControlUrl(ip: cleanHost))
		default: return nil
		}
	}

	/// A hand-entered address becomes a device: DLNA takes the renderer's
	/// device description URL, Roku/Kodi a host (Kodi's port defaults to 8080,
	/// Roku's ECP to 8060), Sonos a speaker IP.
	public static func manualDevice(kind: Kind, address: String) -> Device? {
		let a = address.trimmingCharacters(in: .whitespaces)
		guard !a.isEmpty else { return nil }
		switch kind {
		case .dlna:
			guard a.hasPrefix("http") else { return nil }
			return Device(kind: .dlna, name: a, target: a) // name/control resolved by fetchDescription at play time
		case .sonos:
			guard !a.contains("/") else { return nil }
			return Device(kind: .sonos, name: a, target: sonosControlUrl(ip: a))
		case .roku:
			let base = a.hasPrefix("http") ? a : "http://\(a):8060"
			return Device(kind: .roku, name: a, target: base)
		case .kodi:
			let base = a.hasPrefix("http") ? a : "http://\(a):8080"
			return Device(kind: .kodi, name: a, target: base)
		}
	}

	// MARK: AVTransport

	public static func xmlEscape(_ s: String) -> String {
		s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
	}

	public static func didl(url: String, title: String, mime: String, sonos: Bool) -> String {
		let cls = (sonos || mime.hasPrefix("audio/")) ? "object.item.audioItem.musicTrack" : "object.item.videoItem"
		let proto = mime.isEmpty ? "*" : mime
		return "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" " +
			"xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">" +
			"<item id=\"\" parentID=\"0\" restricted=\"1\"><dc:title>\(xmlEscape(title))</dc:title>" +
			"<upnp:class>\(cls)</upnp:class>" +
			"<res protocolInfo=\"http-get:*:\(proto):DLNA.ORG_OP=01;DLNA.ORG_CI=0\">\(xmlEscape(url))</res></item></DIDL-Lite>"
	}

	public static func soapEnvelope(_ inner: String) -> String {
		"<?xml version=\"1.0\" encoding=\"utf-8\"?>" +
		"<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">" +
		"<s:Body>\(inner)</s:Body></s:Envelope>"
	}

	public static func setUriBody(url: String, title: String, mime: String, sonos: Bool) -> String {
		soapEnvelope("<u:SetAVTransportURI xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\">" +
			"<InstanceID>0</InstanceID><CurrentURI>\(xmlEscape(url))</CurrentURI>" +
			"<CurrentURIMetaData>\(xmlEscape(didl(url: url, title: title, mime: mime, sonos: sonos)))</CurrentURIMetaData></u:SetAVTransportURI>")
	}

	public static func transportBody(_ action: String) -> String {
		action == "Play"
			? soapEnvelope("<u:Play xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"><InstanceID>0</InstanceID><Speed>1</Speed></u:Play>")
			: soapEnvelope("<u:\(action) xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"><InstanceID>0</InstanceID></u:\(action)>")
	}

	// MARK: Roku ECP

	public static let rokuMediaPlayer = "2213"
	static let rokuVideo = ["video/mp4": "mp4", "application/vnd.apple.mpegurl": "hls"]
	static let rokuAudio = ["audio/mpeg": "mp3", "audio/aac": "aac", "audio/flac": "flac", "audio/wav": "wav"]
	public static func rokuSupports(_ mime: String) -> Bool { rokuVideo[mime] != nil || rokuAudio[mime] != nil }

	public static func rokuLaunchUrl(base: String, url: String, title: String, mime: String) -> String {
		let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
		let root = base.hasSuffix("/") ? String(base.dropLast()) : base
		if mime.hasPrefix("audio/") {
			return "\(root)/launch/\(rokuMediaPlayer)?t=a&u=\(enc(url))&audioName=\(enc(title))&audioFormat=\(rokuAudio[mime] ?? "mp3")"
		}
		return "\(root)/launch/\(rokuMediaPlayer)?t=v&u=\(enc(url))&videoName=\(enc(title))&videoFormat=\(rokuVideo[mime] ?? "hls")"
	}

	public static func rokuName(_ deviceInfoXml: String) -> String {
		for t in ["friendly-device-name", "user-device-name", "default-device-name", "model-name"] {
			let v = tag(deviceInfoXml, t)
			if !v.isEmpty { return v }
		}
		return "Roku"
	}

	public static func rokuBase(_ location: String) -> String {
		guard let u = URL(string: location), let scheme = u.scheme, let host = u.host else { return location }
		return u.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
	}

	// MARK: Kodi JSON-RPC

	public static func kodiPayload(method: String, params: [String: Any] = [:]) -> String {
		let object: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": method, "params": params]
		let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
		return String(decoding: data, as: UTF8.self)
	}

	public static func kodiOpenPayload(url: String) -> String {
		kodiPayload(method: "Player.Open", params: ["item": ["file": url]])
	}

	public static func kodiPlayerIds(_ reply: String) throws -> [Int] {
		guard let data = reply.data(using: .utf8),
			let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
		if let error = root["error"] as? [String: Any] {
			throw CastError.refused("Kodi refused: \(error["message"] as? String ?? "")")
		}
		let result = root["result"] as? [[String: Any]] ?? []
		return result.map { ($0["playerid"] as? Int) ?? 1 }
	}

	// MARK: control

	public static func mimeFor(_ url: String) -> String {
		let clean = url.components(separatedBy: "?")[0].components(separatedBy: "|")[0].lowercased()
		if clean.hasSuffix(".m3u8") { return "application/vnd.apple.mpegurl" }
		if clean.hasSuffix(".mp4") { return "video/mp4" }
		if clean.hasSuffix(".mp3") { return "audio/mpeg" }
		if clean.hasSuffix(".aac") { return "audio/aac" }
		return "video/mp2t"
	}

	static func soap(_ transport: Transport, controlUrl: String, action: String, body: String) throws {
		_ = try transport(Request(url: controlUrl, method: "POST", body: body,
			headers: ["Content-Type": "text/xml; charset=\"utf-8\"",
				"SOAPACTION": "\"urn:schemas-upnp-org:service:AVTransport:1#\(action)\""]))
	}

	static func rpc(_ transport: Transport, _ device: Device, method: String, params: [String: Any] = [:]) throws -> String {
		try transport(Request(url: "\(device.target.hasSuffix("/") ? String(device.target.dropLast()) : device.target)/jsonrpc",
			method: "POST", body: kodiPayload(method: method, params: params), headers: ["Content-Type": "application/json"]))
	}

	public static func play(_ transport: Transport, device: Device, url: String, title: String) throws {
		let mime = mimeFor(url)
		switch device.kind {
		case .dlna, .sonos:
			var target = device.target
			var name = device.name
			if device.kind == .dlna, target == name, target.hasPrefix("http"), !target.contains("Control") {
				// Hand-entered description URL: resolve name + control URL first.
				let xml = try transport(Request(url: target, method: "GET"))
				guard let desc = parseDescription(location: target, xml: xml) else { throw CastError.refused("no AVTransport") }
				target = desc.avTransportControlUrl; name = desc.name
			}
			_ = name
			try soap(transport, controlUrl: target, action: "SetAVTransportURI", body: setUriBody(url: url, title: title, mime: mime, sonos: device.kind == .sonos))
			try soap(transport, controlUrl: target, action: "Play", body: transportBody("Play"))
		case .roku:
			guard rokuSupports(mime) else { throw CastError.rokuTS }
			_ = try transport(Request(url: rokuLaunchUrl(base: device.target, url: url, title: title, mime: mime), method: "POST"))
		case .kodi:
			let reply = try transport(Request(url: "\(device.target.hasSuffix("/") ? String(device.target.dropLast()) : device.target)/jsonrpc",
				method: "POST", body: kodiOpenPayload(url: url), headers: ["Content-Type": "application/json"]))
			if let data = reply.data(using: .utf8), let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
				let error = root["error"] as? [String: Any] {
				throw CastError.refused("Kodi refused: \(error["message"] as? String ?? "")")
			}
		}
	}

	public static func pause(_ transport: Transport, device: Device) throws {
		switch device.kind {
		case .dlna, .sonos: try soap(transport, controlUrl: device.target, action: "Pause", body: transportBody("Pause"))
		case .roku: _ = try transport(Request(url: "\(device.target)/keypress/Play", method: "POST"))
		case .kodi: for id in try kodiPlayerIds(rpc(transport, device, method: "Player.GetActivePlayers")) {
			_ = try rpc(transport, device, method: "Player.PlayPause", params: ["playerid": id]) }
		}
	}

	public static func resume(_ transport: Transport, device: Device) throws {
		switch device.kind {
		case .dlna, .sonos: try soap(transport, controlUrl: device.target, action: "Play", body: transportBody("Play"))
		case .roku: _ = try transport(Request(url: "\(device.target)/keypress/Play", method: "POST"))
		case .kodi: for id in try kodiPlayerIds(rpc(transport, device, method: "Player.GetActivePlayers")) {
			_ = try rpc(transport, device, method: "Player.PlayPause", params: ["playerid": id]) }
		}
	}

	public static func stop(_ transport: Transport, device: Device) {
		switch device.kind {
		case .dlna, .sonos: try? soap(transport, controlUrl: device.target, action: "Stop", body: transportBody("Stop"))
		case .roku: _ = try? transport(Request(url: "\(device.target)/keypress/Home", method: "POST")) // ECP has no stop; Home leaves the player.
		case .kodi:
			if let ids = try? kodiPlayerIds(rpc(transport, device, method: "Player.GetActivePlayers")) {
				for id in ids { _ = try? rpc(transport, device, method: "Player.Stop", params: ["playerid": id]) }
			}
		}
	}

	/// The live URLSession transport used by the app.
	public static func urlTransport(_ request: Request) throws -> String {
		var req = URLRequest(url: URL(string: request.url)!)
		req.httpMethod = request.method
		if request.method == "POST" { req.httpBody = request.body.data(using: .utf8) }
		for (k, v) in request.headers { req.setValue(v, forHTTPHeaderField: k) }
		req.timeoutInterval = 8
		let semaphore = DispatchSemaphore(value: 0)
		var result: Result<String, Error> = .success("")
		URLSession.shared.dataTask(with: req) { data, response, error in
			if let error { result = .failure(error) }
			else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
				result = .failure(CastError.refused("HTTP \(http.statusCode)"))
			} else { result = .success(data.map { String(decoding: $0, as: UTF8.self) } ?? "") }
			semaphore.signal()
		}.resume()
		semaphore.wait()
		return try result.get()
	}
}
