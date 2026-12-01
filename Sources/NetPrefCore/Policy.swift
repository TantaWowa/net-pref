import Foundation

public enum Link: String, Equatable {
    case ethernet = "Ethernet"
    case wifi = "Wi-Fi"
}

public struct Policy {
    public static let confirmationDelay: TimeInterval = 8
    public private(set) var pending: Link?
    private var pendingSince: TimeInterval = 0
    public init() {}

    // A zero is a failed sample. Both links must be sampled before switching.
    public mutating func update(preferred: Link, ethernet: Double, wifi: Double?, floor: Double,
                                at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Link? {
        let target: Link?
        switch preferred {
        case .ethernet:
            if ethernet < floor, let wifi, wifi > 0, wifi >= floor || wifi >= ethernet * 1.25 {
                target = .wifi
            } else {
                target = nil
            }
        case .wifi:
            if let wifi, ethernet > 0, ethernet >= floor || ethernet >= wifi * 1.25 {
                target = .ethernet
            } else {
                target = nil
            }
        }
        if let target, pending == target {
            guard time - pendingSince >= Self.confirmationDelay else { return nil }
            pending = nil
            return target
        }
        pendingSince = time
        pending = target
        return nil
    }
}

public struct ProbeSettings {
    public static let defaultURL = "https://speed.cloudflare.com/__down?bytes={bytes}"
    public let minimum: Double
    public let template: String

    public init?(minimum: Double, template: String) {
        let candidate = template.replacingOccurrences(of: "{bytes}", with: "131072")
        guard (0.1...1000).contains(minimum), let url = URLComponents(string: candidate),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.fragment == nil else { return nil }
        self.minimum = minimum
        self.template = template
    }

    // Aim for 0.2 s of body transfer at the chosen floor.
    public var bytes: Int { min(4 * 1024 * 1024, max(32 * 1024, Int(minimum * 25_000))) }
    public var url: String { template.replacingOccurrences(of: "{bytes}", with: String(bytes)) }
}

public enum Sample {
    case measured(Double, String)
    case unavailable(String)

    public var rate: Double {
        if case let .measured(rate, _) = self { return rate }
        return 0
    }
    public var description: String {
        switch self {
        case let .measured(rate, source): return String(format: "%.1f Mbps", rate) + " via " + source
        case let .unavailable(reason): return reason
        }
    }
}
