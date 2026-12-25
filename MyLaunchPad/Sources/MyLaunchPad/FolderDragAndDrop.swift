import AppKit
import SwiftUI

enum LauncherDrag {
    case apps([InstalledApp])
    case folder(UUID)
}

enum FolderDropPosition {
    case before, inside, after
}

@MainActor
final class DropFeedbackState: ObservableObject {
    @Published var highlight: FolderDropHighlight?
}

struct FolderDropHighlight: Equatable {
    let folderID: UUID?
    let position: FolderDropPosition
    var isRoot = false
}

enum LauncherSurfaceKind {
    case app(InstalledApp)
    case folder(UUID)
    case folderTile(UUID)
    case uncategorized
    case root
    case blank
}

struct LauncherDragSurface: NSViewRepresentable {
    let store: LaunchpadStore
    let kind: LauncherSurfaceKind
    var disclosureX: CGFloat? = nil
    var newFolder: (() -> Void)? = nil
    var renameFolder: (() -> Void)? = nil
    var deleteFolder: (() -> Void)? = nil

    func makeNSView(context: Context) -> LauncherDragView {
        LauncherDragView(store: store, kind: kind)
    }

    func updateNSView(_ view: LauncherDragView, context: Context) {
        view.store = store
        view.kind = kind
        view.disclosureX = disclosureX
        view.newFolder = newFolder
        view.renameFolder = renameFolder
        view.deleteFolder = deleteFolder
    }
}

final class LauncherMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("Not used") }
    @objc private func invoke() { handler() }
}

