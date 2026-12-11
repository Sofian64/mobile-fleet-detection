import Foundation

/// Enregistre les positions dans un fichier CSV (EXG-F-03, EXG-F-04).
/// Le fichier est créé dans le dossier « Documents » de l'appli, que l'appli
/// Fichiers affiche dans « Sur mon iPhone > FleetDetection ».
final class CSVRecorder {

    /// Le fichier ouvert en écriture (nil = pas de collecte en cours).
    private var handle: FileHandle?

    /// Nom du fichier en cours, à afficher à l'écran.
    private(set) var fileName: String?

    /// Crée un nouveau fichier, nommé d'après la date de début,
    /// par exemple « collecte_2026-12-11_14-03-27.csv », et y écrit l'en-tête.
    func start(at date: Date) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")   // format fixe, indépendant des réglages
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let name = "collecte_\(formatter.string(from: date)).csv"
        let url = URL.documentsDirectory.appending(path: name)

        try (CSVFormat.header + "\n").write(to: url, atomically: true, encoding: .utf8)
        handle = try FileHandle(forWritingTo: url)
        try handle?.seekToEnd()                                // on écrira après l'en-tête
        fileName = name
    }

    /// Ajoute une ligne à la fin du fichier.
    func append(_ position: MobilePosition) {
        guard let handle else { return }
        try? handle.write(contentsOf: Data((CSVFormat.line(for: position) + "\n").utf8))
    }

    /// Ferme le fichier : les données sont bien écrites sur le disque.
    func stop() {
        try? handle?.close()
        handle = nil
        fileName = nil
    }
}
