import AppKit
import NetPrefCore

if CommandLine.arguments.contains("--register-switching-helper") {
    let client = SwitchClient()
    do {
        try client.setUp(openSettings: false)
        print(client.service.status == .enabled ? "Switching helper enabled." :
            "Approval pending. Allow NetPref in System Settings → General → Login Items & Extensions.")
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
} else if CommandLine.arguments.contains("--check-switching-helper") {
    // Exercise the real XPC and permissions path without changing priority.
    do {
        let pair = try NetworkServices.inventory().pair(wiredID: UserDefaults.standard.string(forKey: "wiredID"))
        SwitchClient().prefer(pair.preferred, observed: pair) { error in
            if let error {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
            print("Approved helper can access this location. Service order preserved.")
            exit(0)
        }
        dispatchMain()
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
} else if CommandLine.arguments.contains("--check") {
    do {
        let pair = try NetworkServices.inventory().pair(wiredID: UserDefaults.standard.string(forKey: "wiredID"))
        let settings = loadSettings()
        print("Preferred service: " + pair.preferred.rawValue)
        print(String(format: "Minimum %.1f Mbps; %d bytes per download", settings.minimum, settings.bytes))
        for service in [pair.ethernet, pair.wifi] {
            print(service.name + " (" + service.device + "): " + sample(service, settings: settings).description)
        }
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
} else {
    let app = NSApplication.shared
    let controller = Controller()
    app.setActivationPolicy(.accessory)
    app.delegate = controller
    app.run()
}