final class LauncherDragView: NSView {
    private static let surfaces = NSHashTable<LauncherDragView>.weakObjects()
    var store: LaunchpadStore
    var kind: LauncherSurfaceKind
    var disclosureX: CGFloat?
    var newFolder: (() -> Void)?
    var renameFolder: (() -> Void)?
    var deleteFolder: (() -> Void)?
    private var mouseDownPoint: NSPoint?
    private var isDragging = false
    private var preview: LauncherDragPreview?
    private var resignObserver: NSObjectProtocol?
    private var dragEventMonitor: Any?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(store: LaunchpadStore, kind: LauncherSurfaceKind) {
        self.store = store
        self.kind = kind
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if let window, resignObserver == nil {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main
            ) { [weak self] _ in self?.finishDrag() }
        }
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        isDragging = false
        if let dragEventMonitor { NSEvent.removeMonitor(dragEventMonitor) }
        // Keep tracking the original source when the pointer crosses SwiftUI hosting views.
        dragEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .leftMouseDragged: self.mouseDragged(with: event); return nil
            case .leftMouseUp: self.mouseUp(with: event); return nil
            case .keyDown where event.keyCode == 53: self.finishDrag(); return nil
            default: return event
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        if isDragging {
            updateDrag(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
        let image: NSImage
        let title: String
        switch kind {
        case .app(let app):
            let selected = store.contextApps(for: app)
            if !store.selectedAppIDs.contains(app.id) { store.select(app) }
            store.draggedItems = .apps(selected)
            image = AppIconCache.shared.icon(for: app)
            title = selected.count > 1 ? "\(selected.count) 个应用" : app.name
        case .folder(let id), .folderTile(let id):
            guard let folder = store.folders.first(where: { $0.id == id }) else { return }
            store.draggedItems = .folder(id)
            image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil) ?? NSImage()
            title = folder.name
        default: return
        }
        store.endDropHover()
        isDragging = true
        let size = NSSize(width: 160, height: 40)
        let imagePreview = NSImage(size: size, flipped: false) { rect in
            NSColor.windowBackgroundColor.withAlphaComponent(0.95).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            image.draw(in: NSRect(x: 6, y: 6, width: 28, height: 28))
            (title as NSString).draw(in: NSRect(x: 40, y: 10, width: 116, height: 22),
                withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
            return true
        }
        let view = LauncherDragPreview(frame: NSRect(origin: .zero, size: size))
        view.image = imagePreview
        preview = view
        // Keep the preview outside the SwiftUI hosting view's managed subview hierarchy.
        if let content = window?.contentView, let host = content.superview {
            host.addSubview(view, positioned: .above, relativeTo: content)
        }
        NSCursor.closedHand.push()
        updateDrag(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        Self.surfaces.remove(self)
        if window != nil { Self.surfaces.add(self) }
        else { finishDrag() }
    }

    deinit {
        if let dragEventMonitor { NSEvent.removeMonitor(dragEventMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    override func cancelOperation(_ sender: Any?) { finishDrag() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finishDrag() }
        else { super.keyDown(with: event) }
    }

    private func target(at windowPoint: NSPoint) -> LauncherDragView? {
        guard let content = window?.contentView else { return nil }
        let point = content.convert(windowPoint, from: nil)
        guard content.bounds.contains(point) else { return nil }
        // Inspect only registered drop surfaces, rather than the entire hosting tree.
        return Self.surfaces.allObjects.first { surface in
            guard surface.window === window, !surface.isHiddenOrHasHiddenAncestor else { return false }
            switch surface.kind {
            case .app, .blank: return false
            default: break
            }
            let local = surface.convert(windowPoint, from: nil)
            return surface.bounds.contains(local) && surface.visibleRect.contains(local)
        }
    }

    private func updateDrag(with event: NSEvent) {
        guard window?.contentView != nil else { return }
        if let host = preview?.superview {
            let point = host.convert(event.locationInWindow, from: nil)
            preview?.setFrameOrigin(NSPoint(x: point.x + 12, y: point.y - 20))
        }
        guard let target = target(at: event.locationInWindow),
              let destination = target.destination(at: event.locationInWindow) else {
            store.endDropHover()
            return
        }
        store.updateDropHover(destination.highlight)
        target.enclosingScrollView?.documentView?.autoscroll(with: event)
    }

    private func finishDrag() {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        if let dragEventMonitor { NSEvent.removeMonitor(dragEventMonitor) }
        dragEventMonitor = nil
        if isDragging {
            NSCursor.pop()
            store.endDropHover()
            store.draggedItems = nil
        }
        isDragging = false
        mouseDownPoint = nil
        preview?.removeFromSuperview()
        preview = nil
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDownPoint != nil else { return }
        defer {
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            resignObserver = nil
            mouseDownPoint = nil
            if let dragEventMonitor { NSEvent.removeMonitor(dragEventMonitor) }
            dragEventMonitor = nil
        }
        if isDragging {
            if let target = target(at: event.locationInWindow) {
                _ = target.acceptDrop(at: event.locationInWindow)
            }
            finishDrag()
            return
        }
        switch kind {
        case .app(let app):
            if event.clickCount == 2, !event.modifierFlags.contains(.command) {
                store.select(app)
                store.launch(app)
            } else {
                store.select(app, extendingSelection: event.modifierFlags.contains(.command))
            }
        case .folder(let id):
            let point = convert(event.locationInWindow, from: nil)
            if let x = disclosureX, point.x >= x, point.x <= x + 20 {
                if store.expandedFolders.contains(id) { store.expandedFolders.remove(id) }
                else { store.expandedFolders.insert(id) }
            } else { store.selectedFolder = id }
        case .folderTile(let id):
            guard let folder = store.folders.first(where: { $0.id == id }) else { return }
            if event.clickCount == 2 { store.openFolder(folder) }
            else {
                store.selectedAppIDs = []
                store.selectedFolderTileID = id
            }
        case .uncategorized: store.selectedFolder = nil
        case .blank:
            store.selectedAppIDs = []
            store.selectedFolderTileID = nil
        case .root: break
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        switch kind {
        case .app(let app):
            if !store.selectedAppIDs.contains(app.id) { store.select(app) }
            // Capture the selection when the menu opens, so later view updates cannot change the batch.
            let apps = store.contextApps(for: app)
            let move = NSMenuItem(title: "移动到", action: nil, keyEquivalent: "")
            let destinations = NSMenu()
            destinations.addItem(LauncherMenuItem("未分类") { [store] in store.move(apps, to: nil) })
            for folder in store.folders {
                destinations.addItem(LauncherMenuItem(store.folderPath(folder)) { [store] in
                    store.move(apps, to: folder.id)
                })
            }
            destinations.addItem(.separator())
            destinations.addItem(LauncherMenuItem("新建…") { [store] in
                store.newFolderApps = apps
            })
            move.submenu = destinations
            menu.addItem(move)
            menu.addItem(LauncherMenuItem("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting(apps.map { URL(fileURLWithPath: $0.path) })
            })
        case .folder, .folderTile:
            if case .folderTile(let id) = kind {
                menu.addItem(LauncherMenuItem("打开") { [store] in
                    if let folder = store.folders.first(where: { $0.id == id }) { store.openFolder(folder) }
                })
                menu.addItem(.separator())
            }
            if let newFolder { menu.addItem(LauncherMenuItem("新建子文件夹", handler: newFolder)) }
            if let renameFolder { menu.addItem(LauncherMenuItem("重命名", handler: renameFolder)) }
            if let deleteFolder { menu.addItem(LauncherMenuItem("删除文件夹", handler: deleteFolder)) }
        default:
            if let newFolder { menu.addItem(LauncherMenuItem("新建文件夹", handler: newFolder)) }
        }
        return menu.items.isEmpty ? nil : menu
    }

    private func destination(at windowPoint: NSPoint) -> (highlight: FolderDropHighlight, parent: UUID?, target: UUID?, after: Bool)? {
        guard let payload = store.draggedItems else { return nil }
        switch kind {
        case .app, .blank: return nil
        case .uncategorized:
            guard case .apps = payload else { return nil }
            return (FolderDropHighlight(folderID: nil, position: .inside), nil, nil, false)
        case .root:
            guard case .folder = payload else { return nil }
            return (FolderDropHighlight(folderID: nil, position: .inside, isRoot: true), nil, nil, false)
        case .folder(let id), .folderTile(let id):
            guard let folder = store.folders.first(where: { $0.id == id }) else { return nil }
            var position = FolderDropPosition.inside
            if case .folder = payload, case .folder = kind {
                let y = convert(windowPoint, from: nil).y
                if y < bounds.height * 0.25 { position = .before }
                else if y > bounds.height * 0.75 { position = .after }
            }
            let parent = position == .inside ? id : folder.parentID
            if case .folder(let draggedID) = payload {
                guard draggedID != id, store.canMoveFolder(draggedID, to: parent) else { return nil }
            }
            return (FolderDropHighlight(folderID: id, position: position), parent,
                    position == .inside ? nil : id, position == .after)
        }
    }

    @discardableResult
    private func acceptDrop(at windowPoint: NSPoint) -> Bool {
        defer { store.endDropHover() }
        guard let destination = destination(at: windowPoint) else { return false }
        switch store.draggedItems {
        case .apps(let apps):
            store.move(apps, to: destination.parent)
            return true
        case .folder(let id):
            return store.moveFolder(id, to: destination.parent, relativeTo: destination.target, after: destination.after)
        case nil: return false
        }
    }
}

// The preview follows the pointer but must never obscure a folder's hit area.
final class LauncherDragPreview: NSView {
    var image: NSImage?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { image?.draw(in: bounds) }
}

struct FolderDropFeedback: ViewModifier {
    @ObservedObject private var feedback: DropFeedbackState
    let folderID: UUID?
    var isRoot = false

    init(store: LaunchpadStore, folderID: UUID?, isRoot: Bool = false) {
        self.feedback = store.dropFeedbackState
        self.folderID = folderID
        self.isRoot = isRoot
    }

    func body(content: Content) -> some View {
        content
            .background {
                if feedback.highlight == FolderDropHighlight(folderID: folderID, position: .inside, isRoot: isRoot) {
                    RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.25))
                }
            }
            .overlay(alignment: .top) {
                if feedback.highlight == FolderDropHighlight(folderID: folderID, position: .before) {
                    Rectangle().fill(Color.accentColor).frame(height: 2).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if feedback.highlight == FolderDropHighlight(folderID: folderID, position: .after) {
                    Rectangle().fill(Color.accentColor).frame(height: 2).allowsHitTesting(false)
                }
            }
    }
}
