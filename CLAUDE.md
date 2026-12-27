# JumpFolder — notes for agents

Menu bar helper for other apps' Open and Save dialogs: click a Finder window behind a dialog to take the dialog there, and a strip of folder buttons (Recent, Favorites, Finder Windows, Reveal) on the dialog's edge. Read `docs/BRIEF.md` before changing anything.

## Rules
- **Never name the reference app** (the paid dialog utility the brief mentions) anywhere: code, comments, commits, README, UI, tests. Call it "the reference app". Copy no code, resources or wording from it; behavior ideas only.
- US spelling in user-facing text. "Settings", never "Preferences".
- Coordinates: JumpFolderKit and Accessibility use global **top-left** coordinates. AppKit windows are bottom-left: convert with `EdgePanel.appKitRect`.
- Pure logic goes in `JumpFolderKit` with Swift Testing tests; AppKit/AX stays in the app target.
- Match the surrounding code: comment density, naming, the house helpers (`AppPresence`, `AppAppearance`, `MenuIcon.showIcon`, `Caption`).

## How dialogs look on macOS 27 (verified 2026-11-15)
- The Open/Save panel runs in `com.apple.appkit.xpc.openAndSavePanelService`, but AX shows it as a window of the host app with `AXIdentifier` `open-panel` (subrole AXStandardWindow); its children come from the service's pid. CGWindowList lists it under the host app, layer 0.
- File rows are `AXTextField`s with `AXURL` file-reference URLs (`file:///.file/id=…`); their parent is the current folder. The folder pop-up has identifier `where popup` (value wrapped in Unicode isolate marks).
- ⌘⇧G opens an `AXSheet` `GoToWindow` with `PathTextField`. Setting its AXValue shows the text but does not change the panel's own path (Return then does nothing), so `DialogNavigator` types the path as key events.
- `DialogNavigator` avoids that sheet (it flashes ~0.5 s, open plus close animation, even with every key sent at once): `FolderRoute` picks a start (here, ⌘↑ up to 2 levels in Open dialogs only, or ⇧⌘H/D/O/A/C, ⌥⌘L) and AXOpen's one folder row after another, checking the `where popup` title after each. Gotchas: (1) the list only gives rows on screen a URL, so long folders are paged with the scroll bar's AXValue; (2) after ⌘↑ the folder you came from stays selected and AXOpen opens the *selection*, so select the row (AXRow AXSelected) first; (3) right after a key the list may rebuild, so re-find the row on retry; (4) hidden folders (/tmp, /private, dot-folders) aren't listed: go straight to the sheet; (5) plan on symlink-resolved paths (Desktop in a cloud folder lists the cloud path).
- `HoverHint`: ring panel at `.normal` level ordered `.above` the Finder window's CG number (so the dialog still covers it), pill at `.popUpMenu`; both `ignoresMouseEvents`. Any click hit-test must drop JumpFolder's own windows first, or the ring wins the hit and the click goes to Finder. Finder windows' corner radius ≈ 24 pt on macOS 27.
- Sidebar starts (`SidebarPlaces`): sidebar rows carry only a name (cell has AXOpen, no URL); names map to Finder sidebar favorites (LSSharedFileList display names) and cloud drives (`~/Library/CloudStorage/OneDrive-Personal` shows as "OneDrive"). Routes through hidden folders (~/Library) are dropped, so cloud folders go via the sidebar instead of the sheet.
- Measure the sheet with `CGWindowListCopyWindowInfo` polling for new 460x345 windows of the host app, not by eye.
- Finder windows expose no folder through AX (`AXDocument` is nil): `FinderWindows` asks Finder over Apple Events and matches by bounds (AppleScript bounds are top-left, same as AX).
- JumpFolder's own Open dialogs go through `OwnPanel.choose`, never `runModal()` (a modal session blocks clicks on the bars). `DialogWatcher` looks at JumpFolder's own process only while one is up.

## Favorites and the Finder button
- `AppSettings.favorites` is All Apps; `appFavorites` is bundle id → list (`com.apple.finder` for the toolbar button). Menus and the bar merge them with `Favorites.sections`.
- The toolbar button is a sandboxed Finder Sync extension (`Sources/JumpFolderFinder`, assembled and signed by `build_app.sh`). It reads the app's preferences through a read-only shared-preference exception (keys `favorites`, `appFavorites`, `folderHistory`) and sends choices as `jumpfolder://finder-go|finder-add|finder-edit` to `FinderButton`. Finder copies only titles, images and tags from its menu, so actions are looked up by tag.

## Build and test
- Unit tests: `swift test`
- Snapshots without touching the real app: `JUMPFOLDER_DATA_DIR=<scratch>/data JUMPFOLDER_SNAPSHOT=<scratch>/snaps "$(swift build --show-bin-path)/JumpFolder"` (debug build; `JUMPFOLDER_SNAPSHOT_PAGES=settings-dialogs,edge,…`).
- Signed app: `./build_app.sh` (Developer ID; keeps the Accessibility grant across rebuilds). Install: `./install.sh`.
- Debug hook (installed app launched with `open --env JUMPFOLDER_DEBUG=1 /Applications/JumpFolder.app`): post distributed notification `com.smanke.JumpFolder.debug` with object `dump:dialog`, `dump:edge`, `dump:finder`, `dump:menu`, `go:<path>`, `click:<x>,<y>`, `show:<Tab>`, `help:<topic>`; results in `~/Library/Logs/JumpFolder.log`.
- Beside the installed app: a Developer ID signed debug build opened with `APP_STORE=<scratch>/store JUMPFOLDER_DEBUG=1 JUMPFOLDER_DEBUG_WATCH=1` watches dialogs with its own settings and log (`<scratch>/store/JumpFolder.log`); `show:Folders` then `press:Add Folder…` opens its own dialog.
- Never capture the live screen; capture only your own test windows (`screencapture -x -o -l <CGWindowID>`). Only send keys or clicks after confirming the test app is frontmost.
- Drive the app with `jumpfolder` (the app binary; `jumpfolder help`). Commands live in `Sources/JumpFolder/Agent/AgentCommands.swift`.
