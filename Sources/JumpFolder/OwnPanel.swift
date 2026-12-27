import AppKit

/// JumpFolder's own Open dialogs (Add Folder…, Other App…, Add App…). They run without a modal
/// session, so the folder bars stay clickable and `DialogWatcher` can treat them like any
/// other app's dialog.
@MainActor
enum OwnPanel {
    private static var current: NSOpenPanel?

    /// The watcher looks at JumpFolder's own windows only while one of these is up.
    static var isOpen: Bool { current != nil }

    /// Shows the panel and passes on what was chosen; nothing happens on Cancel. One at a time:
    /// asking again brings the open one forward.
    static func choose(_ setUp: (NSOpenPanel) -> Void, then done: @escaping @MainActor ([URL]) -> Void) {
        if let current {
            current.makeKeyAndOrderFront(nil)
            return
        }
        let panel = NSOpenPanel()
        setUp(panel)
        current = panel
        panel.begin { response in
            current = nil
            if response == .OK { done(panel.urls) }
        }
    }
}
