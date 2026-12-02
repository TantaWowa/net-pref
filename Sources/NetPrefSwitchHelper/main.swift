import Foundation
import SystemConfiguration
import NetPrefCore

// launchd starts this executable as root on demand. No password is requested
// or received. A client can only nominate an Ethernet/Wi-Fi pair to swap.
final class Session: NSObject, SwitchProtocol {
    let uid: uid_t
    init(uid: uid_t) { self.uid = uid }

    func prefer(_ target: String, ethernet: String, wifi: String, location: String, order: [String],
                withReply reply: @escaping (String?, Bool) -> Void) {
        var consoleUID: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &consoleUID, nil) != nil, consoleUID == uid,
              let target = Link(rawValue: target) else {
            reply("The active Mac user must request the switch.", false)
            return
        }
        do {
            let pair = try NetworkServices.inventory().pair(wiredID: ethernet)
            guard pair.ethernet.id == ethernet, pair.wifi.id == wifi, pair.location == location,
                  pair.order == order else { throw NetworkError("Network services changed", retryable: true) }
            try PreferenceWriter().prefer(target, observed: pair)
            reply(nil, false)
        } catch {
            reply(error.localizedDescription, (error as? NetworkError)?.retryable ?? false)
        }
    }
}

final class Listener: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement(SwitchService.requirement(for: SwitchService.appID))
        connection.exportedInterface = NSXPCInterface(with: SwitchProtocol.self)
        connection.exportedObject = Session(uid: connection.effectiveUserIdentifier)
        connection.resume()
        return true
    }
}

guard geteuid() == 0 else { exit(EX_NOPERM) }
let delegate = Listener()
let listener = NSXPCListener(machServiceName: SwitchService.name)
listener.delegate = delegate
listener.resume()
dispatchMain()
