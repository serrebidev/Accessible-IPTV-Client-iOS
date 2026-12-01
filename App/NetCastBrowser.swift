#if os(iOS)
import Foundation
import IPTVCore

/// Bonjour discovery for the network renderers iOS can find without a
/// multicast entitlement: Kodi (`_xbmc-jsonrpc-h`) and Sonos (`_sonos`).
/// DLNA renderers and Roku are SSDP-only, so they are added by address in
/// the player instead (see NetworkCasting.manualDevice).
final class NetCastBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
	var onChange: (([NetworkCasting.Device]) -> Void)?
	private var browsers: [NetServiceBrowser] = []
	private var resolving: [NetService] = []
	private var devices: [NetworkCasting.Device] = [] {
		didSet { onChange?(devices) }
	}

	func start() {
		for (kind, type) in NetworkCasting.bonjourServices {
			let browser = NetServiceBrowser()
			browser.delegate = self
			browser.searchForServices(ofType: type, inDomain: "local.")
			browsers.append(browser)
			_ = kind
		}
	}

	func stop() {
		browsers.forEach { $0.stop() }
		browsers = []
		resolving.forEach { $0.stop() }
		resolving = []
	}

	private func kind(for service: NetService) -> NetworkCasting.Kind? {
		NetworkCasting.bonjourServices.first { $0.value == service.type }?.key
	}

	func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
		service.delegate = self
		resolving.append(service)
		service.resolve(withTimeout: 5)
	}

	func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
		devices.removeAll { $0.name == service.name }
	}

	func netServiceDidResolveAddress(_ sender: NetService) {
		defer { resolving.removeAll { $0 === sender } }
		guard let kind = kind(for: sender), let host = sender.hostName,
			let device = NetworkCasting.device(kind: kind, name: sender.name, host: host, port: sender.port) else { return }
		if !devices.contains(device) { devices.append(device) }
	}

	func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
		resolving.removeAll { $0 === sender }
	}
}
#endif
