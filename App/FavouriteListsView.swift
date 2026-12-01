import SwiftUI
import IPTVCore
import UniformTypeIdentifiers

/// Named favourite lists: create, rename, delete, open, export and import
/// (no URLs or logins leave the device).
struct FavouriteListsView: View {
	@EnvironmentObject private var model: AppModel
	@State private var status = ""
	@State private var naming: FavNaming?
	@State private var nameText = ""
	@State private var deleting: FavouriteLists.FavList?
	@State private var importing = false
	@State private var exportDoc: ShareDoc?
	@AccessibilityFocusState private var headingFocus: Bool

	struct FavNaming: Identifiable { let id = UUID(); var existing: FavouriteLists.FavList? }

	private var lists: [FavouriteLists.FavList] { model.prefs.favouriteLists }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Button(L("add_list")) { nameText = ""; naming = FavNaming(existing: nil) }.buttonStyle(.bordered)
				#if !os(tvOS)
				Button(L("import_list")) { importing = true }.buttonStyle(.bordered)
				#endif
			}
			StatusLine(text: status)
			Text(L("favourite_lists_count", lists.count)).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocus)
			List {
				ForEach(lists, id: \.id) { l in
					let line2 = L("list_channels_count", l.entries.count)
					Button { model.path.append(.favList(l.id)) } label: { RowLabel(line1: l.name, line2: line2) }
						.row("\(l.name), \(line2)", actions: [
							RowAction(L("open_list")) { model.path.append(.favList(l.id)) },
							RowAction(L("rename_list")) { nameText = l.name; naming = FavNaming(existing: l) },
							RowAction(L("export_list")) { export(l) },
							RowAction(L("delete_list")) { deleting = l },
						])
				}
			}
			.listStyle(.plain)
		}
		.padding(.horizontal)
		.navigationTitle(L("favourite_lists"))
		.onAppear { if lists.isEmpty { say(L("no_favourite_lists")) } }
		.alert(naming?.existing == nil ? L("add_list") : L("rename_list"), isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
			TextField(L("list_name_hint"), text: $nameText, prompt: Text(L("list_name_hint")))
				.accessibilityLabel(L("list_name_hint"))
			Button(L("ok")) { saveName(); headingFocus = true }
			Button(L("cancel"), role: .cancel) { naming = nil; headingFocus = true }
		}
		.alert(L("delete_list"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { l in
			Button(L("delete"), role: .destructive) {
				model.prefs.favouriteLists = lists.filter { $0.id != l.id }
				model.revision += 1
				headingFocus = true
			}
			Button(L("cancel"), role: .cancel) { headingFocus = true }
		} message: { l in Text(l.name) }
		#if !os(tvOS)
		.fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
			if case .success(let url) = result { readImport(url) }
		}
		.sheet(item: $exportDoc) { doc in ActivityShareSheet(items: [doc.url]) }
		#endif
	}

	private func saveName() {
		defer { naming = nil }
		if let existing = naming?.existing {
			do {
				let name = try FavouriteLists.cleanName(nameText)
				guard !lists.contains(where: { $0.id != existing.id && $0.name.lowercased() == name.lowercased() }) else { say(L("name_exists")); return }
				model.prefs.favouriteLists = lists.map { $0.id == existing.id ? FavouriteLists.FavList(id: $0.id, name: name, entries: $0.entries) : $0 }
				model.revision += 1
			} catch { say(L("list_name_invalid")) }
		} else {
			guard lists.count < FavouriteLists.maxLists else { say(L("list_limit")); return }
			do {
				model.prefs.favouriteLists = try FavouriteLists.create(lists, name: nameText)
				model.revision += 1
			} catch FavouriteLists.ListError.nameExists { say(L("name_exists")) }
			catch { say(L("list_name_invalid")) }
		}
	}

	private func export(_ l: FavouriteLists.FavList) {
		#if !os(tvOS)
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("favourites.json")
		try? FavouriteLists.exportJson(l, channels: model.library.channels).write(to: url, atomically: true, encoding: .utf8)
		exportDoc = ShareDoc(url: url)
		say(L("list_exported"))
		#endif
	}

	private func readImport(_ url: URL) {
		guard url.startAccessingSecurityScopedResource() else { say(L("import_failed")); return }
		defer { url.stopAccessingSecurityScopedResource() }
		guard let text = try? String(contentsOf: url, encoding: .utf8),
		      let imported = try? FavouriteLists.parseExport(text) else { say(L("import_failed")); return }
		do {
			var created = try FavouriteLists.create(lists, name: imported.name)
			let newId = created[created.count - 1].id
			let entries = FavouriteLists.matchImported(imported.entries, channels: model.library.channels)
			created = created.map { $0.id == newId ? FavouriteLists.FavList(id: $0.id, name: $0.name, entries: entries) : $0 }
			model.prefs.favouriteLists = created
			model.revision += 1
			say(L("list_imported", imported.name))
		} catch { say(L("import_failed")) }
	}

	private func say(_ s: String) { status = s; announce(s) }
}

