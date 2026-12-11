import XCTest
@testable import FleetDetection

final class MobilePositionTests: XCTestCase {

    /// A position can have a missing speed and heading (nil).
    func testSpeedAndCourseCanBeMissing() {
        let position = MobilePosition(
            mobileId: "sim-1",
            timestamp: Date(timeIntervalSince1970: 0),
            latitude: 49.4179,
            longitude: 2.8261,
            speed: nil,
            course: nil
        )

        XCTAssertNil(position.speed)
        XCTAssertNil(position.course)
    }

    /// Two positions with the same values are equal (useful for detection tests).
    func testSameValuesAreEqual() {
        let date = Date(timeIntervalSince1970: 0)
        let a = MobilePosition(mobileId: "sim-1", timestamp: date,
                               latitude: 49.4179, longitude: 2.8261, speed: 8.3, course: 270)
        let b = MobilePosition(mobileId: "sim-1", timestamp: date,
                               latitude: 49.4179, longitude: 2.8261, speed: 8.3, course: 270)

        XCTAssertEqual(a, b)
    }
}
