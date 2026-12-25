import AppKit
import SwiftUI
import Foundation

struct InstalledApp: Identifiable, Codable, Hashable {
    var id: String                  // bundle identifier; path fallback
    var name: String
    var path: String
    var version: String? = nil
    var buildNumber: String? = nil

    var information: String {
        var lines = [name, "版本：\(version ?? buildNumber ?? "未知")"]
        if let buildNumber, let version, buildNumber != version {
            lines.append("构建版本：\(buildNumber)")
        }
        lines.append("Bundle ID：\(id.hasPrefix("path:") ? "未知" : id)")
        lines.append("安装位置：\(path)")
        return lines.joined(separator: "\n")
    }
}

struct VirtualFolder: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var parentID: UUID? = nil
}

struct FolderRow: Identifiable {
    let folder: VirtualFolder
    let depth: Int
    let hasChildren: Bool
    var id: UUID { folder.id }
}

struct SavedLayout: Codable, Equatable {
    var folders: [VirtualFolder] = []
    var assignments: [String: UUID] = [:]
    var order: [String] = [] // Retained for compatibility with existing layout files.
}

// Only scans standard application locations; does NOT move application bundles.
enum AppScanner {
    static let roots: [URL] = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        // Safari's /Applications alias can be hidden; scan its actual system location.
        URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    ]

    static func scan() -> [InstalledApp]? {
        let fm = FileManager.default
        var found: [String: InstalledApp] = [:]
        var anyRootRead = false
        for root in roots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles], errorHandler: { _, _ in true }) else { continue }
            anyRootRead = true
            for case let url as URL in enumerator {
                guard url.pathExtension.lowercased() == "app" else { continue }
                enumerator.skipDescendants() // never search inside an app bundle
                guard let bundle = Bundle(url: url) else { continue }
                let bundleID = bundle.bundleIdentifier ?? "path:" + url.standardizedFileURL.path
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let version = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
                    .flatMap { $0.isEmpty ? nil : $0 }
                let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
                    .flatMap { $0.isEmpty ? nil : $0 }
                let app = InstalledApp(id: bundleID, name: name, path: url.standardizedFileURL.path,
                                       version: version, buildNumber: build)
                // Prefer the first copy found. /Applications takes precedence.
                if found[bundleID] == nil { found[bundleID] = app }
            }
        }
        return anyRootRead ? Array(found.values) : nil
    }
}

