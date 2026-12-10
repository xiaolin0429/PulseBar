import XCTest
@testable import PulseBarCore

final class TrendSamplesTests: XCTestCase {
    func testMonotonicTimeMappingAcrossAllHistoryWindows() {
        let end = ContinuousClock().now
        let points = [
            HistoryPoint(sequence: 1, wallTime: Date(), monotonicTime: end.advanced(by: .seconds(-60)), value: 0.25),
            HistoryPoint(sequence: 2, wallTime: Date(), monotonicTime: end.advanced(by: .seconds(-30)), value: 0.50),
            HistoryPoint(sequence: 3, wallTime: Date(), monotonicTime: end, value: 0.75)
        ]

        let samples60 = TrendSamples.make(points, upperBound: 1.0, historyWindow: .seconds60, windowEnd: end)
        XCTAssertEqual(samples60.count, 3)
        XCTAssertEqual(samples60[0].x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(samples60[1].x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(samples60[2].x, 1.0, accuracy: 0.0001)
        XCTAssertEqual(samples60[0].y, 0.25, accuracy: 0.0001)
        XCTAssertEqual(samples60[1].y, 0.50, accuracy: 0.0001)
        XCTAssertEqual(samples60[2].y, 0.75, accuracy: 0.0001)

        let samples120 = TrendSamples.make(points, upperBound: 1.0, historyWindow: .seconds120, windowEnd: end)
        XCTAssertEqual(samples120[0].x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(samples120[1].x, 0.75, accuracy: 0.0001)
        XCTAssertEqual(samples120[2].x, 1.0, accuracy: 0.0001)

        let samples300 = TrendSamples.make(points, upperBound: 1.0, historyWindow: .seconds300, windowEnd: end)
        XCTAssertEqual(samples300[0].x, 0.8, accuracy: 0.0001)
        XCTAssertEqual(samples300[1].x, 0.9, accuracy: 0.0001)
        XCTAssertEqual(samples300[2].x, 1.0, accuracy: 0.0001)
    }

    func testClampsOutOfBoundsCoordinatesToZeroThroughOne() {
        let end = ContinuousClock().now
        let points = [
            HistoryPoint(sequence: 1, wallTime: Date(), monotonicTime: end.advanced(by: .seconds(-120)), value: -0.5),
            HistoryPoint(sequence: 2, wallTime: Date(), monotonicTime: end.advanced(by: .seconds(10)), value: 2.5)
        ]

        let samples = TrendSamples.make(points, upperBound: 1.0, historyWindow: .seconds60, windowEnd: end)
        XCTAssertEqual(samples, [TrendSample(x: 0.0, y: 0.0), TrendSample(x: 1.0, y: 1.0)])
    }

    func testSinglePointPlacesAtTrailingEdge() {
        let pointTime = ContinuousClock().now
        let point = HistoryPoint(sequence: 1, wallTime: Date(), monotonicTime: pointTime, value: 0.4)

        let samples = TrendSamples.make([point], upperBound: 1.0, historyWindow: .seconds60)
        XCTAssertEqual(samples.count, 1)
        XCTAssertEqual(samples[0].x, 1.0, accuracy: 0.0001)
        XCTAssertEqual(samples[0].y, 0.4, accuracy: 0.0001)
    }
}
