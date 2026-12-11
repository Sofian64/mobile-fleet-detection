import CoreLocation

/// Source de positions qui lit le GPS réel du téléphone.
/// Elle respecte le contrat `PositionSource` : le reste de l'appli
/// reçoit des `MobilePosition` sans savoir qu'elles viennent du GPS.
final class GPSPositionSource: NSObject, PositionSource, CLLocationManagerDelegate {

    /// L'objet d'iOS qui donne accès au GPS.
    private let manager = CLLocationManager()

    /// Identifiant anonyme du téléphone, recopié dans chaque position.
    private let mobileId: String

    /// Fonction à appeler à chaque nouvelle position (nil = source arrêtée).
    private var onPosition: ((MobilePosition) -> Void)?

    /// Prévient l'écran quand l'autorisation de localisation change.
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

    /// État actuel de l'autorisation (non demandée, acceptée, refusée…).
    var authorizationStatus: CLAuthorizationStatus { manager.authorizationStatus }

    init(mobileId: String) {
        self.mobileId = mobileId
        super.init()
        manager.delegate = self                          // iOS nous appellera (voir plus bas)
        // Précision maximale : GPS combiné aux capteurs de mouvement du téléphone.
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone   // toutes les mesures, même rapprochées
        manager.activityType = .automotiveNavigation     // véhicule sur route (bus)
        manager.pausesLocationUpdatesAutomatically = false   // ne jamais couper le GPS, même à l'arrêt
        // Collecte en arrière-plan (V2) : le GPS continue écran verrouillé ou appli
        // en arrière-plan, tant que la collecte n'est pas arrêtée. Nécessite le mode
        // « location » dans UIBackgroundModes (FleetDetection-Info.plist).
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true  // pastille bleue : l'utilisateur sait que le GPS tourne
    }

    // MARK: - Contrat PositionSource

    func start(onPosition: @escaping (MobilePosition) -> Void) {
        self.onPosition = onPosition
        if manager.authorizationStatus == .notDetermined {
            // Première fois : iOS affiche sa fenêtre « Autoriser la localisation ? ».
            // Le GPS démarrera dans locationManagerDidChangeAuthorization.
            manager.requestWhenInUseAuthorization()
        } else {
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        onPosition = nil
        manager.stopUpdatingLocation()
    }

    // MARK: - Messages envoyés par iOS (CLLocationManagerDelegate)

    /// Appelée par iOS quand l'utilisateur accepte ou refuse la localisation.
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?(manager.authorizationStatus)
        let authorized = manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways
        if authorized && onPosition != nil {
            manager.startUpdatingLocation()
        }
    }

    /// Âge maximal d'une mesure (s). Au démarrage, iOS renvoie souvent d'abord la dernière
    /// position connue, parfois vieille de plusieurs minutes : on l'ignore.
    private static let maxAge: TimeInterval = 5

    /// Appelée par iOS avec une ou plusieurs nouvelles mesures.
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Une précision négative signifie, selon Apple, que la position n'est pas valide.
        for location in locations where location.horizontalAccuracy >= 0
            && -location.timestamp.timeIntervalSinceNow <= Self.maxAge {
            onPosition?(Self.makePosition(from: location, mobileId: mobileId))
        }
    }

    /// Appelée par iOS en cas de problème (par exemple, pas encore de signal).
    /// iOS continue d'essayer tout seul, on n'a rien à faire en V1.
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: - Conversion

    /// Transforme une mesure d'iOS (`CLLocation`) en `MobilePosition`.
    /// iOS signale une vitesse ou un cap inconnus par une valeur négative :
    /// on les remplace par nil (EXG-F-02).
    nonisolated static func makePosition(from location: CLLocation, mobileId: String) -> MobilePosition {
        MobilePosition(
            mobileId: mobileId,
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            speed: location.speed >= 0 ? location.speed : nil,
            course: location.course >= 0 ? location.course : nil,
            accuracy: location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil
        )
    }
}
