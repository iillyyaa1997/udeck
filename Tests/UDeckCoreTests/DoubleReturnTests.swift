import Foundation
import Testing
@testable import UDeckCore

@Suite struct DoubleReturnTests {
    let first = Date(timeIntervalSince1970: 1_000)

    @Test func theSecondReturnSoonAfterIsTwice() {
        #expect(DoubleReturn.isSecond(previous: first, now: first.addingTimeInterval(0.3), interval: 0.5))
        #expect(DoubleReturn.isSecond(previous: first, now: first.addingTimeInterval(0.5), interval: 0.5))
    }

    @Test func aLateReturnOrNoneBeforeIsAFirst() {
        #expect(!DoubleReturn.isSecond(previous: first, now: first.addingTimeInterval(0.51), interval: 0.5))
        #expect(!DoubleReturn.isSecond(previous: nil, now: first, interval: 0.5))
        // A clock set back is not a double.
        #expect(!DoubleReturn.isSecond(previous: first, now: first.addingTimeInterval(-0.1), interval: 0.5))
    }
}
