import XCTest
@testable import Vocaby

final class VocabyIdentityTests: XCTestCase {
    func testHostAppExposesIdentityFromBuildSettings() {
        XCTAssertNotNil(VocabyIdentity.appGroup())
        XCTAssertNotNil(VocabyIdentity.urlScheme())
        XCTAssertNotNil(VocabyIdentity.environment())
    }

    func testDeepLinkUsesTheBundlesOwnScheme() throws {
        let scheme = try XCTUnwrap(VocabyIdentity.urlScheme())

        XCTAssertEqual(VocabyIdentity.url("today").scheme, scheme)
        XCTAssertEqual(NotificationScheduler.dailyReminderURL, VocabyIdentity.url("today"))
        XCTAssertEqual(VocabyDeepLink(url: VocabyIdentity.url("review")), VocabyDeepLink(tab: .learn))
    }

    func testOtherAppsSchemeIsNotAcceptedAsDeepLink() throws {
        let scheme = try XCTUnwrap(VocabyIdentity.urlScheme())
        let other = scheme == "vocaby" ? "vocaby-beta" : "vocaby"

        XCTAssertNil(VocabyDeepLink(url: URL(string: "\(other)://today")!))
    }

    func testMissingOrUnexpandedValuesAreNilInsteadOfFallingBack() {
        // 測試 bundle 的 Info.plist 沒有這些鍵:不得退回任何預設身分。
        let bare = Bundle(for: VocabyIdentityTests.self)

        XCTAssertNil(VocabyIdentity.appGroup(in: bare))
        XCTAssertNil(VocabyIdentity.urlScheme(in: bare))
        XCTAssertNil(VocabyIdentity.environment(in: bare))
    }
}
