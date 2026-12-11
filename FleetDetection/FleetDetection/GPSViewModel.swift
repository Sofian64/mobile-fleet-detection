import CoreLocation
import Observation

/// Links the screen, the GPS source, the CSV file and the detection.
/// `@Observable`: when a property changes, SwiftUI redraws the screen by itself.
@Observable
final class GPSViewModel {

    /// Last position received (nil until there is one).
    private(set) var lastPosition: MobilePosition?

    /// True between "Start" and "Stop" collection.
    private(set) var isRunning = false

    /// True if the user denied location access in iOS.
    private(set) var isDenied = false

    /// Name of the CSV file being written (nil if no collection).
    private(set) var fileName: String?

    /// Error message if the file could not be created.
    private(set) var fileError: String?

    /// Recent, cleaned positions passed to the detection (EXG-F-05).
    private(set) var recentPositions: [MobilePosition] = []

    /// Latest detection result.
    private(set) var detection = DetectionResult(fleets: [], isolated: [])

    /// Tracked fleets, with a stable number (EXG-F-13).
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

    /// Starts collection: new CSV file, then GPS (EXG-F-03).
    func start() {
        do {
            try recorder.start(at: Date())
            fileName = recorder.fileName
            fileError = nil
        } catch {
            fileError = "Could not create the file: \(error.localizedDescription)"
        }
        isRunning = true
        source.start { [weak self] position in
            self?.receive(position)
        }
    }

    /// Stops collection: GPS off, file closed (EXG-F-04).
    func stop() {
        source.stop()
        recorder.stop()
        fileName = nil
        isRunning = false
    }

    /// Last position of each mobile, sorted by identifier (for the map).
    var latestPositions: [MobilePosition] {
        var latest: [String: MobilePosition] = [:]
        for position in recentPositions {
            latest[position.mobileId] = position     // the most recent ones are at the end
        }
        return latest.keys.sorted().map { latest[$0]! }
    }

    /// For each new position: display, file, preprocessing, filtering, then detection.
    /// The file keeps raw positions; only the detection receives cleaned positions.
    private func receive(_ position: MobilePosition) {
        lastPosition = position
        recorder.append(position)

        // Outlier: kept out of the detection (EXG-F-10).
        guard let cleaned = preprocessor.process(position) else { return }

        // Kalman filter: more accurate position, speed and course.
        let position = filter.process(cleaned)

        // Only the positions of the detection time window are kept.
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
