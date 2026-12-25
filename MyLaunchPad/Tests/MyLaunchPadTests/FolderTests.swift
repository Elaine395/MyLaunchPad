import XCTest
@testable import MyLaunchPad

final class FolderTests: XCTestCase {
    func testLegacyFoldersDecodeAsRootFolders() throws {
        let id = UUID()
        let data = Data("{\"folders\":[{\"id\":\"\(id)\",\"name\":\"旧分类\"}],\"assignments\":{},\"order\":[]}".utf8)
        let layout = try JSONDecoder().decode(SavedLayout.self, from: data)
        XCTAssertEqual(layout.folders.first?.id, id)
        XCTAssertNil(layout.folders.first?.parentID)
    }

    func testFolderPreviewIncludesDescendantsAndLimitsIconsInNameOrder() {
        let parent = VirtualFolder(name: "Parent")
        let child = VirtualFolder(name: "Child", parentID: parent.id)
        let grandchild = VirtualFolder(name: "Grandchild", parentID: child.id)
        let other = VirtualFolder(name: "Other")
        let apps = (0..<12).map { InstalledApp(id: "app\($0)", name: "App \($0)", path: "/app\($0).app") }
        var assignments = Dictionary(uniqueKeysWithValues: apps.prefix(10).map { ($0.id, child.id) })
        assignments[apps[0].id] = grandchild.id
        assignments[apps[10].id] = other.id
        let preview = FolderPreview.apps(in: parent.id, folders: [parent, child, grandchild, other],
            assignments: assignments, apps: apps)
        XCTAssertEqual(preview.map(\.id), (0...8).map { "app\($0)" })
        XCTAssertEqual(FolderPreview.apps(in: grandchild.id, folders: [parent, child, grandchild],
            assignments: assignments, apps: apps).map(\.id), ["app0"])
        XCTAssertTrue(FolderPreview.apps(in: UUID(), folders: [], assignments: assignments, apps: apps).isEmpty)
    }

