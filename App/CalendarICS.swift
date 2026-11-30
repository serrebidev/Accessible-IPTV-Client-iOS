import Foundation
import IPTVCore
#if os(iOS) || os(visionOS)
import SwiftUI
import UIKit
#endif

/// "Add to Calendar" without a calendar permission prompt: the programme is written
/// as an .ics file and handed to the share sheet, where Calendar (and every other
/// calendar app) offers to add it. No EventKit, no usage-description key needed.
enum CalendarICS {
	/// One shareable calendar file for a programme, or nil if it could not be written.
	static func file(for p: Programme, channel ch: Channel) -> URL? {
		let stamp = utc(Date())
		let lines = [
			"BEGIN:VCALENDAR",
			"VERSION:2.0",
			"PRODID:-//Accessible IPTV//Programme//EN",
			"BEGIN:VEVENT",
			"UID:\(p.channelKey)-\(p.start)@dev.serrebi.accessibleiptv",
			"DTSTAMP:\(stamp)",
			"DTSTART:\(utc(Date(timeIntervalSince1970: TimeInterval(p.start) / 1000)))",
			"DTEND:\(utc(Date(timeIntervalSince1970: TimeInterval(p.stop) / 1000)))",
			"SUMMARY:\(escape(p.title))",
			"DESCRIPTION:\(escape([ch.name, p.description].filter { !$0.isEmpty }.joined(separator: "\n")))",
			"END:VEVENT",
			"END:VCALENDAR",
		]
		let name = p.title.components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "-")
		let url = FileManager.default.temporaryDirectory
			.appendingPathComponent("programme-\(name.isEmpty ? "event" : name).ics")
		do {
			try lines.joined(separator: "\r\n").write(to: url, atomically: true, encoding: .utf8)
			return url
		} catch { return nil }
	}

	private static func utc(_ date: Date) -> String {
		let f = DateFormatter()
		f.locale = Locale(identifier: "en_US_POSIX")
		f.timeZone = TimeZone(secondsFromGMT: 0)
		f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
		return f.string(from: date)
	}

	/// iCalendar text escaping (RFC 5545): backslash, semicolon, comma, newline.
	private static func escape(_ s: String) -> String {
		s.replacingOccurrences(of: "\\", with: "\\\\")
			.replacingOccurrences(of: ";", with: "\\;")
			.replacingOccurrences(of: ",", with: "\\,")
			.replacingOccurrences(of: "\n", with: "\\n")
	}
}

/// A file being offered through the share sheet.
struct CalendarShareItem: Identifiable {
	let id = UUID()
	let url: URL
}

#if os(iOS) || os(visionOS)
/// The system share sheet for the .ics file.
struct ActivityShareSheet: UIViewControllerRepresentable {
	let items: [Any]
	func makeUIViewController(context: Context) -> UIActivityViewController {
		UIActivityViewController(activityItems: items, applicationActivities: nil)
	}
	func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
#endif
