import XCTest
@testable import NetPrefCore

final class PolicyTests: XCTestCase {
    func testSlowdownAndRecovery() {
        var p = Policy()
        XCTAssertNil(p.update(preferred: .ethernet, ethernet: 4, wifi: 20, floor: 10, at: 0))
        XCTAssertEqual(p.update(preferred: .ethernet, ethernet: 5, wifi: 18, floor: 10, at: 12), .wifi)
        XCTAssertNil(p.update(preferred: .wifi, ethernet: 10, wifi: 45, floor: 10, at: 0))
        XCTAssertEqual(p.update(preferred: .wifi, ethernet: 12, wifi: 45, floor: 10, at: 12), .ethernet)
    }

    func testCandidateMeetingFloorWinsAfterConfirmationDelay() {
        var p = Policy()
        for t in [0.0, 2.0, 7.9] {
            XCTAssertNil(p.update(preferred: .ethernet, ethernet: 9, wifi: 10, floor: 10, at: t))
        }
        XCTAssertEqual(p.update(preferred: .ethernet, ethernet: 9, wifi: 10, floor: 10, at: 8), .wifi)
    }

    func testSpikeOrTwoPoorLinksDoNotCauseChurn() {
        var p = Policy()
        for (wired, wifi) in [(3.0, 20.0), (11, 24), (8, 9), (8, 9), (0, 0), (0, 0)] {
            XCTAssertNil(p.update(preferred: .ethernet, ethernet: wired, wifi: wifi, floor: 10, at: 0))
        }
        XCTAssertNil(p.pending)
    }

    func testSelectsMateriallyBetterPathEvenWhenBothAreBelowFloor() {
        for current in [Link.ethernet, .wifi] {
            let (e, w) = current == .ethernet ? (2.0, 4.0) : (4.0, 2.0)
            var p = Policy()
            XCTAssertNil(p.update(preferred: current, ethernet: e, wifi: w, floor: 10, at: 0))
            XCTAssertEqual(p.update(preferred: current, ethernet: e, wifi: w, floor: 10, at: 12),
                           current == .ethernet ? .wifi : .ethernet)
        }
    }

    func testFailedCandidateAndSkippedCheckCannotTriggerSwitch() {
        var p = Policy()
        XCTAssertNil(p.update(preferred: .ethernet, ethernet: 0, wifi: 5, floor: 10, at: 0))
        XCTAssertNil(p.update(preferred: .ethernet, ethernet: 0, wifi: nil, floor: 10, at: 0))
        XCTAssertNil(p.update(preferred: .ethernet, ethernet: 0, wifi: 5, floor: 10, at: 0))
        XCTAssertEqual(p.update(preferred: .ethernet, ethernet: 0, wifi: 5, floor: 10, at: 12), .wifi)
    }

    func testReorderingPreservesOtherSlotsAndIsReversible() throws {
        let original = ["vpn", "wired", "bridge", "wifi", "phone"]
        let wifi = try NetworkServices.reordered(original, ethernet: "wired", wifi: "wifi", prefer: .wifi)
        XCTAssertEqual(wifi, ["vpn", "wifi", "bridge", "wired", "phone"])
        XCTAssertEqual(try NetworkServices.reordered(wifi, ethernet: "wired", wifi: "wifi", prefer: .ethernet), original)
        XCTAssertThrowsError(try NetworkServices.reordered(wifi, ethernet: "missing", wifi: "wifi", prefer: .ethernet))
    }

    func testSettingsBoundSampleSizeAndRequireHTTPS() throws {
        XCTAssertNil(ProbeSettings(minimum: .infinity, template: ProbeSettings.defaultURL))
        XCTAssertNil(ProbeSettings(minimum: 10, template: "http://example.com/test"))
        let s = try XCTUnwrap(ProbeSettings(minimum: 10, template: ProbeSettings.defaultURL))
        XCTAssertEqual(s.bytes, 250_000)
        XCTAssertTrue(s.url.hasSuffix("bytes=250000"))
    }
}
