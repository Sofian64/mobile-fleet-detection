import MapKit
import SwiftUI

/// Carte des mobiles (EXG-F-24) : une couleur par flotte, les isolés en gris.
struct FleetMapView: View {
    let positions: [MobilePosition]
    let detection: DetectionResult

    /// La carte suit la position du téléphone.
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    /// Couleurs des flottes : flotte 0 en bleu, flotte 1 en orange… (on recommence après la 6e).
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

    /// Couleur d'un mobile : celle de sa flotte, ou gris s'il est isolé.
    private func color(for mobileId: String) -> Color {
        guard let index = detection.fleetIndex(of: mobileId) else { return .gray }
        return Self.fleetColors[index % Self.fleetColors.count]
    }
}
