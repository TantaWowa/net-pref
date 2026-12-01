import Foundation
import Security
import SystemConfiguration

public struct Service: Equatable {
    public let id: String
    public let name: String
    public let device: String
    public let kind: Link
    public let connected: Bool
}

public struct Pair: Equatable {
    public let location: String
    public let order: [String]
    public let ethernet: Service
    public let wifi: Service
    public let preferred: Link
}

public struct NetworkError: LocalizedError {
    public var errorDescription: String?
    public let retryable: Bool
    public init(_ message: String, retryable: Bool = false) {
        errorDescription = message
        self.retryable = retryable
    }
    static func system(_ action: String) -> Self {
        let code = SCError()
        return Self(action + ": " + String(cString: SCErrorString(code)),
                    retryable: code == kSCStatusPrefsBusy || code == kSCStatusStale)
    }
}

public struct Inventory {
    public let services: [Service]
    public let location: String
    public let order: [String]

    public func pair(wiredID: String?) throws -> Pair {
        let wired = services.filter { $0.kind == .ethernet }
        let ethernet = wiredID == nil ? (wired.first(where: \.connected) ?? wired.first) :
            wired.first { $0.id == wiredID }
        guard let ethernet else { throw NetworkError("Waiting for an Ethernet service") }
        let wireless = services.filter { $0.kind == .wifi }
        guard let wifi = wireless.first(where: \.connected) ?? wireless.first else {
            throw NetworkError("Waiting for a Wi-Fi service")
        }
        guard let e = order.firstIndex(of: ethernet.id), let w = order.firstIndex(of: wifi.id) else {
            throw NetworkError("Waiting for macOS to update service order")
        }
        return Pair(location: location, order: order, ethernet: ethernet, wifi: wifi,
                    preferred: e < w ? .ethernet : .wifi)
    }
}

public enum NetworkServices {
    public static func inventory() throws -> Inventory {
        guard let prefs = SCPreferencesCreate(nil, "NetPref" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(prefs),
              let id = SCNetworkSetGetSetID(set) as String?,
              let order = SCNetworkSetGetServiceOrder(set) as? [String],
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService],
              let store = SCDynamicStoreCreate(nil, "NetPref" as CFString, nil, nil)
        else { throw NetworkError.system("Read network services") }

        var byID: [String: Service] = [:]
        for service in services where SCNetworkServiceGetEnabled(service) {
            guard let interface = SCNetworkServiceGetInterface(service),
                  let type = SCNetworkInterfaceGetInterfaceType(interface) as String?,
                  let device = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let sid = SCNetworkServiceGetServiceID(service) as String? else { continue }
            let kind: Link
            if type == kSCNetworkInterfaceTypeEthernet as String {
                kind = .ethernet
            } else if type == kSCNetworkInterfaceTypeIEEE80211 as String {
                kind = .wifi
            } else { continue }
            let connected = ["IPv4", "IPv6"].contains { family in
                let key = "State:/Network/Service/" + sid + "/" + family
                let state = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any]
                let addresses = state?["Addresses"] as? [String] ?? []
                return addresses.contains { !$0.hasPrefix("169.254.") && !$0.lowercased().hasPrefix("fe80:") }
            }
            byID[sid] = Service(id: sid, name: SCNetworkServiceGetName(service) as String? ?? device,
                                device: device, kind: kind, connected: connected)
        }
        return Inventory(services: order.compactMap { byID[$0] }, location: id, order: order)
    }

    public static func reordered(_ current: [String], ethernet: String, wifi: String,
                                 prefer: Link) throws -> [String] {
        guard ethernet != wifi, let e = current.firstIndex(of: ethernet),
              let w = current.firstIndex(of: wifi) else { throw NetworkError("Network services changed") }
        var result = current
        if (e < w) != (prefer == .ethernet) { result.swapAt(e, w) }
        return result
    }
}

// The app keeps its authorization reference for the session. macOS owns any
// administrator prompt. Network preferences are locked only during a change.
public final class PreferenceWriter {
    private var authorization: AuthorizationRef?
    public init() {}
    deinit { if let authorization { AuthorizationFree(authorization, []) } }

    public func prefer(_ link: Link, observed pair: Pair) throws {
        if authorization == nil {
            guard AuthorizationCreate(nil, nil, [], &authorization) == errAuthorizationSuccess else {
                throw NetworkError("Could not request permission to change network settings")
            }
        }
        guard let prefs = SCPreferencesCreateWithAuthorization(nil, "NetPref" as CFString, nil, authorization)
        else { throw NetworkError.system("Open network settings") }
        guard SCPreferencesLock(prefs, false) else { throw NetworkError.system("Lock network settings") }
        defer { SCPreferencesUnlock(prefs) }
        guard let set = try Self.stage(link, observed: pair, in: prefs) else { return }
        guard SCPreferencesCommitChanges(prefs) else { throw NetworkError.system("Save service order") }
        guard SCPreferencesApplyChanges(prefs) else {
            let failure = NetworkError.system("Apply service order")
            if SCNetworkSetSetServiceOrder(set, pair.order as CFArray),
               SCPreferencesCommitChanges(prefs), SCPreferencesApplyChanges(prefs) { throw failure }
            throw NetworkError("macOS saved the service order but could not apply or restore it. Check Network settings.")
        }
    }

    static func stage(_ link: Link, observed pair: Pair, in prefs: SCPreferences) throws -> SCNetworkSet? {
        guard let set = SCNetworkSetCopyCurrent(prefs),
              SCNetworkSetGetSetID(set) as String? == pair.location,
              let current = SCNetworkSetGetServiceOrder(set) as? [String], current == pair.order
        else { throw NetworkError("Service order changed during the comparison", retryable: true) }
        let next = try NetworkServices.reordered(current, ethernet: pair.ethernet.id,
                                                 wifi: pair.wifi.id, prefer: link)
        guard next != current else { return nil }
        guard SCNetworkSetSetServiceOrder(set, next as CFArray) else {
            throw NetworkError.system("Update service order")
        }
        return set
    }
}
