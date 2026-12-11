import SwiftUI

/// Écran principal : position GPS, collecte dans un fichier CSV et carte des flottes.
struct ContentView: View {
    @State private var model = GPSViewModel()

    /// Vrai pendant l'affichage du message de consentement.
    @State private var askingConsent = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    FleetMapView(positions: model.latestPositions, fleets: model.trackedFleets)
                        .frame(height: 280)
                        .listRowInsets(EdgeInsets())
                } header: {
                    Text("Carte")
                } footer: {
                    Text("Flottes détectées : \(model.trackedFleets.count). Une couleur par flotte, mobiles isolés en gris.")
                }

                Section("Position GPS") {
                    let position = model.lastPosition
                    LabeledContent("Latitude",
                                   value: position.map { PositionFormatter.coordinate($0.latitude) } ?? PositionFormatter.missing)
                    LabeledContent("Longitude",
                                   value: position.map { PositionFormatter.coordinate($0.longitude) } ?? PositionFormatter.missing)
                    LabeledContent("Vitesse", value: PositionFormatter.speed(position?.speed))
                    LabeledContent("Cap", value: PositionFormatter.course(position?.course))
                    LabeledContent("Heure",
                                   value: position?.timestamp.formatted(date: .omitted, time: .standard) ?? PositionFormatter.missing)
                }

                Section {
                    if model.isRunning {
                        Button("Arrêter la collecte", role: .destructive) { model.stop() }
                    } else {
                        Button("Démarrer la collecte") { askingConsent = true }
                    }
                } header: {
                    Text("Collecte")
                } footer: {
                    if let error = model.fileError {
                        Text(error).foregroundStyle(.red)
                    } else if model.isDenied {
                        Text("Localisation refusée. Pour l'autoriser : Réglages > Confidentialité et sécurité > Service de localisation > FleetDetection.")
                            .foregroundStyle(.red)
                    } else if model.isRunning && model.lastPosition == nil {
                        Text("Recherche du signal GPS…")
                    } else if let fileName = model.fileName {
                        Text("Enregistrement dans \(fileName). Visible dans l'appli Fichiers > Sur mon iPhone > FleetDetection.")
                    }
                }
            }
            .navigationTitle("Détection de flotte")
            // Consentement demandé avant chaque activation du GPS.
            .alert("Utiliser ta position ?", isPresented: $askingConsent) {
                Button("Refuser", role: .cancel) {}
                Button("Accepter") { model.start() }
            } message: {
                Text("L'appli lit ta position, ta vitesse et ton cap jusqu'à ce que tu arrêtes la collecte, même écran verrouillé (une pastille bleue l'indique). Elles sont enregistrées dans un fichier qui reste sur ton téléphone, avec un identifiant anonyme.")
            }
        }
    }
}

#Preview {
    ContentView()
}
