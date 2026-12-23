import AVFoundation
import Foundation
import IPTVCore
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Recordings and downloads. iOS has no foreground service: while anything records (or a
/// scheduled recording is near), silent background audio keeps the app running, the same way
/// the player keeps playing with the screen locked. Files go to Documents/Recordings, which the
/// Files app shows under "On My iPhone" (tvOS: the cache, the only storage it has).
@MainActor
final class RecorderCenter: ObservableObject {
	/// A recording or download running now. [channelKey] is "" for downloads.
	struct Active: Identifiable {
		let key: String
		let label: String
		let channelKey: String
		let started: Int64
		let end: Int64
		var id: String { key }
	}

	struct Saved: Identifiable {
		let url: URL
		let name: String
		let added: Int64
		let size: Int64
		var id: URL { url }
		/// The recording library item for this file (identity is the file name).
		var libraryItem: RecordingLibrary.Item { RecordingLibrary.Item(id: name, name: name, added: added, size: size) }
	}

	@Published private(set) var active: [String: Active] = [:]
	@Published private(set) var scheduled: [Recording.Scheduled] = []
	weak var library: Library?
	private let prefs: Prefs
	private var tasks: [String: Task<Void, Never>] = [:]
	/// When each running recording ends; the next programme's start can bring it forward.
	private let ends = RecordingEnds()
	private var ticker: Timer?
	private let keepAlive = KeepAlive()

	nonisolated static var folder: URL {
		#if os(tvOS)
		let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
		#else
		let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		#endif
		return base.appendingPathComponent("Recordings", isDirectory: true)
	}

	init(prefs: Prefs) {
		self.prefs = prefs
		scheduled = Self.load()
		// Due schedules start a minute early: streams can be slow to start.
		ticker = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
		tick()
	}

	func isRecording(_ channelKey: String) -> Bool { active[channelKey] != nil }

	// MARK: scheduled list, same JSON as the Android app's

	private static let storeKey = "recordings.list"

	private static func load() -> [Recording.Scheduled] {
		let raw = UserDefaults.standard.string(forKey: storeKey) ?? "[]"
		let all = (try? JSONDecoder().decode([Recording.Scheduled].self, from: Data(raw.utf8))) ?? []
		return all.filter { $0.end > nowMs() }.sorted { $0.start < $1.start }
	}

	private func persist() {
		scheduled = scheduled.filter { $0.end > nowMs() }.sorted { $0.start < $1.start }
		UserDefaults.standard.set(String(decoding: (try? JSONEncoder().encode(scheduled)) ?? Data("[]".utf8), as: UTF8.self), forKey: Self.storeKey)
		updateKeepAlive()
	}

	/// Recordings of one account (source) running now, for the connection limit.
	func runningFor(_ sourceId: String) -> Int {
		active.values.count { !$0.channelKey.isEmpty && RecordingLimits.sourceOf($0.channelKey) == sourceId }
	}

	/**
	 * Schedules [start, end] widened by the padding in Settings. False when the account's
	 * recording connection limit would be passed at any point of the window, counting
	 * scheduled and running recordings of the same account.
	 */
	@discardableResult
	func schedule(_ ch: Channel, title: String, start: Int64, end: Int64) -> Bool {
		let s = Recording.padded(id: Recording.freeId(nowMs(), used: Set(scheduled.map(\.id))), channel: ch, title: title, start: start, end: end,
			preMinutes: prefs.prePadMinutes, postMinutes: prefs.postPadMinutes)
		if scheduled.contains(where: { $0.channelKey == s.channelKey && $0.start == s.start && $0.end == s.end }) { return true }
		let limit = prefs.recordingLimit(ch.sourceId)
		if limit > 0 {
			let windows: [(Int64, Int64)] = scheduled.filter { RecordingLimits.sourceOf($0.channelKey) == ch.sourceId }.map { ($0.start, $0.end) } +
				active.values.filter { !$0.channelKey.isEmpty && RecordingLimits.sourceOf($0.channelKey) == ch.sourceId }.map { ($0.started, $0.end > 0 ? $0.end : Int64.max) }
			if !RecordingLimits.allowed(limit, windows, start: s.start, end: s.end) { return false }
		}
		scheduled.append(s)
		#if os(iOS)
		Donations.recordScheduled(Programme(channelKey: ch.key, start: start, stop: end, title: title, channelName: ch.name), ch)
		#endif
		persist()
		Notify.ask()
		// If the app is not running at the start time, this says so instead of silently not recording.
		Notify.at(s.start, id: "sched-\(s.id)", L("record_open_app", s.title.isEmpty ? s.name : s.title))
		tick()
		return true
	}

	/**
	 * Record Daily / Weekly / Series: expand the rule over this channel's guide, drop airings
	 * already scheduled, recording or recorded, and schedule the rest (limits still apply).
	 * Returns how many recordings were scheduled.
	 */
	func scheduleRecurring(_ ch: Channel, seed: Programme, kind: RecurringRules.Kind) -> Int {
		guard let lib = library else { return 0 }
		let now = nowMs()
		let candidates = lib.epg.schedule(ch, from: min(seed.start, now), to: now + Int64(lib.prefs.epgDaysAhead) * 86_400_000 + 86_400_000)
		let airings = RecurringRules.unseen(
			RecurringRules.expand(kind, seed: seed, candidates: candidates),
			scheduled: scheduled,
			recordingChannels: Set(active.values.map { $0.channelKey }),
			recorded: Recording.recorded(),
			now: now,
			prePadMs: Int64(prefs.prePadMinutes) * 60_000,
			postPadMs: Int64(prefs.postPadMinutes) * 60_000)
		var done = 0
		for a in airings where schedule(ch, title: a.title, start: a.start, end: a.stop) { done += 1 }
		return done
	}

	func cancel(_ id: Int) {
		scheduled.removeAll { $0.id == id }
		persist()
		Notify.cancel("sched-\(id)")
	}

	/// Every 15 s: starts what is due. Writes and publishes only when something changed.
	private func tick() {
		let now = nowMs()
		let due = scheduled.filter { $0.start - 60_000 <= now }
		for s in due {
			scheduled.removeAll { $0.id == s.id }
			Notify.cancel("sched-\(s.id)")
			startScheduled(s)
		}
		if !due.isEmpty || scheduled.contains(where: { $0.end <= now }) { persist() } else { updateKeepAlive() }
	}

	private func startScheduled(_ s: Recording.Scheduled) {
		Task {
			guard let lib = library, let ch = await lib.findChannel(s.channelKey, section: Library.live) else {
				Notify.now(L("recording_failed", s.name))
				return
			}
			await handOver(to: s)
			if !start(ch, title: s.title, endMs: s.end, progStart: s.start) { Notify.now(L("recording_failed", s.name)) }
		}
	}

	/// Schedules follow their channel when its provider renumbered the list.
	func remap(_ moved: [String: String]) {
		guard scheduled.contains(where: { moved[$0.channelKey] != nil }) else { return }
		scheduled = scheduled.map {
			Recording.Scheduled(id: $0.id, channelKey: moved[$0.channelKey] ?? $0.channelKey, name: $0.name, title: $0.title, start: $0.start, end: $0.end)
		}
		persist()
	}

	/// The scheduled recording before [s] still holds the one connection for its padding: it
	/// gives that up at the next programme's start, and [s] waits for it to finish. Programmes
	/// that overlap on one channel share the recording already running.
	private func handOver(to s: Recording.Scheduled) async {
		guard let running = active[s.channelKey] ?? active.values.first(where: { !$0.channelKey.isEmpty }) else { return }
		let end = ends[running.key]
		if let cut = Recording.handoverAt(runningEnd: end, nextStart: s.start, prePadMs: Int64(prefs.prePadMinutes) * 60_000, postPadMs: Int64(prefs.postPadMinutes) * 60_000) {
			endAt(running.key, cut)
			await tasks[running.key]?.value
		} else if running.key == s.channelKey, end != 0, s.end > end {
			endAt(running.key, s.end)
		}
	}

	private func endAt(_ key: String, _ end: Int64) {
		ends[key] = end
		if let a = active[key] { active[key] = Active(key: key, label: a.label, channelKey: a.channelKey, started: a.started, end: end) }
	}

	// MARK: running

	/**
	 * Starts recording now. [endMs] 0 = until stopped. False when the account's recording
	 * limit is already reached: the limit is checked again at start time, as on Android.
	 * Recording the channel already recording adds no connection.
	 */
	@discardableResult
	func start(_ ch: Channel, title: String, endMs: Int64 = 0, progStart: Int64 = 0) -> Bool {
		let limit = prefs.recordingLimit(ch.sourceId)
		if !isRecording(ch.key) && !RecordingLimits.allowedNow(limit, running: runningFor(ch.sourceId)) { return false }
		run(key: ch.key, channel: ch, url: ch.url, name: ch.name, title: title, end: endMs, expect: 0, progStart: progStart)
		return true
	}

	/// Saves a catch-up programme, movie or episode to a file.
	func download(_ url: String, name: String, title: String, expectMs: Int64 = 0) {
		run(key: "dl:\(url.hashValue)", channel: nil, url: url, name: name, title: title, end: 0, expect: expectMs)
	}

	/// Stops one recording or download; what was written is kept.
	func stop(_ key: String) { tasks[key]?.cancel() }

	func stopAll() { tasks.values.forEach { $0.cancel() } }

	private func run(key: String, channel: Channel?, url: String, name: String, title: String, end: Int64, expect: Int64, progStart: Int64 = 0) {
		guard tasks[key] == nil else { return }
		let label = [name, title].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " - ")
		active[key] = Active(key: key, label: label, channelKey: channel == nil ? "" : key, started: nowMs(), end: end)
		ends[key] = end
		let ends = ends
		let lib = library
		tasks[key] = Task {
			let connectionID = UUID()
			let ready = await PlaybackTeardown.ready()
			let acquired = ready && !Task.isCancelled ? await MediaConnection.shared.acquire(connectionID) : false
			guard acquired else {
				active[key] = nil
				tasks[key] = nil
				updateKeepAlive()
				if !Task.isCancelled {
					let message = ready ? L("single_connection_busy") : L("play_failed", URLError(.timedOut).localizedDescription)
					AppModel.shared.setStatus(message)
					Notify.now(message)
				}
				return
			}
			updateKeepAlive()
			Notify.ask()
			let msg = await Self.record(lib: lib, channel: channel, url: url, label: label, title: title, end: end, expect: expect, live: channel != nil, progStart: progStart, endNow: { ends[key] })
			MediaConnection.shared.release(connectionID)
			active[key] = nil
			tasks[key] = nil
			updateKeepAlive()
			Notify.now(msg)
		}
	}

	/// Writes the stream to a file; returns the line to show when it is over.
	private nonisolated static func record(lib: Library?, channel: Channel?, url: String, label: String, title: String, end: Int64, expect: Int64, live: Bool, progStart: Int64 = 0, endNow: @escaping @Sendable () -> Int64) async -> String {
		var real = url
		if let ch = channel, ch.needsResolve {
			guard let r = try? await lib?.resolveUrl(ch) else { return L("recording_failed", label) }
			real = r
		}
		let (plain, headers) = M3U.splitHeaders(real)
		let fm = FileManager.default
		try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
		let name = Recording.fileName(label: label, at: nowMs())
		// A second recording of the same channel inside the same minute gets its own file.
		let taken = { (n: String) in fm.fileExists(atPath: folder.appendingPathComponent(n).path) }
		var file = folder.appendingPathComponent(Recording.freeFileName(name, taken: taken))
		var ok = false
		var early = false
		var reader: Recording.Reader?
		let done = { let at = endNow(); return Task.isCancelled || (at != 0 && nowMs() >= at) }
		// A catch-up download that ends early is fetched again from the start, up to three times.
		for _ in 1...3 {
			let clock = TsClock()
			fm.createFile(atPath: file.path, contents: nil)
			guard let h = try? FileHandle(forWritingTo: file) else { break }
			// Live recordings ride out drops until their end time; a download ends at its end.
			ok = await Recording.copy(open: {
				let next = try Recording.Reader(plain, headers: headers)
				reader = next
				return next.chunks
			}, write: { d in
				try h.write(contentsOf: d)
				clock.feed(d)
			}, close: {
				await reader?.close()
				reader = nil
			}, reconnect: live, done: done)
			try? h.close()
			early = Recording.endedEarly(writtenMs: clock.durationMs, expectMs: expect)
			if !early || done() { break }
			// Python PR #55: a retry captures into a fresh file — the playable part of
			// this attempt stays on disk instead of being truncated away when the next
			// attempt recreates the same file.
			if ((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 {
				file = folder.appendingPathComponent(Recording.freeFileName(name, taken: taken))
			}
			try? await Task.sleep(nanoseconds: 3_000_000_000)
		}
		if !ok { try? fm.removeItem(at: file) }
		// A saved recording is remembered, so a series rule never schedules this airing again.
		if ok, live, let ch = channel {
			let startedAt = progStart > 0 ? progStart : nowMs()
			Recording.noteRecorded(channelKey: ch.key, title: title, start: startedAt, end: end > startedAt ? end : startedAt + 1)
		}
		return !ok ? L("recording_failed", label) : early ? L("download_ended_early", label) : L("recording_saved", label)
	}

	// MARK: saved files

	func saved() -> [Saved] {
		let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey]
		let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: keys)) ?? []
		return files.filter { !$0.hasDirectoryPath }.map { u in
			let v = try? u.resourceValues(forKeys: Set(keys))
			let d = v?.creationDate ?? Date()
			return Saved(url: u, name: u.lastPathComponent, added: Int64(d.timeIntervalSince1970 * 1000), size: Int64(v?.fileSize ?? 0))
		}.sorted { $0.added > $1.added }
	}

	func delete(_ s: Saved) { try? FileManager.default.removeItem(at: s.url) }

	// MARK: staying alive

	/// Silent audio keeps the app running in the background while it records, or when a
	/// scheduled recording starts within six hours (further out, the notification says to
	/// open the app).
	private func updateKeepAlive() {
		keepAlive.set(needsBackgroundAudio)
	}

	var needsBackgroundAudio: Bool { !active.isEmpty || scheduled.contains { $0.start - nowMs() < 6 * 3_600_000 } }
}

