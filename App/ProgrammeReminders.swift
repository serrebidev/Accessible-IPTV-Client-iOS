#if os(iOS)
import Foundation
import IPTVCore
import UserNotifications

/// Desktop Programme Reminders: a local notification a few minutes before a programme starts.
/// The identifiers match RemindProgrammeIntent's, so Siri's reminders are listed and cancelled here too.
enum ProgrammeReminders {
	/// Desktop default lead time.
	static let leadMinutes: Int64 = 5
	static let prefix = "programme-"

	static func id(_ p: Programme) -> String { "\(prefix)\(p.channelKey)-\(p.start)" }

	/// Adds (or replaces) the reminder; throws when notifications are off or the programme has started.
	static func add(_ p: Programme, channelName: String) async throws {
		let now = nowMs()
		guard p.start > now else { throw CocoaError(.featureUnsupported) }
		let center = UNUserNotificationCenter.current()
		guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { throw CocoaError(.userCancelled) }
		let content = UNMutableNotificationContent()
		content.title = p.title
		content.body = L("reminder_text", channelName, Format.time(p.start))
		content.sound = .default
		let at = max(now + 1_000, p.start - leadMinutes * 60_000)
		let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(at - now) / 1000, repeats: false)
		try await center.add(UNNotificationRequest(identifier: id(p), content: content, trigger: trigger))
	}

	/// Pending reminders, soonest first, as (identifier, spoken text).
	static func pending() async -> [(id: String, text: String)] {
		let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
		return requests.filter { $0.identifier.hasPrefix(prefix) }
			.sorted { (($0.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() ?? .distantFuture)
				< (($1.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() ?? .distantFuture) }
			.map { (id: $0.identifier, text: [$0.content.title, $0.content.body].filter { !$0.isEmpty }.joined(separator: ", ")) }
	}

	static func cancel(_ id: String) {
		UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
	}
}
#endif
