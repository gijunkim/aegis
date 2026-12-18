import Foundation

/// Fixed network origins live in the signed resource bundle. Only stable,
/// provider-neutral identifiers belong in snapshots and review payloads.
public enum PublicOrigins {
    public static let reportID = "aggregate-v1"
    public static let builds = origin("builds")
    public static let augments = origin("augments")
    public static let report = origin("report")
    public static let pairings = origin("pairings")
    public static let pairingPage = origin("pairingPage")

    public static func acceptsReport(_ source: String) -> Bool {
        source == reportID || (source == report && report != unavailable)
    }

    private static let unavailable = "https://unavailable.invalid"
    private static let configuration: [String: String] = {
        let bundle: Bundle = Bundle.main.bundleURL.pathExtension == "app" ? .main : .module
        guard let url = bundle.url(forResource: "PublicOrigins", withExtension: "plist"),
              let data = try? Data(contentsOf: url), data.count < 4096,
              let entries = try? PropertyListDecoder().decode([String: String].self, from: data) else { return [:] }
        return entries
    }()

    private static func origin(_ key: String) -> String {
        guard let raw = configuration[key], let parsed = URLComponents(string: raw),
              let host = parsed.host, host.contains("."), raw == "https://" + host,
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 })
        else { return unavailable }
        return raw
    }
}
