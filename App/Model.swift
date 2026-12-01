import Foundation
import SwiftUI
import IPTVCore
#if canImport(UIKit)
import UIKit
#endif

/// Localized string from Localizable.strings (converted from the Android app's 14 languages).
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }
func L(_ key: String, _ args: CVarArg...) -> String { String(format: NSLocalizedString(key, comment: ""), arguments: args) }
/// Plural string from Localizable.stringsdict.
func P(_ key: String, _ n: Int) -> String { String.localizedStringWithFormat(NSLocalizedString(key, comment: ""), n) }

/// Speaks [text] with VoiceOver (polite: queued behind what is being read).
func announce(_ text: String) {
	guard !text.isEmpty else { return }
	AccessibilityNotification.Announcement(text).post()
}

/// TEMPORARY, 0.1.8: what a slow list change costs, said out loud in the status line so it can be
/// measured on a device (the category switch was reported as 5 seconds and does not reproduce on
/// the machine it is built on). Counts the rows the list builds and the redraws the screen does
/// between the tap and the list settling. Silent unless the change took over a second, and goes
/// away once the cost is known.
@MainActor
enum SwitchTiming {
	private static var began: Int64 = 0
	private static var lastRow: Int64 = 0
	private static var beforeMs: Int64 = 0
	private static var label = ""
	private static var rows = 0
	private static var bodies = 0

	static func begin(_ what: String) {
		began = nowMs(); lastRow = began; beforeMs = 0; label = what
		rows = 0; bodies = 0
	}

	/// A row the list built, and a redraw of the main screen.
	static func row() {
		rows += 1
		lastRow = nowMs()
	}
	static func body() { bodies += 1 }
	/// What the work before the list was shown cost: the filter, the load.
	static func before(_ ms: Int64) { beforeMs = ms }

	/// Says what it cost, but only when the list itself was slow.
	static func report() {
		guard began > 0 else { return }
		let showed = lastRow - began - beforeMs
		let total = nowMs() - began
		began = 0
		guard showed > 1_000 else { return }
		AppModel.shared.setStatus("SLOW \(label): filter \(beforeMs) ms, \(rows) rows in \(showed) ms, \(bodies) redraws, \(total) ms total")
	}
}

/// What the player screen is asked to play.
struct PlayRequest: Identifiable, Equatable {
	let id = UUID()
	let url: String
	let title: String
	let channelKey: String
	/// Catch-up, a recording or a file: not the live edge, no reconnects.
	let catchup: Bool
	let channel: Channel?
	let archiveStart: Int64?
	let archiveStop: Int64?
}

/// A title and a block of text in a sheet: details, account info, release notes.
struct InfoText: Identifiable {
	let id = UUID()
	let title: String
	let text: String
}

/// Screens pushed on the main navigation stack.
enum Route: Hashable {
	case sources, onNow, guideSearch, guideChannels, guideByTime, recordings, settings, help
	case savedSearches, favouriteLists, playbackQueue
	case searchResults(String)
	case favList(String)
	case guideAt(Int64, Bool)
	case category(String)
	case channelGuide(String)
	case assignGuide(String)
	case episodes(String)
}

/// A programme to land on inside its channel guide (from Siri / Spotlight).
struct ProgrammeFocus: Equatable {
	let channelKey: String
	let startMs: Int64
}

/// Process-wide state: the Library (lists and guide), the status line, the player request.
@MainActor
final class AppModel: ObservableObject {
	static let shared = AppModel()

	let prefs: Prefs
	let library: Library
	let recorder: RecorderCenter

