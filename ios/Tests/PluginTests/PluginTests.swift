import XCTest

// Placeholder unit tests for the sharehub iOS plugin.
//
// The plugin's runtime behaviour (UIActivityViewController for share-out and
// the App Group / deep-link hand-off for share-in) is exercised through the
// Tauri host application rather than via standalone SPM unit tests, so this
// target only carries a trivial compile check.
final class SharehubPluginTests: XCTestCase {
    func testPlaceholder() throws {
        XCTAssertTrue(true)
    }
}
