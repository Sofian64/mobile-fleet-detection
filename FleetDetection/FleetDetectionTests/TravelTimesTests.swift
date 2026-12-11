import XCTest
@testable import FleetDetection

/// Learned travel times between stops (EXG-F-22).
final class TravelTimesTests: XCTestCase {

    private func passage(_ index: Int, _ t: Double) -> StopPassage {
        StopPassage(stopIndex: index, stopId: "S\(index)", time: Date(timeIntervalSince1970: t), halted: false)
    }

    /// Never observed: distance at the default speed (500 m at 5 m/s = 100 s).
    func testDefaultEstimate() {
        XCTAssertEqual(TravelTimes().estimate(lineId: "1", from: "S0", to: "S1", distance: 500, defaultSpeed: 5), 100)
    }

    /// The estimate is the median: one very slow trip (traffic jam) does not change it much.
    func testEstimateIsTheMedian() {
        var times = TravelTimes()
        for seconds in [60.0, 70, 65, 400] {
            times.record(lineId: "1", from: "S0", to: "S1", seconds: seconds)
        }
        XCTAssertEqual(times.estimate(lineId: "1", from: "S0", to: "S1", distance: 500, defaultSpeed: 5), 67.5)
    }

    /// Implausible durations are ignored, and only the last 20 observations are kept.
    func testImplausibleAndOldObservations() {
        var times = TravelTimes()
        times.record(lineId: "1", from: "S0", to: "S1", seconds: -5)
        times.record(lineId: "1", from: "S0", to: "S1", seconds: 4000)
        XCTAssertEqual(times.count(lineId: "1", from: "S0", to: "S1"), 0)
        for i in 1...25 { times.record(lineId: "1", from: "S0", to: "S1", seconds: Double(i)) }
        XCTAssertEqual(times.count(lineId: "1", from: "S0", to: "S1"), 20)
    }

    /// From a trip: only consecutive stops are recorded, and never twice.
    func testRecordFromTripProgress() {
        var times = TravelTimes()
        // Stop 2 was not seen: segments 0→1 and 3→4 only.
        let progress = TripProgress(passages: [passage(0, 0), passage(1, 50), passage(3, 200), passage(4, 260)],
                                    along: 0, time: Date(timeIntervalSince1970: 260))
        let last = times.record(progress, lineId: "1", after: nil)
        XCTAssertEqual(times.estimate(lineId: "1", from: "S0", to: "S1", distance: 0, defaultSpeed: 5), 50)
        XCTAssertEqual(times.estimate(lineId: "1", from: "S3", to: "S4", distance: 0, defaultSpeed: 5), 60)
        XCTAssertEqual(times.count(lineId: "1", from: "S1", to: "S3"), 0)

        // Same trip analysed again: nothing new is recorded.
        times.record(progress, lineId: "1", after: last)
        XCTAssertEqual(times.count(lineId: "1", from: "S0", to: "S1"), 1)
    }

    /// Saved times are read back identically.
    func testSaveAndLoad() throws {
        var times = TravelTimes()
        times.record(lineId: "2", from: "A", to: "B", seconds: 42)
        let url = FileManager.default.temporaryDirectory.appending(path: "travel_times_test.json")
        try times.save(to: url)
        XCTAssertEqual(TravelTimes.load(from: url), times)
        try? FileManager.default.removeItem(at: url)
    }
}
