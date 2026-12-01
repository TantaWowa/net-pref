import AppKit
import NetPrefCore

if CommandLine.arguments.contains("--check") {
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
