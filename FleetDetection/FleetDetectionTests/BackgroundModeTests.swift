import XCTest
@testable import FleetDetection

/// Background collection requires the "location" mode in the Info.plist:
/// without it, `allowsBackgroundLocationUpdates = true` crashes the app when the GPS starts.
final class BackgroundModeTests: XCTestCase {

    func testLocationBackgroundModeIsDeclared() {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        XCTAssertEqual(modes, ["location"])
    }

    func testFilesAppSharingIsStillEnabled() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool, true)
    }
}
