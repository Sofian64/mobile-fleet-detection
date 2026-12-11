import MapKit
import SwiftUI

/// Map of the mobiles (EXG-F-24): one color per fleet, isolated mobiles in gray.
/// The color depends on the fleet's stable number (tracking, EXG-F-13):
/// it does not change from one detection to the next.
struct FleetMapView: View {
    let positions: [MobilePosition]
    let fleets: [TrackedFleet]

    /// The map follows the phone's position.
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    /// Fleet colors: fleet 1 in blue, fleet 2 in orange… (starting over after the 6th).
    private static let fleetColors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal]

    var body: some View {
        Map(position: $camera) {
            ForEach(positions, id: \.mobileId) { position in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: position.latitude,
                                                                  longitude: position.longitude)) {
                    Circle()
                        .fill(color(for: position.mobileId))
                        .stroke(.white, lineWidth: 2)
                        .frame(width: 18, height: 18)
                }
            }
        }
    }

    /// Color of a mobile: its fleet's color, or gray if it is isolated.
    private func color(for mobileId: String) -> Color {
        guard let fleet = fleets.first(where: { $0.members.contains(mobileId) }) else { return .gray }
        return Self.fleetColors[(fleet.id - 1) % Self.fleetColors.count]
    }
}
