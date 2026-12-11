import Foundation

/// Seuils de la détection naïve (V1). Valeurs de départ, à ajuster.
nonisolated struct DetectionSettings {
    var window: TimeInterval = 10        // s : on ne regarde que les positions récentes (EXG-F-08)
    var maxDistance = 30.0               // m : distance maximale entre deux mobiles
    var maxSpeedDifference = 1.5         // m/s : écart de vitesse maximal
    var maxCourseDifference = 20.0       // degrés : écart de cap maximal
    var minSpeed = 2.0                   // m/s : en dessous, le mobile est jugé immobile et ignoré
    var minFleetSize = 2                 // N : taille minimale d'une flotte (EXG-F-12)
}

/// Résultat de la détection. Tout est trié par identifiant,
/// pour que le même jeu de positions donne toujours le même résultat (EXG-EF-10).
nonisolated struct DetectionResult: Equatable {
    /// Chaque flotte est une liste d'identifiants de mobiles.
    let fleets: [[String]]
    /// Mobiles qui ne sont dans aucune flotte.
    let isolated: [String]

    /// Numéro de la flotte d'un mobile (0, 1, 2…), ou nil s'il est isolé.
    func fleetIndex(of mobileId: String) -> Int? {
        fleets.firstIndex { $0.contains(mobileId) }
    }
}

/// Détection naïve des flottes (EXG-F-11, EXG-F-12).
/// Swift pur : ni écran, ni GPS, ni réseau, ni horloge (`Date()`),
/// donc facile à tester avec des positions écrites à la main.
nonisolated enum FleetDetector {

    static func detect(_ positions: [MobilePosition],
                       settings: DetectionSettings = DetectionSettings()) -> DetectionResult {
        // 1. Fenêtre temporelle : elle se termine à la position la plus récente.
        //    On utilise les horodatages des positions, jamais l'heure du téléphone.
        guard let end = positions.map(\.timestamp).max() else {
            return DetectionResult(fleets: [], isolated: [])
        }
        let start = end.addingTimeInterval(-settings.window)

        // 2. Dans la fenêtre, on garde la dernière position de chaque mobile.
        var latest: [String: MobilePosition] = [:]
        for position in positions where position.timestamp >= start {
            if let known = latest[position.mobileId], known.timestamp >= position.timestamp {
                continue
            }
            latest[position.mobileId] = position
        }

        // 3. Identifiants triés : l'ordre d'un Dictionary n'est pas fiable.
        let allIds = latest.keys.sorted()

        // 4. On ignore les mobiles immobiles ou dont le cap est inconnu.
        let movingIds = allIds.filter { id in
            let p = latest[id]!
            return (p.speed ?? 0) >= settings.minSpeed && p.course != nil
        }

        // 5. Regroupement : deux mobiles qui concordent sont dans la même flotte,
        //    et aussi ceux reliés par des intermédiaires (A~B et B~C : A, B, C ensemble).
        var alreadyGrouped: Set<String> = []
        var groups: [[String]] = []
        for id in movingIds where !alreadyGrouped.contains(id) {
            var group = [id]
            alreadyGrouped.insert(id)
            var i = 0
            while i < group.count {               // le groupe grandit pendant le parcours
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

        // 6. Une flotte doit contenir au moins N mobiles ; les autres sont isolés.
        let fleets = groups.filter { $0.count >= settings.minFleetSize }
        let inFleet = Set(fleets.flatMap { $0 })
        let isolated = allIds.filter { !inFleet.contains($0) }
        return DetectionResult(fleets: fleets, isolated: isolated)
    }

    /// Deux mobiles concordent si leurs positions, vitesses et caps sont proches.
    static func areTogether(_ a: MobilePosition, _ b: MobilePosition,
                            settings: DetectionSettings) -> Bool {
        guard let speedA = a.speed, let speedB = b.speed,
              let courseA = a.course, let courseB = b.course else { return false }
        return distance(a, b) <= settings.maxDistance
            && abs(speedA - speedB) <= settings.maxSpeedDifference
            && courseDifference(courseA, courseB) <= settings.maxCourseDifference
    }

    /// Distance en mètres entre deux positions (formule de haversine, Terre sphérique).
    static func distance(_ a: MobilePosition, _ b: MobilePosition) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Écart entre deux caps, mesuré sur le cercle : entre 0° et 180°.
    /// Exemple : 359° et 1° donnent 2°, et non 358°.
    static func courseDifference(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(d, 360 - d)
    }
}
