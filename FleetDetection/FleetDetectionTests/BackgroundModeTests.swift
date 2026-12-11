import XCTest
@testable import FleetDetection

/// La collecte en arrière-plan exige le mode « location » dans l'Info.plist :
/// sans lui, `allowsBackgroundLocationUpdates = true` fait planter l'appli au démarrage du GPS.
final class BackgroundModeTests: XCTestCase {

    func testLocationBackgroundModeIsDeclared() {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        XCTAssertEqual(modes, ["location"])
    }

    func testFilesAppSharingIsStillEnabled() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool, true)
    }
}