	/// The main screen's status line. Changes are spoken.
	@Published var status = ""
	/// A channel key a new saved search should be scoped to (set from a channel's actions).
	var pendingSearchChannelKey: String?
	/// Bumped when favourites, the guide or the lists change, so rows re-read them.
	@Published var revision = 0
	@Published private(set) var player: PlayerController?
	@Published var playerPresented = false
	@Published var info: InfoText?
	@Published var path: [Route] = []
	@Published var guidePath: [Route] = []
	@Published var selectedTab = 0
	/// A programme Siri or Spotlight asked to land on in its channel guide.
	@Published var programmeFocus: ProgrammeFocus?
	/// A guide search term handed over by the system search schema (iOS 27).
	@Published var pendingGuideSearch: String?
	/// Installed players to pick from for "Play in another app".
	@Published var externalChoice: [(String, URL)]?
	/// Set when playlists change so the main screen reloads on return.
	var sourcesChanged = false {
		didSet {
			#if os(iOS)
			if sourcesChanged {
				let snapshot = library.liveSnapshot
				refreshSystemDiscovery(snapshot.channels, sources: snapshot.sources)
			}
			#endif
		}
	}
	private var opening: Task<Void, Never>?
	/// The show the playing episode came from, in season order (desktop Previous / Next Episode).
	@Published private(set) var episodeList: [Channel] = []
	/// The next episode being counted down to (Automatically Play the Next Episode).
	@Published var nextEpisodeOffer: Channel?
	private var autoNext: Task<Void, Never>?
	private var sleepTimer: Task<Void, Never>?

	/// Where lists, the guide and (tvOS) recordings live. tvOS has no persistent app storage
	/// beyond the cache, so it re-downloads after the system clears it.
	static var dataDir: URL {
		#if os(tvOS)
		let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
		#else
		let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
		#endif
		return base.appendingPathComponent("AccessibleIPTV", isDirectory: true)
	}

	private init() {
		Strings.localize = { key, english in
			let s = NSLocalizedString(key, comment: "")
			return s == key ? english : s
		}
		Net.userAgent = "AccessibleIPTV-iOS/\(AppModel.version)"
		prefs = Prefs()
		do {
			library = try Library(dir: AppModel.dataDir, prefs: prefs)
		} catch {
			// A broken guide database must not stop the app: start over with an empty one.
			try? FileManager.default.removeItem(at: AppModel.dataDir.appendingPathComponent("epg.db"))
			library = try! Library(dir: AppModel.dataDir, prefs: prefs)
		}
		library.readFile = Bookmarks.read
		recorder = RecorderCenter(prefs: prefs)
		recorder.library = library
		#if os(iOS)
		_ = ChannelSpotlight.shared
		library.liveChannelsDidLoad = { [weak self] channels, sources in
			Task { @MainActor in
				guard let self, Source.samePlaylists(sources, self.prefs.sources) else { return }
				self.refreshSystemDiscovery(channels, sources: sources)
			}
		}
		// Programmes change with the guide, not with the channel list.
		library.guideDidImport = { [weak self] in
			Task { @MainActor in
				guard let self else { return }
				let snapshot = self.library.liveSnapshot
				self.refreshSystemDiscovery(snapshot.channels, sources: snapshot.sources)
			}
		}
		#endif
	}

	static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

	/// Sets the status line and speaks it, like the Android status live region.
	func setStatus(_ text: String) {
		status = text
		announce(text)
	}

	func refresh() { revision += 1 }
	#if os(iOS)
	func refreshSystemDiscovery(_ channels: [Channel], sources: [Source]) {
		let active = Set(sources.filter { loaded in prefs.sources.contains { $0.refersToSamePlaylist(as: loaded) } }.map(\.id))
		let live = channels.filter { active.contains($0.sourceId) }
		ChannelSpotlight.shared.update(live)
		ProgrammeSpotlight.shared.update(live, library.epg)
		IPTVShortcuts.updateAppShortcutParameters()
	}

	/// The system search schema (iOS 27) hands a spoken or typed search to
	/// the app's own guide search.
	func openGuideSearch(_ term: String) {
		minimizePlayer()
		selectedTab = 1
		guidePath = [.guideSearch]
		pendingGuideSearch = term
	}

