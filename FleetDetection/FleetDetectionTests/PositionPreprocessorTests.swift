import XCTest
@testable import FleetDetection

/// Tests du prétraitement (EXG-F-09, EXG-F-10). Repère : 0,0001° de latitude ≈ 11 m.
final class PositionPreprocessorTests: XCTestCase {

    private func pos(_ id: String = "A", t: Double, dLat: Double = 0, dLon: Double = 0,
                     speed: Double? = 10, course: Double? = 0, accuracy: Double? = 5) -> MobilePosition {
        MobilePosition(mobileId: id, timestamp: Date(timeIntervalSince1970: t),
                       latitude: 49.4179 + dLat, longitude: 2.8261 + dLon,
                       speed: speed, course: course, accuracy: accuracy)
    }

    /// Positions normales (10 m/s) : toutes gardées.
    func testNormalPositionsAreKept() {
        let positions = [pos(t: 0), pos(t: 1, dLat: 0.0001), pos(t: 2, dLat: 0.0002)]
        XCTAssertEqual(PositionPreprocessor.clean(positions), positions)
    }

    /// Précision de 80 m (> 50 m) : écartée. Précision inconnue : gardée.
    func testInaccuratePositionIsRemoved() {
        let kept = PositionPreprocessor.clean([pos(t: 0, accuracy: 80), pos(t: 1, accuracy: nil)])
        XCTAssertEqual(kept.map(\.timestamp), [Date(timeIntervalSince1970: 1)])
    }

    /// Saut de 1,1 km en 2 s (550 m/s) : écarté, et la position suivante,
    /// normale par rapport à la dernière gardée, est gardée.
    func testImpossibleJumpIsRemoved() {
        let kept = PositionPreprocessor.clean([
            pos(t: 0), pos(t: 2, dLat: 0.01), pos(t: 3, dLat: 0.0003)
        ])
        XCTAssertEqual(kept.map(\.timestamp.timeIntervalSince1970), [0, 3])
    }

    /// Seuil de 100 km/h : 80 km/h (22 m en 1 s) est gardé, 120 km/h (33 m en 1 s) est écarté.
    func testMaxSpeedIs100KmPerHour() {
        XCTAssertEqual(PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0002)]).count, 2)
        XCTAssertEqual(PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0003)]).count, 1)
    }

    /// Après plus de 10 s, la position précédente est trop ancienne pour juger :
    /// un grand déplacement est accepté (sortie de tunnel, par exemple).
    func testJumpAfterLongGapIsKept() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 20, dLat: 0.1)])
        XCTAssertEqual(kept.count, 2)
    }

    /// Deux mesures à 0,2 s d'écart : trop proches pour juger un saut, on garde.
    func testVeryCloseMeasurementsAreNotJudged() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 0.2, dLat: 0.0002)])
        XCTAssertEqual(kept.count, 2)
    }

    /// Même horodatage qu'une position déjà gardée : doublon écarté.
    func testDuplicateTimestampIsRemoved() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 0, dLat: 0.0001)])
        XCTAssertEqual(kept.count, 1)
    }

    /// Une position arrivée en retard (plus ancienne que la dernière gardée) est écartée.
    func testLatePositionIsRemoved() {
        var preprocessor = PositionPreprocessor()
        XCTAssertNotNil(preprocessor.process(pos(t: 5)))
        XCTAssertNil(preprocessor.process(pos(t: 4)))
    }

    /// Chaque mobile est jugé par rapport à ses propres positions.
    func testMobilesAreJudgedSeparately() {
        let kept = PositionPreprocessor.clean([pos("A", t: 0), pos("B", t: 1, dLat: 0.01)])
        XCTAssertEqual(kept.count, 2)
    }

    /// Même résultat quel que soit l'ordre d'arrivée (EXG-EF-10).
    func testResultDoesNotDependOnInputOrder() {
        let positions = [pos("A", t: 0), pos("B", t: 0, dLat: 0.001),
                         pos("A", t: 2, dLat: 0.01), pos("B", t: 1, dLat: 0.0011)]
        XCTAssertEqual(PositionPreprocessor.clean(positions),
                       PositionPreprocessor.clean(positions.reversed()))
    }

    // MARK: - Vitesse et cap calculés (EXG-F-09)

    /// Vitesse absente : 22,2 m parcourus en 2 s, soit environ 11,1 m/s.
    func testMissingSpeedIsComputed() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 2, dLat: 0.0002, speed: nil)])
        XCTAssertEqual(kept[1].speed!, 11.1, accuracy: 0.1)
    }

    /// Cap absent : déplacement vers le nord, donc environ 0°.
    func testMissingCourseIsComputed() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0001, course: nil)])
        XCTAssertEqual(kept[1].course!, 0, accuracy: 0.5)
    }

    /// Les valeurs données par le GPS ne sont pas remplacées.
    func testKnownValuesAreNotReplaced() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.0001, speed: 3, course: 45)])
        XCTAssertEqual(kept[1].speed, 3)
        XCTAssertEqual(kept[1].course, 45)
    }

    /// Première position d'un mobile : rien pour comparer, les valeurs restent absentes.
    func testFirstPositionStaysUnknown() {
        let kept = PositionPreprocessor.clean([pos(t: 0, speed: nil, course: nil)])
        XCTAssertNil(kept[0].speed)
        XCTAssertNil(kept[0].course)
    }

    /// Immobile (moins de 2 m parcourus) : vitesse quasi nulle, cap inconnu.
    func testCourseStaysUnknownWhenStill() {
        let kept = PositionPreprocessor.clean([pos(t: 0), pos(t: 1, dLat: 0.00001, speed: nil, course: nil)])
        XCTAssertEqual(kept[1].speed!, 1.1, accuracy: 0.1)
        XCTAssertNil(kept[1].course)
    }

    /// Cap sur les quatre directions : nord 0°, est 90°, sud 180°, ouest 270°.
    func testBearing() {
        let origin = pos(t: 0)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLat: 0.001)), 0, accuracy: 0.5)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLon: 0.001)), 90, accuracy: 0.5)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLat: -0.001)), 180, accuracy: 0.5)
        XCTAssertEqual(PositionPreprocessor.bearing(from: origin, to: pos(t: 1, dLon: -0.001)), 270, accuracy: 0.5)
    }
}
