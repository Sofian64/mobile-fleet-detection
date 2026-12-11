import Foundation

/// Seuils du prétraitement (V2). Valeurs de départ, à ajuster.
nonisolated struct PreprocessingSettings {
    var maxAccuracy = 50.0               // m : au-delà, la position est trop imprécise
    var maxSpeed = 100.0 / 3.6           // m/s (100 km/h) : au-delà, le déplacement est impossible pour un bus
    var minInterval: TimeInterval = 1    // s : en dessous, deux mesures sont trop proches pour juger un saut
    var maxInterval: TimeInterval = 10   // s : au-delà, la position précédente est trop ancienne pour juger
    var minDistanceForCourse = 2.0       // m : en dessous, le cap calculé ne serait que du bruit
}

/// Prétraitement des positions avant la détection (EXG-F-09, EXG-F-10).
/// Il écarte les positions aberrantes :
/// - précision annoncée trop faible (plus de 50 m) ;
/// - déplacement impossible depuis la dernière position gardée du même mobile
///   (plus de 100 km/h) ;
/// - position plus ancienne que la dernière gardée, ou en double.
/// Puis il complète la vitesse et le cap absents à partir de la position précédente.
/// Swift pur, sans horloge : on ne se fie qu'aux horodatages des positions.
nonisolated struct PositionPreprocessor {
    var settings = PreprocessingSettings()

    /// Dernière position gardée de chaque mobile, pour juger la suivante.
    private var lastKept: [String: MobilePosition] = [:]

    init(settings: PreprocessingSettings = PreprocessingSettings()) {
        self.settings = settings
    }

    /// Traite une position : la renvoie si elle est gardée, nil si elle est écartée.
    /// `mutating` : la fonction modifie `lastKept`, la mémoire du prétraitement.
    mutating func process(_ incoming: MobilePosition) -> MobilePosition? {
        var position = incoming

        // 1. Précision trop faible. Précision inconnue (nil) : on garde la position.
        if let accuracy = position.accuracy, accuracy > settings.maxAccuracy {
            return nil
        }

        if let previous = lastKept[position.mobileId] {
            let interval = position.timestamp.timeIntervalSince(previous.timestamp)

            // 2. Position plus ancienne que la précédente, ou en double.
            if interval <= 0 {
                return nil
            }

            // 3. Saut impossible. On ne juge que si l'intervalle est assez long
            //    (sinon le bruit du GPS donne des vitesses énormes) et assez court
            //    (sinon un mobile vraiment déplacé, après un tunnel par exemple,
            //    serait écarté pour toujours).
            if interval >= settings.minInterval && interval <= settings.maxInterval {
                let distance = FleetDetector.distance(previous, position)
                if distance / interval > settings.maxSpeed {
                    return nil
                }

                // 4. Vitesse ou cap absents : calculés avec la position précédente (EXG-F-09).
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

    /// Cap pour aller de `a` à `b`, en degrés de 0 à 360 (0 = nord, 90 = est).
    /// Formule classique du cap initial sur une Terre sphérique.
    static func bearing(from a: MobilePosition, to b: MobilePosition) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi            // entre -180 et 180
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Traite toute une liste de positions, triées par horodatage puis par identifiant
    /// pour que le résultat ne dépende pas de l'ordre d'arrivée (EXG-EF-10).
    static func clean(_ positions: [MobilePosition],
                      settings: PreprocessingSettings = PreprocessingSettings()) -> [MobilePosition] {
        let sorted = positions.sorted {
            ($0.timestamp, $0.mobileId) < ($1.timestamp, $1.mobileId)
        }
        var preprocessor = PositionPreprocessor(settings: settings)
        return sorted.compactMap { preprocessor.process($0) }
    }
}
