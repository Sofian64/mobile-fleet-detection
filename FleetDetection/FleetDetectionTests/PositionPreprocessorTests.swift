import XCTest
@testable import FleetDetection

/// Preprocessing tests (EXG-F-09, EXG-F-10). Rule of thumb: 0.0001° of latitude ≈ 11 m.
final class PositionPreprocessorTests: XCTestCase {

    private func pos(_ id: String = "A", t: Double, dLat: Double = 0, dLon: Double = 0,
                     speed: Double? = 10, course: Double? = 0, accuracy: Double? = 5) -> MobilePosition {
        MobilePosition(mobileId: id, timestamp: Date(timeIntervalSince1970: t),
                       latitude: 49.4179 + dLat, longitude: 2.8261 + dLon,
                       speed: speed, course: course, accuracy: accuracy)
    }

    /// Normal positions (10 m/s): all kept.
    func testNormalPositionsAreKept() {
        let positions = [pos(t: 0), pos(t: 1, dLat: 0.0001), pos(t: 2, dLat: 0.0002)]
        XCTAssertEqual(PositionPreprocessor.clean(positions), positions)
    }

    /// Accuracy of 80 m (> 50 m): removed. Unknown accuracy: kept.
    func testInaccuratePositionIsRemoved() {
        let kept = PositionPreprocessor.clean([pos(t: 0, accuracy: 80), pos(t: 1, accuracy: nil)])
        XCTAssertEqual(kept.map(\.timestamp), [Date(timeIntervalSince1970: 1)])
    }

    /// Jump of 1.1 km in 2 s (550 m/s): removed; the next position,
    /// normal compared with the last kept one, is kept.
    func testImpossibleJumpIsRemoved() {
        let kept = PositionPreprocessor.clean([
            pos(t: 0), pos(t: 2, dLat: 0.01), pos(t: 3, dLat: 0.0003)
        ])
        XCTAssertEqual(kept.map(\.timestamp.timeIntervalSince1970), [0, 3])
    }

    /// 100 km/h threshold: 80 km/h (22 m in 1 s) is kept, 120 km/h (33 m in 1 s) is removed.
    func testMaxSpeedIs100KmPerHour() {
        XCTAssertEqual(PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0002)]).count, 2)
        XCTAssertEqual(PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0003)]).count, 1)
    }

    /// After more than 10 s, the previous position is too old to judge:
    /// a large move is accepted (leaving a tunnel, for example).
    func testJumpAfterLongGapIsKept() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 20, dLat: 0.1)])
        XCTAssertEqual(kept.count, 2)
    }

    /// Two measurements 0.2 s apart: too close to judge a jump, kept.
    func testVeryCloseMeasurementsAreNotJudged() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 0.2, dLat: 0.0002)])
        XCTAssertEqual(kept.count, 2)
    }

    /// Same timestamp as an already kept position: duplicate removed.
    func testDuplicateTimestampIsRemoved() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 0, dLat: 0.0001)])
        XCTAssertEqual(kept.count, 1)
    }

    /// A late position (older than the last kept one) is removed.
    func testLatePositionIsRemoved() {
        var preprocessor = PositionPreprocessor()
        XCTAssertNotNil(preprocessor.process(pos(t: 5)))
        XCTAssertNil(preprocessor.process(pos(t: 4)))
    }

    /// Each mobile is judged against its own positions.
    func testMobilesAreJudgedSeparately() {
        let kept = PositionPreprocessor.clean([pos("A", t: 0), pos("B", t: 1, dLat: 0.01)])
        XCTAssertEqual(kept.count, 2)
    }

    /// Same result whatever the arrival order (EXG-EF-10).
    func testResultDoesNotDependOnInputOrder() {
        let positions = [pos("A", t: 0), pos("B", t: 0, dLat: 0.001),
                         pos("A", t: 2, dLat: 0.01), pos("B", t: 1, dLat: 0.0011)]
        XCTAssertEqual(PositionPreprocessor.clean(positions),
                       PositionPreprocessor.clean(positions.reversed()))
    }

    // MARK: - Computed speed and heading (EXG-F-09)

    /// Missing speed: 22.2 m travelled in 2 s, i.e. about 11.1 m/s.
    func testMissingSpeedIsComputed() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 2, dLat: 0.0002, speed: nil)])
        XCTAssertEqual(kept[1].speed!, 11.1, accuracy: 0.1)
    }

    /// Missing heading: moving north, so about 0°.
    func testMissingCourseIsComputed() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0001, course: nil)])
        XCTAssertEqual(kept[1].course!, 0, accuracy: 0.5)
    }

    /// Values given by the GPS are not replaced.
    func testKnownValuesAreNotReplaced() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0001, speed: 3, course: 45)])
        XCTAssertEqual(kept[1].speed, 3)
        XCTAssertEqual(kept[1].course, 45)
    }

    /// First position of a mobile: nothing to compare with, values stay unknown.
    func testFirstPositionStaysUnknown() {
        let kept = PositionPreprocessor.clean([pos(t: 0, speed: nil, course: nil)])
        XCTAssertNil(kept[0].speed)
        XCTAssertNil(kept[0].course)
    }

    /// Still (less than 2 m travelled): near-zero speed, unknown heading.
    func testCourseStaysUnknownWhenStill() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.00001, speed: nil, course: nil)])
        XCTAssertEqual(kept[1].speed!, 1.1, accuracy: 0.1)
        XCTAssertNil(kept[1].course)
    }

    /// Heading in the four directions: north 0°, east 90°, south 180°, west 270°.
    func testBearing() {
        let origin = pos(t: 0)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLat: 0.001)), 0, accuracy: 0.5)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLon: 0.001)), 90, accuracy: 0.5)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLat: -0.001)), 180, accuracy: 0.5)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLon: -0.001)), 270, accuracy: 0.5)
    }
}
