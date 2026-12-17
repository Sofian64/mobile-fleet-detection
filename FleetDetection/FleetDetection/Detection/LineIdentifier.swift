import Foundation

/// Line identification thresholds. Starting values, to be tuned.
nonisolated struct LineIdentificationSettings {
    var window: TimeInterval = 1800      // s: trajectory used (the last 30 minutes): longer = less ambiguous
    var minSpeed = 2.0                   // m/s: still points are not used
    var minTrajectoryLength = 300.0      // m: below this, too short to decide
    var sampling = 25.0                  // m: one trajectory point kept every 25 m
    var maxDistance = 25.0               // m: a point fits a shape if it is this close…
    var maxCourseDifference = 45.0       // degrees: …and moves in the shape's direction
    var minCoverage = 0.9                // share of fitting points needed for a line to match
    var coverageMargin = 0.03            // lines fitting less than (best − 3 points) are dropped
    var walkingWindow: TimeInterval = 60 // s: passenger on foot if slow for this long…
    var maxWalkingSpeed = 2.5            // m/s: …never faster than this…
    var offRouteDuration: TimeInterval = 10  // s: …and off the bus route for this long
}

/// Result of the line identification (EXG-F-18, EXG-F-19).
nonisolated enum LineIdentification: Equatable {
    /// One line matches: its identifier and the best variant (direction, route).
    case identified(lineId: String, variantId: String)
    /// Several lines match equally well (shared streets): their identifiers, sorted.
    case ambiguous(lineIds: [String])
    /// No line matches, or the trajectory is too short.
    case unidentified
}

