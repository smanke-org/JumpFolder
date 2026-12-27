import AppKit
import JumpFolderKit
import SwiftUI

/// Favorite folders (synced) and recent folders (this Mac).
struct FolderSettings: View {
    @Bindable var settings = AppSettings.shared
    @State private var selection: Favorite.ID?

    var body: some View {
        Form {
            Section("Favorite Folders") {
                HStack {
                    Picker("Show favorites for", selection: $settings.editedFavoritesApp) {
                        Text("All Apps").tag(String?.none)
                        Divider()
                        ForEach(apps, id: \.self) { Text(AppLabel.name(for: $0)).tag(String?.some($0)) }
                    }
                    Button("Other App…") { chooseApp() }
                }
                Caption(listNote)
                List(selection: $selection) {
                    ForEach(list) { $favorite in
                        FavoriteRow(favorite: $favorite)
                    }
                    .onMove { list.wrappedValue.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { list.wrappedValue.remove(atOffsets: $0) }
                }
                .frame(minHeight: 120)
                HStack {
                    Button("Add Folder…") { addFolders() }
                    Button("Remove") {
                        list.wrappedValue.removeAll { $0.id == selection }
                        selection = nil
                    }
                    .disabled(selection == nil)
                    Menu("Move To") {
                        if app != nil { Button("All Apps") { move(to: nil) } }
                        ForEach(apps.filter { $0 != app }, id: \.self) { id in
                            Button(AppLabel.name(for: id)) { move(to: id) }
                        }
                    }
                    .fixedSize()
                    .disabled(selection == nil)
                    Spacer()
                }
                Caption("Drag to reorder. Favorites follow you to your other Macs when settings sync is on.")
            }
            .onChange(of: settings.editedFavoritesApp) { selection = nil }
            .onChange(of: settings.favorites) { DialogWatcher.shared.settingsChanged() }
            .onChange(of: settings.appFavorites) { DialogWatcher.shared.settingsChanged() }
            FinderButtonSection()
            Section("Recent Folders") {
                Stepper(value: $settings.recentsLimit, in: FolderHistory.limitRange) {
                    Text("Remember \(settings.recentsLimit) folders")
                }
                HStack {
                    Text(settings.history.entries.isEmpty ? "No recent folders yet." : "\(settings.history.entries.count) remembered on this Mac.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Recent Folders") { settings.history.clear() }
                        .disabled(settings.history.entries.isEmpty)
                }
                Caption("A folder becomes recent when a dialog closes in it or JumpFolder takes a dialog there. Each app's last folder is listed first in that app's dialogs. Recent folders stay on this Mac.")
            }
        }
        .formStyle(.grouped)
    }

    private var app: String? { settings.editedFavoritesApp }

    private var list: Binding<[Favorite]> {
        let app = app
        return Binding { settings.favoriteList(app) } set: { settings.setFavoriteList($0, for: app) }
    }

    /// Finder, apps with favorites of their own, apps whose dialogs were used, and the one chosen.
    private var apps: [String] {
        var ids = Set(settings.appFavorites.keys).union(settings.history.lastByApp.keys)
        ids.insert(FinderButton.finderID)
        if let app { ids.insert(app) }
        return AppLabel.sorted(ids)
    }

    private var listNote: String {
        guard let app else { return "Shown in every app's Open and Save dialogs, below the app's own favorites." }
        if app == FinderButton.finderID { return "Shown first in the JumpFolder button in Finder's toolbar." }
        return "Shown only in \(AppLabel.name(for: app))'s Open and Save dialogs, above All Apps."
    }

    private func move(to other: String?) {
        guard let selection else { return }
        settings.moveFavorite(selection, from: app, to: other)
        self.selection = nil
    }

    private func chooseApp() {
        OwnPanel.choose { panel in
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.prompt = "Choose"
        } then: { urls in
            guard let url = urls.first, let id = Bundle(url: url)?.bundleIdentifier else { return }
            settings.editedFavoritesApp = id
        }
    }

    private func addFolders() {
        // The list showing now, even if another is picked while the dialog is up.
        let app = app
        OwnPanel.choose { panel in
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.prompt = "Add to Favorites"
        } then: { urls in
            for url in urls { settings.addFavorite(url.path, to: app) }
        }
    }
}

private struct FavoriteRow: View {
    @Binding var favorite: Favorite

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: favorite.path)).resizable().frame(width: 18, height: 18)
            TextField("Name", text: $favorite.name, prompt: Text(FolderPath.displayName(favorite.path)))
                .textFieldStyle(.plain)
                .frame(maxWidth: 180, alignment: .leading)
            Text(FolderPath.abbreviated(favorite.path))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(favorite.path)
        }
    }
}
