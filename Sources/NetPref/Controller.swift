import AppKit
import Sparkle
import NetPrefCore

private let defaults = UserDefaults.standard
private let baseline = ProbeSettings(minimum: 10, template: ProbeSettings.defaultURL)!

func loadSettings() -> ProbeSettings {
    let minimum = (defaults.object(forKey: "minimum") as? Double) ?? baseline.minimum
    return ProbeSettings(minimum: minimum, template: defaults.string(forKey: "probeURL") ?? baseline.template) ?? baseline
}

private struct Comparison {
    let pair: Pair
    let wired: Sample
    let wireless: Sample?
}

final class Controller: NSObject, NSApplicationDelegate, SPUStandardUserDriverDelegate {
    private var item: NSStatusItem!
    private let worker = DispatchQueue(label: "NetPref.downloads", qos: .utility)
    private let writer = SwitchClient()
    private var updater: SPUStandardUpdaterController!
    private var offeredVersion: String?
    private var automatic = defaults.object(forKey: "automatic") as? Bool ?? true
    private var timer: Timer?
    private var busy = false
    private var generation = 0
    private var queuedCheck = false
    private var policy = Policy()
    private var lastPair: Pair?
    private var result: Comparison?
    private var timestamp: Date?
    private var message = "Checking network services…"
    private var wiredID: String? { defaults.string(forKey: "wiredID") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NetPrefMark.menuImage
        item.button?.setAccessibilityLabel("NetPref")
        item.button?.imagePosition = .imageOnly
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
            name: NSWorkspace.didWakeNotification, object: nil)
        if automatic { check(both: true) }
        else { message = "Automatic switching is paused"; rebuildMenu() }
    }

    @objc private func woke() {
        reset()
        if automatic { check(both: true) } else { rebuildMenu() }
    }

    private func reset() {
        generation += 1
        timer?.invalidate()
        queuedCheck = false
        policy = Policy()
        lastPair = nil
        result = nil
        timestamp = nil
    }

    private func schedule(after seconds: TimeInterval) {
        timer?.invalidate()
        guard automatic else { return }
        let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.check(both: false) }
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func check(both: Bool) {
        timer?.invalidate()
        if busy { queuedCheck = true; return }
        busy = true
        let version = generation, settings = loadSettings(), selected = wiredID
        rebuildMenu()
        worker.async {
            let outcome = Result { () -> Comparison in
                let pair = try NetworkServices.inventory().pair(wiredID: selected)
                let wired = sample(pair.ethernet, settings: settings)
                let needWifi = both || pair.preferred == .wifi || wired.rate < settings.minimum
                let wireless = needWifi ? sample(pair.wifi, settings: settings) : nil
                return Comparison(pair: pair, wired: wired, wireless: wireless)
            }
            DispatchQueue.main.async {
                self.busy = false
                if version == self.generation { self.finish(outcome, settings: settings) }
                if self.queuedCheck {
                    self.queuedCheck = false
                    self.check(both: true)
                } else {
                    self.rebuildMenu()
                }
            }
        }
    }

    private func finish(_ outcome: Result<Comparison, Error>, settings: ProbeSettings) {
        do {
            let current = try outcome.get()
            guard try NetworkServices.inventory().pair(wiredID: wiredID) == current.pair else {
                policy = Policy()
                result = nil
                message = "Network changed during the test"
                schedule(after: 2)
                return
            }
            if lastPair != current.pair { policy = Policy() }
            lastPair = current.pair
            result = current
            timestamp = Date()
            message = current.pair.preferred.rawValue + " preferred"
            guard automatic else { return }
            guard writer.service.status == .enabled else {
                message = "Set up the switching helper to enable automatic switching."
                policy = Policy()
                schedule(after: 120)
                return
            }
            let decision = policy.update(preferred: current.pair.preferred, ethernet: current.wired.rate,
                                         wifi: current.wireless?.rate, floor: settings.minimum)
            if let decision {
                busy = true
                let version = generation
                writer.prefer(decision, observed: current.pair) { error in
                    self.busy = false
                    if version == self.generation {
                        self.message = error?.localizedDescription ?? ("Switched preference to " + decision.rawValue)
                        self.schedule(after: error?.retryable == true ? 15 : 120)
                    }
                    if self.queuedCheck {
                        self.queuedCheck = false
                        self.check(both: true)
                    } else {
                        self.rebuildMenu()
                    }
                }
                return
            } else if let pending = policy.pending {
                message = "Confirming " + pending.rawValue + " in 8 seconds"
            } else if current.wired.rate == 0 && current.wireless?.rate == 0 {
                message = "Neither path passed the download test"
            }
            schedule(after: policy.pending == nil ? 120 : Policy.confirmationDelay)
        } catch {
            policy = Policy()
            result = nil
            message = error.localizedDescription
            schedule(after: 15)
        }
    }

    private func row(_ menu: NSMenu, _ title: String, _ action: Selector? = nil) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = action != nil
        return item
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let header = NSMenuItem()
        header.view = MenuSummary(message: message, pair: result?.pair, wired: result?.wired,
                                  wifi: result?.wireless, checked: timestamp)
        menu.addItem(header)
        menu.addItem(.separator())
        if writer.service.status != .enabled {
            let action = writer.service.status == .requiresApproval ? "Approve Switching Helper…" : "Set Up Switching Helper…"
            _ = row(menu, action, #selector(setupHelper))
        }
        row(menu, "Automatic Switching", #selector(toggle)).state = automatic ? (writer.service.status == .enabled ? .on : .mixed) : .off
        let check = row(menu, busy ? "Testing connections…" : "Check Both Now", #selector(manualCheck))
        check.isEnabled = !busy
        let minimum = loadSettings().minimum.formatted(.number.precision(.fractionLength(0...2)))
        _ = row(menu, "Minimum Speed: " + minimum + " Mbps…", #selector(settings))
        let adapters = NSMenu()
        adapters.autoenablesItems = false
        row(adapters, "Automatic", #selector(chooseEthernet(_:))).state = wiredID == nil ? .on : .off
        if let inventory = try? NetworkServices.inventory() {
            for s in inventory.services where s.kind == .ethernet {
                let choice = row(adapters, s.name + " (" + s.device + ")", #selector(chooseEthernet(_:)))
                choice.representedObject = s.id
                choice.state = wiredID == s.id ? .on : .off
            }
        }
        let picker = row(menu, "Ethernet Adapter")
        picker.isEnabled = true
        picker.submenu = adapters
        menu.addItem(.separator())
        let updateTitle = offeredVersion.map { "Update to " + $0 + "…" } ?? "Check for Updates…"
        _ = row(menu, updateTitle, #selector(checkUpdates(_:)))
        row(menu, "Automatically Check for Updates", #selector(toggleUpdates)).state =
            updater.updater.automaticallyChecksForUpdates ? .on : .off
        _ = row(menu, "Quit NetPref", #selector(quitApp))
        item.menu = menu
        item.button?.toolTip = message
    }

    @objc private func setupHelper() {
        do {
            try writer.setUp()
            message = writer.service.status == .enabled ? "Switching helper ready" : "Allow NetPref in Login Items & Extensions."
            reset()
            check(both: true)
        } catch {
            message = error.localizedDescription
            rebuildMenu()
        }
    }

    @objc private func manualCheck() { check(both: true) }

    @objc private func toggle() {
        automatic.toggle()
        defaults.set(automatic, forKey: "automatic")
        reset()
        if automatic { message = "Checking network services…"; check(both: true) }
        else { message = "Automatic switching is paused"; rebuildMenu() }
    }

    @objc private func chooseEthernet(_ sender: NSMenuItem) {
        defaults.set(sender.representedObject as? String, forKey: "wiredID")
        reset()
        check(both: true)
    }

    @objc private func settings() {
        let current = loadSettings()
        let alert = NSAlert()
        alert.icon = NSApp.applicationIconImage
        alert.messageText = "Connection settings"
        alert.informativeText = "When Ethernet falls below the minimum, NetPref compares Wi-Fi before switching."
        let speed = NSTextField(string: String(current.minimum))
        let endpoint = NSTextField(string: current.template)
        let stack = NSStackView(views: [NSTextField(labelWithString: "Minimum download speed (Mbps)"), speed,
                                       NSTextField(labelWithString: "HTTPS download test URL"), endpoint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: 108)
        for field in [speed, endpoint] { field.widthAnchor.constraint(equalToConstant: 360).isActive = true }
        alert.accessoryView = stack
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = speed
        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            let input = speed.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let number = Double(input) ?? (try? Double(input, format: .number, lenient: false))
            guard let number, let updated = ProbeSettings(minimum: number, template: endpoint.stringValue) else {
                alert.informativeText = "Enter 0.1 to 1,000 Mbps and an HTTPS URL without credentials or a fragment."
                continue
            }
            defaults.set(updated.minimum, forKey: "minimum")
            defaults.set(updated.template, forKey: "probeURL")
            reset()
            check(both: true)
            break
        }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        offeredVersion = update.displayVersionString
        item.button?.imagePosition = .imageLeading
        item.button?.title = "↑"
        rebuildMenu()
    }

    func standardUserDriverWillFinishUpdateSession() {
        offeredVersion = nil
        item.button?.title = ""
        item.button?.imagePosition = .imageOnly
        rebuildMenu()
    }

    @objc private func checkUpdates(_ sender: Any?) { updater.checkForUpdates(sender) }
    @objc private func toggleUpdates() {
        updater.updater.automaticallyChecksForUpdates.toggle()
        rebuildMenu()
    }

    @objc private func quitApp() { NSApp.terminate(nil) }
}