@MainActor
final class LaunchpadStore: ObservableObject {
    @Published private(set) var apps: [InstalledApp] = [] {
        didSet {
            folderPreviews.removeAll()
            visibleAppsCache = nil
        }
    }
    @Published private(set) var folders: [VirtualFolder] = [] {
        didSet {
            folderPreviews.removeAll()
            visibleAppsCache = nil
            folderRowsCache = nil
            folderIndex = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
    @Published private(set) var assignments: [String: UUID] = [:] {
        didSet { folderPreviews.removeAll(); visibleAppsCache = nil }
    }
    @Published var selectedFolder: UUID? = nil {
        didSet {
            visibleAppsCache = nil
            showingAllApps = false
            if selectedFolder != oldValue {
                selectedAppIDs = []
                selectedFolderTileID = nil
            }
        }
    }
    @Published private(set) var showingAllApps = false {
        didSet {
            visibleAppsCache = nil
            if showingAllApps != oldValue {
                selectedAppIDs = []
                selectedFolderTileID = nil
            }
        }
    }

    func showAllApps() {
        selectedFolder = nil
        showingAllApps = true
    }

    @Published var selectedFolderTileID: UUID? = nil
    @Published var expandedFolders: Set<UUID> = [] {
        didSet { folderRowsCache = nil }
    }
    @Published var selectedAppIDs: Set<String> = []
    @Published var newFolderApps: [InstalledApp]? = nil
    @Published var search: String = "" {
        didSet {
            visibleAppsCache = nil
            if search.isEmpty && !oldValue.isEmpty { revealSearchSelection() }
        }
    }
    private var lastSelectedAppID: String?

    private func revealSearchSelection() {
        let selected = selectedAppIDs
        guard let app = apps.first(where: { $0.id == lastSelectedAppID && selected.contains($0.id) })
            ?? apps.first(where: { selected.contains($0.id) }) else { return }
        let destination = assignments[app.id]
        selectedFolder = destination
        selectedAppIDs = Set(selected.filter { assignments[$0] == destination })
        var ancestor = destination
        var visited: Set<UUID> = []
        while let id = ancestor, visited.insert(id).inserted {
            expandedFolders.insert(id)
            ancestor = folderIndex[id]?.parentID
        }
    }
    @Published var isScanning = false
    @Published var warning: String? = nil

    @Published var draggedItems: LauncherDrag?
    let dropFeedbackState = DropFeedbackState()
    var dropHighlight: FolderDropHighlight? {
        get { dropFeedbackState.highlight }
        set { dropFeedbackState.highlight = newValue }
    }
    private var hoverExpansion: Task<Void, Never>?
    private var hoverFolderID: UUID?

    private var layout = SavedLayout()
    private let storage: URL
    private let indexStorage: URL
    private let scanApplications: @Sendable () -> [InstalledApp]?
    private var lastSuccessfulScan: Date?
    private var folderPreviews: [UUID: [InstalledApp]] = [:]
    private var visibleAppsCache: [InstalledApp]?
    private var folderRowsCache: [FolderRow]?
    private var folderIndex: [UUID: VirtualFolder] = [:]

    init(storageURL: URL? = nil, scanner: @escaping @Sendable () -> [InstalledApp]? = { AppScanner.scan() }) {
        scanApplications = scanner
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyLaunchPad", isDirectory: true)
        #if DEBUG
        let testStorage = ProcessInfo.processInfo.environment["MYLAUNCHPAD_TEST_LAYOUT_PATH"]
            .map { URL(fileURLWithPath: $0) }
        #else
        let testStorage: URL? = nil
        #endif
        storage = storageURL ?? testStorage ?? support.appendingPathComponent("layout.json")
        indexStorage = storage.deletingLastPathComponent().appendingPathComponent("app-index.json")
        try? FileManager.default.createDirectory(at: storage.deletingLastPathComponent(), withIntermediateDirectories: true)
        LayoutDiskWriter.flush()
        if let data = try? Data(contentsOf: storage),
           let saved = try? JSONDecoder().decode(SavedLayout.self, from: data) {
            layout = saved
        }
        folders = layout.folders
        folderIndex = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        assignments = layout.assignments
        if let data = try? Data(contentsOf: indexStorage),
           let cached = try? JSONDecoder().decode(CachedAppIndex.self, from: data), cached.formatVersion == 1 {
            apps = AppNameOrdering.sorted(cached.apps)
        }
    }

    func refresh(ifStale: Bool = false) {
        guard !isScanning else { return }
        if ifStale, let lastSuccessfulScan, Date().timeIntervalSince(lastSuccessfulScan) < 30 { return }
        isScanning = true
        let scan = scanApplications
        Task.detached(priority: .userInitiated) {
            let result = scan().map { AppNameOrdering.sorted($0) }
            await MainActor.run {
                defer { self.isScanning = false }
                guard let result else {
                    self.warning = "无法读取应用目录；现有分类没有被删除。"
                    return
                }
                self.warning = nil
                self.lastSuccessfulScan = Date()
                let previousLayout = self.layout
                let indexChanged = self.apps != result
                if indexChanged {
                    AppIconCache.shared.invalidateChanges(from: self.apps, to: result)
                    self.apps = result
                }
                let validIDs = Set(result.map(\.id))
                self.layout.assignments = self.layout.assignments.filter { validIDs.contains($0.key) }
                if self.assignments != self.layout.assignments { self.assignments = self.layout.assignments }
                if self.layout != previousLayout { self.save() }
                if indexChanged {
                    AppIndexDiskCache.save(CachedAppIndex(apps: result), to: self.indexStorage)
                }
            }
        }
    }

    var visibleApps: [InstalledApp] {
        // Use the same name order in every view, including after moving an app.
        if let visibleAppsCache { return visibleAppsCache }
        let result = apps.filter { app in
            let matchesFolder = (selectedFolder == nil)
                ? assignments[app.id] == nil
                : assignments[app.id] == selectedFolder
            return search.isEmpty ? (showingAllApps || matchesFolder) : app.name.localizedCaseInsensitiveContains(search)
        }
        visibleAppsCache = result
        return result
    }

    var visibleSubfolders: [VirtualFolder] {
        guard !showingAllApps, search.isEmpty, let selectedFolder else { return [] }
        return folders.filter { $0.parentID == selectedFolder }
    }

    func folderPreviewApps(_ folder: VirtualFolder) -> [InstalledApp] {
        if let cached = folderPreviews[folder.id] { return cached }
        let result = FolderPreview.apps(in: folder.id, folders: folders, assignments: assignments,
                                        apps: apps)
        folderPreviews[folder.id] = result
        return result
    }

    func openFolder(_ folder: VirtualFolder) {
        selectedAppIDs = []
        selectedFolder = folder.id
        search = ""
        var parentID = folder.parentID
        var visited: Set<UUID> = []
        while let id = parentID, visited.insert(id).inserted {
            expandedFolders.insert(id)
            parentID = folderIndex[id]?.parentID
        }
    }

    var folderRows: [FolderRow] {
        if let folderRowsCache { return folderRowsCache }
        var rows: [FolderRow] = []
        let children = Dictionary(grouping: folders, by: \.parentID)
        func appendChildren(of parentID: UUID?, depth: Int) {
            for folder in children[parentID] ?? [] {
                rows.append(FolderRow(folder: folder, depth: depth,
                    hasChildren: !(children[folder.id] ?? []).isEmpty))
                if expandedFolders.contains(folder.id) {
                    appendChildren(of: folder.id, depth: depth + 1)
                }
            }
        }
        appendChildren(of: nil, depth: 0)
        folderRowsCache = rows
        return rows
    }

    func folderPath(_ folder: VirtualFolder) -> String {
        var names = [folder.name]
        var parentID = folder.parentID
        var visited: Set<UUID> = [folder.id]
        while let id = parentID, visited.insert(id).inserted,
              let parent = folderIndex[id] {
            names.insert(parent.name, at: 0)
            parentID = parent.parentID
        }
        return names.joined(separator: " / ")
    }

    func addFolder(_ name: String, parentID: UUID? = nil, moving appsToMove: [InstalledApp] = []) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        guard parentID == nil || folders.contains(where: { $0.id == parentID }) else { return }
        let folder = VirtualFolder(name: cleaned, parentID: parentID)
        if let parentID { expandedFolders.insert(parentID) }
        layout.folders.append(folder)
        for app in appsToMove { layout.assignments[app.id] = folder.id }
        folders = layout.folders
        assignments = layout.assignments
        selectedFolder = folder.id
        save()
    }

    func renameFolder(_ folder: VirtualFolder, to name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let index = layout.folders.firstIndex(where: { $0.id == folder.id }) else { return }
        layout.folders[index].name = cleaned
        folders = layout.folders
        save()
    }

    func deleteFolder(_ folder: VirtualFolder) {
        // Apps return to the Uncategorized page, never deleted from disk.
        var deletedIDs: Set<UUID> = [folder.id]
        var previousCount = 0
        while deletedIDs.count != previousCount {
            previousCount = deletedIDs.count
            for child in layout.folders {
                if let parentID = child.parentID, deletedIDs.contains(parentID) {
                    deletedIDs.insert(child.id)
                }
            }
        }
        layout.assignments = layout.assignments.filter { !deletedIDs.contains($0.value) }
        layout.folders.removeAll { deletedIDs.contains($0.id) }
        expandedFolders.subtract(deletedIDs)
        if let selectedFolder, deletedIDs.contains(selectedFolder) { self.selectedFolder = nil }
        folders = layout.folders
        assignments = layout.assignments
        save()
    }

    func select(_ app: InstalledApp, extendingSelection: Bool = false) {
        selectedFolderTileID = nil
        if extendingSelection {
            if selectedAppIDs.contains(app.id) { selectedAppIDs.remove(app.id) }
            else { selectedAppIDs.insert(app.id) }
        } else {
            selectedAppIDs = [app.id]
        }
        lastSelectedAppID = selectedAppIDs.contains(app.id) ? app.id : nil
    }

    func contextApps(for app: InstalledApp) -> [InstalledApp] {
        guard selectedAppIDs.contains(app.id) else { return [app] }
        return visibleApps.filter { selectedAppIDs.contains($0.id) }
    }

    func move(_ app: InstalledApp, to folder: UUID?) {
        move([app], to: folder)
    }

    func move(_ apps: [InstalledApp], to folder: UUID?) {
        for app in apps {
            if let folder { layout.assignments[app.id] = folder }
            else { layout.assignments.removeValue(forKey: app.id) }
        }
        assignments = layout.assignments
        selectedAppIDs.formIntersection(visibleApps.map(\.id))
        save()
    }

    // A folder can never become its own descendant.
    func canMoveFolder(_ id: UUID, to parentID: UUID?) -> Bool {
        guard folders.contains(where: { $0.id == id }) else { return false }
        var ancestor = parentID
        var visited: Set<UUID> = []
        while let current = ancestor {
            guard current != id, visited.insert(current).inserted,
                  let folder = folders.first(where: { $0.id == current }) else { return false }
            ancestor = folder.parentID
        }
        return true
    }

    @discardableResult
    func moveFolder(_ id: UUID, to parentID: UUID?, relativeTo targetID: UUID? = nil,
                    after: Bool = false) -> Bool {
        guard canMoveFolder(id, to: parentID),
              let original = folderIndex[id] else { return false }
        if let targetID {
            guard targetID != id,
                  layout.folders.contains(where: { $0.id == targetID && $0.parentID == parentID }) else { return false }
        }
        var moved = original
        moved.parentID = parentID
        layout.folders.removeAll { $0.id == id }
        if let targetID, let index = layout.folders.firstIndex(where: { $0.id == targetID }) {
            layout.folders.insert(moved, at: index + (after ? 1 : 0))
        } else {
            layout.folders.append(moved)
        }
        if let parentID { expandedFolders.insert(parentID) }
        folders = layout.folders
        save()
        return true
    }

    func updateDropHover(_ highlight: FolderDropHighlight) {
        if dropHighlight != highlight { dropHighlight = highlight }
        guard highlight.position == .inside, let id = highlight.folderID else {
            cancelHoverExpansion()
            return
        }
        guard hoverFolderID != id else { return }
        cancelHoverExpansion()
        hoverFolderID = id
        guard !expandedFolders.contains(id), folders.contains(where: { $0.parentID == id }) else { return }
        hoverExpansion = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let self, self.hoverFolderID == id else { return }
            self.expandedFolders.insert(id)
        }
    }

