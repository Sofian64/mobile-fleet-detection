import XCTest
@testable import FleetDetection

/// Tests de la détection avec des positions écrites à la main.
/// Repère : 0,0001° de latitude ≈ 11 m.
final class FleetDetectorTests: XCTestCase {

    /// Fabrique une position près de Compiègne, `t` secondes après l'instant 0.
    private func pos(_ id: String, t: Double = 0, dLat: Double = 0, dLon: Double = 0,
                     speed: Double? = 10, course: Double? = 90) -> MobilePosition {
        MobilePosition(mobileId: id, timestamp: Date(timeIntervalSince1970: t),
                       latitude: 49.4179 + dLat, longitude: 2.8261 + dLon,
                       speed: speed, course: course)
    }

    func testNoPositionGivesEmptyResult() {
        XCTAssertEqual(FleetDetector.detect([]), DetectionResult(fleets: [], isolated: []))
    }

    /// Deux mobiles côte à côte, même vitesse, même cap : une flotte.
    func testTwoMobilesTogetherFormAFleet() {
        let result = FleetDetector.detect([pos("A"), pos("B", dLat: 0.0001)])
        XCTAssertEqual(result.fleets, [["A", "B"]])
        XCTAssertEqual(result.isolated, [])
    }

    /// Un seul mobile ne suffit pas (N = 2) : il est isolé.
    func testSingleMobileIsIsolated() {
        let result = FleetDetector.detect([pos("A")])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A"])
    }

    /// Trop loin (environ 55 m > 30 m) : pas de flotte.
    func testDistantMobilesAreNotTogether() {
        let result = FleetDetector.detect([pos("A"), pos("B", dLat: 0.0005)])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A", "B"])
    }

    /// Vitesses trop différentes (10 et 13 m/s) : pas de flotte.
    func testDifferentSpeedsAreNotTogether() {
        let result = FleetDetector.detect([pos("A", speed: 10), pos("B", speed: 13)])
        XCTAssertEqual(result.fleets, [])
    }

    /// Caps opposés (croisement de deux bus) : pas de flotte.
    func testOppositeCoursesAreNotTogether() {
        let result = FleetDetector.detect([pos("A", course: 90), pos("B", course: 270)])
        XCTAssertEqual(result.fleets, [])
    }

    /// 359° et 1° ne sont qu'à 2° l'un de l'autre.
    func testCourseDifferenceIsMeasuredOnACircle() {
        XCTAssertEqual(FleetDetector.courseDifference(359, 1), 2, accuracy: 1e-9)
        XCTAssertEqual(FleetDetector.courseDifference(10, 350), 20, accuracy: 1e-9)
        XCTAssertEqual(FleetDetector.courseDifference(0, 180), 180, accuracy: 1e-9)
        let result = FleetDetector.detect([pos("A", course: 359), pos("B", course: 1)])
        XCTAssertEqual(result.fleets, [["A", "B"]])
    }

    /// Mobiles quasi immobiles (1 m/s < 2 m/s) : ignorés, donc isolés.
    func testStillMobilesAreIgnored() {
        let result = FleetDetector.detect([pos("A", speed: 1), pos("B", speed: 1)])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A", "B"])
    }

    /// Vitesse ou cap inconnu : on ne peut pas comparer, le mobile est isolé.
    func testMissingSpeedOrCourseIsIsolated() {
        let result = FleetDetector.detect([pos("A"), pos("B", speed: nil), pos("C", course: nil)])
        XCTAssertEqual(result.fleets, [])
        XCTAssertEqual(result.isolated, ["A", "B", "C"])
    }

    /// A~B et B~C, mais A et C à 44 m : tous les trois dans la même flotte
    /// (effet de chaîne, limite assumée de la V1).
    func testMobilesLinkedThroughAnotherFormOneFleet() {
        let result = FleetDetector.detect([pos("A"), pos("B", dLat: 0.0002), pos("C", dLat: 0.0004)])
        XCTAssertEqual(result.fleets, [["A", "B", "C"]])
    }

    /// Un bus, une seconde voiture loin, et un piéton : une flotte et des isolés.
    func testFleetAndIsolatedMobiles() {
        let result = FleetDetector.detect([
            pos("bus1"), pos("bus2", dLon: 0.0001), pos("bus3", dLat: -0.0001),
            pos("car", dLat: 0.01),
            pos("walker", dLat: 0.0001, speed: 1.2)
        ])
        XCTAssertEqual(result.fleets, [["bus1", "bus2", "bus3"]])
        XCTAssertEqual(result.isolated, ["car", "walker"])
    }

    /// Deux flottes distinctes, triées par identifiant.
    func testTwoSeparateFleets() {
        let result = FleetDetector.detect([
            pos("D"), pos("C", dLat: 0.0001),
            pos("B", dLat: 0.01), pos("A", dLat: 0.0101)
        ])
        XCTAssertEqual(result.fleets, [["A", "B"], ["C", "D"]])
        XCTAssertEqual(result.fleetIndex(of: "C"), 1)
        XCTAssertNil(result.fleetIndex(of: "E"))
    }

    /// Fenêtre temporelle (10 s) : une position trop ancienne n'est plus prise en compte,
    /// et seule la dernière position de chaque mobile compte.
    func testOnlyRecentPositionsAreUsed() {
        let result = FleetDetector.detect([
            pos("A", t: 0), pos("B", t: 0),                      // ensemble il y a 30 s
            pos("A", t: 30), pos("B", t: 30, dLat: 0.01)          // séparés maintenant
        ])
        XCTAssertEqual(result.fleets, [])

        let old = FleetDetector.detect([pos("A", t: 0), pos("B", t: 0), pos("C", t: 30)])
        XCTAssertEqual(old.isolated, ["C"])                      // A et B sont sortis de la fenêtre
    }

    /// Même jeu de positions dans un autre ordre : même résultat (EXG-EF-10).
    func testResultDoesNotDependOnInputOrder() {
        let positions = [pos("A"), pos("B", dLat: 0.0001), pos("C", dLat: 0.01),
                         pos("D", dLat: 0.0101), pos("E", dLat: 0.05)]
        let expected = FleetDetector.detect(positions)
        XCTAssertEqual(FleetDetector.detect(positions.reversed()), expected)
        XCTAssertEqual(FleetDetector.detect([positions[2], positions[4], positions[0], positions[3], positions[1]]), expected)
    }

    /// 0,0001° de latitude ≈ 11,1 m.
    func testDistance() {
        XCTAssertEqual(FleetDetector.distance(pos("A"), pos("B", dLat: 0.0001)), 11.1, accuracy: 0.1)
    }
}
