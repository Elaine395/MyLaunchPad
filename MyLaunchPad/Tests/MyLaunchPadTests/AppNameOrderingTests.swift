import XCTest
@testable import MyLaunchPad

final class AppNameOrderingTests: XCTestCase {
    func testNamesUseLocalizedStandardCompare() {
        let names = ["Safari", "哔哩哔哩", "カメラ", "あいうえお", "Zoom", "微信", "Ｂｒｏｗｓｅｒ", "App 10", "app 2"]
        let apps = names.map { InstalledApp(id: $0, name: $0, path: "/\($0).app") }
        let sorted = AppNameOrdering.sorted(apps)
        XCTAssertEqual(sorted.map(\.name), names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        XCTAssertLessThan(sorted.firstIndex { $0.name == "app 2" }!, sorted.firstIndex { $0.name == "App 10" }!)
    }

    @MainActor
    func testMovingNewAppKeepsCategoriesAndAllAppsSortedAfterReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The newly discovered app is appended after the saved apps.
        let apps = ["Zoom", "Safari", "App 10", "app 2"].map {
            InstalledApp(id: $0, name: $0, path: "/\($0).app")
        }
        try JSONEncoder().encode(CachedAppIndex(apps: apps))
            .write(to: directory.appendingPathComponent("app-index.json"))
        var layout = SavedLayout()
        layout.order = apps.map(\.id)
        let storage = directory.appendingPathComponent("layout.json")
        try JSONEncoder().encode(layout).write(to: storage)
        let expected = ["app 2", "App 10", "Safari", "Zoom"]
        let store = LaunchpadStore(storageURL: storage)
        XCTAssertEqual(store.visibleApps.map(\.name), expected)
        store.addFolder("Tools")
        let folder = try XCTUnwrap(store.folders.last)
        store.move(Array(apps.prefix(3)), to: folder.id)
        store.openFolder(folder)
        XCTAssertEqual(store.visibleApps.map(\.name), ["App 10", "Safari", "Zoom"])
        store.move(apps[3], to: folder.id)
        XCTAssertEqual(store.visibleApps.map(\.name), expected)
        store.showAllApps()
        XCTAssertEqual(store.visibleApps.map(\.name), expected)
        store.search = "app"
        XCTAssertEqual(store.visibleApps.map(\.name), ["app 2", "App 10"])
        let reloaded = LaunchpadStore(storageURL: storage)
        reloaded.openFolder(folder)
        XCTAssertEqual(reloaded.visibleApps.map(\.name), expected)
        reloaded.selectedFolder = nil
        XCTAssertTrue(reloaded.visibleApps.isEmpty)
    }
}
