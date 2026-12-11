import Foundation

/// Turns a position into one line of a CSV file.
/// One line = one position, comma-separated values:
/// mobileId,timestamp,latitude,longitude,speed,course,accuracy
/// - timestamp in ISO 8601, UTC (e.g. 2026-12-11T14:03:27.512Z);
/// - speed in m/s, course in degrees, accuracy in meters;
///   empty cell when the value is unknown.
nonisolated enum CSVFormat {
    static let header = "mobileId,timestamp,latitude,longitude,speed,course,accuracy"

    static func line(for position: MobilePosition) -> String {
        [
            position.mobileId,
            timestamp(position.timestamp),
            String(format: "%.6f", position.latitude),
            String(format: "%.6f", position.longitude),
            position.speed.map { String(format: "%.2f", $0) } ?? "",
            position.course.map { String(format: "%.1f", $0) } ?? "",
            position.accuracy.map { String(format: "%.1f", $0) } ?? ""
        ].joined(separator: ",")
    }

    /// Date → ISO 8601 text with milliseconds, always in UTC
    /// (the file is the same whatever the phone's time zone).
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
