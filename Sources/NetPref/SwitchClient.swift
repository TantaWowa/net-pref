import Foundation
import ServiceManagement
import Security
import NetPrefCore

final class SwitchClient {
    let service = SMAppService.daemon(plistName: SwitchService.name + ".plist")

    // Called only from the setup menu. Probe timers can never register a
    // daemon, launch Settings, or request interactive authorization.
    func setUp(openSettings: Bool = true) throws {
        var code: SecCode?
        var requirement: SecRequirement?
        let rule = SwitchService.requirement(for: SwitchService.appID) as CFString
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule, [], &requirement) == errSecSuccess, let requirement,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else {
            throw NetworkError("Install the signed NetPref release to set up automatic switching.")
        }
        if service.status != .enabled && service.status != .requiresApproval { try service.register() }
        if openSettings && service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func prefer(_ link: Link, observed pair: Pair, completion: @escaping (NetworkError?) -> Void) {
        guard service.status == .enabled else {
            completion(NetworkError("Approve the switching helper in the NetPref menu.", retryable: true))
            return
        }
        let connection = NSXPCConnection(machServiceName: SwitchService.name, options: .privileged)
        connection.setCodeSigningRequirement(SwitchService.requirement(for: SwitchService.name))
        connection.remoteObjectInterface = NSXPCInterface(with: SwitchProtocol.self)
        var finished = false
        func finish(_ error: NetworkError?) {
            DispatchQueue.main.async {
                guard !finished else { return }
                finished = true
                connection.invalidationHandler = nil
                connection.invalidate()
                completion(error)
            }
        }
        connection.invalidationHandler = { finish(NetworkError("Switching helper disconnected.", retryable: true)) }
        connection.resume()
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            finish(NetworkError(error.localizedDescription, retryable: true))
        } as? SwitchProtocol
        proxy?.prefer(link.rawValue, ethernet: pair.ethernet.id, wifi: pair.wifi.id,
                      location: pair.location, order: pair.order) { message, retryable in
            finish(message.map { NetworkError($0, retryable: retryable) })
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            finish(NetworkError("Switching helper timed out.", retryable: true))
        }
    }
}
