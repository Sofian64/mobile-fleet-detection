import MapKit
import SwiftUI

/// Carte des mobiles (EXG-F-24) : une couleur par flotte, les isolés en gris.
/// La couleur dépend du numéro stable de la flotte (suivi, EXG-F-13) :
/// elle ne change pas d'une détection à l'autre.
struct FleetMapView: View {
    let positions: [MobilePosition]
    let fleets: [TrackedFleet]

    /// La carte suit la position du téléphone.
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    /// Couleurs des flottes : flotte 1 en bleu, flotte 2 en orange… (on recommence après la 6e).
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
        guard let fleet = fleets.first(where: { $0.members.contains(mobileId) }) else { return .gray }
        return Self.fleetColors[(fleet.id - 1) % Self.fleetColors.count]
    }
}
