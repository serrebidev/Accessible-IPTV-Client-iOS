import SwiftUI
import IPTVCore

/// The recording playback queue: reorder, remove, play, stop after the current recording.
struct PlaybackQueueView: View {
	@EnvironmentObject private var model: AppModel
	@State private var status = ""

	private var queue: [PlaybackQueue.Entry] { model.prefs.playbackQueue }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Button(L("play_queue")) { model.startPlaybackQueue(); say(L("in_queue", queue.count)) }.buttonStyle(.bordered)
				Button(L("stop_after_current")) { PlaybackQueue.stopAfterCurrent = true; say(L("stop_after_current_set")) }.buttonStyle(.bordered)
			}
			StatusLine(text: status)
			Text(L("in_queue", queue.count)).font(.headline).accessibilityAddTraits(.isHeader)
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
		}
		.padding(.horizontal)
		.navigationTitle(L("playback_queue"))
		.onAppear { if queue.isEmpty { say(L("queue_empty")) } }
	}

	private func edit(_ index: Int, _ delta: Int?) {
		model.prefs.playbackQueue = PlaybackQueue.edit(queue, index: index, delta: delta)
		model.revision += 1
	}

	private func say(_ s: String) { status = s; announce(s) }
}
