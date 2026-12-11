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

    // MARK: - Expected arrivals (EXG-F-23)

    /// Halfway between stops 4 and 5, with learned times of 60 s per segment:
    /// stop 5 in about 30 s, stop 6 in about 90 s, stop 7 in about 150 s.
    func testArrivalsUseLearnedTimes() {
        var times = TravelTimes()
        for k in 4..<8 {
            times.record(lineId: route.lineId, from: route.stops[k].id, to: route.stops[k + 1].id, seconds: 60)
        }
        let middle = (route.stopAlongs[4] + route.stopAlongs[5]) / 2
        let progress = TripProgress(passages: [], along: middle, time: Date(timeIntervalSince1970: 1000))
        let arrivals = TripAnalyzer.arrivals(after: progress, on: route, times: times)
        XCTAssertEqual(arrivals.map(\.stopId), [route.stops[5].id, route.stops[6].id, route.stops[7].id])
        XCTAssertEqual(arrivals.map(\.seconds), [30, 90, 150])
        XCTAssertEqual(arrivals[0].time, Date(timeIntervalSince1970: 1030))
    }

    /// Before any learning: distance at 18 km/h (5 m/s).
    func testArrivalsBeforeLearning() {
        let progress = TripProgress(passages: [], along: route.stopAlongs[2],
                                    time: Date(timeIntervalSince1970: 0))
        let arrivals = TripAnalyzer.arrivals(after: progress, on: route, times: TravelTimes(), count: 1)
        XCTAssertEqual(arrivals[0].seconds, (route.stopAlongs[3] - route.stopAlongs[2]) / 5, accuracy: 0.001)
    }

    /// End of the line: no stop left.
    func testNoArrivalAfterTheLastStop() {
        let progress = TripProgress(passages: [], along: route.shape.length + 1, time: Date())
        XCTAssertEqual(TripAnalyzer.arrivals(after: progress, on: route, times: TravelTimes()), [])
    }

    /// Learning from a simulated trip, then predicting the next trip: the predicted time
    /// matches the real one within 10 s (same bus speed and halts).
    func testLearnThenPredict() {
        let halts = [route.stopAlongs[3], route.stopAlongs[5]]
        let (first, _) = bus(from: 0, to: route.stopAlongs[8], halts: halts, seed: 1)
        var times = TravelTimes()
        times.record(TripAnalyzer.progress(of: first, on: route)!, lineId: route.lineId, after: nil)

        // Second trip: we are just after stop 2; when will we reach stop 6?
        let (second, truth) = bus(from: 0, to: route.stopAlongs[8], halts: halts, seed: 2)
        let now = second.firstIndex { p in
            let along = route.shape.locate(LocalMap.point(lat: p.latitude, lon: p.longitude), course: p.course)
            return (along ?? 0) > route.stopAlongs[2] + 10
        }!
        let progress = TripAnalyzer.progress(of: Array(second[...now]), on: route)!
        let arrival = TripAnalyzer.arrivals(after: progress, on: route, times: times, count: 10)
            .first { $0.stopId == route.stops[6].id }!
        XCTAssertEqual(arrival.time.timeIntervalSince1970, truth[6]!, accuracy: 10)
    }
}
