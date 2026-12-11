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
