import Foundation

/// Turns a line identification into text for the screen (EXG-F-18, EXG-F-19).
nonisolated enum LineFormatter {

    static func text(for identification: LineIdentification, in network: BusNetwork?) -> String {
        switch identification {
        case .identified(let lineId, let variantId):
            guard let line = network?.lines.first(where: { $0.id == lineId }) else { return "Line \(lineId)" }
            let headsign = line.variants.first { $0.id == variantId }?.headsign
            return "Line \(line.name)" + (headsign.map { " → \($0)" } ?? "")
        case .ambiguous(let lineIds):
            let names = lineIds.map { id in network?.lines.first { $0.id == id }?.name ?? id }
            return "Line " + names.joined(separator: " or ")
        case .unidentified:
            return "Line not identified"
        }
    }

    /// Time before reaching a stop, rounded to the minute (EXG-F-25).
    static func arrival(_ seconds: Double) -> String {
        seconds < 60 ? "< 1 min" : "\(Int((seconds / 60).rounded())) min"
    }
}
