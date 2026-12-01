import AppKit
import NetPrefCore

final class MenuSummary: NSView {
    init(message: String, pair: Pair?, wired: Sample?, wifi: Sample?, checked: Date?) {
        let width = 284.0
        let hasRows = pair != nil
        let status = NSTextField(wrappingLabelWithString: message)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        let maxWidth = width - 36
        let statusHeight = ceil(status.attributedStringValue.boundingRect(
            with: NSSize(width: maxWidth, height: 200), options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height) + 3
        let height = (hasRows ? 107.0 : 44.0) + statusHeight
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let name = NSTextField(labelWithString: "NetPref")
        name.font = .systemFont(ofSize: 17, weight: .semibold)
        name.frame = NSRect(x: 17, y: height - 30, width: 105, height: 23)
        addSubview(name)
        if let checked {
            let time = NSTextField(labelWithString: checked.formatted(date: .omitted, time: .shortened))
            time.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            time.textColor = .secondaryLabelColor
            time.alignment = .right
            time.toolTip = "Time of last check"
            time.frame = NSRect(x: 150, y: height - 26, width: width - 169, height: 15)
            addSubview(time)
        }
        status.frame = NSRect(x: 17, y: height - 33 - statusHeight, width: maxWidth, height: statusHeight)
        addSubview(status)
        if let pair {
            addRow(name: pair.ethernet.name, symbol: "cable.connector", sample: wired, y: 39)
            addRow(name: pair.wifi.name, symbol: "wifi", sample: wifi, y: 11)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func addRow(name: String, symbol: String, sample: Sample?, y: CGFloat) {
        let icon = NSImageView(frame: NSRect(x: 18, y: y + 1, width: 17, height: 17))
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        addSubview(icon)
        let label = NSTextField(labelWithString: name)
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.frame = NSRect(x: 42, y: y, width: 117, height: 19)
        addSubview(label)
        let text: String
        switch sample {
        case let .measured(rate, _): text = String(format: "%.1f Mbps", rate)
        case .unavailable: text = "Unavailable"
        case nil: text = "Standby"
        }
        let value = NSTextField(labelWithString: text)
        value.alignment = .right
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        value.textColor = sample?.rate ?? 0 > 0 ? .labelColor : .secondaryLabelColor
        value.frame = NSRect(x: 160, y: y, width: bounds.width - 179, height: 19)
        value.toolTip = sample?.description ?? "Ethernet meets the minimum. Use Check Both Now to test Wi-Fi."
        addSubview(value)
    }
}
