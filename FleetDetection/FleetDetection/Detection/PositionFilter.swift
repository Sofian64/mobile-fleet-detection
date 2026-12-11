import Foundation

/// Kalman filter settings. Starting values, to be tuned.
nonisolated struct FilterSettings {
    var accelerationNoise = 1.0         // m/s²: typical unexpected acceleration of a bus
    var velocityNoise = 1.0             // m/s: uncertainty of the measured velocity (speed + heading)
    var defaultAccuracy = 10.0          // m: assumed accuracy when the GPS does not report one
    var maxGap: TimeInterval = 10       // s: beyond this, the filter restarts for this mobile
    var minSpeedForCourse = 0.5         // m/s: below this, a filtered heading is meaningless
}

/// Kalman filter on one axis (east or north), in meters.
/// State: position `p` and velocity `v`; uncertainties: symmetric 2×2
/// covariance matrix [[pp, pv], [pv, vv]].
nonisolated struct KalmanAxis {
    var p: Double
    var v: Double
    var pp: Double
    var pv: Double
    var vv: Double

    /// Prediction: move forward `dt` seconds at constant velocity;
    /// the uncertainty grows according to `q` (variance of the unexpected acceleration).
    mutating func predict(dt: Double, q: Double) {
        p += v * dt
        let newPP = pp + 2 * dt * pv + dt * dt * vv + q * dt * dt * dt * dt / 4
        let newPV = pv + dt * vv + q * dt * dt * dt / 2
        let newVV = vv + q * dt * dt
        pp = newPP; pv = newPV; vv = newVV
    }

    /// Correction with a measured position `z` of variance `r`.
    mutating func update(position z: Double, variance r: Double) {
        let s = pp + r
        let kp = pp / s, kv = pv / s           // gains: weight given to the measurement
        let error = z - p
        p += kp * error
        v += kv * error
        let newPP = (1 - kp) * pp
        let newPV = (1 - kp) * pv
        let newVV = vv - kv * pv
        pp = newPP; pv = newPV; vv = newVV
    }

    /// Correction with a measured velocity `z` of variance `r`.
    mutating func update(velocity z: Double, variance r: Double) {
        let s = vv + r
        let kp = pv / s, kv = vv / s
        let error = z - v
        p += kp * error
        v += kv * error
        let newPP = pp - kp * pv
        let newPV = (1 - kv) * pv
        let newVV = (1 - kv) * vv
        pp = newPP; pv = newPV; vv = newVV
    }
}

/// Kalman filter of each mobile's positions (accuracy, V2).
/// It combines the measured position, speed and heading, giving more weight
/// to accurate measurements, and assumes a nearly constant velocity.
/// Pure Swift and deterministic: only position timestamps matter.
nonisolated struct PositionFilter {
    var settings = FilterSettings()

    /// Filter state for one mobile, in a local frame in meters
    /// centered on its first position (x towards east, y towards north).
    private struct MobileState {
        let originLat: Double
        let originLon: Double
        var east: KalmanAxis
        var north: KalmanAxis
        var lastTime: Date
    }

    private var states: [String: MobileState] = [:]

    init(settings: FilterSettings = FilterSettings()) {
        self.settings = settings
    }

    private static let earthRadius = 6_371_000.0
    private static let metersPerDegree = earthRadius * .pi / 180

    /// Filters a position and returns the corrected position.
    mutating func process(_ position: MobilePosition) -> MobilePosition {
        let r = pow(position.accuracy ?? settings.defaultAccuracy, 2)    // position variance
        let rv = pow(settings.velocityNoise, 2)                          // velocity variance
        let velocity = velocity(of: position)                            // (east, north) or nil

        guard var state = states[position.mobileId],
              case let dt = position.timestamp.timeIntervalSince(state.lastTime),
              dt > 0, dt <= settings.maxGap else {
            // First position, or no news for too long: restart from the measurement.
            let unknownVelocityVariance = 100.0                          // (10 m/s)²
            states[position.mobileId] = MobileState(
                originLat: position.latitude,
                originLon: position.longitude,
                east: KalmanAxis(p: 0, v: velocity?.east ?? 0, pp: r, pv: 0,
                                 vv: velocity == nil ? unknownVelocityVariance : rv),
                north: KalmanAxis(p: 0, v: velocity?.north ?? 0, pp: r, pv: 0,
                                  vv: velocity == nil ? unknownVelocityVariance : rv),
                lastTime: position.timestamp)
            return position
        }

        // Measurement converted to meters in the mobile's local frame.
        let metersPerDegreeLon = Self.metersPerDegree * cos(state.originLat * .pi / 180)
        let measuredEast = (position.longitude - state.originLon) * metersPerDegreeLon
        let measuredNorth = (position.latitude - state.originLat) * Self.metersPerDegree

        // 1. Prediction, 2. correction by the position, 3. by the velocity if known.
        let q = pow(settings.accelerationNoise, 2)
        state.east.predict(dt: dt, q: q)
        state.north.predict(dt: dt, q: q)
        state.east.update(position: measuredEast, variance: r)
        state.north.update(position: measuredNorth, variance: r)
        if let velocity {
            state.east.update(velocity: velocity.east, variance: rv)
            state.north.update(velocity: velocity.north, variance: rv)
        }
        state.lastTime = position.timestamp
        states[position.mobileId] = state

        // Back to latitude, longitude, speed and heading.
        let speed = hypot(state.east.v, state.north.v)
        let course = speed >= settings.minSpeedForCourse
            ? (atan2(state.east.v, state.north.v) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            : position.course
        return MobilePosition(
            mobileId: position.mobileId,
            timestamp: position.timestamp,
            latitude: state.originLat + state.north.p / Self.metersPerDegree,
            longitude: state.originLon + state.east.p / metersPerDegreeLon,
            speed: speed,
            course: course,
            accuracy: sqrt(max(state.east.pp, state.north.pp))           // estimated accuracy, in m
        )
    }

    /// Measured velocity split into (east, north), if speed and heading are known.
    /// Near-zero speed without a heading: the mobile is still, velocity (0, 0).
    private func velocity(of p: MobilePosition) -> (east: Double, north: Double)? {
        guard let speed = p.speed else { return nil }
        guard let course = p.course else {
            return speed < settings.minSpeedForCourse ? (east: 0, north: 0) : nil
        }
        let rad = course * .pi / 180
        return (east: speed * sin(rad), north: speed * cos(rad))
    }

    /// Filters a whole list, sorted by timestamp then identifier (EXG-EF-10).
    static func smooth(_ positions: [MobilePosition],
                       settings: FilterSettings = FilterSettings()) -> [MobilePosition] {
        let sorted = positions.sorted {
            ($0.timestamp, $0.mobileId) < ($1.timestamp, $1.mobileId)
        }
        var filter = PositionFilter(settings: settings)
        return sorted.map { filter.process($0) }
    }
}
