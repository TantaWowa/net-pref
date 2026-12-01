import Foundation
import SystemConfiguration
import XCTest
@testable import NetPrefCore

final class NetworkPreferencesTests: XCTestCase {
    func testSwitchAndRestoreThroughSystemConfiguration() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("preferences.plist")
        let startingOrder = ["eth", "other", "wifi"]
        let fixture: [String: Any] = [
            "CurrentSet": "/Sets/test",
            "Sets": ["test": ["Network": ["Global": ["IPv4": ["ServiceOrder": startingOrder]]]]]
        ]
        try PropertyListSerialization.data(fromPropertyList: fixture, format: .xml, options: 0).write(to: file)
        func session() throws -> SCPreferences {
            try XCTUnwrap(SCPreferencesCreate(nil, "NetPrefTest" as CFString, file.path as CFString))
        }
        let prefs = try session()
        func stagedOrder() throws -> [String] {
            let set = try XCTUnwrap(SCNetworkSetCopyCurrent(prefs))
            return try XCTUnwrap(SCNetworkSetGetServiceOrder(set) as? [String])
        }
        let ethernet = Service(id: "eth", name: "Wired", device: "en0", kind: .ethernet, connected: true)
        let wifi = Service(id: "wifi", name: "Wireless", device: "en1", kind: .wifi, connected: true)
        func observed(_ preferred: Link) throws -> Pair {
            Pair(location: "test", order: try stagedOrder(), ethernet: ethernet, wifi: wifi, preferred: preferred)
        }
        let initial = try observed(.ethernet)
        _ = try PreferenceWriter.stage(.wifi, observed: initial, in: prefs)
        XCTAssertEqual(try stagedOrder(), ["wifi", "other", "eth"])
        XCTAssertThrowsError(try PreferenceWriter.stage(.ethernet, observed: initial, in: prefs))
        _ = try PreferenceWriter.stage(.ethernet, observed: observed(.wifi), in: prefs)
        XCTAssertEqual(try stagedOrder(), startingOrder)
    }
}
