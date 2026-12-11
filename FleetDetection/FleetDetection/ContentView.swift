import SwiftUI

/// Main screen: GPS position, collection into a CSV file and fleet map.
struct ContentView: View {
    @State private var model = GPSViewModel()

    /// True while the consent message is shown.
    @State private var askingConsent = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    FleetMapView(positions: model.latestPositions, fleets: model.trackedFleets,
                                 routes: model.identifiedRoutes)
                        .frame(height: 280)
                        .listRowInsets(EdgeInsets())
                } header: {
                    Text("Map")
                } footer: {
                    Text("Fleets detected: \(model.trackedFleets.count). One color per fleet, isolated mobiles in gray.")
                }

                Section {
                    LabeledContent("My trip", value: LineFormatter.text(for: model.ownLine, in: model.network))
                    ForEach(model.ownArrivals, id: \.stopId) { arrival in
                        LabeledContent("  → \(arrival.stopName)", value: LineFormatter.arrival(arrival.seconds))
                    }
                    ForEach(model.trackedFleets, id: \.id) { fleet in
                        LabeledContent("Fleet \(fleet.id) (\(fleet.members.count) phones)",
                                       value: LineFormatter.text(for: model.fleetLines[fleet.id] ?? .unidentified,
                                                                 in: model.network))
                        ForEach(model.fleetArrivals[fleet.id] ?? [], id: \.stopId) { arrival in
                            LabeledContent("  → \(arrival.stopName)", value: LineFormatter.arrival(arrival.seconds))
                        }
                    }
                } header: {
                    Text("Bus line")
                } footer: {
                    Text("Identified from the route shapes of the Compiègne network, after a few hundred meters on the bus. Times to the next stops are learned from previous trips, without any timetable.")
                }

                Section("GPS position") {
                    let position = model.lastPosition
                    LabeledContent("Latitude",
                                   value: position.map { PositionFormatter.coordinate($0.latitude) } ?? PositionFormatter.missing)
                    LabeledContent("Longitude",
                                   value: position.map { PositionFormatter.coordinate($0.longitude) } ?? PositionFormatter.missing)
                    LabeledContent("Speed", value: PositionFormatter.speed(position?.speed))
                    LabeledContent("Heading", value: PositionFormatter.course(position?.course))
                    LabeledContent("Time",
                                   value: position?.timestamp.formatted(date: .omitted, time: .standard) ?? PositionFormatter.missing)
                }

                Section {
                    if model.isRunning {
                        Button("Stop collection", role: .destructive) { model.stop() }
                    } else {
                        Button("Start collection") { askingConsent = true }
                    }
                } header: {
                    Text("Collection")
                } footer: {
                    if let error = model.fileError {
                        Text(error).foregroundStyle(.red)
                    } else if model.isDenied {
                        Text("Location access denied. To allow it: Settings > Privacy & Security > Location Services > FleetDetection.")
                            .foregroundStyle(.red)
                    } else if model.isRunning && model.lastPosition == nil {
                        Text("Searching for GPS signal…")
                    } else if let fileName = model.fileName {
                        Text("Recording to \(fileName). Visible in the Files app > On My iPhone > FleetDetection.")
                    }
                }
            }
            .navigationTitle("Fleet detection")
            // Consent asked before each GPS activation.
            .alert("Use your location?", isPresented: $askingConsent) {
                Button("Decline", role: .cancel) {}
                Button("Accept") { model.start() }
            } message: {
                Text("The app reads your position, speed and heading until you stop the collection, even with the screen locked (a blue indicator shows it). They are saved in a file that stays on your phone, with an anonymous identifier.")
            }
        }
    }
}

#Preview {
    ContentView()
}
