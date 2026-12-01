import SwiftUI
import IPTVCore
#if os(iOS)
import UserNotifications
#endif

/// Saved programme searches: list, add (all channels, one channel, or a favourite list
/// snapshot), delete, view results. New matches after a guide import notify once.
struct SavedSearchesView: View {
	@EnvironmentObject private var model: AppModel
	@State private var status = ""
	@State private var adding = false
	@State private var query = ""
	@State private var inDescriptions = false
	@State private var scopePicking: SavedSearches.Search?
	@AccessibilityFocusState private var headingFocus: Bool

	private var searches: [SavedSearches.Search] { model.prefs.savedSearches }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Button(L("add_search")) { query = ""; inDescriptions = false; adding = true }.buttonStyle(.bordered)
			StatusLine(text: status)
			Text(L("saved_searches_count", searches.count)).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocus)
			List {
				ForEach(searches, id: \.id) { s in
					let scope = s.channelKeys.isEmpty ? L("all_channels_search") : s.channelKeys.count == 1 ? L("one_channel_search") : L("list_snapshot_search", s.channelKeys.count)
					Button { model.path.append(.searchResults(s.id)) } label: { RowLabel(line1: s.query, line2: scope) }
						.row("\(s.query), \(scope)", actions: [
							RowAction(L("view_results")) { model.path.append(.searchResults(s.id)) },
							RowAction(L("delete_search")) {
								model.prefs.savedSearches = searches.filter { $0.id != s.id }
								model.revision += 1
							},
						])
				}
			}
			.listStyle(.plain)
		}
		.padding(.horizontal)
		.navigationTitle(L("saved_searches"))
		.onAppear { if searches.isEmpty { say(L("no_saved_searches")) } }
		.alert(L("add_search"), isPresented: $adding) {
			TextField(L("search_words"), text: $query, prompt: Text(L("search_words")))
				.accessibilityLabel(L("search_words"))
			#if os(iOS) || os(visionOS)
			Toggle(L("search_descriptions"), isOn: $inDescriptions)
			#endif
			Button(L("add_search")) {
				guard searches.count < SavedSearches.max else { say(L("search_limit_reached")); headingFocus = true; return }
				guard let s = SavedSearches.newSearch(query, description: inDescriptions) else { say(L("search_too_short")); headingFocus = true; return }
				scopePicking = s
				headingFocus = true
			}
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		}
		.alert(L("scope"), isPresented: Binding(get: { scopePicking != nil }, set: { if !$0 { scopePicking = nil } })) {
			Button(L("all_channels_search")) { if let s = scopePicking { save(s) }; scopePicking = nil; headingFocus = true }
			if let key = model.pendingSearchChannelKey {
				Button(L("one_channel_search")) {
					if let s = scopePicking { save(s.withScope([key])) }
					model.pendingSearchChannelKey = nil
					scopePicking = nil
					headingFocus = true
				}
			}
			ForEach(model.prefs.favouriteLists, id: \.id) { l in
				Button(l.name) {
					if let s = scopePicking {
						let keys = Set(FavouriteLists.resolve(l, channels: model.library.channels).compactMap { $0.1?.key })
						save(s.withScope(keys))
					}
					scopePicking = nil
					headingFocus = true
				}
			}
			Button(L("cancel"), role: .cancel) { scopePicking = nil; headingFocus = true }
		}
	}

	private func save(_ s: SavedSearches.Search) {
		model.prefs.savedSearches = searches + [s]
		model.revision += 1
		say(L("saved_search_added", s.query))
	}

	private func say(_ s: String) { status = s; announce(s) }
}

private extension SavedSearches.Search {
	func withScope(_ keys: Set<String>) -> SavedSearches.Search {
		SavedSearches.Search(id: id, query: query, description: description, channelKeys: keys)
	}
}

/// One saved search's matches, with the usual programme actions: record, remind, details.
struct SavedSearchResultsView: View {
	@EnvironmentObject private var model: AppModel
	let searchId: String
	@State private var status = ""

	private var search: SavedSearches.Search? { model.prefs.savedSearches.first { $0.id == searchId } }

	private var outcome: SavedSearches.Outcome? {
		guard let s = search else { return nil }
		let now = nowMs()
		var programmes: [Programme] = []
		for ch in model.library.channels where ch.isLive {
			if !s.channelKeys.isEmpty && !s.channelKeys.contains(ch.key) { continue }
			programmes += model.library.epg.schedule(ch, from: now, to: now + SavedSearches.windowMs)
		}
		return SavedSearches.match(s, programmes, now: now)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			StatusLine(text: status)
			let matches = outcome?.matches ?? []
			Text(L("search_results_count", matches.count)).font(.headline).accessibilityAddTraits(.isHeader)
			List {
				ForEach(matches, id: \.self) { p in
					let line2 = L("programme_on", p.channelName, Format.dateTime(p.start))
					Button { } label: { RowLabel(line1: p.title, line2: line2) }
						.row("\(p.title), \(line2)", actions: actions(p))
				}
			}
			.listStyle(.plain)
		}
		.padding(.horizontal)
		.navigationTitle(L("search_results"))
		.onAppear {
			if outcome?.truncated == true { say(L("matches_truncated")) }
			else if (outcome?.matches ?? []).isEmpty { say(L("no_matches")) }
		}
	}

	private func actions(_ p: Programme) -> [RowAction] {
		guard let ch = model.library.channel(p.channelKey) else { return [] }
		var out: [RowAction] = []
		if !p.description.isEmpty { out.append(RowAction(L("programme_details")) { model.info = InfoText(title: p.title, text: p.description) }) }
		out.append(RowAction(L("schedule_recording")) {
			say(model.recorder.schedule(ch, title: p.title, start: p.start, end: p.stop)
				? L("recording_scheduled", p.title, Format.dateTime(p.start)) : L("recording_limit_reached"))
		})
		#if os(iOS)
		out.append(RowAction(L("remind_me")) {
			Task {
				do { try await ProgrammeReminders.add(p, channelName: ch.name); say(L("reminder_set", p.title, Format.dateTime(p.start))) }
				catch { say(L("reminder_failed", p.title)) }
			}
		})
		#endif
		return out
	}

	private func say(_ s: String) { status = s; announce(s) }
}

/// Posts the saved-search notification after a guide import found new matches.
enum SavedSearchNotifier {
	static func notify(count: Int) {
		#if os(iOS)
		let content = UNMutableNotificationContent()
		content.title = L("saved_searches")
		content.body = L("new_matches", count)
		UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "saved-searches-\(nowMs())", content: content, trigger: nil))
		#endif
	}
}
