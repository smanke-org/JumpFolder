import AppKit
import FinderSync
import JumpFolderKit

/// JumpFolder's button in Finder's toolbar: Finder's own favorites, the All Apps ones and
/// recent folders. The extension is sandboxed, so it only reads the lists (from the app's
/// preferences, see FinderButton.entitlements) and hands each choice to the app as a
/// `jumpfolder://finder-…` URL, which also starts the app when it isn't running.
@objc(FinderButtonExtension)
final class FinderButtonExtension: FIFinderSync {
    private static let appID = "com.smanke.JumpFolder"
    private static let finderID = "com.apple.finder"

    /// What each menu item does, by its tag: Finder shows a copy of the menu that keeps only
    /// titles, images and tags.
    private var links: [URL] = []

    override init() {
        super.init()
        // Finder only tells the extension which folder a window shows inside these folders.
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override var toolbarItemName: String { "JumpFolder" }
    override var toolbarItemToolTip: String { "Go to a JumpFolder favorite" }
    override var toolbarItemImage: NSImage {
        let image = NSImage(systemSymbolName: "star", accessibilityDescription: "JumpFolder Favorites") ?? NSImage()
        image.isTemplate = true
        return image
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .toolbarItemMenu else { return nil }
        links = []
        let defaults = UserDefaults(suiteName: Self.appID)
        let read = { (key: String) in defaults?.data(forKey: key) ?? Data() }
        let decoder = JSONDecoder()
        let all = (try? decoder.decode([Favorite].self, from: read("favorites"))) ?? []
        let own = (try? decoder.decode([String: [Favorite]].self, from: read("appFavorites")))?[Self.finderID] ?? []
        let history = (try? decoder.decode(FolderHistory.self, from: read("folderHistory"))) ?? FolderHistory()

        let menu = NSMenu(title: "JumpFolder")
        menu.autoenablesItems = false
        let lists = Favorites.sections(own: own, all: all)
        if !lists.own.isEmpty {
            menu.addItem(note("In Finder"))
            lists.own.forEach { menu.addItem(folderItem($0.path, title: $0.displayName)) }
            if !lists.all.isEmpty {
                menu.addItem(.separator())
                menu.addItem(note("All Apps"))
            }
        }
        lists.all.forEach { menu.addItem(folderItem($0.path, title: $0.displayName)) }
        if menu.items.isEmpty { menu.addItem(note("No favorites yet")) }

        let recents = history.paths.prefix(10)
        if !recents.isEmpty {
            menu.addItem(.separator())
            let item = NSMenuItem(title: "Recent Folders", action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: item.title)
            submenu.autoenablesItems = false
            recents.forEach { submenu.addItem(folderItem($0, title: FolderPath.displayName($0))) }
            item.submenu = submenu
            menu.addItem(item)
        }

        menu.addItem(.separator())
        if let folder = FIFinderSyncController.default().targetedURL().map({ FolderPath.normalized($0.path) }), !folder.isEmpty {
            let name = FolderPath.displayName(folder)
            if !own.contains(where: { $0.path == folder }) {
                menu.addItem(item("Add “\(name)” to Finder Favorites", "finder-add", ["path": folder, "list": "finder"]))
            }
            if !all.contains(where: { $0.path == folder }) {
                menu.addItem(item("Add “\(name)” to All Apps Favorites", "finder-add", ["path": folder, "list": "all"]))
            }
        }
        menu.addItem(item("Edit Favorites…", "finder-edit"))
        return menu
    }

    private func note(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func folderItem(_ path: String, title: String) -> NSMenuItem {
        let item = item(title, "finder-go", ["path": path])
        let icon = NSWorkspace.shared.icon(for: .folder)
        icon.size = NSSize(width: 16, height: 16)
        item.image = icon
        return item
    }

    private func item(_ title: String, _ action: String, _ query: [String: String] = [:]) -> NSMenuItem {
        var link = URLComponents()
        link.scheme = "jumpfolder"
        link.host = action
        if !query.isEmpty { link.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.tag = links.count
        if let url = link.url { links.append(url) }
        return item
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard links.indices.contains(item.tag) else { return }
        var url = links[item.tag]
        // Option: a new window instead of this one.
        if url.host() == "finder-go", NSEvent.modifierFlags.contains(.option) {
            url.append(queryItems: [URLQueryItem(name: "new", value: "1")])
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(url, configuration: configuration) { _, error in
            if let error { NSLog("JumpFolder button: %@", error.localizedDescription) }
        }
    }
}
