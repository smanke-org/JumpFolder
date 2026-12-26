import AppKit
import JumpFolderKit

/// The folder lists shown beside a dialog, in the menu bar menu and by the shortcuts.
/// Picking a folder takes the dialog in front there; with no dialog open, it opens the
/// folder in Finder.
@MainActor
enum FolderMenus {
    private final class Target: NSObject {
        @MainActor @objc func pick(_ item: NSMenuItem) {
            guard let path = item.representedObject as? String else { return }
            FolderMenus.open(path)
        }
        @MainActor @objc func clearRecents() { AppSettings.shared.history.clear() }
        @MainActor @objc func addFavorite(_ item: NSMenuItem) {
            guard let new = item.representedObject as? NewFavorite else { return }
            AppSettings.shared.addFavorite(new.folder, to: new.app)
            DialogWatcher.shared.settingsChanged()
        }
        @MainActor @objc func editFavorites(_ item: NSMenuItem) {
            AppSettings.shared.editedFavoritesApp = item.representedObject as? String
            SettingsWindow.shared.show(tab: "Folders")
        }
    }

    /// A folder to add, and the app whose list gets it (nil: All Apps).
    private struct NewFavorite {
        let folder: String
        let app: String?
    }

    private static let target = Target()

    static func open(_ path: String) {
        if DialogWatcher.shared.dialog != nil {
            DialogNavigator.go(to: path)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
        }
    }

    static func exists(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    static func folderItem(_ path: String, title: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title ?? FileManager.default.displayName(atPath: path),
                              action: #selector(Target.pick(_:)), keyEquivalent: "")
        item.target = target
        item.representedObject = path
        item.toolTip = FolderPath.abbreviated(path)
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 16, height: 16)
        item.showIcon(icon)
        return item
    }

