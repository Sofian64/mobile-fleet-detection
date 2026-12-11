import Foundation

/// Transforme les valeurs d'une position en texte pour l'écran.
/// Une valeur absente (nil) s'affiche « — » (EXG-EF-06).
nonisolated enum PositionFormatter {
    static let missing = "—"

    /// Latitude ou longitude, 6 décimales (environ 10 cm).
    static func coordinate(_ degrees: Double) -> String {
        String(format: "%.6f°", degrees)
    }

    /// Vitesse convertie de m/s en km/h (× 3,6), 1 décimale.
    static func speed(_ metersPerSecond: Double?) -> String {
        guard let metersPerSecond else { return missing }
        return String(format: "%.1f km/h", metersPerSecond * 3.6)
    }

    /// Cap en degrés, sans décimale (0° = nord, 90° = est).
    static func course(_ degrees: Double?) -> String {
        guard let degrees else { return missing }
        return String(format: "%.0f°", degrees)
    }
}
