import CoreLocation
import XCTest
@testable import FleetDetection

final class GPSConversionTests: XCTestCase {

    /// Builds an iOS measurement with the given speed and heading.
    private func location(speed: Double, course: Double) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: 49.4179, longitude: 2.8261),
                   altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                   course: course, speed: speed,
                   timestamp: Date(timeIntervalSince1970: 0))
    }

    /// Valid values are copied as they are.
    func testValidValuesAreKept() {
        let p = GPSPositionSource.makePosition(from: location(speed: 8.3, course: 270), mobileId: "id-1")

        XCTAssertEqual(p.mobileId, "id-1")
        XCTAssertEqual(p.latitude, 49.4179)
        XCTAssertEqual(p.longitude, 2.8261)
        XCTAssertEqual(p.speed, 8.3)
        XCTAssertEqual(p.course, 270)
        XCTAssertEqual(p.timestamp, Date(timeIntervalSince1970: 0))
        XCTAssertEqual(p.accuracy, 5)
    }

    /// iOS uses -1 when it does not know the speed or heading: we must get nil.
    func testNegativeSpeedAndCourseBecomeNil() {
        let p = GPSPositionSource.makePosition(from: location(speed: -1, course: -1), mobileId: "id-1")

        XCTAssertNil(p.speed)
        XCTAssertNil(p.course)
    }

    /// A missing value is shown as "—" (EXG-EF-06).
    func testMissingValuesAreDisplayedAsDash() {
        XCTAssertEqual(PositionFormatter.speed(nil), "—")
        XCTAssertEqual(PositionFormatter.course(nil), "—")
    }

    /// Speed is shown in km/h: 10 m/s = 36 km/h.
    func testSpeedIsDisplayedInKmPerHour() {
        XCTAssertEqual(PositionFormatter.speed(10), "36.0 km/h")
    }
}
