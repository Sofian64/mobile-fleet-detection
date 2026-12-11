import Foundation
import XCTest
@testable import FleetDetection

/// Générateur de nombres « au hasard » à graine fixe (algorithme SplitMix64) :
/// la même graine donne toujours la même suite, donc le test est reproductible (EXG-EF-10).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Robustesse (EXG-EF-04) : avec 20 % de positions manquantes,
/// au moins 85 % des flottes doivent être détectées.
final class RobustnessTests: XCTestCase {

    /// Un mobile du scénario : départ, vitesse et cap constants.
    private struct Mover {
        let id: String
        let startLat: Double
        let startLon: Double
        let speed: Double      // m/s
        let course: Double     // degrés
    }

    /// Scénario : 10 bus de 3 passagers, éloignés de 1 km les uns des autres,
    /// et 10 mobiles isolés (voitures, piétons). Retourne aussi les flottes attendues.
    private func scenario(_ rng: inout SeededGenerator) -> (movers: [Mover], fleets: [[String]]) {
        var movers: [Mover] = []
        var fleets: [[String]] = []
        for bus in 0..<10 {
            let lat = 49.40 + Double(bus) * 0.01            // 1,1 km entre deux bus
            let speed = Double.random(in: 6...14, using: &rng)
            let course = Double.random(in: 0..<360, using: &rng)
            var members: [String] = []
            for passenger in 0..<3 {
                let id = "bus\(bus)-p\(passenger)"
                // Passagers répartis dans le bus : jusqu'à environ 6 m d'écart.
                movers.append(Mover(id: id,
                                    startLat: lat + Double.random(in: -0.00003...0.00003, using: &rng),
                                    startLon: 2.80 + Double.random(in: -0.00004...0.00004, using: &rng),
                                    speed: speed, course: course))
                members.append(id)
            }
            fleets.append(members.sorted())
        }
        for single in 0..<10 {
            movers.append(Mover(id: "single\(single)",
                                startLat: 49.40 + Double(single) * 0.01 + 0.005,  // entre deux bus
                                startLon: 2.80,
                                speed: Double.random(in: 1...14, using: &rng),
                                course: Double.random(in: 0..<360, using: &rng)))
        }
        return (movers, fleets)
    }

    /// Position d'un mobile à l'instant t (secondes), avec un bruit GPS de quelques mètres.
    private func position(of mover: Mover, at t: Double, _ rng: inout SeededGenerator) -> MobilePosition {
        let metersPerDegree = 111_320.0
        let rad = mover.course * .pi / 180
        let north = mover.speed * t * cos(rad) + Double.random(in: -3...3, using: &rng)
        let east = mover.speed * t * sin(rad) + Double.random(in: -3...3, using: &rng)
        return MobilePosition(
            mobileId: mover.id,
            timestamp: Date(timeIntervalSince1970: t),
            latitude: mover.startLat + north / metersPerDegree,
            longitude: mover.startLon + east / (metersPerDegree * cos(mover.startLat * .pi / 180)),
            speed: mover.speed + Double.random(in: -0.3...0.3, using: &rng),
            course: (mover.course + Double.random(in: -3...3, using: &rng) + 360)
                .truncatingRemainder(dividingBy: 360),
            accuracy: 5
        )
    }

    /// Part des flottes retrouvées exactement, sur 60 s de trajet,
    /// en évaluant la détection toutes les 5 s.
    private func detectionRate(missingRate: Double, seed: UInt64) -> Double {
        var rng = SeededGenerator(seed: seed)
        let (movers, fleets) = scenario(&rng)

        // Une position par seconde ; chacune manque avec la probabilité `missingRate`.
        var positions: [MobilePosition] = []
        for t in 0...60 {
            for mover in movers {
                let p = position(of: mover, at: Double(t), &rng)
                if Double.random(in: 0..<1, using: &rng) >= missingRate {
                    positions.append(p)
                }
            }
        }

        var found = 0, expected = 0
        for end in stride(from: 15, through: 60, by: 5) {
            let known = positions.filter { $0.timestamp.timeIntervalSince1970 <= Double(end) }
            let result = FleetDetector.detect(PositionFilter.smooth(PositionPreprocessor.clean(known)))
            for fleet in fleets {
                expected += 1
                if result.fleets.contains(fleet) { found += 1 }
            }
        }
        return Double(found) / Double(expected)
    }

    /// Sans perte, toutes les flottes sont retrouvées.
    func testAllFleetsFoundWithoutMissingPositions() {
        XCTAssertEqual(detectionRate(missingRate: 0, seed: 1), 1)
    }

    /// Avec 20 % de positions manquantes : au moins 85 % des flottes (EXG-EF-04).
    /// Plusieurs graines, pour ne pas dépendre d'un tirage chanceux.
    func testAtLeast85PercentOfFleetsWith20PercentMissing() {
        for seed: UInt64 in 1...5 {
            let rate = detectionRate(missingRate: 0.2, seed: seed)
            print("EF-04, graine \(seed) : \(Int(rate * 100)) % des flottes détectées")
            XCTAssertGreaterThanOrEqual(rate, 0.85, "graine \(seed) : \(Int(rate * 100)) %")
        }
    }

    /// Même graine, même résultat (EXG-EF-10).
    func testSameSeedSameResult() {
        XCTAssertEqual(detectionRate(missingRate: 0.2, seed: 7), detectionRate(missingRate: 0.2, seed: 7))
    }
}