    private func cancelHoverExpansion() {
        hoverExpansion?.cancel()
        hoverExpansion = nil
        hoverFolderID = nil
    }

    func endDropHover() {
        cancelHoverExpansion()
        if dropHighlight != nil { dropHighlight = nil }
    }

    func launch(_ app: InstalledApp) {
        let url = URL(fileURLWithPath: app.path)
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { NSLog("MyLaunchPad launch error: %@", error.localizedDescription) }
        }
    }

    private func save() {
        LayoutDiskWriter.save(layout, to: storage) { [weak self] error in
            Task { @MainActor [weak self] in
                self?.warning = "保存分类失败：\(error.localizedDescription)"
            }
        }
    }
}

struct AppTile: View, Equatable {
    let app: InstalledApp
    let store: LaunchpadStore
    let isSelected: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.app == rhs.app && lhs.isSelected == rhs.isSelected && lhs.store === rhs.store
    }

    var body: some View {
        VStack(spacing: 7) {
                Image(nsImage: AppIconCache.shared.icon(for: app))
                    .resizable().interpolation(.high).frame(width: 66, height: 66)
                Text(app.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                    .frame(width: 105, height: 34, alignment: .top)
            }
            .frame(width: 116, height: 116)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            }
            .contentShape(Rectangle())
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityAction {
            store.select(app)
            store.launch(app)
        }
        .overlay(LauncherDragSurface(store: store, kind: .app(app)))
        .help(app.information)
    }
}

