import SwiftUI
import IPTVCore

/// Recordings in progress first (each with Stop), then scheduled ones, then saved files.
/// Saved files carry the recording library tools: rename (display only), search, sort,
/// trash with restore, permanent delete with confirmation, and the playback queue.
struct RecordingsView: View {
	@EnvironmentObject private var model: AppModel
	@ObservedObject private var recorder = AppModel.shared.recorder
	@State private var saved: [RecorderCenter.Saved] = []
	@State private var status = ""
	@State private var cancelling: Recording.Scheduled?
	@State private var deleting: RecorderCenter.Saved?
	@State private var renaming: RecorderCenter.Saved?
	@State private var titleText = ""
	@State private var query = ""
	@State private var sort = RecordingLibrary.Sort.date
	@State private var showTrashed = false
	/// After a confirmation closes, VoiceOver goes back to the list heading.
	@AccessibilityFocusState private var headingFocus: Bool

	private var now: [RecorderCenter.Active] { recorder.active.values.sorted { $0.started < $1.started } }

	/// Saved files after the trash split, the library search and the chosen sort.
	private var libraryFiles: [RecorderCenter.Saved] {
		let titles = model.prefs.recordingTitles
		let items = saved.map { f -> (RecorderCenter.Saved, RecordingLibrary.Item) in
			var item = f.libraryItem
			item.trashed = model.prefs.recordingTrash.contains(f.name)
			return (f, item)
		}
		let visible = items.filter { $0.1.trashed == showTrashed }
		let searched = RecordingLibrary.search(visible.map { $0.1 }, titles: titles, query: query)
		let sorted = RecordingLibrary.sort(searched, titles: titles, by: sort)
		let byId = Dictionary(uniqueKeysWithValues: items.map { ($0.1.id, $0.0) })
		return sorted.compactMap { byId[$0.id] }
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Button(L("stop_all_recordings")) {
				recorder.stopAll()
				say(L("recordings_stopped"))
			}
			.buttonStyle(.bordered)
			HStack {
				Button(L("sort_by")) { sort = sort == .date ? .title : sort == .title ? .size : .date; say(sortName) }.buttonStyle(.bordered)
				Button(L("show_deleted")) { showTrashed.toggle() }.buttonStyle(.bordered)
				Button(L("playback_queue")) { model.path.append(.playbackQueue) }.buttonStyle(.bordered)
			}
			#if !os(tvOS)
			TextField(L("search_recordings"), text: $query)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
				.accessibilityLabel(L("search_recordings"))
			#endif
			StatusLine(text: status)
			Text(headingText).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocus)
			List {
				if !showTrashed {
					ForEach(now) { a in
						let line2 = a.end > 0 ? L("recording_until", Format.time(a.end)) : L("recording_now")
						let stop = { recorder.stop(a.key); say(L("recording_stopped", a.label)) }
						Button(action: stop) { RowLabel(line1: a.label, line2: line2) }
							.row("\(a.label), \(line2)", actions: [RowAction(L("stop_recording"), stop)])
					}
					ForEach(recorder.scheduled) { s in
						let line1 = [s.title, s.name].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: ", ")
						let line2 = L("scheduled_for", Format.dateTime(s.start), Format.time(s.end))
						Button { cancelling = s } label: { RowLabel(line1: line1, line2: line2) }
							.row("\(line1), \(line2)", actions: [RowAction(L("cancel_recording")) { cancelling = s }])
					}
				}
				ForEach(libraryFiles) { f in
					let title = RecordingLibrary.displayTitle(f.libraryItem, titles: model.prefs.recordingTitles)
					let line2 = L("saved_on_size", Format.dateTime(f.added), Format.size(f.size))
					Button { model.play(f.url.absoluteString, title: title, key: "", catchup: true) } label: { RowLabel(line1: title, line2: line2) }
						.row("\(title), \(line2)", actions: actions(f, title: title))
				}
			}
			.listStyle(.plain)
		}
		.padding(.horizontal)
		.navigationTitle(L("recordings"))
		.onAppear { saved = recorder.saved() }
		.onChange(of: recorder.active.count) { _, _ in saved = recorder.saved() }
		.alert(L("cancel_recording"), isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } }), presenting: cancelling) { s in
			Button(L("cancel_recording"), role: .destructive) {
				recorder.cancel(s.id)
				say(L("recording_cancelled"))
				headingFocus = true
			}
			Button(L("keep"), role: .cancel) { headingFocus = true }
		} message: { s in
			Text(L("cancel_recording_q", s.title.isEmpty ? s.name : s.title))
		}
		.alert(L("delete"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { f in
			Button(L("delete"), role: .destructive) {
				recorder.delete(f)
				model.prefs.recordingTrash.remove(f.name)
				model.prefs.recordingTitles.removeValue(forKey: f.name)
				model.prefs.playbackQueue = model.prefs.playbackQueue.filter { $0.id != f.url.absoluteString }
				saved = recorder.saved()
				say(L("recording_deleted", f.name))
				headingFocus = true
			}
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		} message: { f in
			Text(L("delete_recording_q", RecordingLibrary.displayTitle(f.libraryItem, titles: model.prefs.recordingTitles)))
		}
		.alert(L("rename_title"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { f in
			TextField(L("title_hint"), text: $titleText, prompt: Text(L("title_hint")))
				.accessibilityLabel(L("title_hint"))
			Button(L("ok")) {
				if let t = try? RecordingLibrary.cleanTitle(titleText) {
					model.prefs.recordingTitles[f.name] = t
					say(L("recording_renamed", t))
				} else { say(L("title_invalid")) }
				headingFocus = true
			}
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		}
	}

	private var headingText: String {
		showTrashed ? L("deleted_recordings_count", libraryFiles.count)
			: L("recordings_heading", now.count, recorder.scheduled.count, libraryFiles.count)
	}

	private var sortName: String {
		L("sort_by") + ": " + L(sort == .date ? "sort_date" : sort == .title ? "sort_title" : "sort_size")
	}

	private func actions(_ f: RecorderCenter.Saved, title: String) -> [RowAction] {
		if showTrashed {
			return [
				RowAction(L("restore_recording")) {
					model.prefs.recordingTrash.remove(f.name)
					say(L("restored", title))
				},
				RowAction(L("delete")) { deleting = f },
			]
		}
		var out = [
			RowAction(L("rename_title")) { titleText = title; renaming = f },
			RowAction(L("add_to_queue")) {
				model.prefs.playbackQueue = PlaybackQueue.add(model.prefs.playbackQueue, more: [PlaybackQueue.Entry(id: f.url.absoluteString, name: title)])
				say(L("in_queue", model.prefs.playbackQueue.count))
			},
			RowAction(L("move_to_trash")) {
				model.prefs.recordingTrash.insert(f.name)
				say(L("trashed", title))
			},
			RowAction(L("delete")) { deleting = f },
		]
		#if os(iOS) || os(visionOS)
		out.append(RowAction(L("play_external")) { ExternalPlayers.share(f.url) })
		#endif
		return out
	}

	private func say(_ s: String) { status = s; announce(s) }
}
