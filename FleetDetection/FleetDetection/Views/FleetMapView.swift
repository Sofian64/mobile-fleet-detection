import MapKit
import SwiftUI

/// Map of the mobiles (EXG-F-24): one color per fleet, isolated mobiles in gray.
/// The color depends on the fleet's stable number (tracking, EXG-F-13):
/// it does not change from one detection to the next.
struct FleetMapView: View {
    let positions: [MobilePosition]
    let fleets: [TrackedFleet]
    /// Identified bus routes to draw, in the line's color (EXG-F-24).
    var routes: [(id: String, points: [[Double]], color: String)] = []

    /// The map follows the phone's position.
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    /// Fleet colors: fleet 1 in blue, fleet 2 in orange… (starting over after the 6th).
    private static let fleetColors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal]

    var body: some View {
        Map(position: $camera) {
            ForEach(routes, id: \.id) { route in
                MapPolyline(coordinates: route.points.map {
                    CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1])
                })
                .stroke(Color(hex: route.color), lineWidth: 5)
            }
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

extension Color {
    /// Color from a hexadecimal RGB text such as "FFED00" (GTFS line colors).
    init(hex: String) {
        let value = UInt32(hex, radix: 16) ?? 0x808080
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}
