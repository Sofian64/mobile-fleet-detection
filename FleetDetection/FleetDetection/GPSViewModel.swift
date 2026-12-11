import CoreLocation
import Observation

/// Fait le lien entre l'écran et la source GPS.
/// `@Observable` : quand une propriété change, SwiftUI redessine l'écran tout seul.
@Observable
final class GPSViewModel {

    /// Dernière position reçue (nil tant qu'il n'y en a pas).
    private(set) var lastPosition: MobilePosition?

    /// Vrai entre « Démarrer » et « Arrêter ».
    private(set) var isRunning = false

    /// Vrai si l'utilisateur a refusé la localisation dans iOS.
    private(set) var isDenied = false

    private let source: GPSPositionSource

    init() {
        source = GPSPositionSource(mobileId: MobileIdentity.current())
        isDenied = Self.isDenied(source.authorizationStatus)
        source.onAuthorizationChange = { [weak self] status in
            self?.isDenied = Self.isDenied(status)
        }
    }

    func start() {
        isRunning = true
        source.start { [weak self] position in
            self?.lastPosition = position
        }
    }

    func stop() {
        source.stop()
        isRunning = false
    }

    private static func isDenied(_ status: CLAuthorizationStatus) -> Bool {
        status == .denied || status == .restricted
    }
}
