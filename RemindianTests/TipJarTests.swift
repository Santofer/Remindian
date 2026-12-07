#if APPSTORE
import XCTest
@testable import Remindian

/// The store itself can't be reached from unit tests; this only guards the id list.
/// (Compiled only in the AppStore configuration; skipped in Debug/Release.)
final class TipJarTests: XCTestCase {
    func testProductIDsAreUniqueAndPrefixedWithBundleID() {
        let ids = TipJar.productIDs
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ids { XCTAssertTrue(id.hasPrefix("com.remindian.app.tip."), id) }
    }
}
#endif
