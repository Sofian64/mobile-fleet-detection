import XCTest
@testable import FleetDetection

final class CSVFormatTests: XCTestCase {

    func testLineContainsAllValues() {
        let p = MobilePosition(mobileId: "id-1", timestamp: Date(timeIntervalSince1970: 0.5),
                               latitude: 49.4179, longitude: 2.8261, speed: 8.3, course: 270, accuracy: 4.7)
        XCTAssertEqual(CSVFormat.line(for: p),
                       "id-1,1970-01-01T00:00:00.500Z,49.417900,2.826100,8.30,270.0,4.7")
    }

    /// Unknown speed, heading and accuracy: empty cells.
    func testMissingValuesAreEmpty() {
        let p = MobilePosition(mobileId: "id-1", timestamp: Date(timeIntervalSince1970: 0),
                               latitude: 49.4179, longitude: 2.8261, speed: nil, course: nil)
        XCTAssertEqual(CSVFormat.line(for: p),
                       "id-1,1970-01-01T00:00:00.000Z,49.417900,2.826100,,,")
    }
}
