import XCTest
@testable import FleetDetection

final class LineFormatterTests: XCTestCase {

    private let network = try! BusNetwork.loadBundled()

    func testIdentifiedLineShowsNameAndDestination() {
        let variant = network.lines.first { $0.name == "1" }!.variants[0]
        XCTAssertEqual(LineFormatter.text(for: .identified(lineId: "1", variantId: variant.id), in: network),
                       "Line 1 → \(variant.headsign)")
    }

    func testAmbiguousLinesAreListed() {
        XCTAssertEqual(LineFormatter.text(for: .ambiguous(lineIds: ["4", "D2"]), in: network), "Line 4 or D2")
    }

    func testArrivalTime() {
        XCTAssertEqual(LineFormatter.arrival(25), "< 1 min")
        XCTAssertEqual(LineFormatter.arrival(150), "3 min")
    }

    func testUnidentified() {
        XCTAssertEqual(LineFormatter.text(for: .unidentified, in: network), "Line not identified")
    }
}