	/// Lands on one programme inside its channel's guide.
	func openProgramme(_ channelKey: String, startMs: Int64) {
		minimizePlayer()
		selectedTab = 1
		guidePath = [.channelGuide(channelKey)]
		programmeFocus = ProgrammeFocus(channelKey: channelKey, startMs: startMs)
	}

	/// Stops playback after [minutes]; zero or less cancels a running timer.
	func setSleepTimer(minutes: Int) {
		sleepTimer?.cancel()
		sleepTimer = nil
		guard minutes > 0 else { return }
		sleepTimer = Task { [weak self] in
			try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
			guard !Task.isCancelled else { return }
			self?.stopPlayback()
		}
	}
	#endif
	func rememberChannel(_ channel: Channel) {
		prefs.addRecent(channel.key)
		#if os(iOS)
		IPTVShortcuts.updateAppShortcutParameters()
		#endif
	}
	func navigate(_ route: Route) {
		if selectedTab == 1 { guidePath.append(route) } else { path.append(route) }
		#if os(iOS)
		if case .channelGuide(let key) = route, let ch = library.channel(key) { Donations.guideOpened(ch) }
		#endif
	}

	/// Plays any list entry: shows open their episode list; Stalker links are fetched first.
	func open(_ ch: Channel, external: Bool = false) {
		opening?.cancel()
		if ch.kind == Channel.kindSeries { path.append(.episodes(ch.key)); return }
		// Recently watched / Previous channel: live channels only, as on the desktop.
		if ch.isLive { rememberChannel(ch) }
		if !ch.needsResolve {
			external ? ExternalPlayers.offer(ch.url, title: ch.name) : play(ch.url, title: ch.name, key: ch.key, channel: ch)
			return
		}
		setStatus(L("connecting"))
		opening = Task {
			do {
				let url = try await library.resolveUrl(ch)
				guard !Task.isCancelled else { return }
				external ? ExternalPlayers.offer(url, title: ch.name) : play(url, title: ch.name, key: ch.key, channel: ch)
				status = ""
			} catch {
				guard !Task.isCancelled else { return }
				setStatus(L("play_failed", error.localizedDescription))
			}
		}
	}

	func play(_ url: String, title: String, key: String, catchup: Bool = false, channel: Channel? = nil,
		archiveStart: Int64? = nil, archiveStop: Int64? = nil, fromSharePlay: Bool = false, internalPlayer: Bool = false) {
		// Playing anything by hand ends the recording playback queue; the queue's own
		// advance flags itself first (desktop: a manual stop cancels advancement).
		if PlaybackQueue.playing && !PlaybackQueue.expectingNext { PlaybackQueue.stop() }
		if prefs.useExternalPlayer && !fromSharePlay && !internalPlayer && !SharePlayCenter.shared.isActive { ExternalPlayers.offer(url, title: title); return }
		stopPlayback(leavingSharePlay: false)
		PlaybackQueue.expectingNext = false
		// Anything but another episode of the same show ends Previous / Next Episode.
		if !episodeList.contains(where: { $0.key == key }) { episodeList = [] }
		let request = PlayRequest(url: url, title: title, channelKey: key, catchup: catchup,
			channel: channel ?? library.channel(key), archiveStart: archiveStart, archiveStop: archiveStop)
		let controller = PlayerController(request: request)
		player = controller
		controller.onEnded = { [weak self, weak controller] in
			guard let self, let controller else { return }
			self.episodeEnded(controller)
		}
		#if os(iOS)
		if let tuned = request.channel, tuned.isLive { Donations.tuned(tuned) }
		#endif
		controller.start()
		controller.scene(UIApplication.shared.applicationState == .background ? .background : .active)
		playerPresented = true
		SharePlayCenter.shared.playerChanged(controller, fromSession: fromSharePlay)
	}

	func openEpisode(_ ep: Channel, in list: [Channel]) {
		episodeList = list
		open(ep)
	}

	var playingEpisode: Bool {
		guard let key = player?.request.channelKey else { return false }
		return episodeList.contains { $0.key == key }
	}