/// End times read by a running copy loop off the main thread while the schedule may move them.
final class RecordingEnds: @unchecked Sendable {
	private let lock = NSLock()
	private var ends: [String: Int64] = [:]
	subscript(_ key: String) -> Int64 {
		get { lock.withLock { ends[key] ?? 0 } }
		set { lock.withLock { ends[key] = newValue } }
	}
}

/// A looping silent sound: with the audio background mode, the app keeps running while it plays.
final class KeepAlive {
	private var player: AVAudioPlayer?

	func set(_ on: Bool) {
		if on == (player != nil) { return }
		if !on { player?.stop(); player = nil; return }
		try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
		try? AVAudioSession.sharedInstance().setActive(true)
		player = try? AVAudioPlayer(data: KeepAlive.silence)
		player?.numberOfLoops = -1
		player?.volume = 0
		player?.play()
	}

	/// One second of 8 kHz mono 16-bit silence as a WAV file.
	static let silence: Data = {
		let samples = 8000, bytes = samples * 2
		var d = Data()
		func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
		func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
		d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + bytes)); d.append(contentsOf: Array("WAVEfmt ".utf8))
		u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
		d.append(contentsOf: Array("data".utf8)); u32(UInt32(bytes))
		d.append(Data(count: bytes))
		return d
	}()
}

/// Local notifications for recordings: saved, failed, ended early, and "open the app" for a
/// scheduled start the app could not stay awake for. tvOS shows none.
enum Notify {
	static func ask() {
		#if !os(tvOS)
		UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
		#endif
	}

	static func now(_ text: String) {
		#if !os(tvOS)
		let c = UNMutableNotificationContent()
		c.title = text
		UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
		#endif
	}

	static func at(_ ms: Int64, id: String, _ text: String) {
		#if !os(tvOS)
		let seconds = Double(ms - nowMs()) / 1000
		guard seconds > 1 else { return }
		let c = UNMutableNotificationContent()
		c.title = text
		c.sound = .default
		UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
		#endif
	}

	static func cancel(_ id: String) {
		#if !os(tvOS)
		UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
		#endif
	}
}
