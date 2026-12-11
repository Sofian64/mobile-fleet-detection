import XCTest
@testable import FleetDetection

/// Detection tests with hand-written positions.
/// Rule of thumb: 0.0001° of latitude ≈ 11 m.
final class FleetDetectorTests: XCTestCase {

    /// Builds a position near Compiègne, `t` seconds after time 0.
    private func pos(_ id: String, t: Double = 0, dLat: Double = 0, dLon: Double = 0,
                     speed: Double? = 10, course: Double? = 90) -> MobilePosition {
        MobilePosition(mobileId: id, timestamp: Date(timeIntervalSince1970: t),
                       latitude: 49.4179 + dLat, longitude: 2.8261 + dLon,
                       speed: speed, course: course)
    }

    func testNoPositionGivesEmptyResult() {
        XCTAssertEqual(FleetDetector.detect([]), DetectionResult(fleets: [], isolated: []))
    }

    /// Two mobiles side by side, same speed, same heading: one fleet.
    func testTwoMobilesTogetherFormAFleet() {
        let result = FleetDetector.detect([pos("A"), pos("B", dLat: 0.0001)])
        XCTAssertEqual(result.fleets, [["A", "B"]])
        XCTAssertEqual(result.isolated, [])
    }

    /// A single mobile is not enough (N = 2): it is isolated.
    func testSingleMobileIsIsolated() {
        let result = FleetDetector.detect([pos("A")])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A"])
    }

    /// Too far apart (about 55 m > 30 m): no fleet.
    func testDistantMobilesAreNotTogether() {
        let result = FleetDetector.detect([pos("A"), pos("B", dLat: 0.0005)])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A", "B"])
    }

    /// Speeds too different (10 and 13 m/s): no fleet.
    func testDifferentSpeedsAreNotTogether() {
        let result = FleetDetector.detect([pos("A", speed: 10), pos("B", speed: 13)])
        XCTAssertEqual(result.fleets, [])
    }

    /// Opposite headings (two buses crossing): no fleet.
    func testOppositeCoursesAreNotTogether() {
        let result = FleetDetector.detect([pos("A", course: 90), pos("B", course: 270)])
        XCTAssertEqual(result.fleets, [])
    }

    /// 359° and 1° are only 2° apart.
    func testCourseDifferenceIsMeasuredOnACircle() {
        XCTAssertEqual(FleetDetector.courseDifference(359, 1), 2, accuracy: 1e-9)
        XCTAssertEqual(FleetDetector.courseDifference(10, 350), 20, accuracy: 1e-9)
        XCTAssertEqual(FleetDetector.courseDifference(0, 180), 180, accuracy: 1e-9)
        let result = FleetDetector.detect([pos("A", course: 359), pos("B", course: 1)])
        XCTAssertEqual(result.fleets, [["A", "B"]])
    }

    /// Nearly still mobiles (1 m/s < 2 m/s): ignored, so isolated.
    func testStillMobilesAreIgnored() {
        let result = FleetDetector.detect([pos("A", speed: 1), pos("B", speed: 1)])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A", "B"])
    }

    /// Unknown speed or heading: cannot be compared, the mobile is isolated.
    func testMissingSpeedOrCourseIsIsolated() {
        let result = FleetDetector.detect([pos("A"), pos("B", speed: nil), pos("C", course: nil)])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A", "B", "C"])
    }

    /// A~B and B~C, but A and C are 44 m apart: all three in the same fleet
    /// (chaining effect, an accepted limitation).
    func testMobilesLinkedThroughAnotherFormOneFleet() {
        let result = FleetDetector.detect([pos("A"), pos("B", dLat: 0.0002), pos("C", dLat: 0.0004)])
        XCTAssertEqual(result.fleets, [["A", "B", "C"]])
    }

    /// A bus, a car far away and a pedestrian: one fleet and isolated mobiles.
    func testFleetAndIsolatedMobiles() {
        let result = FleetDetector.detect([
            pos("bus1"), pos("bus2", dLon: 0.0001), pos("bus3", dLat: -0.0001),
            pos("car", dLat: 0.01),
            pos("walker", dLat: 0.0001, speed: 1.2)
        ])
        XCTAssertEqual(result.fleets, [["bus1", "bus2", "bus3"]])
        XCTAssertEqual(result.isolated, ["car", "walker"])
    }

    /// Two separate fleets, sorted by identifier.
    func testTwoSeparateFleets() {
        let result = FleetDetector.detect([
            pos("D"), pos("C", dLat: 0.0001),
            pos("B", dLat: 0.01), pos("A", dLat: 0.0101)
        ])
        XCTAssertEqual(result.fleets, [["A", "B"], ["C", "D"]])
        XCTAssertEqual(result.fleetIndex(of: "C"), 1)
        XCTAssertNil(result.fleetIndex(of: "E"))
    }

    /// Time window (10 s): a position that is too old is no longer used,
    /// and only the last position of each mobile counts.
    func testOnlyRecentPositionsAreUsed() {
        let result = FleetDetector.detect([
            pos("A", t: 0), pos("B", t: 0),                      // together 30 s ago
            pos("A", t: 30), pos("B", t: 30, dLat: 0.01)          // apart now
        ])
        XCTAssertEqual(result.fleets, [])

        let old = FleetDetector.detect([pos("A", t: 0), pos("B", t: 0), pos("C", t: 30)])
        XCTAssertEqual(old.isolated, ["C"])                      // A and B left the window
    }

    /// Same set of positions in another order: same result (EXG-EF-10).
    func testResultDoesNotDependOnInputOrder() {
        let positions = [pos("A"), pos("B", dLat: 0.0001), pos("C", dLat: 0.01),
                         pos("D", dLat: 0.0101), pos("E", dLat: 0.05)]
        let expected = FleetDetector.detect(positions)
        XCTAssertEqual(FleetDetector.detect(positions.reversed()), expected)
        XCTAssertEqual(FleetDetector.detect([positions[2], positions[4], positions[0], positions[3], positions[1]]), expected)
    }

    /// 0.0001° of latitude ≈ 11.1 m.
    func testDistance() {
        XCTAssertEqual(FleetDetector.distance(pos("A"), pos("B", dLat: 0.0001)), 11.1, accuracy: 0.1)
    }
}
