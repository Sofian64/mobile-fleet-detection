import Foundation

/// Anonymous, stable identifier of the phone (EXG-EF-07).
/// Drawn at random the first time, then kept in the app settings:
/// it never changes, even when the app is relaunched.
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
