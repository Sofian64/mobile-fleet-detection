import CoreLocation

/// Position source that reads the phone's real GPS.
/// It follows the `PositionSource` contract: the rest of the app
/// receives `MobilePosition` values without knowing they come from the GPS.
final class GPSPositionSource: NSObject, PositionSource, CLLocationManagerDelegate {

    /// The iOS object that gives access to the GPS.
    private let manager = CLLocationManager()

    /// Anonymous identifier of the phone, copied into each position.
    private let mobileId: String

    /// Function called for each new position (nil = source stopped).
    private var onPosition: ((MobilePosition) -> Void)?

    /// Tells the screen when the location authorization changes.
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

    /// Current authorization state (not asked yet, granted, denied…).
    var authorizationStatus: CLAuthorizationStatus { manager.authorizationStatus }

    init(mobileId: String) {
        self.mobileId = mobileId
        super.init()
        manager.delegate = self                          // iOS will call us back (see below)
        // Best accuracy: GPS combined with the phone's motion sensors.
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone   // every measurement, even close ones
        manager.activityType = .automotiveNavigation     // road vehicle (bus)
        manager.pausesLocationUpdatesAutomatically = false   // never turn the GPS off, even when still
        // Background collection (V2): the GPS keeps running with the screen locked or the
        // app in the background, until collection is stopped. Requires the "location"
        // mode in UIBackgroundModes (FleetDetection-Info.plist).
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true  // blue pill: the user knows the GPS is on
    }

    // MARK: - PositionSource contract

    func start(onPosition: @escaping (MobilePosition) -> Void) {
        self.onPosition = onPosition
        if manager.authorizationStatus == .notDetermined {
            // First time: iOS shows its "Allow location?" prompt.
            // The GPS will start in locationManagerDidChangeAuthorization.
            manager.requestWhenInUseAuthorization()
        } else {
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        onPosition = nil
        manager.stopUpdatingLocation()
    }

    // MARK: - Messages sent by iOS (CLLocationManagerDelegate)

    /// Called by iOS when the user grants or denies location access.
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?(manager.authorizationStatus)
        let authorized = manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways
        if authorized && onPosition != nil {
            manager.startUpdatingLocation()
        }
    }

    /// Maximum age of a measurement (s). At startup, iOS often first returns the last
    /// known position, sometimes several minutes old: it is ignored.
    private static let maxAge: TimeInterval = 5

    /// Called by iOS with one or more new measurements.
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // A negative accuracy means, according to Apple, that the position is invalid.
        for location in locations where location.horizontalAccuracy >= 0
            && -location.timestamp.timeIntervalSinceNow <= Self.maxAge {
            onPosition?(Self.makePosition(from: location, mobileId: mobileId))
        }
    }

    /// Called by iOS when something goes wrong (for example, no signal yet).
    /// iOS keeps trying on its own; nothing to do here.
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: - Conversion

    /// Turns an iOS measurement (`CLLocation`) into a `MobilePosition`.
    /// iOS reports an unknown speed or course with a negative value:
    /// it is replaced with nil (EXG-F-02).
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
