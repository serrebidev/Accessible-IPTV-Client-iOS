import SwiftUI
import IPTVCore

/// Assign Programme Guide: pick the guide channel for one live channel, by
/// searching name or guide ID. "Use Automatic Matching" removes the assignment.
/// Rows are one focus stop, like every other list in the app.
struct AssignGuideView: View {
	let channelKey: String

	private struct GRow: Identifiable { let id: String; let name: String }

	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var query = ""
	@State private var all: [GRow] = []
	@State private var shown: [GRow] = []
	@State private var channel: Channel?
	@State private var current = ""
	@State private var searchTask: Task<Void, Never>?

	private var library: Library { model.library }
	private var prefs: Prefs { model.prefs }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text(L("assigned_guide_is", current)).font(.headline).accessibilityAddTraits(.isHeader)
			TextField(L("search_guide_channels"), text: $query, prompt: Text(L("search_guide_channels")))
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
				.submitLabel(.search)
				.accessibilityLabel(L("search_guide_channels"))
			Button { assign("") } label: {
				RowLabel(line1: L("use_automatic_matching"), line2: "")
			}
			.row(L("use_automatic_matching"), actions: [])
			List {
				ForEach(shown) { g in
					Button { assign(g.id) } label: {
						RowLabel(line1: g.name, line2: g.id)
					}
					.row("\(g.name), \(g.id)", actions: [])
				}
			}
			.listStyle(.plain)
			.accessibilityLabel(L("channels"))
		}
		.padding(.horizontal)
		.navigationTitle(L("assign_guide"))
		.task {
			guard let ch = library.channel(channelKey) else { return }
			channel = ch
			current = GuideAssign.assigned(prefs.epgOverrides, ch) ?? L("use_automatic_matching")
			let epg = library.epg
			all = await Task.detached { epg.guideChannels() }.value.map { GRow(id: $0.id, name: $0.name) }
			shown = all
			model.setStatus(all.isEmpty ? L("no_guide") : P("channel_count", all.count))
		}
		.onChange(of: query) { _, q in
			searchTask?.cancel()
			searchTask = Task {
				try? await Task.sleep(nanoseconds: 300_000_000)
				guard !Task.isCancelled else { return }
				shown = GuideAssign.filter(all.map { (id: $0.id, name: $0.name) }, q).map { GRow(id: $0.id, name: $0.name) }
			}
		}
	}

	private func assign(_ guideId: String) {
		guard let ch = channel else { return }
		library.assignGuide(ch, guideId)
		if guideId.isEmpty {
			model.setStatus(L("guide_auto"))
		} else {
			let picked = all.first { $0.id == guideId }
			model.setStatus(L("guide_assigned", picked.map { "\($0.name) [\($0.id)]" } ?? guideId))
		}
		dismiss()
	}
}
