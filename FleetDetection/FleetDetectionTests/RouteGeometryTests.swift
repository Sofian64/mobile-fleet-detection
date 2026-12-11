import XCTest
@testable import FleetDetection

/// Geometry tests on a simple L-shaped route: 1 km east, then 1 km north.
final class RouteGeometryTests: XCTestCase {

    /// Converts meters on the local map back to [latitude, longitude].
    private func latLon(x: Double, y: Double) -> [Double] {
        let metersPerDegree = 6_371_000.0 * .pi / 180
        return [LocalMap.originLat + y / metersPerDegree,
                LocalMap.originLon + x / (metersPerDegree * cos(LocalMap.originLat * .pi / 180))]
    }

    private lazy var shape = RouteShape(latLon: [latLon(x: 0, y: 0), latLon(x: 1000, y: 0),
                                                 latLon(x: 1000, y: 1000)])

    func testLength() {
        XCTAssertEqual(shape.length, 2000, accuracy: 0.01)
    }

    /// A point on the shape: distance 0, position along it, bearing east (90°).
    func testPointOnFirstSegment() {
        let p = shape.project(LocalPoint(x: 300, y: 0))
        XCTAssertEqual(p.distance, 0, accuracy: 0.01)
        XCTAssertEqual(p.along, 300, accuracy: 0.01)
        XCTAssertEqual(p.bearing, 90, accuracy: 0.01)
    }

    /// A point 12 m beside the second segment: distance 12, bearing north (0°).
    func testPointBesideSecondSegment() {
        let p = shape.project(LocalPoint(x: 1012, y: 400))
        XCTAssertEqual(p.distance, 12, accuracy: 0.01)
        XCTAssertEqual(p.along, 1400, accuracy: 0.01)
        XCTAssertEqual(p.bearing, 0, accuracy: 0.01)
    }

    /// A point beyond the end: distance to the last point.
    func testPointBeyondTheEnd() {
        let p = shape.project(LocalPoint(x: 1000, y: 1030))
        XCTAssertEqual(p.distance, 30, accuracy: 0.01)
        XCTAssertEqual(p.along, 2000, accuracy: 0.01)
    }

    /// Bounding box: 0 inside, real distance outside.
    func testBoxDistance() {
        XCTAssertEqual(shape.boxDistance(to: LocalPoint(x: 500, y: 500)), 0)
        XCTAssertEqual(shape.boxDistance(to: LocalPoint(x: -300, y: -400)), 500, accuracy: 0.01)
    }

    /// The local map gives real distances: same result as the haversine formula.
    func testLocalMapMatchesHaversine() {
        let a = MobilePosition(mobileId: "A", timestamp: Date(), latitude: 49.40, longitude: 2.80, speed: nil, course: nil)
        let b = MobilePosition(mobileId: "B", timestamp: Date(), latitude: 49.43, longitude: 2.85, speed: nil, course: nil)
        let pa = LocalMap.point(lat: a.latitude, lon: a.longitude)
        let pb = LocalMap.point(lat: b.latitude, lon: b.longitude)
        XCTAssertEqual(hypot(pb.x - pa.x, pb.y - pa.y), FleetDetector.distance(a, b), accuracy: 5)
    }
}
