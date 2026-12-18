import Foundation

/// A precaution based only on macOS application metadata; this does not inspect
/// the game, its files, memory, network endpoints, or private player state.
public enum LeagueAppPresence {
    public static func matches(bundleID: String?, name: String?, executableName: String?) -> Bool {
        let bundle = (bundleID ?? "").lowercased()
        let title = (name ?? "").lowercased().replacingOccurrences(of: " ", with: "")
        let binary = (executableName ?? "").lowercased()
        return bundle.contains("riotgames.league") || title.contains("leagueoflegends") ||
            title.hasPrefix("leagueclient") || binary.hasPrefix("leagueclient") || binary == "leagueoflegends"
    }
}
