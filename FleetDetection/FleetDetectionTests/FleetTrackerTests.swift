import XCTest
@testable import FleetDetection

/// Tests du suivi des flottes (EXG-F-13, EXG-F-14, EXG-F-15).
final class FleetTrackerTests: XCTestCase {

    private func result(_ fleets: [[String]]) -> DetectionResult {
        DetectionResult(fleets: fleets, isolated: [])
    }

    /// Deux nouvelles flottes : numéros 1 et 2.
    func testNewFleetsGetNewIds() {
        var tracker = FleetTracker()
        XCTAssertEqual(tracker.update(with: result([["A", "B"], ["C", "D"]])),
                       [TrackedFleet(id: 1, members: ["A", "B"]), TrackedFleet(id: 2, members: ["C", "D"])])
    }

    /// La même flotte garde son numéro d'une détection à l'autre (EXG-F-13).
    func testSameFleetKeepsItsId() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["C", "D"]]))
        _ = tracker.update(with: result([["A", "B"], ["C", "D"]]))
        // [A, B] est triée avant [C, D] par la détection, mais [C, D] garde le numéro 1.
        XCTAssertEqual(tracker.fleetId(of: "C"), 1)
        XCTAssertEqual(tracker.fleetId(of: "A"), 2)
    }

    /// Un passager descend : il est retiré, la flotte garde son numéro (EXG-F-14).
    func testMobileLeavingIsRemoved() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B", "C"]]))
        XCTAssertEqual(tracker.update(with: result([["A", "B"]])), [TrackedFleet(id: 1, members: ["A", "B"])])
        XCTAssertNil(tracker.fleetId(of: "C"))
    }

    /// Un passager monte : il est ajouté à la flotte existante (EXG-F-15).
    func testMobileJoiningIsAdded() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B"]]))
        XCTAssertEqual(tracker.update(with: result([["A", "B", "C"]])), [TrackedFleet(id: 1, members: ["A", "B", "C"])])
    }

    /// Tous les passagers changent petit à petit : la flotte garde son numéro.
    func testFleetSurvivesGradualChange() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B"]]))
        _ = tracker.update(with: result([["B", "C"]]))
        XCTAssertEqual(tracker.update(with: result([["C", "D"]])), [TrackedFleet(id: 1, members: ["C", "D"])])
    }

    /// Une flotte disparue ne rend pas son numéro : la suivante reçoit un nouveau numéro.
    func testIdsAreNeverReused() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B"]]))
        _ = tracker.update(with: result([]))
        XCTAssertEqual(tracker.update(with: result([["A", "B"]])), [TrackedFleet(id: 2, members: ["A", "B"])])
    }

    /// Une flotte se coupe en deux : le groupe qui garde le plus de membres garde le numéro.
    func testSplitFleetKeepsIdForLargestPart() {
        var tracker = FleetTracker()
        _ = tracker.update(with: result([["A", "B", "C", "D", "E"]]))
        let fleets = tracker.update(with: result([["A", "B"], ["C", "D", "E"]]))
        XCTAssertEqual(fleets, [TrackedFleet(id: 1, members: ["C", "D", "E"]), TrackedFleet(id: 2, members: ["A", "B"])])
    }

    /// Avec la vraie détection : un passager monte dans le bus entre deux fenêtres.
    func testWithDetectorPassengerBoards() {
        func pos(_ id: String, t: Double, dLat: Double) -> MobilePosition {
            MobilePosition(mobileId: id, timestamp: Date(timeIntervalSince1970: t),
                           latitude: 49.4179 + dLat, longitude: 2.8261, speed: 10, course: 0)
        }
        var tracker = FleetTracker()
        // t = 0 : bus (A, B) ; C est à 1 km.
        _ = tracker.update(with: FleetDetector.detect([pos("A", t: 0, dLat: 0), pos("B", t: 0, dLat: 0.0001),
                                                       pos("C", t: 0, dLat: 0.01)]))
        XCTAssertEqual(tracker.fleets, [TrackedFleet(id: 1, members: ["A", "B"])])
        // t = 30 : C est dans le bus.
        _ = tracker.update(with: FleetDetector.detect([pos("A", t: 30, dLat: 0.003), pos("B", t: 30, dLat: 0.0031),
                                                       pos("C", t: 30, dLat: 0.0032)]))
        XCTAssertEqual(tracker.fleets, [TrackedFleet(id: 1, members: ["A", "B", "C"])])
    }
}
