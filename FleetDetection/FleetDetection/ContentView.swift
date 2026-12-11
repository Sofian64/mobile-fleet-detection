import SwiftUI

/// Écran principal (étape 4) : affiche la position GPS du téléphone.
struct ContentView: View {
    @State private var model = GPSViewModel()

    /// Vrai pendant l'affichage du message de consentement.
    @State private var askingConsent = false

    var body: some View {
        NavigationStack {
            List {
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
                        Button("Arrêter le GPS", role: .destructive) { model.stop() }
                    } else {
                        Button("Démarrer le GPS") { askingConsent = true }
                    }
                } footer: {
                    if model.isDenied {
                        Text("Localisation refusée. Pour l'autoriser : Réglages > Confidentialité et sécurité > Service de localisation > FleetDetection.")
                            .foregroundStyle(.red)
                    } else if model.isRunning && model.lastPosition == nil {
                        Text("Recherche du signal GPS…")
                    }
                }
            }
            .navigationTitle("Détection de flotte")
            // Consentement demandé avant chaque activation du GPS.
            .alert("Utiliser ta position ?", isPresented: $askingConsent) {
                Button("Refuser", role: .cancel) {}
                Button("Accepter") { model.start() }
            } message: {
                Text("L'appli lit ta position, ta vitesse et ton cap tant qu'elle est ouverte. Les données restent sur ton téléphone et sont associées à un identifiant anonyme.")
            }
        }
    }
}

#Preview {
    ContentView()
}
