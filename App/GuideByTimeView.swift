import SwiftUI
import IPTVCore

/// Guide by Time: type a local date and time, optionally favourites only, then
/// Show programmes lists what is on then across the chosen channels.
struct GuideByTimeView: View {
	@EnvironmentObject private var model: AppModel
	@State private var date = ""
	@State private var time = ""
	@State private var favouritesOnly = false
	@State private var error = ""
	@AccessibilityFocusState private var errorFocus: Bool

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text(L("date_hint")).font(.headline).accessibilityAddTraits(.isHeader)
			TextField(L("date_hint"), text: $date, prompt: Text("YYYY-MM-DD"))
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
				.accessibilityLabel(L("date_hint"))
			Text(L("time_hint")).font(.headline).accessibilityAddTraits(.isHeader)
			TextField(L("time_hint"), text: $time, prompt: Text("HH:MM"))
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
				.accessibilityLabel(L("time_hint"))
			Toggle(L("favourites_only"), isOn: $favouritesOnly)
			if !error.isEmpty {
				Text(error).foregroundStyle(.red).accessibilityFocused($errorFocus)
			}
			Button(L("show_programmes")) { show() }
				.buttonStyle(.bordered)
			Spacer()
		}
		.padding(.horizontal)
		.navigationTitle(L("guide_by_time"))
		.onAppear {
			guard date.isEmpty else { return }
			let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: Date())
			date = String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
			time = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
		}
	}

	private func show() {
		guard let at = GuideByTime.parse(date, time) else {
			error = L("invalid_date_time")
			announce(error)
			errorFocus = true
			return
		}
		error = ""
		model.navigate(.guideAt(at, favouritesOnly))
	}
}
