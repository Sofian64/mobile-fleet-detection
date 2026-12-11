import Foundation

/// A fleet tracked over time: its number does not change from one detection to the next.
nonisolated struct TrackedFleet: Equatable {
    let id: Int                 // stable number: 1, 2, 3…
    let members: [String]       // mobile identifiers, sorted
}

/// Tracks fleets from one time window to the next (EXG-F-13).
/// Each detected group takes the number of the previous fleet it shares the most
/// mobiles with. Its members are those of the group, so:
/// - a mobile that no longer matches is removed (getting off the bus, EXG-F-14);
/// - a mobile that matches is added (getting on the bus, EXG-F-15).
/// A group sharing no mobile with a previous fleet gets a new number.
/// Pure Swift and deterministic (EXG-EF-10).
nonisolated struct FleetTracker {

    /// Fleets tracked after the last update, sorted by number.
    private(set) var fleets: [TrackedFleet] = []

    /// Next free number (an old number is never reused).
    private var nextId = 1

    /// Updates the tracking with a new detection and returns the tracked fleets.
    mutating func update(with result: DetectionResult) -> [TrackedFleet] {
        let groups = result.fleets                    // already sorted by the detection

        // 1. Every possible pair (new group, previous fleet)
        //    sharing at least one mobile.
        var pairs: [(group: Int, id: Int, common: Int)] = []
        for (index, group) in groups.enumerated() {
            for fleet in fleets {
                let common = Set(fleet.members).intersection(group).count
                if common > 0 {
                    pairs.append((group: index, id: fleet.id, common: common))
                }
            }
        }

        // 2. Pairs sharing the most mobiles are handled first;
        //    on a tie, the smallest number then the first group (fixed order).
        pairs.sort { a, b in
            if a.common != b.common { return a.common > b.common }
            if a.id != b.id { return a.id < b.id }
            return a.group < b.group
        }

        // 3. Each group and each previous number is used only once.
        var idOfGroup: [Int: Int] = [:]
        var usedIds: Set<Int> = []
        for pair in pairs where idOfGroup[pair.group] == nil && !usedIds.contains(pair.id) {
            idOfGroup[pair.group] = pair.id
            usedIds.insert(pair.id)
        }

        // 4. The remaining groups are new fleets.
        var updated: [TrackedFleet] = []
        for (index, group) in groups.enumerated() {
            let id: Int
            if let known = idOfGroup[index] {
                id = known                            // same fleet as before
            } else {
                id = nextId                           // new fleet
                nextId += 1
            }
            updated.append(TrackedFleet(id: id, members: group))
        }

        // Previous fleets that were not found again disappear.
        fleets = updated.sorted { $0.id < $1.id }
        return fleets
    }

    /// Number of a mobile's fleet, or nil if it is isolated.
    func fleetId(of mobileId: String) -> Int? {
        fleets.first { $0.members.contains(mobileId) }?.id
    }
}
