import CoreLocation
import Observation

/// Fait le lien entre l'écran, la source GPS, le fichier CSV et la détection.
/// `@Observable` : quand une propriété change, SwiftUI redessine l'écran tout seul.
@Observable
final class GPSViewModel {

    /// Dernière position reçue (nil tant qu'il n'y en a pas).
    private(set) var lastPosition: MobilePosition?

    /// Vrai entre « Démarrer » et « Arrêter » la collecte.
    private(set) var isRunning = false

    /// Vrai si l'utilisateur a refusé la localisation dans iOS.
    private(set) var isDenied = false

    /// Nom du fichier CSV en cours d'écriture (nil si pas de collecte).
    private(set) var fileName: String?

    /// Message d'erreur si le fichier n'a pas pu être créé.
    private(set) var fileError: String?

    /// Positions récentes, nettoyées, transmises à la détection (EXG-F-05).
    private(set) var recentPositions: [MobilePosition] = []

    /// Dernier résultat de la détection.
    private(set) var detection = DetectionResult(fleets: [], isolated: [])

    /// Flottes suivies, avec un numéro stable (EXG-F-13).
    private(set) var trackedFleets: [TrackedFleet] = []

    private let source: GPSPositionSource
    private let recorder = CSVRecorder()
    private var preprocessor = PositionPreprocessor()
    private var tracker = FleetTracker()
    private var filter = PositionFilter()
    private let settings = DetectionSettings()

    init() {
        source = GPSPositionSource(mobileId: MobileIdentity.current())
        isDenied = Self.isDenied(source.authorizationStatus)
        source.onAuthorizationChange = { [weak self] status in
            self?.isDenied = Self.isDenied(status)
        }
    }

    /// Démarre la collecte : nouveau fichier CSV, puis GPS (EXG-F-03).
    func start() {
        do {
            try recorder.start(at: Date())
            fileName = recorder.fileName
            fileError = nil
        } catch {
            fileError = "Impossible de créer le fichier : \(error.localizedDescription)"
        }
        isRunning = true
        source.start { [weak self] position in
            self?.receive(position)
        }
    }

    /// Arrête la collecte : plus de GPS, fichier fermé (EXG-F-04).
    func stop() {
        source.stop()
        recorder.stop()
        fileName = nil
        isRunning = false
    }

    /// Dernière position de chaque mobile, triée par identifiant (pour la carte).
    var latestPositions: [MobilePosition] {
        var latest: [String: MobilePosition] = [:]
        for position in recentPositions {
            latest[position.mobileId] = position     // les plus récentes sont à la fin
        }
        return latest.keys.sorted().map { latest[$0]! }
    }

    /// À chaque nouvelle position : affichage, fichier, prétraitement, puis détection.
    /// Le fichier garde les positions brutes ; seule la détection reçoit les positions nettoyées.
    private func receive(_ position: MobilePosition) {
        lastPosition = position
        recorder.append(position)

        // Position aberrante : écartée de la détection (EXG-F-10).
        guard let cleaned = preprocessor.process(position) else { return }

        // Filtre de Kalman : position, vitesse et cap plus précis.
        let position = filter.process(cleaned)

        // On ne garde que les positions de la fenêtre temporelle de la détection.
        recentPositions.append(position)
        let start = position.timestamp.addingTimeInterval(-settings.window)
        recentPositions.removeAll { $0.timestamp < start }

        detection = FleetDetector.detect(recentPositions, settings: settings)
        trackedFleets = tracker.update(with: detection)
    }

    private static func isDenied(_ status: CLAuthorizationStatus) -> Bool {
        status == .denied || status == .restricted
    }
}