    private static func note(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// Recent folders: the app's own first, then every app's.
    static func recentsMenu(for app: FileDialog?) -> NSMenu {
        let menu = NSMenu(title: "Recent Folders")
        menu.autoenablesItems = false
        let history = AppSettings.shared.history
        let own = history.ownRecent(for: app?.bundleID, count: 10, exists: exists)
        let all = history.paths.filter { !own.contains($0) && exists($0) }
        let titles = distinctTitles(own + all)
        if let app, !own.isEmpty {
            menu.addItem(note("In \(app.appName)"))
            for path in own { menu.addItem(folderItem(path, title: titles[path])) }
            if !all.isEmpty {
                menu.addItem(.separator())
                menu.addItem(note("All Apps"))
            }
        }
        if own.isEmpty, all.isEmpty {
            menu.addItem(note("No recent folders yet"))
        }
        for path in all { menu.addItem(folderItem(path, title: titles[path])) }
        menu.addItem(.separator())
        let clear = menu.addItem(withTitle: "Clear Recent Folders", action: #selector(Target.clearRecents), keyEquivalent: "")
        clear.target = target
        clear.isEnabled = !history.entries.isEmpty
        return menu
    }

    /// Folder names, with the enclosing folder's name added where two share a name
    /// ("JumpFolder — Sources").
    static func distinctTitles(_ paths: [String]) -> [String: String] {
        let names = paths.map { FileManager.default.displayName(atPath: $0) }
        var counts: [String: Int] = [:]
        names.forEach { counts[$0, default: 0] += 1 }
        var titles: [String: String] = [:]
        for (path, name) in zip(paths, names) {
            let parent = FileManager.default.displayName(atPath: (path as NSString).deletingLastPathComponent)
            titles[path] = counts[name, default: 0] > 1 ? "\(name) — \(parent)" : name
        }
        return titles
    }

    /// Everything the bottom bar draws its folders from, for its More button.
    static func sourceMenu(_ source: BarSource) -> NSMenu {
        let app = DialogWatcher.shared.dialog
        switch source {
        case .favorites: return favoritesMenu(for: app, currentFolder: DialogWatcher.shared.currentFolder)
        case .recent: return recentsMenu(for: app)
        case .mostUsed:
            let menu = NSMenu(title: "Most Used Folders")
            menu.autoenablesItems = false
            let paths = AppSettings.shared.history.mostUsed(for: app?.bundleID, count: 15, exists: exists)
            if let app { menu.addItem(note("Most Used in \(app.appName)")) }
            if paths.isEmpty { menu.addItem(note("No folders yet")) }
            for path in paths { menu.addItem(folderItem(path)) }
            return menu
        }
    }

    /// Favorite folders: the app's own first, then All Apps. Without an app (the menu bar
    /// menu), All Apps and then a submenu for each app that has its own.
    static func favoritesMenu(for app: FileDialog?, currentFolder: String?) -> NSMenu {
        let menu = NSMenu(title: "Favorite Folders")
        menu.autoenablesItems = false
        let settings = AppSettings.shared
        let own = app?.bundleID.map { settings.favoriteList($0) } ?? []
        let lists = Favorites.sections(own: own, all: settings.favorites)
        if let app, !lists.own.isEmpty {
            menu.addItem(note("In \(app.appName)"))
            lists.own.forEach { menu.addItem(favoriteItem($0)) }
            if !lists.all.isEmpty {
                menu.addItem(.separator())
                menu.addItem(note("All Apps"))
            }
        }
        lists.all.forEach { menu.addItem(favoriteItem($0)) }
        if app == nil, !settings.appFavorites.isEmpty {
            if !lists.all.isEmpty { menu.addItem(.separator()) }
            for id in AppLabel.sorted(settings.appFavorites.keys) {
                let submenu = NSMenu(title: AppLabel.name(for: id))
                submenu.autoenablesItems = false
                settings.favoriteList(id).forEach { submenu.addItem(favoriteItem($0)) }
                let item = menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "")
                item.submenu = submenu
            }
        }
        if menu.items.isEmpty { menu.addItem(note("No favorites yet")) }
        menu.addItem(.separator())
        if let folder = currentFolder {
            let name = FileManager.default.displayName(atPath: folder)
            if let app, let id = app.bundleID, !own.contains(where: { $0.path == folder }) {
                menu.addItem(addItem("Add “\(name)” to \(app.appName) Favorites", folder: folder, app: id))
            }
            if !settings.favorites.contains(where: { $0.path == folder }) {
                menu.addItem(addItem("Add “\(name)” to All Apps Favorites", folder: folder, app: nil))
            }
        }
        let edit = menu.addItem(withTitle: "Edit Favorites…", action: #selector(Target.editFavorites(_:)), keyEquivalent: "")
        edit.target = target
        // The list the menu showed first.
        edit.representedObject = own.isEmpty ? nil : app?.bundleID
        return menu
    }

    private static func favoriteItem(_ favorite: Favorite) -> NSMenuItem {
        let item = folderItem(favorite.path, title: favorite.displayName)
        item.isEnabled = exists(favorite.path)
        return item
    }

    private static func addItem(_ title: String, folder: String, app: String?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(Target.addFavorite(_:)), keyEquivalent: "")
        item.target = target
        item.representedObject = NewFavorite(folder: folder, app: app)
        item.showIcon("star.badge.plus")
        return item
    }

    /// Finder's open windows, front to back. Asks Finder first, so it calls back.
    static func finderWindowsMenu(_ done: @escaping @MainActor (NSMenu) -> Void) {
        FinderWindows.list { windows, error in
            let menu = NSMenu(title: "Finder Windows")
            menu.autoenablesItems = false
            var seen = Set<String>()
            for window in windows where !window.path.isEmpty && seen.insert(window.path).inserted {
                menu.addItem(folderItem(window.path, title: window.name))
            }
            if menu.items.isEmpty {
                menu.addItem(note(error ?? "No Finder windows open"))
            }
            done(menu)
        }
    }

    /// Shows the dialog's folder in Finder.
    static func reveal(_ path: String?) {
        guard let path, exists(path) else {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }
}
