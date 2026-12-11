import XCTest
@testable import FleetDetection

/// Checks the bus network shipped in the app (built from the Compiègne GTFS feed).
final class BusNetworkTests: XCTestCase {

    private var network: BusNetwork!

    override func setUpWithError() throws {
        network = try BusNetwork.loadBundled()
    }

    /// 15 lines: 1 to 6, D1, D2, the Hauts de Margny shuttle and 6 school lines.
    func testAllLinesAreLoaded() {
        XCTAssertEqual(network.lines.count, 15)
        XCTAssertEqual(network.lines.filter { !$0.isSchool }.map(\.name),
                       ["1", "2", "3", "4", "5", "6", "D1", "D2", "Navette HMb"])
    }

    /// Every variant has a shape and stops, and every stop it uses exists.
    func testVariantsAreComplete() {
        for line in network.lines {
            XCTAssertFalse(line.variants.isEmpty, line.name)
            for variant in line.variants {
                XCTAssertGreaterThanOrEqual(variant.points.count, 2, variant.id)
                XCTAssertGreaterThanOrEqual(variant.stopIds.count, 2, variant.id)
                XCTAssertTrue(variant.points.allSatisfy { $0.count == 2 }, variant.id)
                for stopId in variant.stopIds {
                    XCTAssertNotNil(network.stop(id: stopId), "\(variant.id): \(stopId)")
                }
            }
        }
    }

    /// All shapes and stops are around Compiègne (within about 20 km).
    func testEverythingIsAroundCompiegne() {
        let points = network.lines.flatMap { $0.variants.flatMap(\.points) }
            + network.stops.map { [$0.lat, $0.lon] }
        for point in points {
            XCTAssertEqual(point[0], 49.41, accuracy: 0.2)
            XCTAssertEqual(point[1], 2.82, accuracy: 0.3)
        }
    }
}