struct ContentView: View {
    @StateObject private var store = LaunchpadStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingNewFolder = false
    @State private var folderName = ""
    @State private var newFolderParent: VirtualFolder?
    @State private var folderToDelete: VirtualFolder?
    @State private var folderToRename: VirtualFolder?
    @State private var renamedFolder = ""
    private let columns = [GridItem(.adaptive(minimum: 118, maximum: 150), spacing: 14)]

    var body: some View {
        let visibleApps = store.visibleApps
        let visibleSubfolders = store.visibleSubfolders
        NavigationSplitView {
            ScrollView {
                LazyVStack(spacing: 2) {
                    Button {
                        store.showAllApps()
                    } label: {
                        Label("全部应用", systemImage: "square.grid.3x3")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(RoundedRectangle(cornerRadius: 6).fill(
                        store.showingAllApps ? Color.accentColor.opacity(0.15) : Color.clear
                    ))

                    Button {
                        store.selectedFolder = nil
                    } label: {
                        Label("未分类", systemImage: "square.grid.2x2")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(RoundedRectangle(cornerRadius: 6).fill(
                        !store.showingAllApps && store.selectedFolder == nil ? Color.accentColor.opacity(0.15) : Color.clear
                    ))
                    .modifier(FolderDropFeedback(store: store, folderID: nil))
                    .overlay(LauncherDragSurface(store: store, kind: .uncategorized))

                    ForEach(store.folderRows) { row in
                        HStack(spacing: 4) {
                            if row.hasChildren {
                                Button {
                                    if store.expandedFolders.contains(row.id) {
                                        store.expandedFolders.remove(row.id)
                                    } else {
                                        store.expandedFolders.insert(row.id)
                                    }
                                } label: {
                                    Image(systemName: store.expandedFolders.contains(row.id)
                                        ? "chevron.down" : "chevron.right")
                                        .font(.caption).frame(width: 16)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(store.expandedFolders.contains(row.id) ? "折叠" : "展开")
                            } else {
                                Color.clear.frame(width: 16, height: 16)
                            }
                            Label(row.folder.name, systemImage: "folder")
                                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture { store.selectedFolder = row.id }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { store.selectedFolder = row.id }
                        }
                        .padding(.leading, CGFloat(row.depth) * 18)
                        .contentShape(Rectangle())
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .modifier(FolderDropFeedback(store: store, folderID: row.id))
                        .help("拖到中间成为子分类；拖到上沿或下沿调整同级顺序；悬停可展开")
                        .background(RoundedRectangle(cornerRadius: 6).fill(
                            store.selectedFolder == row.id ? Color.accentColor.opacity(0.15) : Color.clear
                        ))
                        .overlay(LauncherDragSurface(
                            store: store, kind: .folder(row.id),
                            disclosureX: row.hasChildren ? CGFloat(row.depth) * 18 + 10 : nil,
                            newFolder: {
                                newFolderParent = row.folder
                                folderName = ""
                                showingNewFolder = true
                            },
                            renameFolder: {
                                renamedFolder = row.folder.name
                                folderToRename = row.folder
                            },
                            deleteFolder: { folderToDelete = row.folder }
                        ))
                    }
                    Text("拖到此处移为顶层分类")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                        .modifier(FolderDropFeedback(store: store, folderID: nil, isRoot: true))
                        .overlay(LauncherDragSurface(store: store, kind: .root))
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WindowGlassBackground(material: .menu).ignoresSafeArea())
            .navigationTitle("MyLaunchPad")
            .navigationSplitViewColumnWidth(min: 200, ideal: 260, max: 400)
            .contextMenu {
                Button("新建文件夹") {
                    newFolderParent = nil
                    folderName = ""
                    showingNewFolder = true
                }
            }
        } detail: {
            VStack(spacing: 0) {
                HStack {
                    Text(store.search.isEmpty
                        ? (store.showingAllApps ? "全部应用" : (store.folders.first(where: { $0.id == store.selectedFolder }).map { store.folderPath($0) } ?? "未分类"))
                        : "全部应用的搜索结果")
                        .font(.title2).bold()
                    Spacer()
                    if store.isScanning { ProgressView().controlSize(.small) }
                    Text(visibleSubfolders.isEmpty
                        ? "\(visibleApps.count) 个应用"
                        : "\(visibleSubfolders.count) 个文件夹 · \(visibleApps.count) 个应用")
                        .foregroundStyle(.secondary)
                    Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .help("重新扫描应用")
                }.padding(18)
                if let warning = store.warning { Text(warning).foregroundStyle(.orange).padding(.horizontal) }
                GeometryReader { viewport in
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(visibleSubfolders) { folder in
                                FolderTile(folder: folder, store: store,
                                    isSelected: store.selectedFolderTileID == folder.id,
                                    previews: store.folderPreviewApps(folder),
                                    newFolder: {
                                        newFolderParent = folder
                                        folderName = ""
                                        showingNewFolder = true
                                    },
                                    renameFolder: {
                                        renamedFolder = folder.name
                                        folderToRename = folder
                                    },
                                    deleteFolder: { folderToDelete = folder }).equatable()
                            }
                            ForEach(visibleApps) { app in
                                AppTile(app: app, store: store, isSelected: store.selectedAppIDs.contains(app.id)).equatable()
                            }
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
                        .background(LauncherDragSurface(store: store, kind: .blank))
                    }
                }
            }
            .background(WindowGlassBackground(material: .menu).ignoresSafeArea())
            .searchable(text: $store.search, prompt: "搜索全部应用")
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .modifier(GlassWindowContainer())
        .frame(minWidth: 700, minHeight: 480)
        .onAppear { store.refresh(ifStale: true) }
        .onChange(of: visibleApps.map(\.id)) { visibleIDs in
            store.selectedAppIDs.formIntersection(visibleIDs)
        }
        .onChange(of: visibleSubfolders.map(\.id)) { visibleIDs in
            if let selectedID = store.selectedFolderTileID, !visibleIDs.contains(selectedID) {
                store.selectedFolderTileID = nil
            }
        }
        .onChange(of: scenePhase) { phase in if phase == .active { store.refresh(ifStale: true) } }
        .onChange(of: store.newFolderApps) { apps in
            guard apps != nil else { return }
            folderName = ""
            newFolderParent = store.folders.first { $0.id == store.selectedFolder }
            showingNewFolder = true
        }
        .alert(newFolderParent == nil ? "新建文件夹" : "新建子文件夹", isPresented: $showingNewFolder) {
            TextField("文件夹名称", text: $folderName)
            Button("创建") {
                store.addFolder(folderName, parentID: newFolderParent?.id, moving: store.newFolderApps ?? [])
                store.newFolderApps = nil
            }
            .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("取消", role: .cancel) { store.newFolderApps = nil }
        } message: {
            Text((newFolderParent.map { "在“\(store.folderPath($0))”中新建子文件夹。" }
                ?? "文件夹仅存在于 MyLaunchPad 中，不会移动真实应用。")
                + (store.newFolderApps.map { "创建后将移入所选的 \($0.count) 个应用。" } ?? ""))
        }
        .alert("重命名文件夹", isPresented: Binding(get: { folderToRename != nil }, set: { if !$0 { folderToRename = nil } })) {
            TextField("名称", text: $renamedFolder)
            Button("保存") { if let f = folderToRename { store.renameFolder(f, to: renamedFolder) }; folderToRename = nil }
            Button("取消", role: .cancel) { folderToRename = nil }
        }
        .confirmationDialog("删除这个虚拟文件夹？", isPresented: Binding(get: { folderToDelete != nil }, set: { if !$0 { folderToDelete = nil } })) {
            Button("删除文件夹及子文件夹（应用返回未分类）", role: .destructive) {
                if let f = folderToDelete { store.deleteFolder(f) }; folderToDelete = nil
            }
        } message: { Text("将删除这个分类及其所有子文件夹，其中的应用返回未分类。不会卸载或移动任何 macOS 应用。") }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) { LayoutDiskWriter.flush() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct MyLaunchPadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }
    var body: some Scene {
        WindowGroup("MyLaunchPad") {
            ContentView()
                .onAppear {
                    DispatchQueue.main.async {
                        NSApp.activate(ignoringOtherApps: true)

                        NSApp.mainWindow?.makeKeyAndOrderFront(nil)
                    }
                }
        }
            .defaultSize(width: 980, height: 650)
    }
}
