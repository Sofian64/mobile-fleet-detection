import Foundation

/// Thresholds of the naive detection. Starting values, to be tuned.
nonisolated struct DetectionSettings {
    var window: TimeInterval = 10        // s: only recent positions are considered (EXG-F-08)
    var maxDistance = 30.0               // m: maximum distance between two mobiles
    var maxSpeedDifference = 1.5         // m/s: maximum speed difference
    var maxCourseDifference = 20.0       // degrees: maximum heading difference
    var minSpeed = 2.0                   // m/s: below this, the mobile is considered still and ignored
    var minFleetSize = 2                 // N: minimum size of a fleet (EXG-F-12)
}

/// Detection result. Everything is sorted by identifier,
/// so the same set of positions always gives the same result (EXG-EF-10).
nonisolated struct DetectionResult: Equatable {
    /// Each fleet is a list of mobile identifiers.
    let fleets: [[String]]
    /// Mobiles that belong to no fleet.
    let isolated: [String]

    /// Index of a mobile's fleet (0, 1, 2…), or nil if it is isolated.
    func fleetIndex(of mobileId: String) -> Int? {
        fleets.firstIndex { $0.contains(mobileId) }
    }
}

/// Naive fleet detection (EXG-F-11, EXG-F-12).
/// Pure Swift: no screen, no GPS, no network, no clock (`Date()`),
/// so it is easy to test with hand-written positions.
nonisolated enum FleetDetector {

    static func detect(_ positions: [MobilePosition],
                       settings: DetectionSettings = DetectionSettings()) -> DetectionResult {
        // 1. Time window: it ends at the most recent position.
        //    Only position timestamps are used, never the phone's clock.
        guard let end = positions.map(\.timestamp).max() else {
            return DetectionResult(fleets: [], isolated: [])
        }
        let start = end.addingTimeInterval(-settings.window)

        // 2. Within the window, keep the last position of each mobile.
        var latest: [String: MobilePosition] = [:]
        for position in positions where position.timestamp >= start {
            if let known = latest[position.mobileId], known.timestamp >= position.timestamp {
                continue
            }
            latest[position.mobileId] = position
        }

        // 3. Sorted identifiers: the order of a Dictionary is not reliable.
        let allIds = latest.keys.sorted()

        // 4. Ignore still mobiles and mobiles with an unknown heading.
        let movingIds = allIds.filter { id in
            let p = latest[id]!
            return (p.speed ?? 0) >= settings.minSpeed && p.course != nil
        }

        // 5. Grouping: two matching mobiles are in the same fleet,
        //    and so are mobiles linked through others (A~B and B~C: A, B, C together).
        var alreadyGrouped: Set<String> = []
        var groups: [[String]] = []
        for id in movingIds where !alreadyGrouped.contains(id) {
            var group = [id]
            alreadyGrouped.insert(id)
            var i = 0
            while i < group.count {               // the group grows while it is scanned
                let current = latest[group[i]]!
                for other in movingIds where !alreadyGrouped.contains(other) {
                    if areTogether(current, latest[other]!, settings: settings) {
                        group.append(other)
                        alreadyGrouped.insert(other)
                    }
                }
                i += 1
            }
            groups.append(group.sorted())
        }

        // 6. A fleet must contain at least N mobiles; the others are isolated.
        let fleets = groups.filter { $0.count >= settings.minFleetSize }
        let inFleet = Set(fleets.flatMap { $0 })
        let isolated = allIds.filter { !inFleet.contains($0) }
        return DetectionResult(fleets: fleets, isolated: isolated)
    }

    /// Two mobiles match if their positions, speeds and headings are close.
    static func areTogether(_ a: MobilePosition, _ b: MobilePosition,
                            settings: DetectionSettings) -> Bool {
        guard let speedA = a.speed, let speedB = b.speed,
              let courseA = a.course, let courseB = b.course else { return false }
        return distance(a, b) <= settings.maxDistance
            && abs(speedA - speedB) <= settings.maxSpeedDifference
            && courseDifference(courseA, courseB) <= settings.maxCourseDifference
    }

    /// Distance in meters between two positions (haversine formula, spherical Earth).
    static func distance(_ a: MobilePosition, _ b: MobilePosition) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Difference between two headings, measured on the circle: between 0° and 180°.
    /// Example: 359° and 1° give 2°, not 358°.
    static func courseDifference(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(d, 360 - d)
    }
}
