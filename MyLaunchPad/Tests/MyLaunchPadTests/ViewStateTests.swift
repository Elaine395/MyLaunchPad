import Combine
import XCTest
@testable import MyLaunchPad

final class ViewStateTests: XCTestCase {
    @MainActor
    func testDragHighlightPublishesOnlyToFeedbackObservers() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LaunchpadStore(storageURL: directory.appendingPathComponent("layout.json"))
        var storeChanges = 0
        var highlightChanges = 0
        let storeToken = store.objectWillChange.sink { storeChanges += 1 }
        let feedbackToken = store.dropFeedbackState.objectWillChange.sink { highlightChanges += 1 }
        store.updateDropHover(FolderDropHighlight(folderID: nil, position: .inside))
        store.endDropHover()
        XCTAssertEqual(storeChanges, 0)
        XCTAssertEqual(highlightChanges, 2)
        withExtendedLifetime((storeToken, feedbackToken)) {}
    }
}
