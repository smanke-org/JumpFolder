import AppKit
import FinderSync
import JumpFolderKit
import SwiftUI

/// The app's side of the button in Finder's toolbar. The button is a Finder Sync extension
/// (Sources/JumpFolderFinder) that shows the menu and sends each choice here as a URL.
@MainActor
enum FinderButton {
    nonisolated static let finderID = "com.apple.finder"

    /// `finder-go?path=…[&new=1]`, `finder-add?path=…&list=finder|all` and `finder-edit`.
    static func handle(_ action: String, url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in query.first { $0.name == name }?.value }
        if action == "finder-edit" {
            AppSettings.shared.editedFavoritesApp = finderID
            SettingsWindow.shared.show(tab: "Folders")
            return
        }
        let path = FolderPath.normalized(value("path") ?? "")
        guard FolderMenus.exists(path) else {
            Diagnostics.note("finder button: no folder at \(path)")
            NSSound.beep()
            return
        }
        if action == "finder-add" {
            AppSettings.shared.addFavorite(path, to: value("list") == "finder" ? finderID : nil)
            DialogWatcher.shared.settingsChanged()
        } else {
            FinderWindows.show(path, inNewWindow: value("new") == "1")
        }
    }
}

/// Settings › Folders: whether the button is on, and how to turn it on and place it.
struct FinderButtonSection: View {
    @State private var isOn = FIFinderSyncController.isExtensionEnabled

    var body: some View {
        Section("Finder Toolbar Button") {
            HStack {
                Text(isOn ? "The JumpFolder button is on." : "The JumpFolder button is off.")
                Spacer()
                Button(isOn ? "Extension Settings…" : "Turn On…") { FIFinderSyncController.showExtensionManagementInterface() }
            }
            Caption(isOn
                ? "Don't see the star in Finder's toolbar? In Finder, choose View › Customize Toolbar and drag JumpFolder into it. Choosing a folder takes that window there; hold Option for a new window."
                : "Adds a star to Finder's toolbar with your Finder favorites, All Apps favorites and recent folders. In System Settings, turn on JumpFolder under Finder extensions.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isOn = FIFinderSyncController.isExtensionEnabled
        }
    }
}