    @MainActor
    func testCreateFolderAndMoveSelectedAppsPersistsTogether() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let store = LaunchpadStore(storageURL: url)
        store.addFolder("Parent")
        let parent = try XCTUnwrap(store.folders.first)
        let apps = [InstalledApp(id: "one", name: "One", path: "/one.app"),
                    InstalledApp(id: "two", name: "Two", path: "/two.app")]
        store.addFolder("   ", parentID: parent.id, moving: apps)
        XCTAssertEqual(store.folders.count, 1)
        XCTAssertTrue(store.assignments.isEmpty)
        store.addFolder("  New Category  ", parentID: parent.id, moving: apps)
        let created = try XCTUnwrap(store.folders.last)
        XCTAssertEqual(created.name, "New Category")
        XCTAssertEqual(created.parentID, parent.id)
        XCTAssertEqual(store.selectedFolder, created.id)
        XCTAssertTrue(store.expandedFolders.contains(parent.id))
        for app in apps { XCTAssertEqual(store.assignments[app.id], created.id) }
        let restored = LaunchpadStore(storageURL: url)
        XCTAssertEqual(restored.folders, store.folders)
        XCTAssertEqual(restored.assignments, store.assignments)
    }

    @MainActor
    func testContentViewListsOnlyImmediateChildrenAndFolderNavigationClearsSelection() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LaunchpadStore(storageURL: directory.appendingPathComponent("layout.json"))
        store.addFolder("Parent")
        let parent = try XCTUnwrap(store.folders.last)
        store.addFolder("Child", parentID: parent.id)
        let child = try XCTUnwrap(store.folders.last)
        store.addFolder("Grandchild", parentID: child.id)
        let grandchild = try XCTUnwrap(store.folders.last)
        store.openFolder(parent)
        XCTAssertEqual(store.visibleSubfolders.map(\.id), [child.id])
        store.search = "missing"
        XCTAssertTrue(store.visibleSubfolders.isEmpty)
        store.search = "child"
        XCTAssertTrue(store.visibleSubfolders.isEmpty)
        store.selectedFolderTileID = child.id
        store.selectedAppIDs = ["app"]
        store.expandedFolders = []
        store.openFolder(grandchild)
        XCTAssertEqual(store.selectedFolder, grandchild.id)
        XCTAssertTrue(store.search.isEmpty)
        XCTAssertTrue(store.selectedAppIDs.isEmpty)
        XCTAssertNil(store.selectedFolderTileID)
        XCTAssertTrue(store.expandedFolders.isSuperset(of: [parent.id, child.id]))
        store.selectedFolder = nil
        XCTAssertTrue(store.visibleSubfolders.isEmpty)
    }

    @MainActor
    func testFolderDragReordersReparentsAndRejectsCycles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let store = LaunchpadStore(storageURL: url)
        store.addFolder("A")
        let a = try XCTUnwrap(store.folders.last)
        store.addFolder("B")
        let b = try XCTUnwrap(store.folders.last)
        store.addFolder("Child", parentID: a.id)
        let child = try XCTUnwrap(store.folders.last)
        store.addFolder("Grandchild", parentID: child.id)
        let grandchild = try XCTUnwrap(store.folders.last)
        let app = InstalledApp(id: "nested.app", name: "Nested", path: "/nested.app")
        store.move(app, to: grandchild.id)

        XCTAssertFalse(store.moveFolder(a.id, to: grandchild.id))
        XCTAssertFalse(store.moveFolder(a.id, to: a.id))
        XCTAssertFalse(store.moveFolder(a.id, to: UUID()))
        XCTAssertFalse(store.moveFolder(a.id, to: nil, relativeTo: child.id))
        XCTAssertTrue(store.moveFolder(b.id, to: nil, relativeTo: a.id))
        XCTAssertEqual(store.folderRows.filter { $0.depth == 0 }.map(\.id), [b.id, a.id])
        XCTAssertTrue(store.moveFolder(a.id, to: b.id))
        XCTAssertEqual(store.folderPath(grandchild), "B / A / Child / Grandchild")
        XCTAssertEqual(store.assignments[app.id], grandchild.id)
        XCTAssertTrue(store.moveFolder(child.id, to: nil, relativeTo: b.id, after: true))
        XCTAssertEqual(store.folderPath(grandchild), "Child / Grandchild")
        XCTAssertEqual(store.folderRows.filter { $0.depth == 0 }.map(\.id), [b.id, child.id])
        XCTAssertTrue(store.moveFolder(a.id, to: nil))
        XCTAssertEqual(store.folderRows.filter { $0.depth == 0 }.map(\.id), [b.id, child.id, a.id])
        let restored = LaunchpadStore(storageURL: url)
        XCTAssertEqual(restored.folders, store.folders)
        XCTAssertEqual(restored.assignments[app.id], grandchild.id)
    }

    @MainActor
    func testHoverExpandsAndLeavingCancelsExpansion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LaunchpadStore(storageURL: directory.appendingPathComponent("layout.json"))
        store.addFolder("Parent")
        let parent = try XCTUnwrap(store.folders.first)
        store.addFolder("Child", parentID: parent.id)
        store.expandedFolders.remove(parent.id)
        let highlight = FolderDropHighlight(folderID: parent.id, position: .inside)
        store.updateDropHover(highlight)
        store.endDropHover()
        try await Task.sleep(nanoseconds: 850_000_000)
        XCTAssertFalse(store.expandedFolders.contains(parent.id))
        XCTAssertNil(store.dropHighlight)
        store.updateDropHover(highlight)
        try await Task.sleep(nanoseconds: 850_000_000)
        XCTAssertTrue(store.expandedFolders.contains(parent.id))
        store.endDropHover()
    }

    @MainActor
    func testCommandSelectionAndBatchMove() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let store = LaunchpadStore(storageURL: url)
        let first = InstalledApp(id: "first", name: "First", path: "/first.app")
        let second = InstalledApp(id: "second", name: "Second", path: "/second.app")
        let third = InstalledApp(id: "third", name: "Third", path: "/third.app")
        store.select(first)
        store.select(second, extendingSelection: true)
        XCTAssertEqual(store.selectedAppIDs, [first.id, second.id])
        store.select(first, extendingSelection: true)
        XCTAssertEqual(store.selectedAppIDs, [second.id])
        store.select(third)
        XCTAssertEqual(store.selectedAppIDs, [third.id])
        XCTAssertEqual(store.contextApps(for: first), [first])

        store.addFolder("批量分类")
        let folder = try XCTUnwrap(store.folders.first)
        store.move([first, second], to: folder.id)
        XCTAssertEqual(store.assignments[first.id], folder.id)
        XCTAssertEqual(store.assignments[second.id], folder.id)
        XCTAssertNil(store.assignments[third.id])
        XCTAssertEqual(LaunchpadStore(storageURL: url).assignments, store.assignments)
        store.move([first, second], to: nil)
        XCTAssertTrue(LaunchpadStore(storageURL: url).assignments.isEmpty)
    }

    @MainActor
    func testNestedFoldersPersistCollapseAndDeleteRecursively() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let store = LaunchpadStore(storageURL: url)
        store.addFolder("根分类")
        let root = try XCTUnwrap(store.folders.last)
        store.addFolder("子分类", parentID: root.id)
        let child = try XCTUnwrap(store.folders.last)
        store.addFolder("孙分类", parentID: child.id)
        let grandchild = try XCTUnwrap(store.folders.last)
        store.addFolder("保留分类")
        let sibling = try XCTUnwrap(store.folders.last)
        let app = InstalledApp(id: "test.app", name: "Test", path: "/test.app")
        let otherApp = InstalledApp(id: "other.app", name: "Other", path: "/other.app")
        store.move(app, to: grandchild.id)
        store.move(otherApp, to: sibling.id)
        XCTAssertEqual(store.folderRows.map(\.depth), [0, 1, 2, 0])
        XCTAssertEqual(store.folderPath(grandchild), "根分类 / 子分类 / 孙分类")
        store.expandedFolders.remove(root.id)
        XCTAssertEqual(store.folderRows.map(\.id), [root.id, sibling.id])

        let reloaded = LaunchpadStore(storageURL: url)
        XCTAssertEqual(reloaded.folders, store.folders)
        XCTAssertEqual(reloaded.assignments[app.id], grandchild.id)
        reloaded.renameFolder(child, to: "新名称")
        XCTAssertEqual(reloaded.folderPath(grandchild), "根分类 / 新名称 / 孙分类")
        reloaded.selectedFolder = grandchild.id
        reloaded.deleteFolder(root)
        XCTAssertEqual(reloaded.folders.map(\.id), [sibling.id])
        XCTAssertNil(reloaded.selectedFolder)
        XCTAssertNil(reloaded.assignments[app.id])
        XCTAssertEqual(reloaded.assignments[otherApp.id], sibling.id)
        XCTAssertEqual(LaunchpadStore(storageURL: url).folders.map(\.id), [sibling.id])
    }
}
