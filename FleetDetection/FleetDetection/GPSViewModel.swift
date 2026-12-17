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

    /// Bus line of the phone's own trip (identified even without a fleet).
    private(set) var ownLine: LineIdentification = .unidentified

    /// Bus line of each tracked fleet, by fleet number (EXG-F-18).
    private(set) var fleetLines: [Int: LineIdentification] = [:]

    /// Expected arrival of the own bus at the next stops (EXG-F-23).
    private(set) var ownArrivals: [StopArrival] = []

    /// Expected arrival of each fleet at its next stops, by fleet number.
    private(set) var fleetArrivals: [Int: [StopArrival]] = [:]

    /// Travel times learned from observed trips, kept on the phone (EXG-F-22).
    private var travelTimes = TravelTimes.load()

    /// Time of the last passage already recorded, per trip ("own" or fleet number).
    private var lastRecorded: [String: Date] = [:]

    /// Bus network shipped in the app (nil if the file could not be read).
    let network: BusNetwork? = try? BusNetwork.loadBundled()

    private let source: GPSPositionSource
    private let recorder = CSVRecorder()
    private var preprocessor = PositionPreprocessor()
    private var tracker = FleetTracker()
    private var filter = PositionFilter()
    private let settings = DetectionSettings()
    private let ownId = MobileIdentity.current()
    private let identifier: LineIdentifier?

    /// Cleaned positions of the line identification window (30 minutes).
    private var history: [MobilePosition] = []

    /// Time of the last line identification (position time, not the phone's clock).
    private var lastIdentification: Date?

    /// The line is identified every 10 s: often enough, and cheap for the battery.
    private let identificationInterval: TimeInterval = 10

    /// True while a line identification runs in the background.
    private var isIdentifying = false

    init() {
        identifier = network.map { LineIdentifier(network: $0) }
        source = GPSPositionSource(mobileId: ownId)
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
        forgetTrip()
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

    /// Forgets the phone's previous trip: a new collection, or the passenger got off the bus.
    /// The learned travel times are kept.
    private func forgetTrip() {
        history.removeAll { $0.mobileId == ownId }
        ownLine = .unidentified
        ownArrivals = []
        lastIdentification = nil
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

        identifyLines(after: position)
    }

    /// Identifies the bus line of the own trip and of each fleet, every 10 s (EXG-F-17).
    private func identifyLines(after position: MobilePosition) {
        guard let identifier else { return }
        history.append(position)
        let start = position.timestamp.addingTimeInterval(-identifier.settings.window)
        history.removeAll { $0.timestamp < start }

        if isIdentifying { return }          // the previous identification is still running
        if let last = lastIdentification,
           position.timestamp.timeIntervalSince(last) < identificationInterval {
            return
        }

        // Passenger on foot, away from the route: the bus trip is over.
        if identifier.hasLeftBus(history.filter { $0.mobileId == ownId }, line: ownLine) {
            forgetTrip()
        }
        lastIdentification = position.timestamp

        // Positions to analyse, prepared here; the computation itself runs in the
        // background (it can take about a second) so the screen never freezes.
        let ownTrack = history.filter { $0.mobileId == ownId }
        let fleetTracks = trackedFleets.map { fleet in
            (id: fleet.id, positions: history.filter { Set(fleet.members).contains($0.mobileId) })
        }
        isIdentifying = true
        let network = self.network
        Task.detached(priority: .utility) { [weak self] in
            let own = identifier.identify(ownTrack)
            let ownTrip = Self.trip(of: ownTrack, line: own, network: network)
            var lines: [Int: LineIdentification] = [:]
            var fleetTrips: [Int: (route: VariantRoute, progress: TripProgress)] = [:]
            for fleet in fleetTracks {
                lines[fleet.id] = identifier.identify(fleet.positions)
                fleetTrips[fleet.id] = Self.trip(of: fleet.positions, line: lines[fleet.id]!, network: network)
            }
            // Fixed copies of the results, handed back to the main thread (screen).
            let finalLines = lines, finalTrips = fleetTrips
            await self?.apply(own: own, ownTrip: ownTrip, lines: finalLines, fleetTrips: finalTrips)
        }
    }

    /// Route and progress of a trip whose line is identified (EXG-F-20, F-21).
    nonisolated private static func trip(of positions: [MobilePosition], line: LineIdentification,
                                         network: BusNetwork?) -> (route: VariantRoute, progress: TripProgress)? {
        guard case .identified(let lineId, let variantId) = line, let network,
              let route = VariantRoute(lineId: lineId, variantId: variantId, network: network),
              let progress = TripAnalyzer.progress(of: positions, on: route) else { return nil }
        return (route, progress)
    }

    /// Shows the results, learns the travel times and computes the expected arrivals.
    private func apply(own: LineIdentification, ownTrip: (route: VariantRoute, progress: TripProgress)?,
                       lines: [Int: LineIdentification],
                       fleetTrips: [Int: (route: VariantRoute, progress: TripProgress)]) {
        ownLine = own
        fleetLines = lines
        isIdentifying = false

        // Learning (EXG-F-22): the own trip, and the fleets the phone is not part of
        // (otherwise the same bus would be counted twice).
        var changed = false
        func learn(_ trip: (route: VariantRoute, progress: TripProgress), key: String) {
            let before = lastRecorded[key]
            lastRecorded[key] = travelTimes.record(trip.progress, lineId: trip.route.lineId, after: before)
            changed = changed || lastRecorded[key] != before
        }
        if let ownTrip { learn(ownTrip, key: "own") }
        for fleet in trackedFleets where !fleet.members.contains(ownId) {
            if let trip = fleetTrips[fleet.id] { learn(trip, key: "fleet-\(fleet.id)") }
        }
        if changed { try? travelTimes.save() }

        // Expected arrivals at the next stops (EXG-F-23).
        ownArrivals = ownTrip.map { TripAnalyzer.arrivals(after: $0.progress, on: $0.route, times: travelTimes) } ?? []
        fleetArrivals = fleetTrips.mapValues { TripAnalyzer.arrivals(after: $0.progress, on: $0.route, times: travelTimes) }
    }

    /// Route shape and color of every identified line (own trip and fleets), for the map.
    var identifiedRoutes: [(id: String, points: [[Double]], color: String)] {
        let identifications = [ownLine] + trackedFleets.compactMap { fleetLines[$0.id] }
        var routes: [(id: String, points: [[Double]], color: String)] = []
        for case .identified(let lineId, let variantId) in identifications {
            guard !routes.contains(where: { $0.id == variantId }),
                  let line = network?.lines.first(where: { $0.id == lineId }),
                  let variant = line.variants.first(where: { $0.id == variantId }) else { continue }
            routes.append((id: variantId, points: variant.points, color: line.color))
        }
        return routes
    }

    private static func isDenied(_ status: CLAuthorizationStatus) -> Bool {
        status == .denied || status == .restricted
    }
}
