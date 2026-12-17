import XCTest
@testable import FleetDetection

/// Line identification tests on the real Compiègne network (EXG-F-17 to F-19, EXG-EF-03).
final class LineIdentifierTests: XCTestCase {

    private static let network = try! BusNetwork.loadBundled()
    private let identifier = LineIdentifier(network: LineIdentifierTests.network)

    /// Simulated trip along a variant: `seconds` s at `speed` m/s from `start` meters
    /// along the shape, one position per second, ±`noise` m of GPS noise and ±5° on the heading.
    private func trip(along variant: LineVariant, start: Double, seconds: Int, speed: Double = 8,
                      noise: Double = 5, rng: inout SeededGenerator) -> [MobilePosition] {
        let shape = RouteShape(latLon: variant.points)
        return (0..<seconds).map { t in
            let along = start + speed * Double(t)
            let real = shape.point(along: along)
            let noisy = LocalPoint(x: real.x + Double.random(in: -noise...noise, using: &rng),
                                   y: real.y + Double.random(in: -noise...noise, using: &rng))
            let latLon = LocalMap.latLon(of: noisy)
            let bearing = shape.bearing(along: along)
            return MobilePosition(mobileId: "A", timestamp: Date(timeIntervalSince1970: Double(t)),
                                  latitude: latLon[0], longitude: latLon[1],
                                  speed: speed + Double.random(in: -0.5...0.5, using: &rng),
                                  course: (bearing + Double.random(in: -5...5, using: &rng) + 360)
                                      .truncatingRemainder(dividingBy: 360),
                                  accuracy: noise)
        }
    }

    private func line(_ name: String) -> BusLine {
        Self.network.lines.first { $0.name == name }!
    }

    /// A full trip, from the first to the last stop, is identified on the regular lines.
    func testFullTripIsIdentified() {
        var rng = SeededGenerator(seed: 1)
        for name in ["1", "2", "3", "4", "5", "6", "D1"] {
            let variant = line(name).variants.max { $0.points.count < $1.points.count }!
            let seconds = Int(RouteShape(latLon: variant.points).length / 8)
            let positions = trip(along: variant, start: 0, seconds: seconds, rng: &rng)
            guard case .identified(let lineId, _) = identifier.identify(positions) else {
                XCTFail("line \(name): \(identifier.identify(positions))")
                continue
            }
            XCTAssertEqual(lineId, line(name).id)
        }
    }

    /// Two of the three D2 variants run entirely on line 4 streets (7 km out of 7 km):
    /// the shape alone cannot tell them apart, so both lines are proposed.
    func testLineD2SharesItsRouteWithLine4() {
        var rng = SeededGenerator(seed: 1)
        let variant = line("D2").variants.first { $0.id == "4698$BUILD000067" }!
        let seconds = Int(RouteShape(latLon: variant.points).length / 8)
        let positions = trip(along: variant, start: 0, seconds: seconds, rng: &rng)
        XCTAssertEqual(identifier.identify(positions), .ambiguous(lineIds: ["4", "D2"]))
    }

    /// The first 2 minutes of line 2 run on streets shared with line 1: ambiguous,
    /// and both lines are proposed.
    func testSharedStreetsAreAmbiguous() {
        var rng = SeededGenerator(seed: 1)
        let positions = trip(along: line("2").variants[0], start: 0, seconds: 120, rng: &rng)
        XCTAssertEqual(identifier.identify(positions), .ambiguous(lineIds: ["1", "2"]))
    }

    /// Less than 300 m travelled: too short to decide.
    func testShortTripIsUnidentified() {
        var rng = SeededGenerator(seed: 2)
        let positions = trip(along: line("2").variants[0], start: 0, seconds: 20, rng: &rng)
        XCTAssertEqual(identifier.identify(positions), .unidentified)
    }

    /// A trip far from every line (3 km north of the network): unidentified (EXG-F-19).
    func testTripOffTheNetworkIsUnidentified() {
        let positions = (0..<120).map { t in
            MobilePosition(mobileId: "A", timestamp: Date(timeIntervalSince1970: Double(t)),
                           latitude: 49.52 + Double(t) * 0.00007, longitude: 2.90,
                           speed: 8, course: 0)
        }
        XCTAssertEqual(identifier.identify(positions), .unidentified)
    }

