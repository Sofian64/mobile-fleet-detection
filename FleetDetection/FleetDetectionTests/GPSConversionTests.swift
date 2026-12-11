import CoreLocation
import XCTest
@testable import FleetDetection

final class GPSConversionTests: XCTestCase {

    /// Fabrique une mesure iOS avec la vitesse et le cap voulus.
    private func location(speed: Double, course: Double) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: 49.4179, longitude: 2.8261),
                   altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                   course: course, speed: speed,
                   timestamp: Date(timeIntervalSince1970: 0))
    }

    /// Des valeurs valides sont recopiées telles quelles.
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

    /// iOS met -1 quand il ne connaît pas la vitesse ou le cap : on doit obtenir nil.
    func testNegativeSpeedAndCourseBecomeNil() {
        let p = GPSPositionSource.makePosition(from: location(speed: -1, course: -1), mobileId: "id-1")

        XCTAssertNil(p.speed)
        XCTAssertNil(p.course)
    }

    /// Une valeur absente s'affiche « — » (EXG-EF-06).
    func testMissingValuesAreDisplayedAsDash() {
        XCTAssertEqual(PositionFormatter.speed(nil), "—")
        XCTAssertEqual(PositionFormatter.course(nil), "—")
    }

    /// La vitesse est convertie en km/h : 10 m/s = 36 km/h.
    func testSpeedIsDisplayedInKmPerHour() {
        XCTAssertEqual(PositionFormatter.speed(10), "36.0 km/h")
    }
}
