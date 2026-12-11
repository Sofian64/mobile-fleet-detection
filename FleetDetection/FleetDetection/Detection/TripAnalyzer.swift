import Foundation

/// A line variant ready to follow a bus: its shape and where each stop is along it.
nonisolated struct VariantRoute {
    let lineId: String
    let variantId: String
    let shape: RouteShape
    let stops: [BusStop]           // in travel order
    let stopAlongs: [Double]       // m: position of each stop along the shape

    init?(lineId: String, variantId: String, network: BusNetwork) {
        guard let variant = network.lines.first(where: { $0.id == lineId })?
                .variants.first(where: { $0.id == variantId }) else { return nil }
        self.lineId = lineId
        self.variantId = variantId
        shape = RouteShape(latLon: variant.points)
        stops = variant.stopIds.compactMap { network.stop(id: $0) }
        // Stops are located in order: each one after the previous (the route may pass twice).
        var alongs: [Double] = []
        var minAlong = 0.0
        for stop in stops {
            let along = shape.locate(LocalMap.point(lat: stop.lat, lon: stop.lon), course: nil,
                                     minAlong: minAlong, maxDistance: 60)
                ?? minAlong
            alongs.append(along)
            minAlong = along
        }
        stopAlongs = alongs
    }
}

/// The bus going past a stop (EXG-F-20, EXG-F-21).
nonisolated struct StopPassage: Equatable {
    let stopIndex: Int             // index of the stop in the variant
    let stopId: String
    let time: Date                 // when the bus went past the stop
    let halted: Bool               // true if the bus stopped there
}

/// Where a bus is on its route, and the stops it went past.
nonisolated struct TripProgress: Equatable {
    let passages: [StopPassage]
    let along: Double              // m: current position along the route
    let time: Date                 // time of that position
}

/// Expected arrival of the bus at a coming stop (EXG-F-23).
nonisolated struct StopArrival: Equatable {
    let stopId: String
    let stopName: String
    let time: Date                 // expected time the bus reaches the stop
    let seconds: Double            // s: from the bus's last known position
}

/// Thresholds of the trip analysis. Starting values, to be tuned.
nonisolated struct TripSettings {
    var haltSpeed = 1.0                    // m/s: below this the bus is stopped…
    var minHaltDuration: TimeInterval = 5  // s: …for at least this long
    var maxHaltDistance = 30.0             // m: a halt this close to a stop is a stop at it (EXG-F-21)
    var defaultSpeed = 5.0                 // m/s (18 km/h): travel time guess before learning
}

/// Follows a bus along its identified route (pure Swift, deterministic).
nonisolated enum TripAnalyzer {

    /// Progress of a trajectory along a route: passages at stops and current position.
    static func progress(of positions: [MobilePosition], on route: VariantRoute,
                         settings: TripSettings = TripSettings()) -> TripProgress? {
        let sorted = positions.sorted { ($0.timestamp, $0.mobileId) < ($1.timestamp, $1.mobileId) }

        // 1. Position along the route of each point, never going backwards.
        var samples: [(along: Double, time: Date, speed: Double)] = []
        var minAlong = 0.0
        for p in sorted {
            let moving = (p.speed ?? 0) >= settings.haltSpeed
            guard let along = route.shape.locate(LocalMap.point(lat: p.latitude, lon: p.longitude),
                                                 course: moving ? p.course : nil,
                                                 minAlong: max(0, minAlong - 20)) else { continue }
            let kept = max(along, minAlong)
            samples.append((kept, p.timestamp, p.speed ?? 0))
            minAlong = kept
        }
        guard let last = samples.last else { return nil }

        // 2. Halts: the bus stays below `haltSpeed` for at least `minHaltDuration` (EXG-F-20).
        var halts: [(along: Double, start: Date, end: Date)] = []
        var i = 0
        while i < samples.count {
            guard samples[i].speed < settings.haltSpeed else { i += 1; continue }
            var j = i
            while j + 1 < samples.count && samples[j + 1].speed < settings.haltSpeed { j += 1 }
            if samples[j].time.timeIntervalSince(samples[i].time) >= settings.minHaltDuration {
                let mean = samples[i...j].map(\.along).reduce(0, +) / Double(j - i + 1)
                halts.append((mean, samples[i].time, samples[j].time))
            }
            i = j + 1
        }

        // 3. Passage at each stop: time when the bus crossed the stop's position
        //    (interpolated between two points), or the halt at that stop (EXG-F-21).
        var passages: [StopPassage] = []
        for (index, stopAlong) in route.stopAlongs.enumerated() {
            if let halt = halts.first(where: { abs($0.along - stopAlong) <= settings.maxHaltDistance }) {
                passages.append(StopPassage(stopIndex: index, stopId: route.stops[index].id,
                                            time: halt.end, halted: true))
                continue
            }
            guard let k = samples.indices.dropLast().first(where: {
                samples[$0].along < stopAlong && samples[$0 + 1].along >= stopAlong
            }) else { continue }
            let a = samples[k], b = samples[k + 1]
            let t = (stopAlong - a.along) / (b.along - a.along)
            passages.append(StopPassage(stopIndex: index, stopId: route.stops[index].id,
                                        time: a.time.addingTimeInterval(t * b.time.timeIntervalSince(a.time)),
                                        halted: false))
        }
        return TripProgress(passages: passages, along: last.along, time: last.time)
    }

    /// Expected arrival at the next `count` stops (EXG-F-23, local version): the rest of the
    /// current segment, then the learned travel times of the following segments.
    static func arrivals(after progress: TripProgress, on route: VariantRoute, times: TravelTimes,
                         count: Int = 3, settings: TripSettings = TripSettings()) -> [StopArrival] {
        guard let next = route.stopAlongs.firstIndex(where: { $0 > progress.along }) else { return [] }

        func segmentTime(to index: Int) -> Double {
            guard index > 0 else { return (route.stopAlongs[0] - progress.along) / settings.defaultSpeed }
            return times.estimate(lineId: route.lineId, from: route.stops[index - 1].id, to: route.stops[index].id,
                                  distance: route.stopAlongs[index] - route.stopAlongs[index - 1],
                                  defaultSpeed: settings.defaultSpeed)
        }

        // Part of the current segment still to travel (between 0 and 1).
        var seconds: Double
        if next == 0 {
            seconds = segmentTime(to: 0)
        } else {
            let segment = route.stopAlongs[next] - route.stopAlongs[next - 1]
            let remaining = segment > 0 ? (route.stopAlongs[next] - progress.along) / segment : 0
            seconds = remaining * segmentTime(to: next)
        }

        var arrivals: [StopArrival] = []
        for index in next..<min(next + count, route.stops.count) {
            if index > next { seconds += segmentTime(to: index) }
            arrivals.append(StopArrival(stopId: route.stops[index].id, stopName: route.stops[index].name,
                                        time: progress.time.addingTimeInterval(seconds), seconds: seconds))
        }
        return arrivals
    }
}