/// Identifies the bus line followed by a trajectory (EXG-F-17).
/// Pure Swift and deterministic: lines are scanned in a fixed order.
nonisolated struct LineIdentifier {
    let network: BusNetwork
    var settings = LineIdentificationSettings()

    /// Shapes on the local map, computed once: [line index][variant index].
    private let shapes: [[RouteShape]]

    init(network: BusNetwork, settings: LineIdentificationSettings = LineIdentificationSettings()) {
        self.network = network
        self.settings = settings
        shapes = network.lines.map { line in line.variants.map { RouteShape(latLon: $0.points) } }
    }

    /// A trajectory point: where it is and which way it goes.
    private struct TrackPoint {
        let point: LocalPoint
        let course: Double
    }

    /// Identifies the line from positions of one mobile or of all mobiles of a fleet.
    /// Only the last `window` seconds and moving points are used.
    func identify(_ positions: [MobilePosition]) -> LineIdentification {
        let track = trajectory(positions)

        // 1. Too short a trajectory: not enough to tell lines apart.
        //    (Farthest point from the start, so that a loop still counts.)
        guard let first = track.first?.point else { return .unidentified }
        let extent = track.map { hypot($0.point.x - first.x, $0.point.y - first.y) }.max() ?? 0
        guard extent >= settings.minTrajectoryLength else { return .unidentified }

        // 2. For each line, its best variant: highest share of fitting points.
        var candidates: [(lineIndex: Int, variantIndex: Int, coverage: Double)] = []
        for (lineIndex, lineShapes) in shapes.enumerated() {
            var best: (variantIndex: Int, coverage: Double)?
            for (variantIndex, shape) in lineShapes.enumerated() {
                let coverage = self.coverage(of: shape, track: track)
                if coverage >= settings.minCoverage && coverage > (best?.coverage ?? 0) {
                    best = (variantIndex, coverage)
                }
            }
            if let best {
                candidates.append((lineIndex, best.variantIndex, best.coverage))
            }
        }

        // 3. Only lines fitting about as well as the best one remain:
        //    a line leaving the trajectory, even briefly, is dropped.
        let bestCoverage = candidates.map(\.coverage).max() ?? 0
        candidates.removeAll { $0.coverage < bestCoverage - settings.coverageMargin }

        // 4. Regular lines are preferred to school lines when both match.
        if candidates.contains(where: { !network.lines[$0.lineIndex].isSchool }) {
            candidates.removeAll { network.lines[$0.lineIndex].isSchool }
        }

        // 5. Decision.
        switch candidates.count {
        case 0:
            return .unidentified
        case 1:
            let c = candidates[0]
            return .identified(lineId: network.lines[c.lineIndex].id,
                               variantId: network.lines[c.lineIndex].variants[c.variantIndex].id)
        default:
            return .ambiguous(lineIds: candidates.map { network.lines[$0.lineIndex].id }.sorted())
        }
    }

    /// Has the passenger got off the bus of this line? True if BOTH:
    /// - slow during the last minute (a bus at a stop or in traffic is slow too, but stays on its route);
    /// - farther than `maxDistance` from the route during the last 10 seconds (not a single bad GPS point).
    /// `positions`: one mobile only, in time order.
    func hasLeftBus(_ positions: [MobilePosition], line: LineIdentification) -> Bool {
        guard let first = positions.first, let last = positions.last else { return false }

        // Less than a minute of positions: too early to tell.
        let start = last.timestamp.addingTimeInterval(-settings.walkingWindow)
        guard first.timestamp <= start else { return false }
        let recent = positions.filter { $0.timestamp >= start }
        guard recent.allSatisfy({ ($0.speed ?? 0) <= settings.maxWalkingSpeed }) else { return false }

        // The route of the identified line, or every route of the lines still possible.
        let routes: [RouteShape]
        switch line {
        case .identified(let lineId, let variantId):
            guard let l = network.lines.firstIndex(where: { $0.id == lineId }),
                  let v = network.lines[l].variants.firstIndex(where: { $0.id == variantId }) else { return false }
            routes = [shapes[l][v]]
        case .ambiguous(let lineIds):
            routes = network.lines.indices.filter { lineIds.contains(network.lines[$0].id) }.flatMap { shapes[$0] }
        case .unidentified:
            return false
        }

        let offRouteStart = last.timestamp.addingTimeInterval(-settings.offRouteDuration)
        return recent.filter { $0.timestamp >= offRouteStart }.allSatisfy { position in
            let point = LocalMap.point(lat: position.latitude, lon: position.longitude)
            return routes.allSatisfy { $0.project(point).distance > settings.maxDistance }
        }
    }

    /// Moving points of the window, in time order, keeping one point every `sampling` meters:
    /// fewer computations, and a stop in traffic does not weigh more than the rest of the trip.
    private func trajectory(_ positions: [MobilePosition]) -> [TrackPoint] {
        guard let end = positions.map(\.timestamp).max() else { return [] }
        let start = end.addingTimeInterval(-settings.window)
        let moving = positions
            .filter { $0.timestamp >= start && ($0.speed ?? 0) >= settings.minSpeed && $0.course != nil }
            .sorted { ($0.timestamp, $0.mobileId) < ($1.timestamp, $1.mobileId) }

        var track: [TrackPoint] = []
        for position in moving {
            let point = LocalMap.point(lat: position.latitude, lon: position.longitude)
            if let last = track.last?.point, hypot(point.x - last.x, point.y - last.y) < settings.sampling {
                continue
            }
            track.append(TrackPoint(point: point, course: position.course!))
        }
        return track
    }

    /// Share of trajectory points that are close to the shape and move in its direction.
    /// Stops early (returns 0) as soon as the shape can no longer reach `minCoverage`.
    private func coverage(of shape: RouteShape, track: [TrackPoint]) -> Double {
        let allowedMisses = Int((1 - settings.minCoverage) * Double(track.count))
        var misses = 0
        for trackPoint in track {
            let fits = shape.fits(trackPoint.point, course: trackPoint.course,
                                  maxDistance: settings.maxDistance,
                                  maxCourseDifference: settings.maxCourseDifference)
            if !fits {
                misses += 1
                if misses > allowedMisses { return 0 }
            }
        }
        return Double(track.count - misses) / Double(track.count)
    }
}
