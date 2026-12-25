import XCTest
@testable import MyLaunchPad

final class SearchTests: XCTestCase {
    @MainActor
    func testGlobalSearchClearingRevealsSelectedAppsCategoryAndAncestors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let apps = [InstalledApp(id: "one", name: "Editor One", path: "/one.app"),
                    InstalledApp(id: "two", name: "Editor Two", path: "/two.app"),
                    InstalledApp(id: "three", name: "Browser", path: "/three.app")]
        try JSONEncoder().encode(CachedAppIndex(apps: apps))
            .write(to: directory.appendingPathComponent("app-index.json"))
        let store = LaunchpadStore(storageURL: directory.appendingPathComponent("layout.json"))
        store.addFolder("Parent")
        let parent = try XCTUnwrap(store.folders.last)
        store.addFolder("Child", parentID: parent.id, moving: [apps[0]])
        let child = try XCTUnwrap(store.folders.last)
        store.showAllApps()
        XCTAssertTrue(store.showingAllApps)
        XCTAssertEqual(Set(store.visibleApps.map(\.id)), Set(apps.map(\.id)))
        XCTAssertTrue(store.visibleSubfolders.isEmpty)
        store.select(apps[0])
        store.selectedFolder = nil
        XCTAssertFalse(store.showingAllApps)
        XCTAssertTrue(store.selectedAppIDs.isEmpty)
        XCTAssertEqual(Set(store.visibleApps.map(\.id)), ["two", "three"])
        store.showAllApps()
        store.expandedFolders = []
        store.search = "editor"
        XCTAssertEqual(Set(store.visibleApps.map(\.id)), ["one", "two"])
        XCTAssertTrue(store.visibleSubfolders.isEmpty)
        store.select(apps[0])
        store.search = ""
        XCTAssertEqual(store.selectedFolder, child.id)
        XCTAssertFalse(store.showingAllApps)
        XCTAssertEqual(store.selectedAppIDs, ["one"])
        XCTAssertEqual(store.visibleApps.map(\.id), ["one"])
        XCTAssertTrue(store.expandedFolders.contains(parent.id))

        store.search = "Editor"
        store.select(apps[1])
        store.search = ""
        XCTAssertNil(store.selectedFolder)
        XCTAssertEqual(store.selectedAppIDs, ["two"])

        store.openFolder(parent)
        store.search = "no matches"
        store.search = ""
        XCTAssertEqual(store.selectedFolder, parent.id)
        XCTAssertTrue(store.selectedAppIDs.isEmpty)

        store.search = "editor"
        store.select(apps[0])
        store.select(apps[1], extendingSelection: true)
        store.search = ""
        XCTAssertNil(store.selectedFolder)
        XCTAssertEqual(store.selectedAppIDs, ["two"])
    }
}