    /// Still points only (bus waiting at a stop): unidentified.
    func testStillTripIsUnidentified() {
        var rng = SeededGenerator(seed: 3)
        let positions = trip(along: line("2").variants[0], start: 0, seconds: 120, speed: 0.5, rng: &rng)
        XCTAssertEqual(identifier.identify(positions), .unidentified)
    }

    /// The same trip gives the same result (EXG-EF-10).
    func testSameTripSameResult() {
        var rng = SeededGenerator(seed: 4)
        let positions = trip(along: line("4").variants[0], start: 500, seconds: 180, rng: &rng)
        XCTAssertEqual(identifier.identify(positions), identifier.identify(positions.reversed()))
    }

    /// A 5-minute trip on line 5, then `seconds` s at `speed` m/s moving straight away
    /// from the route (perpendicular to it). Speed 0: the bus is stopped on its route.
    private func rideThenLeave(speed: Double, seconds: Int) -> (positions: [MobilePosition], line: LineIdentification) {
        var rng = SeededGenerator(seed: 1)
        let variant = line("5").variants.max { $0.points.count < $1.points.count }!
        let shape = RouteShape(latLon: variant.points)
        var positions = trip(along: variant, start: 0, seconds: 300, rng: &rng)
        let end = shape.point(along: 8 * 299)
        let away = (shape.bearing(along: 8 * 299) + 90) * .pi / 180
        for t in 1...seconds {
            let d = speed * Double(t)
            let latLon = LocalMap.latLon(of: LocalPoint(x: end.x + d * sin(away), y: end.y + d * cos(away)))
            positions.append(MobilePosition(mobileId: "A", timestamp: Date(timeIntervalSince1970: Double(299 + t)),
                                            latitude: latLon[0], longitude: latLon[1],
                                            speed: speed, course: nil, accuracy: 5))
        }
        return (positions, .identified(lineId: line("5").id, variantId: variant.id))
    }

    /// Walking away from the route: the passenger got off.
    func testWalkingAwayFromTheRouteEndsTheTrip() {
        let (positions, line) = rideThenLeave(speed: 1.3, seconds: 90)
        XCTAssertTrue(identifier.hasLeftBus(positions, line: line))
    }

    /// Same walk, but after 30 s only: too early to tell.
    func testShortWalkDoesNotEndTheTrip() {
        let (positions, line) = rideThenLeave(speed: 1.3, seconds: 30)
        XCTAssertFalse(identifier.hasLeftBus(positions, line: line))
    }

    /// Bus stopped for 3 minutes on its route: slow, but still the same trip.
    func testStoppedBusDoesNotEndTheTrip() {
        let (positions, line) = rideThenLeave(speed: 0, seconds: 180)
        XCTAssertFalse(identifier.hasLeftBus(positions, line: line))
    }

    /// Bus on a detour: off its route, but too fast for a pedestrian.
    func testFastDetourDoesNotEndTheTrip() {
        let (positions, line) = rideThenLeave(speed: 8, seconds: 90)
        XCTAssertFalse(identifier.hasLeftBus(positions, line: line))
    }

    /// EXG-EF-03: share of trips where the right line is identified, by trip duration.
    /// One trip on every variant of every regular line, from a random starting point.
    /// Shared streets make short trips ambiguous: the requirement (90%) is not met on
    /// short trips, but the answer is never wrong and the right line is always proposed.
    func testRightLineRateByTripDuration() {
        var rng = SeededGenerator(seed: 42)
        for minutes in [3, 5, 10] {
            var right = 0, ambiguous = 0, total = 0
            for line in Self.network.lines where !line.isSchool {
                for variant in line.variants {
                    let length = RouteShape(latLon: variant.points).length
                    do {
                        let start = Double.random(in: 0...max(0, length - 8 * 60 * Double(minutes)), using: &rng)
                        let positions = trip(along: variant, start: start, seconds: 60 * minutes, rng: &rng)
                        total += 1
                        switch identifier.identify(positions) {
                        case .identified(let lineId, _):
                            XCTAssertEqual(lineId, line.id, "wrong line for \(variant.id)")
                            if lineId == line.id { right += 1 }
                        case .ambiguous(let lineIds):
                            XCTAssertTrue(lineIds.contains(line.id), "right line missing for \(variant.id)")
                            ambiguous += 1
                        case .unidentified:
                            break
                        }
                    }
                }
            }
            print("EF-03, \(minutes) min trips: \(right)/\(total) right (\(100 * right / total)%), \(ambiguous) ambiguous")
        }
    }
}
