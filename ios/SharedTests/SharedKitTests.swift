import XCTest
import SharedKit

final class SharedKitTests: XCTestCase {
    func testScaffoldVersion() {
        XCTAssertEqual(SharedKit.version, "0.1.0")
    }
}
