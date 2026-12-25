import XCTest
@testable import MyLaunchPad

final class LayoutWriterTests: XCTestCase {
    func testQueuedWritesPreserveLatestSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("layout.json")
        for index in 0..<30 {
            LayoutDiskWriter.save(SavedLayout(folders: [VirtualFolder(name: "Folder \(index)")]), to: destination) {
                XCTFail("Unexpected save error: \($0)")
            }
        }
        LayoutDiskWriter.flush()
        let restored = try JSONDecoder().decode(SavedLayout.self, from: Data(contentsOf: destination))
        XCTAssertEqual(restored.folders.map(\.name), ["Folder 29"])
    }

    func testSaveFailureIsReported() {
        let failure = expectation(description: "Save failure reported")
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("missing/layout.json")
        LayoutDiskWriter.save(SavedLayout(), to: destination) { _ in failure.fulfill() }
        wait(for: [failure], timeout: 3)
    }
}
