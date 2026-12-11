import Foundation

/// Preprocessing thresholds (V2). Starting values, to be tuned.
nonisolated struct PreprocessingSettings {
    var maxAccuracy = 50.0               // m: beyond this, the position is too inaccurate
    var maxSpeed = 100.0 / 3.6           // m/s (100 km/h): beyond this, the move is impossible for a bus
    var minInterval: TimeInterval = 1    // s: below this, two measurements are too close to judge a jump
    var maxInterval: TimeInterval = 10   // s: beyond this, the previous position is too old to judge
    var minDistanceForCourse = 2.0       // m: below this, a computed heading would only be noise
}

/// Preprocessing of positions before detection (EXG-F-09, EXG-F-10).
/// It removes outliers:
/// - reported accuracy too low (more than 50 m);
/// - impossible move since the last kept position of the same mobile
///   (more than 100 km/h);
/// - position older than the last kept one, or duplicated.
/// Then it fills in a missing speed and heading from the previous position.
/// Pure Swift, no clock: only position timestamps are used.
nonisolated struct PositionPreprocessor {
    var settings = PreprocessingSettings()

    /// Last kept position of each mobile, used to judge the next one.
    private var lastKept: [String: MobilePosition] = [:]

    init(settings: PreprocessingSettings = PreprocessingSettings()) {
        self.settings = settings
    }

    /// Processes a position: returns it if kept, nil if removed.
    /// `mutating`: the function changes `lastKept`, the preprocessor's memory.
    mutating func process(_ incoming: MobilePosition) -> MobilePosition? {
        var position = incoming

        // 1. Accuracy too low. Unknown accuracy (nil): the position is kept.
        if let accuracy = position.accuracy, accuracy > settings.maxAccuracy {
            return nil
        }

        if let previous = lastKept[position.mobileId] {
            let interval = position.timestamp.timeIntervalSince(previous.timestamp)

            // 2. Position older than the previous one, or duplicated.
            if interval <= 0 {
                return nil
            }

            // 3. Impossible jump. Only judged if the interval is long enough
            //    (otherwise GPS noise gives huge speeds) and short enough
            //    (otherwise a mobile that really moved, after a tunnel for example,
            //    would be rejected forever).
            if interval >= settings.minInterval && interval <= settings.maxInterval {
                let distance = FleetDetector.distance(previous, position)
                if distance / interval > settings.maxSpeed {
                    return nil
                }

                // 4. Missing speed or heading: computed from the previous position (EXG-F-09).
                position = MobilePosition(
                    mobileId: position.mobileId,
                    timestamp: position.timestamp,
                    latitude: position.latitude,
                    longitude: position.longitude,
                    speed: position.speed ?? distance / interval,
                    course: position.course ?? (distance >= settings.minDistanceForCourse
                                                ? Self.bearing(from: previous, to: position) : nil),
                    accuracy: position.accuracy
                )
            }
        }

        lastKept[position.mobileId] = position
        return position
    }

    /// Heading to go from `a` to `b`, in degrees from 0 to 360 (0 = north, 90 = east).
    /// Classic initial-bearing formula on a spherical Earth.
    static func bearing(from a: MobilePosition, to b: MobilePosition) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi            // between -180 and 180
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Processes a whole list of positions, sorted by timestamp then identifier
    /// so the result does not depend on the arrival order (EXG-EF-10).
    static func clean(_ positions: [MobilePosition],
                      settings: PreprocessingSettings = PreprocessingSettings()) -> [MobilePosition] {
        let sorted = positions.sorted {
            ($0.timestamp, $0.mobileId) < ($1.timestamp, $1.mobileId)
        }
        var preprocessor = PositionPreprocessor(settings: settings)
        return sorted.compactMap { preprocessor.process($0) }
    }
}
