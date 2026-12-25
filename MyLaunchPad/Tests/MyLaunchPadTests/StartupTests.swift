import XCTest
@testable import MyLaunchPad

private final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.lock(); value += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}

final class StartupTests: XCTestCase {
    @MainActor
    func testCachedIndexAppearsImmediatelyAndDoesNotPruneCategories() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let folder = VirtualFolder(name: "Keep")
        let app = InstalledApp(id: "cached", name: "Cached", path: "/cached.app", version: "1.0")
        let layout = SavedLayout(folders: [folder], assignments: ["not-in-cache": folder.id], order: [app.id])
        try JSONEncoder().encode(layout).write(to: url)
        try JSONEncoder().encode(CachedAppIndex(apps: [app]))
            .write(to: directory.appendingPathComponent("app-index.json"))
        let counter = ScanCounter()
        let store = LaunchpadStore(storageURL: url, scanner: { counter.increment(); return [] })
        XCTAssertEqual(store.apps, [app])
        XCTAssertEqual(store.assignments["not-in-cache"], folder.id)
        XCTAssertEqual(counter.count, 0)
        try Data("corrupt cache".utf8).write(to: directory.appendingPathComponent("app-index.json"))
        let fallback = LaunchpadStore(storageURL: url)
        XCTAssertTrue(fallback.apps.isEmpty)
        XCTAssertEqual(fallback.folders, [folder])
        XCTAssertEqual(fallback.assignments["not-in-cache"], folder.id)
    }

    @MainActor
    func testAutomaticRefreshIsThrottledButManualRefreshStillRuns() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let app = InstalledApp(id: "cached", name: "Cached", path: "/cached.app")
        let layoutData = try JSONEncoder().encode(SavedLayout(order: [app.id]))
        try layoutData.write(to: url)
        try JSONEncoder().encode(CachedAppIndex(apps: [app]))
            .write(to: directory.appendingPathComponent("app-index.json"))
        let counter = ScanCounter()
        let store = LaunchpadStore(storageURL: url, scanner: { counter.increment(); return [app] })
        store.refresh(ifStale: true)
        store.refresh(ifStale: true)
        for _ in 0..<200 {
            if !store.isScanning { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(store.isScanning)
        XCTAssertEqual(counter.count, 1)
        store.refresh(ifStale: true)
        XCTAssertFalse(store.isScanning)
        XCTAssertEqual(counter.count, 1)
        store.refresh()
        for _ in 0..<200 {
            if !store.isScanning { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(store.isScanning)
        XCTAssertEqual(counter.count, 2)
        XCTAssertEqual(try Data(contentsOf: url), layoutData, "An unchanged scan should not rewrite the category file")
    }

    @MainActor
    func testFolderPreviewCacheInvalidatesWhenAppsMove() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("layout.json")
        let first = VirtualFolder(name: "First")
        let second = VirtualFolder(name: "Second")
        let app = InstalledApp(id: "cached", name: "Cached", path: "/cached.app")
        try JSONEncoder().encode(SavedLayout(folders: [first, second], assignments: [app.id: first.id], order: [app.id]))
            .write(to: url)
        try JSONEncoder().encode(CachedAppIndex(apps: [app]))
            .write(to: directory.appendingPathComponent("app-index.json"))
        let store = LaunchpadStore(storageURL: url)
        XCTAssertEqual(store.folderPreviewApps(first), [app])
        XCTAssertTrue(store.folderPreviewApps(second).isEmpty)
        store.move(app, to: second.id)
        XCTAssertTrue(store.folderPreviewApps(first).isEmpty)
        XCTAssertEqual(store.folderPreviewApps(second), [app])
    }
}
