import Foundation

/// A point on a flat local map, in meters (x towards east, y towards north).
nonisolated struct LocalPoint: Equatable {
    let x: Double
    let y: Double
}

/// Flat local map centered on Compiègne. Over a city (about 20 km), treating the
/// Earth as flat (equirectangular projection) changes distances by far less than 1%.
nonisolated enum LocalMap {
    static let originLat = 49.41
    static let originLon = 2.82
    private static let metersPerDegree = 6_371_000.0 * .pi / 180
    private static let metersPerDegreeLon = metersPerDegree * cos(originLat * .pi / 180)

    static func point(lat: Double, lon: Double) -> LocalPoint {
        LocalPoint(x: (lon - originLon) * metersPerDegreeLon,
                   y: (lat - originLat) * metersPerDegree)
    }

    /// The reverse: [latitude, longitude] of a point of the local map.
    static func latLon(of p: LocalPoint) -> [Double] {
        [originLat + p.y / metersPerDegree, originLon + p.x / metersPerDegreeLon]
    }
}

/// Where a point falls on a route shape.
nonisolated struct ShapeProjection: Equatable {
    let distance: Double     // m: distance from the point to the shape
    let along: Double        // m: distance travelled along the shape up to the closest spot
    let bearing: Double      // degrees: direction of the shape at that spot (0 = north, 90 = east)
}

/// A route shape (polyline) on the local map, ready for distance computations.
nonisolated struct RouteShape {
    let points: [LocalPoint]
    /// Distance travelled along the shape at each point (first one = 0).
    let cumulative: [Double]
    /// Bounding box: used to skip shapes that are far away.
    let minX: Double, maxX: Double, minY: Double, maxY: Double

    /// Builds a shape from [latitude, longitude] pairs.
    init(latLon: [[Double]]) {
        points = latLon.map { LocalMap.point(lat: $0[0], lon: $0[1]) }
        var total = 0.0
        var cumulative = [0.0]
        for i in 1..<max(points.count, 1) {
            total += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
            cumulative.append(total)
        }
        self.cumulative = cumulative
        minX = points.map(\.x).min() ?? 0
        maxX = points.map(\.x).max() ?? 0
        minY = points.map(\.y).min() ?? 0
        maxY = points.map(\.y).max() ?? 0
    }

    /// Total length of the shape, in meters.
    var length: Double { cumulative.last ?? 0 }

    /// Distance from `p` to the bounding box (0 if inside): a quick lower bound.
    func boxDistance(to p: LocalPoint) -> Double {
        let dx = max(minX - p.x, 0, p.x - maxX)
        let dy = max(minY - p.y, 0, p.y - maxY)
        return hypot(dx, dy)
    }

    /// Point located `distance` meters along the shape (clamped to its ends).
    func point(along distance: Double) -> LocalPoint {
        let d = min(max(distance, 0), length)
        var i = 0
        while i < points.count - 2 && cumulative[i + 1] < d { i += 1 }
        let segment = cumulative[i + 1] - cumulative[i]
        let t = segment == 0 ? 0 : (d - cumulative[i]) / segment
        return LocalPoint(x: points[i].x + t * (points[i + 1].x - points[i].x),
                          y: points[i].y + t * (points[i + 1].y - points[i].y))
    }

    /// Direction of the shape (degrees) `distance` meters along it.
    func bearing(along distance: Double) -> Double {
        let d = min(max(distance, 0), length)
        var i = 0
        while i < points.count - 2 && cumulative[i + 1] < d { i += 1 }
        return Self.bearing(from: points[i], to: points[i + 1])
    }

    /// Does a point moving with heading `course` follow the shape?
    /// True if ANY segment is close enough and goes the same way: on a street travelled
    /// out and back, the nearest segment may be the one going the other way.
    func fits(_ p: LocalPoint, course: Double, maxDistance: Double, maxCourseDifference: Double) -> Bool {
        if boxDistance(to: p) > maxDistance { return false }          // quick skip
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            if Self.distance(from: p, toSegment: a, b) <= maxDistance,
               FleetDetector.courseDifference(course, Self.bearing(from: a, to: b)) <= maxCourseDifference {
                return true
            }
        }
        return false
    }

    /// Distance along the shape of the closest segment that goes the same way as `course`
    /// and is not behind `minAlong`: used to follow a bus along its route, even when the
    /// route uses the same street twice. Nil if no segment is close enough.
    func locate(_ p: LocalPoint, course: Double?, minAlong: Double = 0,
                maxDistance: Double = 30, maxCourseDifference: Double = 60) -> Double? {
        if boxDistance(to: p) > maxDistance { return nil }
        var best: (distance: Double, along: Double)?
        for i in 0..<(points.count - 1) where cumulative[i + 1] >= minAlong {
            let a = points[i], b = points[i + 1]
            if let course, FleetDetector.courseDifference(course, Self.bearing(from: a, to: b)) > maxCourseDifference {
                continue
            }
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared == 0 ? 0
                : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
            let distance = hypot(a.x + t * dx - p.x, a.y + t * dy - p.y)
            let along = cumulative[i] + t * sqrt(lengthSquared)
            if distance <= maxDistance && along >= minAlong && distance < (best?.distance ?? .infinity) {
                best = (distance, along)
            }
        }
        return best?.along
    }

    /// Direction from `a` to `b`, in degrees (0 = north, 90 = east).
    private static func bearing(from a: LocalPoint, to b: LocalPoint) -> Double {
        (atan2(b.x - a.x, b.y - a.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Distance from `p` to segment [a, b].
    private static func distance(from p: LocalPoint, toSegment a: LocalPoint, _ b: LocalPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared == 0 ? 0
            : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(a.x + t * dx - p.x, a.y + t * dy - p.y)
    }

    /// Closest spot of the shape to `p`: checks every segment and keeps the nearest.
    func project(_ p: LocalPoint) -> ShapeProjection {
        var best = ShapeProjection(distance: .infinity, along: 0, bearing: 0)
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            // Position of the closest spot on segment [a, b], between 0 (at a) and 1 (at b).
            let t = lengthSquared == 0 ? 0
                : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
            let distance = hypot(a.x + t * dx - p.x, a.y + t * dy - p.y)
            if distance < best.distance {
                let bearing = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
                best = ShapeProjection(distance: distance,
                                       along: cumulative[i] + t * sqrt(lengthSquared),
                                       bearing: bearing)
            }
        }
        return best
    }
}
