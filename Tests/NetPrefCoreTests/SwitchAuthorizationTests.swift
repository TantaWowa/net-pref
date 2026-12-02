import Security
import XCTest
@testable import NetPrefCore

final class SwitchAuthorizationTests: XCTestCase {
    func testOrdinaryProcessCannotAuthorizeOrWritePreferences() throws {
        if geteuid() == 0 { throw XCTSkip("Run as a regular user") }
        let ethernet = Service(id: "e", name: "Ethernet", device: "en0", kind: .ethernet, connected: true)
        let wifi = Service(id: "w", name: "Wi-Fi", device: "en1", kind: .wifi, connected: true)
        let pair = Pair(location: "test", order: ["e", "hidden", "w"], ethernet: ethernet, wifi: wifi, preferred: .ethernet)
        XCTAssertThrowsError(try PreferenceWriter().prefer(.wifi, observed: pair)) { error in
            XCTAssertEqual(error.localizedDescription, "Automatic switching needs the approved helper.")
        }
    }

    func testPeerRequirementsParseAndExcludeUnrelatedBinaries() throws {
        var tool: SecStaticCode?
        let url = URL(fileURLWithPath: "/usr/bin/true") as CFURL
        XCTAssertEqual(SecStaticCodeCreateWithPath(url, [], &tool), errSecSuccess)
        let code = try XCTUnwrap(tool)
        for id in [SwitchService.appID, SwitchService.name] {
            var requirement: SecRequirement?
            XCTAssertEqual(SecRequirementCreateWithString(SwitchService.requirement(for: id) as CFString,
                                                          [], &requirement), errSecSuccess)
            XCTAssertNotEqual(SecStaticCodeCheckValidity(code, [], try XCTUnwrap(requirement)), errSecSuccess)
        }
    }
}
