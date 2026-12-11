import XCTest
@testable import FleetDetection

/// Tests du filtre de Kalman : il doit rapprocher les positions de la réalité.
final class PositionFilterTests: XCTestCase {

    private let metersPerDegree = 6_371_000.0 * .pi / 180
    private let lat0 = 49.4179, lon0 = 2.8261

    /// Trajet réel : vers le nord-est (cap 45°) à `speed` m/s.
    /// Mesures : bruit GPS de ±`noise` m sur la position, ±0,5 m/s et ±5° sur la vitesse et le cap.
    private func trip(speed: Double, noise: Double, seconds: Int, seed: UInt64)
        -> (truth: [(north: Double, east: Double)], measured: [MobilePosition]) {
        var rng = SeededGenerator(seed: seed)
        let rad = 45.0 * .pi / 180
        let lonFactor = metersPerDegree * cos(lat0 * .pi / 180)
        var truth: [(north: Double, east: Double)] = []
        var measured: [MobilePosition] = []
        for t in 0..<seconds {
            let north = speed * Double(t) * cos(rad), east = speed * Double(t) * sin(rad)
            truth.append((north, east))
            measured.append(MobilePosition(
                mobileId: "A", timestamp: Date(timeIntervalSince1970: Double(t)),
                latitude: lat0 + (north + Double.random(in: -noise...noise, using: &rng)) / metersPerDegree,
                longitude: lon0 + (east + Double.random(in: -noise...noise, using: &rng)) / lonFactor,
                speed: speed + Double.random(in: -0.5...0.5, using: &rng),
                course: 45 + Double.random(in: -5...5, using: &rng),
                accuracy: noise))
        }
        return (truth, measured)
    }

    /// Erreur moyenne (m) entre les positions et la réalité, en ignorant les 5 premières
    /// secondes, le temps que le filtre se stabilise.
    private func meanError(_ positions: [MobilePosition], _ truth: [(north: Double, east: Double)]) -> Double {
        let lonFactor = metersPerDegree * cos(lat0 * .pi / 180)
        let errors = zip(positions, truth).dropFirst(5).map { p, real in
            hypot((p.latitude - lat0) * metersPerDegree - real.north,
                  (p.longitude - lon0) * lonFactor - real.east)
        }
        return errors.reduce(0, +) / Double(errors.count)
    }

    /// Bus à 10 m/s, bruit de ±10 m : le filtre divise l'erreur au moins par 2.
    func testFilterReducesErrorWhileMoving() {
        let (truth, measured) = trip(speed: 10, noise: 10, seconds: 60, seed: 1)
        let raw = meanError(measured, truth)
        let filtered = meanError(PositionFilter.smooth(measured), truth)
        XCTAssertLessThan(filtered, raw / 2, "brut \(raw) m, filtré \(filtered) m")
    }

    /// Mobile immobile, bruit de ±10 m : le filtre réduit aussi l'erreur.
    func testFilterReducesErrorWhenStill() {
        let (truth, measured) = trip(speed: 0, noise: 10, seconds: 60, seed: 2)
        let still = measured.map {
            MobilePosition(mobileId: $0.mobileId, timestamp: $0.timestamp, latitude: $0.latitude,
                           longitude: $0.longitude, speed: 0, course: nil, accuracy: $0.accuracy)
        }
        XCTAssertLessThan(meanError(PositionFilter.smooth(still), truth), meanError(still, truth) / 2)
    }

    /// La vitesse et le cap filtrés restent proches de la réalité (10 m/s, 45°).
    func testFilteredSpeedAndCourse() {
        let (_, measured) = trip(speed: 10, noise: 10, seconds: 60, seed: 3)
        let last = PositionFilter.smooth(measured).last!
        XCTAssertEqual(last.speed!, 10, accuracy: 0.5)
        XCTAssertEqual(last.course!, 45, accuracy: 3)
    }

    /// La première position d'un mobile est renvoyée telle quelle.
    func testFirstPositionIsUnchanged() {
        let (_, measured) = trip(speed: 10, noise: 10, seconds: 1, seed: 4)
        XCTAssertEqual(PositionFilter.smooth(measured), measured)
    }

    /// Après plus de 10 s sans nouvelles, le filtre repart de la mesure.
    func testRestartsAfterLongGap() {
        let (_, measured) = trip(speed: 10, noise: 10, seconds: 30, seed: 5)
        let withGap = Array(measured[0..<5]) + [measured[25]]
        XCTAssertEqual(PositionFilter.smooth(withGap).last, measured[25])
    }

    /// Chaque mobile a son propre filtre.
    func testMobilesAreFilteredSeparately() {
        let (_, a) = trip(speed: 10, noise: 10, seconds: 10, seed: 6)
        let b = a.map { MobilePosition(mobileId: "B", timestamp: $0.timestamp, latitude: $0.latitude + 0.01,
                                       longitude: $0.longitude, speed: $0.speed, course: $0.course,
                                       accuracy: $0.accuracy) }
        let filtered = PositionFilter.smooth(a + b)
        let onlyA = PositionFilter.smooth(a)
        XCTAssertEqual(filtered.filter { $0.mobileId == "A" }, onlyA)
    }

    /// Même résultat quel que soit l'ordre d'arrivée (EXG-EF-10).
    func testResultDoesNotDependOnInputOrder() {
        let (_, measured) = trip(speed: 10, noise: 10, seconds: 20, seed: 7)
        XCTAssertEqual(PositionFilter.smooth(measured), PositionFilter.smooth(measured.reversed()))
    }
}
