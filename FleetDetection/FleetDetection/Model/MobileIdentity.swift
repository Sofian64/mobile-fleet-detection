import Foundation

/// Identifiant anonyme et stable du téléphone (EXG-EF-07).
/// Tiré au hasard la première fois, puis gardé dans les réglages de l'appli :
/// il ne change plus, même si on relance l'appli.
enum MobileIdentity {
    private static let key = "mobileId"

    static func current() -> String {
        if let saved = UserDefaults.standard.string(forKey: key) {
            return saved
        }
        let newId = UUID().uuidString
        UserDefaults.standard.set(newId, forKey: key)
        return newId
    }
}
