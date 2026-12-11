import Foundation

/// Travel times between consecutive stops, learned from observed trips (EXG-F-22).
/// No timetable is used: only what the phones saw.
nonisolated struct TravelTimes: Codable, Equatable {

    /// Observed durations (s) per segment, key "line|from stop|to stop", most recent last.
    private(set) var observations: [String: [Double]] = [:]

    /// At most this many observations are kept per segment: recent trips count most.
    static let maxObservations = 20

    private static func key(_ lineId: String, _ from: String, _ to: String) -> String {
        "\(lineId)|\(from)|\(to)"
    }

    /// Records one observed duration between two consecutive stops.
    /// Durations that are not plausible (≤ 0 s or ≥ 30 min) are ignored.
    mutating func record(lineId: String, from: String, to: String, seconds: Double) {
        guard seconds > 0 && seconds < 1800 else { return }
        let key = Self.key(lineId, from, to)
        var list = observations[key, default: []]
        list.append(seconds)
        observations[key] = Array(list.suffix(Self.maxObservations))
    }

    /// Records the segments of a trip between consecutive stops passed after `after`
    /// (so a segment is never counted twice). Returns the time of the last recorded passage.
    @discardableResult
    mutating func record(_ progress: TripProgress, lineId: String, after: Date?) -> Date? {
        var latest = after
        for (a, b) in zip(progress.passages, progress.passages.dropFirst())
        where b.stopIndex == a.stopIndex + 1 && b.time > (after ?? .distantPast) {
            record(lineId: lineId, from: a.stopId, to: b.stopId, seconds: b.time.timeIntervalSince(a.time))
            latest = max(latest ?? b.time, b.time)
        }
        return latest
    }

    /// Estimated travel time (s) between two consecutive stops: median of the observations,
    /// or the distance at `defaultSpeed` when the segment was never observed.
    func estimate(lineId: String, from: String, to: String, distance: Double, defaultSpeed: Double) -> Double {
        guard let list = observations[Self.key(lineId, from, to)], !list.isEmpty else {
            return distance / defaultSpeed
        }
        let sorted = list.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// Number of observations for a segment (0 if never observed).
    func count(lineId: String, from: String, to: String) -> Int {
        observations[Self.key(lineId, from, to)]?.count ?? 0
    }

    // MARK: - Saving on the phone

    /// File where the learned times are kept between launches.
    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "travel_times.json")
    }

    static func load(from url: URL = defaultURL) -> TravelTimes {
        guard let data = try? Data(contentsOf: url),
              let times = try? JSONDecoder().decode(TravelTimes.self, from: data) else { return TravelTimes() }
        return times
    }

    func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
