import XCTest
@testable import FleetDetection

/// Trip analysis tests on a real route (line 1): passages and halts at stops (EXG-F-20, EXG-F-21).
final class TripAnalyzerTests: XCTestCase {

    private static let network = try! BusNetwork.loadBundled()
    private let route: VariantRoute = {
        let line = TripAnalyzerTests.network.lines.first { $0.name == "1" }!
        return VariantRoute(lineId: line.id, variantId: line.variants[0].id, network: TripAnalyzerTests.network)!
    }()

    /// Simulated bus: 8 m/s from `start` to `end` meters along the route, one position per
    /// second, ±3 m of GPS noise; it waits `haltSeconds` at each position listed in `halts`.
    /// Returns the positions and the true time the bus went past each stop.
    private func bus(from start: Double, to end: Double, halts: [Double], haltSeconds: Int = 20,
                     seed: UInt64 = 1) -> (positions: [MobilePosition], truth: [Int: Double]) {
        var rng = SeededGenerator(seed: seed)
        var positions: [MobilePosition] = []
        var truth: [Int: Double] = [:]
        var along = start, t = 0.0
        var pendingHalts = halts.sorted()
        func record(speed: Double) {
            let p = route.shape.point(along: along)
            let latLon = LocalMap.latLon(of: LocalPoint(x: p.x + Double.random(in: -3...3, using: &rng),
                                                         y: p.y + Double.random(in: -3...3, using: &rng)))
            positions.append(MobilePosition(mobileId: "A", timestamp: Date(timeIntervalSince1970: t),
                                            latitude: latLon[0], longitude: latLon[1], speed: speed,
                                            course: speed > 0 ? route.shape.bearing(along: along) : nil))
            t += 1
        }
        while along < end {
            if let halt = pendingHalts.first, along >= halt {
                pendingHalts.removeFirst()
                for _ in 0..<haltSeconds { record(speed: 0) }
            }
            record(speed: 8)
            let next = along + 8
            for (index, stopAlong) in route.stopAlongs.enumerated() where stopAlong >= along && stopAlong < next {
                truth[index] = t - 1 + (stopAlong - along) / 8
            }
            along = next
        }
        return (positions, truth)
    }

    /// Stops are located in travel order along the route.
    func testStopsAreInOrderAlongTheRoute() {
        XCTAssertEqual(route.stops.count, route.stopAlongs.count)
        XCTAssertEqual(route.stopAlongs, route.stopAlongs.sorted())
    }

    /// Without halts: the passage time at each stop is found within 3 s.
    func testPassageTimesWithoutHalts() {
        let (positions, truth) = bus(from: 0, to: route.shape.length, halts: [])
        let progress = TripAnalyzer.progress(of: positions, on: route)!
        XCTAssertGreaterThanOrEqual(progress.passages.count, route.stops.count - 2)
        for passage in progress.passages {
            guard let expected = truth[passage.stopIndex] else { continue }
            XCTAssertEqual(passage.time.timeIntervalSince1970, expected, accuracy: 3, passage.stopId)
            XCTAssertFalse(passage.halted)
        }
    }

    /// Halts at stops 3 and 5 are detected and associated with those stops (EXG-F-20, F-21);
    /// a halt between two stops (traffic light) is associated with no stop.
    func testHaltsAreAssociatedWithStops() {
        let light = (route.stopAlongs[6] + route.stopAlongs[7]) / 2
        let (positions, _) = bus(from: 0, to: route.stopAlongs[9],
                                 halts: [route.stopAlongs[3], route.stopAlongs[5], light])
        let progress = TripAnalyzer.progress(of: positions, on: route)!
        let halted = progress.passages.filter(\.halted).map(\.stopIndex)
        XCTAssertEqual(halted, [3, 5])
    }

    /// The current position along the route is where the bus is now.
    func testCurrentPosition() {
        let (positions, _) = bus(from: 0, to: 2000, halts: [])
        let progress = TripAnalyzer.progress(of: positions, on: route)!
        XCTAssertEqual(progress.along, 2000, accuracy: 15)
        XCTAssertEqual(progress.time, positions.last!.timestamp)
    }
}
