import XCTest
@testable import MyLaunchPad

final class ScannerTests: XCTestCase {
    func testSafariInCryptexIsDiscoveredOnce() throws {
        let safari = URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications/Safari.app")
        guard FileManager.default.fileExists(atPath: safari.path) else {
            throw XCTSkip("This macOS does not install Safari in Cryptex")
        }
        let apps = try XCTUnwrap(AppScanner.scan())
        let matches = apps.filter { $0.id == "com.apple.Safari" }
        XCTAssertEqual(matches.count, 1)
        let app = try XCTUnwrap(matches.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: app.path))
        XCTAssertNotNil(Bundle(url: URL(fileURLWithPath: app.path)))
    }
}