	/// The current episode keeps playing until the other one is found; none leaves it unchanged.
	func switchEpisode(_ step: Int) {
		cancelNextEpisode()
		guard let key = player?.request.channelKey, let ep = Episodes.neighbour(episodeList, of: key, step: step) else {
			player?.say(L(step > 0 ? "no_next_episode" : "no_previous_episode"), 1)
			return
		}
		open(ep)
	}

	/// Starts the recording playback queue: plays the first entry from the beginning.
	func startPlaybackQueue() {
		guard let first = prefs.playbackQueue.first else { PlaybackQueue.stop(); return }
		PlaybackQueue.playing = true
		PlaybackQueue.stopAfterCurrent = false
		PlaybackQueue.expectingNext = true
		play(first.id, title: first.name, key: "", catchup: true)
	}

	/// A queued recording ended: drop it and play the next, unless Stop after Current was set.
	private func queueEnded(_ c: PlayerController) -> Bool {
		guard PlaybackQueue.playing, c === player else { return false }
		if PlaybackQueue.stopAfterCurrent { PlaybackQueue.stop(); return true }
		prefs.playbackQueue = PlaybackQueue.afterEnd(prefs.playbackQueue)
		guard let next = prefs.playbackQueue.first else { PlaybackQueue.stop(); return true }
		PlaybackQueue.expectingNext = true
		play(next.id, title: next.name, key: "", catchup: true)
		return true
	}

	private func episodeEnded(_ c: PlayerController) {
		if queueEnded(c) { return }
		guard prefs.autoNextEpisode, c === player, let next = Episodes.neighbour(episodeList, of: c.request.channelKey, step: 1) else { return }
		nextEpisodeOffer = next
		announce(L("next_episode_countdown", next.name, Episodes.countdownSeconds))
		autoNext?.cancel()
		autoNext = Task { [weak self] in
			try? await Task.sleep(nanoseconds: UInt64(Episodes.countdownSeconds) * 1_000_000_000)
			guard !Task.isCancelled, let self, self.nextEpisodeOffer?.key == next.key else { return }
			self.nextEpisodeOffer = nil
			self.open(next)
		}
	}

	func cancelNextEpisode() {
		autoNext?.cancel()
		autoNext = nil
		nextEpisodeOffer = nil
	}

	func minimizePlayer() {
		player?.fullscreen = false
		playerPresented = false
	}

	func stopPlayback(leavingSharePlay: Bool = true) {
		// A manual stop ends the queue; the stop inside play() for the queue's own
		// advance is flagged expectingNext and leaves it running.
		if !PlaybackQueue.expectingNext { PlaybackQueue.stop() }
		cancelNextEpisode()
		SharePlayCenter.shared.cancelActivation()
		opening?.cancel()
		opening = nil
		if leavingSharePlay { SharePlayCenter.shared.leave() }
		player?.close()
		player = nil
		playerPresented = false
	}

	func showInfo(_ title: String, _ text: String) { info = InfoText(title: title, text: text) }
}

/// M3U files picked in Files: kept as security-scoped bookmarks, so a refresh re-reads the
/// file where it is (the Android app keeps the content:// permission the same way).
enum Bookmarks {
	static func make(_ url: URL) throws -> String {
		let ok = url.startAccessingSecurityScopedResource()
		defer { if ok { url.stopAccessingSecurityScopedResource() } }
		#if os(tvOS)
		let data = try url.bookmarkData()
		#else
		let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
		#endif
		return Source.fileScheme + data.base64EncodedString()
	}

	static func read(_ value: String) throws -> String {
		guard let data = Data(base64Encoded: String(value.dropFirst(Source.fileScheme.count))) else { throw CocoaError(.fileReadCorruptFile) }
		var stale = false
		let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
		let ok = url.startAccessingSecurityScopedResource()
		defer { if ok { url.stopAccessingSecurityScopedResource() } }
		let raw = try Data(contentsOf: url)
		return String(data: raw, encoding: .utf8) ?? String(decoding: raw, as: UTF8.self)
	}
}
