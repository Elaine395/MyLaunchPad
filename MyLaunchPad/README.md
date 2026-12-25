# MyLaunchPad (macOS 13+)

SwiftUI + AppKit virtual-folder application launcher. It never edits Spotlight, Launchpad, or actual `.app` bundles.

This is an independent, unofficial project. It is not affiliated with, sponsored, authorized, or endorsed by Apple Inc. See the [repository README](../README.md) for development provenance, third-party resource notices, and publication guidance. The source, documentation, and project-created icon assets are available under the [MIT License](LICENSE); this does not license Apple resources, third-party application icons, or trademarks.

## Run

1. Install Xcode (full Xcode, not just Command Line Tools).
2. Double-click `Package.swift` to open the package in Xcode (or File > Open and choose the `MyLaunchPad` directory).
3. Set the run destination to **My Mac** and scheme to **MyLaunchPad**.
4. Press **Command-R** to build and run. If prompted, trust the package.

Or, from Terminal on a Mac with Xcode's developer tools selected:

```sh
cd /path/to/MyLaunchPad
swift run MyLaunchPad
```

## Standalone macOS app (Dock)

Run `bash Scripts/package-app.sh` from this directory. This builds the Release executable, adds an icon and bundle metadata, applies a local ad-hoc signature, and exports:

- `dist/MyLaunchPad.app` — standalone application for this Mac's architecture.
- `dist/MyLaunchPad.zip` — zipped application bundle.

Move `MyLaunchPad.app` into Applications, then double-click to launch it. Right-click its Dock icon and choose **Options > Keep in Dock**. You can quit Xcode; the app runs independently. Your existing categories remain in `~/Library/Application Support/MyLaunchPad/layout.json`.

To update the exported app after changing the source, quit MyLaunchPad and run the packaging script again, then replace the copy in Applications. The local signature is intended for your own Mac; distribution to other users would need a separate signing/notarization workflow.

## Appearance

On macOS 15 and later, the window uses a single native ultra-thin material so desktop/window colors blur through without stacking gray backdrops. On macOS 26 the material remains active when the window loses focus. macOS 13–14 use an AppKit behind-window material fallback. Only the backdrop is translucent; labels and app icons retain full opacity. Native materials follow macOS appearance and accessibility settings. Background views do not receive pointer events, preserving selection and drag handling.

The exported app icon uses a pale lavender base, a violet search field, and six pastel tiles in coordinating lavender, lilac, periwinkle, and mist blue. Its editable drawing source is `Scripts/make-icon.swift`; `Packaging/AppIcon-preview.png` is a preview. Running the packaging script regenerates all icon sizes and embeds the icon in the app bundle.

## Use

- Applications found in `/Applications`, `/System/Applications` and `~/Applications` are indexed in the background at startup. Later launches immediately show the previous index while checking for changes. Returning to the window only scans again after 30 seconds; the refresh button always requests a scan. Newly discovered apps appear in **未分类**.
- Right-click the blank area in the sidebar and choose **新建文件夹** to create a virtual folder.
- Right-click an app > **移动到** > choose a folder (or **未分类** to remove its assignment).
- Right-click a folder in the sidebar to create a child folder, rename it, or delete it. Use the disclosure arrows to expand or collapse nested folders. Deleting a folder also deletes its descendants and returns all their apps to **未分类**.
- Each folder shows its immediate child folders followed by directly assigned apps. Child folder icons preview up to nine apps from their category subtree; empty folders show a folder icon. Single-click a folder tile to select it and double-click to enter it. Folder tiles support the same context menu and accept app/folder drops.
- All Apps, Uncategorized, search results, category app lists, and category thumbnails use `localizedStandardCompare` name ordering. The app move menu and current category title show full folder paths. Existing categories load as root folders.
- Single-click an application to select it; Command-click to add or remove individual apps from the selection. Double-click to launch an app. Selected apps are highlighted.
- Hover over an app to view its name, version, build number, Bundle ID, and installation path.
- Click empty space in the content grid (including gaps between tiles) to clear app and folder tile selection.
- Choose **移动到 > 新建…** to name a new category and move the selected apps into it. In Uncategorized this creates a root folder; inside a category it creates a child folder. Cancelling leaves categories and app assignments unchanged.
- Right-click a selected app to move all selected apps to a category or reveal them together in Finder. Right-clicking an unselected app applies the menu action only to that app.
- Drag an app (or a selected group of apps) onto a sidebar folder to classify it. Drop onto **未分类** to remove its category.
- Drag a sidebar folder onto the middle of another folder to make it a child. Drop near the top or bottom edge to place it before or after that folder as a sibling; a blue line shows the insertion position. Drop on **拖到此处移为顶层分类** to move it to the end of the root level.
- Hover over the middle of a collapsed folder for 0.7 seconds while dragging to expand its children. Leaving the target cancels pending expansion. Folders cannot be moved into themselves or their descendants.
- Native macOS dragging supports mouse dragging and system-enabled three-finger dragging. Enable three-finger dragging in System Settings > Accessibility > Pointer Control > Trackpad Options > Use trackpad for dragging > Three Finger Drag.
- Press refresh to scan manually.
- Close the last window with the red close button to quit MyLaunchPad completely.
- Layout persists in `~/Library/Application Support/MyLaunchPad/layout.json` (back up this file to preserve your categories).

## Startup performance

- A rebuildable `app-index.json` beside `layout.json` caches the app list and version information. The first launch builds it; later launches show the saved list before background scanning finishes. Missing or corrupt index data falls back to scanning and does not remove categories.
- App tiles, category thumbnails, and drag previews share an in-memory icon cache (up to 256 icons). Version information is read during the background scan instead of every view redraw.
- Category thumbnails, filtered application lists, and sidebar rows are cached and invalidated when their inputs change. Folder ID lookups use an index. Application ordering is computed during the background refresh, and cached application data is sorted when loaded.
- Unchanged background scans do not rewrite the category file. Index and category writes use serial utility queues. Pending category writes are drained before layout reloads and normal app termination.
- For everyday use without Xcode's build/debug startup overhead, build with `swift build -c release` and run the resulting executable.

## MVP limitations

- Standard installation roots only; apps installed in custom paths or on external disks are not indexed.
- Apps sharing a Bundle ID are displayed as one entry, preferring `/Applications` over system and user directories.
- An app removed from one of the indexed roots is removed from the index on the next successful scan. In unusual cases a directory read failure could make apps disappear; keep a backup of layout.json.
- Folder membership persists; app lists use name ordering. A legacy app-order field is retained for file compatibility but is no longer used to order the UI.
- This is a normal macOS window, not the legacy fullscreen Launchpad overlay. No touchpad gesture or background agent yet.
- UI labels are currently Chinese.
## Validation

Run `swift test` to check classification persistence, name ordering, folder hierarchy, batch selection/moves, hover expansion/cancellation, sequential saves, save error reporting, and isolated drag feedback. Unit tests do not replace manual interaction testing or measure end-to-end performance.

Drag handling uses AppKit mouse events across the app's own window, including mouse release at the destination. Escape, releasing outside a valid target, or deactivating the window cancels the drag. Sidebar row controls use full-row native hit areas; the drag preview does not intercept targets.

For manual UI checks without changing your saved categories, a Debug build accepts `MYLAUNCHPAD_TEST_LAYOUT_PATH=/tmp/mylaunchpad-test/layout.json`. Release builds always use the normal saved layout. Verify moving an app from Uncategorized to a sidebar folder, dragging selected apps together, nesting/reordering/un-nesting folders, hovering over a collapsed folder, and the app/folder context menus.
