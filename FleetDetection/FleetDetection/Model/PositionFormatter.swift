import Foundation

/// Turns the values of a position into text for the screen.
/// A missing value (nil) is shown as "—" (EXG-EF-06).
nonisolated enum PositionFormatter {
    static let missing = "—"

    /// Latitude or longitude, 6 decimals (about 10 cm).
    static func coordinate(_ degrees: Double) -> String {
        String(format: "%.6f°", degrees)
    }

    /// Speed converted from m/s to km/h (× 3.6), 1 decimal.
    static func speed(_ metersPerSecond: Double?) -> String {
        guard let metersPerSecond else { return missing }
        return String(format: "%.1f km/h", metersPerSecond * 3.6)
    }

    /// Heading in degrees, no decimal (0° = north, 90° = east).
    static func course(_ degrees: Double?) -> String {
        guard let degrees else { return missing }
        return String(format: "%.0f°", degrees)
    }
}
