import Foundation

/// Réglages du filtre de Kalman. Valeurs de départ, à ajuster.
nonisolated struct FilterSettings {
    var accelerationNoise = 1.0         // m/s² : accélération imprévue typique d'un bus
    var velocityNoise = 1.0             // m/s : incertitude de la vitesse mesurée (vitesse + cap)
    var defaultAccuracy = 10.0          // m : précision supposée quand le GPS ne la donne pas
    var maxGap: TimeInterval = 10       // s : au-delà, on repart de zéro pour ce mobile
    var minSpeedForCourse = 0.5         // m/s : en dessous, le cap filtré n'a pas de sens
}

/// Filtre de Kalman sur un axe (est ou nord), en mètres.
/// État : position `p` et vitesse `v` ; incertitudes : matrice de covariance
/// symétrique 2×2 [[pp, pv], [pv, vv]].
nonisolated struct KalmanAxis {
    var p: Double
    var v: Double
    var pp: Double
    var pv: Double
    var vv: Double

    /// Prédiction : on avance de `dt` secondes à vitesse constante,
    /// et l'incertitude grandit selon `q` (variance de l'accélération imprévue).
    mutating func predict(dt: Double, q: Double) {
        p += v * dt
        let newPP = pp + 2 * dt * pv + dt * dt * vv + q * dt * dt * dt * dt / 4
        let newPV = pv + dt * vv + q * dt * dt * dt / 2
        let newVV = vv + q * dt * dt
        pp = newPP; pv = newPV; vv = newVV
    }

    /// Correction avec une position mesurée `z`, de variance `r`.
    mutating func update(position z: Double, variance r: Double) {
        let s = pp + r
        let kp = pp / s, kv = pv / s           // gains : poids donné à la mesure
        let error = z - p
        p += kp * error
        v += kv * error
        let newPP = (1 - kp) * pp
        let newPV = (1 - kp) * pv
        let newVV = vv - kv * pv
        pp = newPP; pv = newPV; vv = newVV
    }

    /// Correction avec une vitesse mesurée `z`, de variance `r`.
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

/// Filtre de Kalman des positions de chaque mobile (précision, V2).
/// Il combine la position, la vitesse et le cap mesurés, en donnant plus de poids
/// aux mesures précises, et suppose un déplacement à vitesse presque constante.
/// Swift pur et déterministe : seuls les horodatages des positions comptent.
nonisolated struct PositionFilter {
    var settings = FilterSettings()

    /// État du filtre pour un mobile, dans un repère local en mètres
    /// centré sur sa première position (x vers l'est, y vers le nord).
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

    /// Filtre une position et renvoie la position corrigée.
    mutating func process(_ position: MobilePosition) -> MobilePosition {
        let r = pow(position.accuracy ?? settings.defaultAccuracy, 2)    // variance de la position
        let rv = pow(settings.velocityNoise, 2)                          // variance de la vitesse
        let velocity = velocity(of: position)                       // (est, nord) ou nil

        guard var state = states[position.mobileId],
              case let dt = position.timestamp.timeIntervalSince(state.lastTime),
              dt > 0, dt <= settings.maxGap else {
            // Première position, ou trop longtemps sans nouvelles : on repart de la mesure.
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

        // Mesure convertie en mètres dans le repère local du mobile.
        let metersPerDegreeLon = Self.metersPerDegree * cos(state.originLat * .pi / 180)
        let measuredEast = (position.longitude - state.originLon) * metersPerDegreeLon
        let measuredNorth = (position.latitude - state.originLat) * Self.metersPerDegree

        // 1. Prédiction, 2. correction par la position, 3. par la vitesse si connue.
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

        // Retour en latitude, longitude, vitesse et cap.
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
            accuracy: sqrt(max(state.east.pp, state.north.pp))           // précision estimée, en m
        )
    }

    /// Vitesse mesurée décomposée en (est, nord), si la vitesse et le cap sont connus.
    /// Vitesse quasi nulle sans cap : le mobile est à l'arrêt, vitesse (0, 0).
    private func velocity(of p: MobilePosition) -> (east: Double, north: Double)? {
        guard let speed = p.speed else { return nil }
        guard let course = p.course else {
            return speed < settings.minSpeedForCourse ? (east: 0, north: 0) : nil
        }
        let rad = course * .pi / 180
        return (east: speed * sin(rad), north: speed * cos(rad))
    }

    /// Filtre toute une liste, triée par horodatage puis par identifiant (EXG-EF-10).
    static func smooth(_ positions: [MobilePosition],
                       settings: FilterSettings = FilterSettings()) -> [MobilePosition] {
        let sorted = positions.sorted {
            ($0.timestamp, $0.mobileId) < ($1.timestamp, $1.mobileId)
        }
        var filter = PositionFilter(settings: settings)
        return sorted.map { filter.process($0) }
    }
}