struct ShareDoc: Identifiable { let id = UUID(); let url: URL }

/// One named list's channels, in order. Missing channels stay listed, unavailable,
/// and can be relinked to a replacement channel.
struct FavListChannelsView: View {
	@EnvironmentObject private var model: AppModel
	let listId: String
	@State private var status = ""
	@State private var relinking: FavouriteLists.Entry?

	private var list: FavouriteLists.FavList? { model.prefs.favouriteLists.first { $0.id == listId } }

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			StatusLine(text: status)
			let resolved = list.map { FavouriteLists.resolve($0, channels: model.library.channels) } ?? []
			Text(L("list_channels_count", resolved.count)).font(.headline).accessibilityAddTraits(.isHeader)
			List {
				ForEach(resolved, id: \.0.key) { entry, ch in
					let name = entry.name.isEmpty ? (ch?.name ?? "") : entry.name
					let line2 = ch == nil ? L("unavailable_channel") : (ch?.group ?? "")
					Button {
						if let ch { model.open(ch) } else { say(L("unavailable_channel")) }
					} label: { RowLabel(line1: name, line2: line2) }
						.row("\(name), \(line2)", actions: actions(entry, ch: ch))
				}
			}
			.listStyle(.plain)
		}
		.padding(.horizontal)
		.navigationTitle(list?.name ?? L("favourite_lists"))
		.onAppear { if (list?.entries ?? []).isEmpty { say(L("list_empty")) } }
		.sheet(item: Binding(get: { relinking.map { RelinkTarget(entry: $0) } }, set: { relinking = $0?.entry })) { target in
			RelinkPicker(entry: target.entry) { ch in
				do {
					model.prefs.favouriteLists = try FavouriteLists.relink(model.prefs.favouriteLists, id: listId, oldKey: target.entry.key, ch: ch)
					model.revision += 1
				} catch { say(L("already_in_list")) }
				relinking = nil
			}
		}
	}

	private func actions(_ entry: FavouriteLists.Entry, ch: Channel?) -> [RowAction] {
		var out = [
			RowAction(L("move_up")) { model.prefs.favouriteLists = FavouriteLists.move(model.prefs.favouriteLists, id: listId, key: entry.key, delta: -1); model.revision += 1 },
			RowAction(L("move_down")) { model.prefs.favouriteLists = FavouriteLists.move(model.prefs.favouriteLists, id: listId, key: entry.key, delta: 1); model.revision += 1 },
			RowAction(L("remove_from_list")) { model.prefs.favouriteLists = FavouriteLists.removeEntry(model.prefs.favouriteLists, id: listId, key: entry.key); model.revision += 1 },
		]
		if ch == nil { out.append(RowAction(L("relink")) { relinking = entry }) }
		return out
	}

	private func say(_ s: String) { status = s; announce(s) }
}

struct RelinkTarget: Identifiable { let entry: FavouriteLists.Entry; var id: String { entry.key } }

/// Picks the replacement channel for a missing list entry.
struct RelinkPicker: View {
	@EnvironmentObject private var model: AppModel
	let entry: FavouriteLists.Entry
	let pick: (Channel) -> Void
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		NavigationStack {
			List {
				ForEach(model.library.channels.filter { $0.isLive }, id: \.key) { ch in
					Button(ch.name) { pick(ch); dismiss() }
						.row(ch.name, actions: [])
				}
			}
			.listStyle(.plain)
			.navigationTitle(L("relink"))
		}
	}
}
