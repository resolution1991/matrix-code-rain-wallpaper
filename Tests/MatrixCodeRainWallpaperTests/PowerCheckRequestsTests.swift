import Foundation
import Testing
@testable import MatrixCodeRainWallpaper

@Suite("Power checks")
struct PowerCheckRequestsTests {
    private func startCheck(_ requests: inout PowerCheckRequests) throws -> UUID {
        let id = requests.begin()
        return try #require(id)
    }

    @Test func lateResultAfterWakeCannotOverwriteFreshResult() throws {
        var requests = PowerCheckRequests()
        let beforeSleep = try startCheck(&requests)
        requests.cancel()
        let afterWake = try startCheck(&requests)
        #expect(requests.finish(afterWake) == .apply)
        #expect(requests.finish(beforeSleep) == .discard)
    }

    @Test func lateResultCannotClearNewRequestOrItsPendingRefresh() throws {
        var requests = PowerCheckRequests()
        let old = try startCheck(&requests)
        requests.cancel()
        let current = try startCheck(&requests)
        #expect(requests.begin() == nil)
        #expect(requests.finish(old) == .discard)
        #expect(requests.finish(current) == .recheck)
        let refreshed = try startCheck(&requests)
        #expect(requests.finish(refreshed) == .apply)
    }

    @Test func repeatedNotificationsCoalesceIntoOneFreshRead() throws {
        var requests = PowerCheckRequests()
        let initial = try startCheck(&requests)
        #expect(requests.begin() == nil)
        #expect(requests.begin() == nil)
        #expect(requests.finish(initial) == .recheck)
        let latest = try startCheck(&requests)
        #expect(requests.finish(latest) == .apply)
    }
}
