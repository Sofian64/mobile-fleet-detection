import Foundation

/// Une position mesurée pour un mobile, à un instant donné.
/// C'est la donnée qui circule dans toute l'appli (source, détection, carte, fichier).
/// `nonisolated` : utilisable hors du fil principal (tests, détection), car le projet
/// place par défaut tout le code sur le fil principal (MainActor).
nonisolated struct MobilePosition: Equatable {
    let mobileId: String      // identifiant anonyme et stable du mobile (EXG-EF-07)
    let timestamp: Date       // horodatage de la mesure
    let latitude: Double      // degrés
    let longitude: Double     // degrés
    let speed: Double?        // m/s, nil si inconnue (EXG-F-02)
    let course: Double?       // cap en degrés (0 à 360), nil si inconnu (EXG-F-02)
    /// Précision horizontale annoncée par le GPS, en mètres (rayon d'incertitude),
    /// nil si inconnue (EXG-F-10). Valeur par défaut nil : on peut l'omettre
    /// quand on écrit une position à la main.
    var accuracy: Double? = nil
}
