import Foundation

/// Records positions into a CSV file (EXG-F-03, EXG-F-04).
/// The file is created in the app's "Documents" folder, which the Files app
/// shows under "On My iPhone > FleetDetection".
final class CSVRecorder {

    /// The file open for writing (nil = no collection in progress).
    private var handle: FileHandle?

    /// Name of the current file, shown on screen.
    private(set) var fileName: String?

    /// Creates a new file named after the start date,
    /// e.g. "collection_2026-12-11_14-03-27.csv", and writes the header.
    func start(at date: Date) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")   // fixed format, independent of settings
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let name = "collection_\(formatter.string(from: date)).csv"
        let url = URL.documentsDirectory.appending(path: name)

        try (CSVFormat.header + "\n").write(to: url, atomically: true, encoding: .utf8)
        handle = try FileHandle(forWritingTo: url)
        try handle?.seekToEnd()                                // write after the header
        fileName = name
    }

    /// Appends one line at the end of the file.
    func append(_ position: MobilePosition) {
        guard let handle else { return }
        try? handle.write(contentsOf: Data((CSVFormat.line(for: position) + "\n").utf8))
    }

    /// Closes the file: the data is safely written to disk.
    func stop() {
        try? handle?.close()
        handle = nil
        fileName = nil
    }
}
