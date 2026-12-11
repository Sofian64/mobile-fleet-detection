import Foundation

/// A bus stop of the network.
nonisolated struct BusStop: Decodable, Equatable {
    let id: String
    let name: String
    let lat: Double
    let lon: Double
}

/// One variant of a line: a route shape in one direction and its ordered stops.
/// A line has several variants (directions, short trips, detours).
nonisolated struct LineVariant: Decodable, Equatable {
    let id: String
    let direction: Int             // 0 or 1
    let headsign: String           // destination shown on the bus
    let stopIds: [String]          // stops in travel order
    let points: [[Double]]         // shape: [latitude, longitude] pairs in travel order
}

/// A bus line (EXG-F-17).
nonisolated struct BusLine: Decodable, Equatable {
    let id: String
    let name: String               // short name, e.g. "1" or "D2"
    let longName: String           // e.g. "Gare - Hôpital"
    let color: String              // hexadecimal RGB, e.g. "FFED00"
    let isSchool: Bool             // school line
    let variants: [LineVariant]
}

/// The bus network: lines and stops, without any timetable.
/// Built from the open GTFS feed of the Compiègne urban network
/// by `tools/gtfs_to_json.py`, and shipped in the app as `bus_lines.json`.
nonisolated struct BusNetwork: Decodable {
    let source: String
    let lines: [BusLine]
    let stops: [BusStop]

    /// Reads the network shipped in the app.
    static func loadBundled() throws -> BusNetwork {
        guard let url = Bundle.main.url(forResource: "bus_lines", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(BusNetwork.self, from: Data(contentsOf: url))
    }

    /// The stop with this identifier, if any.
    func stop(id: String) -> BusStop? {
        stops.first { $0.id == id }
    }
}
