import SwiftUI
import IPTVCore

/// The recording playback queue: reorder, remove, play, stop after the current recording,
/// and named saved queues: save the queue under a name, load one back, delete one.
struct PlaybackQueueView: View {
	@EnvironmentObject private var model: AppModel
	@State private var status = ""
	@State private var naming = false
	@State private var nameText = ""
	@State private var replacing: String?
	@State private var loading: PlaybackQueue.SavedQueue?
	@State private var deleting: PlaybackQueue.SavedQueue?
	@AccessibilityFocusState private var headingFocus: Bool

	private var queue: [PlaybackQueue.Entry] { model.prefs.playbackQueue }
	private var saved: [PlaybackQueue.SavedQueue] { model.prefs.savedPlaybackQueues }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Button(L("play_queue")) { model.startPlaybackQueue(); say(L("in_queue", queue.count)) }.buttonStyle(.bordered)
				Button(L("stop_after_current")) { PlaybackQueue.stopAfterCurrent = true; say(L("stop_after_current_set")) }.buttonStyle(.bordered)
				Button(L("save_queue")) { askSave() }.buttonStyle(.bordered)
			}
			StatusLine(text: status)
			Text(L("in_queue", queue.count)).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocus)
			List {
				ForEach(Array(queue.enumerated()), id: \.element.id) { index, e in
					let line2 = L("queue_position", index + 1, queue.count)
					Button { } label: { RowLabel(line1: e.name, line2: line2) }
						.row("\(e.name), \(line2)", actions: [
							RowAction(L("move_up")) { edit(index, -1) },
							RowAction(L("move_down")) { edit(index, 1) },
							RowAction(L("remove_from_queue")) { edit(index, nil) },
						])
				}
			}
			.listStyle(.plain)
			Text(L("saved_playback_queues")).font(.headline).accessibilityAddTraits(.isHeader)
			List {
				ForEach(saved, id: \.name) { q in
					let line2 = L("in_queue", q.entries.count)
					Button { askLoad(q) } label: { RowLabel(line1: q.name, line2: line2) }
						.row("\(q.name), \(line2)", actions: [
							RowAction(L("load_saved_queue")) { askLoad(q) },
							RowAction(L("delete_saved_queue")) { if PlaybackQueue.playing { say(L("queue_playing_save")) } else { deleting = q } },
						])
				}
			}
			.listStyle(.plain)
		}
		.padding(.horizontal)
		.navigationTitle(L("playback_queue"))
		.onAppear { if queue.isEmpty { say(L("queue_empty")) } }
		.alert(L("save_queue"), isPresented: $naming) {
			TextField(L("queue_name_hint"), text: $nameText, prompt: Text(L("queue_name_hint")))
				.accessibilityLabel(L("queue_name_hint"))
			Button(L("ok")) { saveEntered(); headingFocus = true }
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		}
		.alert(L("saved_playback_queues"), isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), presenting: replacing) { name in
			Button(L("ok")) { doSave(name, replace: true); headingFocus = true }
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		} message: { _ in Text(L("replace_saved_queue")) }
		.alert(L("saved_playback_queues"), isPresented: Binding(get: { loading != nil }, set: { if !$0 { loading = nil } }), presenting: loading) { q in
			Button(L("ok")) { doLoad(q); headingFocus = true }
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		} message: { _ in Text(L("replace_current_queue")) }
		.alert(L("delete_saved_queue"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { q in
			Button(L("delete"), role: .destructive) {
				model.prefs.savedPlaybackQueues = PlaybackQueue.deleteNamed(saved, name: q.name)
				model.revision += 1
				say(L("queue_deleted", q.name))
				headingFocus = true
			}
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		} message: { q in Text(L("delete_this_queue", q.name)) }
	}

	private func edit(_ index: Int, _ delta: Int?) {
		model.prefs.playbackQueue = PlaybackQueue.edit(queue, index: index, delta: delta)
		model.revision += 1
	}

	private func askSave() {
		if PlaybackQueue.playing { say(L("queue_playing_save")); return }
		if queue.isEmpty { say(L("queue_empty")); return }
		nameText = ""
		naming = true
	}

	private func saveEntered() {
		let name = nameText
		if saved.contains(where: { $0.name.lowercased() == name.trimmingCharacters(in: .whitespaces).lowercased() }) {
			replacing = name
			return
		}
		doSave(name, replace: false)
	}

	private func doSave(_ name: String, replace: Bool) {
		do {
			model.prefs.savedPlaybackQueues = try PlaybackQueue.saveNamed(saved, name: name, entries: queue, replace: replace)
			model.revision += 1
			say(L("queue_saved", PlaybackQueue.cleanSavedName(name) ?? name))
		} catch PlaybackQueue.SavedError.full { say(L("saved_queue_limit")) }
		catch PlaybackQueue.SavedError.exists { say(L("queue_name_exists")) }
		catch { say(L("queue_name_bad")) }
	}

	private func askLoad(_ q: PlaybackQueue.SavedQueue) {
		if PlaybackQueue.playing { say(L("queue_playing_save")); return }
		if queue.isEmpty { doLoad(q) } else { loading = q }
	}

	private func doLoad(_ q: PlaybackQueue.SavedQueue) {
		guard let rows = PlaybackQueue.loadNamed(saved, name: q.name) else { return }
		model.prefs.playbackQueue = rows
		model.revision += 1
		say(L("queue_loaded", q.name))
	}

	private func say(_ s: String) { status = s; announce(s) }
}
