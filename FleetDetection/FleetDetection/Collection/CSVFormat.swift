import Foundation

/// Transforme une position en une ligne de fichier CSV (étape 5).
/// Une ligne = une position, valeurs séparées par des virgules :
/// mobileId,timestamp,latitude,longitude,speed,course
/// - timestamp au format ISO 8601 en heure UTC (ex. 2026-12-11T14:03:27.512Z) ;
/// - speed en m/s et course en degrés ; case vide si la valeur est inconnue.
nonisolated enum CSVFormat {
    static let header = "mobileId,timestamp,latitude,longitude,speed,course"

    static func line(for position: MobilePosition) -> String {
        [
            position.mobileId,
            timestamp(position.timestamp),
            String(format: "%.6f", position.latitude),
            String(format: "%.6f", position.longitude),
            position.speed.map { String(format: "%.2f", $0) } ?? "",
            position.course.map { String(format: "%.1f", $0) } ?? ""
        ].joined(separator: ",")
    }

    /// Date → texte ISO 8601 avec millisecondes, toujours en UTC
    /// (le fichier est le même quel que soit le fuseau du téléphone).
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
