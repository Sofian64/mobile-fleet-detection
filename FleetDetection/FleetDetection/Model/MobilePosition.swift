import Foundation

/// A position measured for a mobile at a given time.
/// This is the data that flows through the whole app (source, detection, map, file).
/// `nonisolated`: usable off the main thread (tests, detection), because the project
/// puts all code on the main thread (MainActor) by default.
nonisolated struct MobilePosition: Equatable {
    let mobileId: String      // anonymous, stable identifier of the mobile (EXG-EF-07)
    let timestamp: Date       // time of the measurement
    let latitude: Double      // degrees
    let longitude: Double     // degrees
    let speed: Double?        // m/s, nil if unknown (EXG-F-02)
    let course: Double?       // heading in degrees (0 to 360), nil if unknown (EXG-F-02)
    /// Horizontal accuracy reported by the GPS, in meters (uncertainty radius),
    /// nil if unknown (EXG-F-10). Defaults to nil so it can be omitted
    /// when writing a position by hand.
    var accuracy: Double? = nil
}
