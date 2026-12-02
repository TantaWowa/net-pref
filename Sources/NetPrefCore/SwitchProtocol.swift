import Foundation

public enum SwitchService {
    public static let name = "org.netpref.NetPref.SwitchHelper"
    public static let appID = "org.netpref.NetPref"
    public static func requirement(for identifier: String) -> String {
        "anchor apple generic and certificate leaf[subject.OU] = \"3638PPS227\" and identifier \"\(identifier)\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and !(entitlement[\"com.apple.security.get-task-allow\"] exists)"
    }
}

@objc public protocol SwitchProtocol {
    func prefer(_ target: String, ethernet: String, wifi: String, location: String, order: [String],
                withReply reply: @escaping (String?, Bool) -> Void)
}
