import XCTest
@testable import FleetDetection

/// Fleet tracking tests (EXG-F-13, EXG-F-14, EXG-F-15).
final class FleetTrackerTests: XCTestCase {

    private func result(_ fleets: [[String]]) -> DetectionResult {
        DetectionResult(fleets: fleets, isolated: [])
    }

    /// Two new fleets: numbers 1 and 2.
    func testNewFleetsGetNewIds() {
        var tracker = FleetTracker()
        XCTAssertEqual(tracker.update(with: result([["A", "B"], ["C", "D"]])),
                       [TrackedFleet(id: 1, members: ["A", "B"]), TrackedFleet(id: 2, members: ["C", "D"])])
    }

    /// The same fleet keeps its number from one detection to the next (EXG-F-13).
    func testSameFleetKeepsItsId() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["C", "D"]]))
        _ = tracker.update(with: result([["A", "B"], ["C", "D"]]))
        // [A, B] is sorted before [C, D] by the detection, but [C, D] keeps number 1.
        XCTAssertEqual(tracker.fleetId(of: "C"), 1)
        XCTAssertEqual(tracker.fleetId(of: "A"), 2)
    }

    /// A passenger gets off: removed, the fleet keeps its number (EXG-F-14).
    func testMobileLeavingIsRemoved() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B", "C"]]))
        XCTAssertEqual(tracker.update(with: result([["A", "B"]])), [TrackedFleet(id: 1, members: ["A", "B"])])
        XCTAssertNil(tracker.fleetId(of: "C"))
    }

    /// A passenger gets on: added to the existing fleet (EXG-F-15).
    func testMobileJoiningIsAdded() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B"]]))
        XCTAssertEqual(tracker.update(with: result([["A", "B", "C"]])), [TrackedFleet(id: 1, members: ["A", "B", "C"])])
    }

    /// All passengers change little by little: the fleet keeps its number.
    func testFleetSurvivesGradualChange() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B"]]))
        _ = tracker.update(with: result([["B", "C"]]))
        XCTAssertEqual(tracker.update(with: result([["C", "D"]])), [TrackedFleet(id: 1, members: ["C", "D"])])
    }

    /// A vanished fleet does not give its number back: the next one gets a new number.
    func testIdsAreNeverReused() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B"]]))
        _ = tracker.update(with: result([]))
        XCTAssertEqual(tracker.update(with: result([["A", "B"]])), [TrackedFleet(id: 2, members: ["A", "B"])])
    }

    /// A fleet splits in two: the group keeping the most members keeps the number.
    func testSplitFleetKeepsIdForLargestPart() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B", "C", "D", "E"]]))
        let fleets = tracker.update(with: result([["A", "B"], ["C", "D", "E"]]))
        XCTAssertEqual(fleets, [TrackedFleet(id: 1, members: ["C", "D", "E"]), TrackedFleet(id: 2, members: ["A", "B"])])
    }

    /// With the real detection: a passenger gets on the bus between two windows.
    func testWithDetectorPassengerBoards() {
        func pos(_ id: String, t: Double, dLat: Double) -> MobilePosition {
            MobilePosition(mobileId: id, timestamp: Date(timeIntervalSince1970: t),
                           latitude: 49.4179 + dLat, longitude: 2.8261, speed: 10, course: 0)
        }
        var tracker = FleetTracker()
        // t = 0: bus (A, B); C is 1 km away.
        _ = tracker.update(with: FleetDetector.detect([pos("A", t: 0, dLat: 0), pos("B", t: 0, dLat: 0.0001),
                                                       pos("C", t: 0, dLat: 0.01)]))
        XCTAssertEqual(tracker.fleets, [TrackedFleet(id: 1, members: ["A", "B"])])
        // t = 30: C is in the bus.
        _ = tracker.update(with: FleetDetector.detect([pos("A", t: 30, dLat: 0.003), pos("B", t: 30, dLat: 0.0031),
                                                       pos("C", t: 30, dLat: 0.0032)]))
        XCTAssertEqual(tracker.fleets, [TrackedFleet(id: 1, members: ["A", "B", "C"])])
    }
}
