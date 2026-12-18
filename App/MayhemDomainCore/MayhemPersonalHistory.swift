import Foundation
import MayhemLiveCore

/// Anonymous results from saved Mayhem scoreboards. Nothing here is an
/// account key, a replay path, a match identifier or an inference input.
public struct MayhemPersonalHistory: Sendable, Equatable {
    public struct Game: Sendable, Equatable {
        public init(key: String, role: String, won: Bool, deaths: Int, seconds: Int) {
            self.key = key
            self.role = role
            self.won = won
            self.deaths = deaths
            self.seconds = seconds
        }

        public let key: String
        public let role: String
        public let won: Bool
        public let deaths: Int
        public let seconds: Int
        public var deathsPerTen: Double { Double(deaths) * 600 / Double(max(1, seconds)) }
    }

    public struct Signal: Sendable, Equatable {
        public let wins, games: Int
        public let posterior: Double
        public let points: Double
        public let watchDeaths: Bool
        public var record: String { "You \(wins)–\(games - wins)" }
        public var badge: String { record + (watchDeaths ? " · Watch deaths" : "") }
        public var detail: String {
            "\(record) in saved Mayhem games. Adjusted toward your other games with 16 games of prior weight. " +
                "At most ±0.25 draft points in close comparisons." +
                (watchDeaths ? " Your deaths per 10 min are high for this role. Wait for the second engage." : "")
        }
    }

    public internal(set) var games: [Game]

    public init(games: [Game] = []) { self.games = games }

    public func meanDeaths(won: Bool) -> Double? {
        let rows = games.filter { $0.won == won }
        return rows.isEmpty ? nil : rows.reduce(0.0) { $0 + $1.deathsPerTen } / Double(rows.count)
    }

    /// Compare wins and losses on the same champion. Within each champion,
    /// the variance of a difference of means scales with 1/wins + 1/losses
    /// under equal game variance. This also keeps one-sided records out.
    public struct DeathGap: Equatable {
        public let champions, games: Int
        public let lossMinusWin: Double
    }

    public var deathGap: DeathGap? {
        let groups = Dictionary(grouping: games.filter { $0.seconds >= 300 && !$0.key.isEmpty }, by: \.key)
        var n = 0, kits = 0, sum = 0.0, weights = 0.0
        for key in groups.keys.sorted() {
            guard let group = groups[key] else { continue }
            let wins = group.filter(\.won), losses = group.filter { !$0.won }
            guard !wins.isEmpty, !losses.isEmpty else { continue }
            let w = Double(wins.count), l = Double(losses.count)
            let weight = w * l / (w + l)
            let delta = losses.map(\.deathsPerTen).reduce(0, +) / l - wins.map(\.deathsPerTen).reduce(0, +) / w
            sum += weight * delta
            weights += weight
            kits += 1
            n += group.count
        }
        guard kits >= 3, n >= 10 else { return nil }
        return .init(champions: kits, games: n, lossMinusWin: sum / weights)
    }

    public static func role(_ champ: MayhemChampion?) -> String {
        let roles: Set<MechanicTag> = [.assassin, .fighter, .tank, .support, .mage, .marksman]
        return champ?.tags.first(where: roles.contains)?.rawValue.capitalized ?? ""
    }

    /// Center on this player's other champions. A 2-0 start with only
    /// a few replays should not outweigh a clear lobby or champion edge.
    public func signal(for key: String) -> Signal? {
        let here = games.filter { $0.key == key }
        let other = games.filter { $0.key != key }
        guard here.count >= 2, other.count >= 10 else { return nil }
        let wins = here.filter(\.won).count
        let baseline = Double(other.filter(\.won).count + 1) / Double(other.count + 2)
        let posterior = (Double(wins) + 16 * baseline) / Double(here.count + 16)
        let comparison = other.filter { $0.role == here.first?.role && !$0.role.isEmpty && $0.seconds >= 300 }
        let full = here.filter { $0.seconds >= 300 }
        let watch = full.count >= 3 && comparison.count >= 6 &&
            full.map(\.deathsPerTen).reduce(0, +) / Double(full.count) >=
                comparison.map(\.deathsPerTen).reduce(0, +) / Double(comparison.count) + 1.5
        return .init(wins: wins, games: here.count, posterior: posterior,
                     points: max(-0.25, min(0.25, 3 * (posterior - baseline))), watchDeaths: watch)
    }

    /// Point-biserial correlation. Constant outcomes or rates have no
    /// defined correlation. A small group on either side is too unstable.
    public static func correlation(_ pairs: [(rate: Double, won: Bool)]) -> Double? {
        let valid = pairs.filter { $0.rate.isFinite && $0.rate >= 0 }
        let n = Double(valid.count)
        let wins = Double(valid.filter(\.won).count)
        guard n >= 10, wins >= 3, n - wins >= 3 else { return nil }
        let mean = valid.map(\.rate).reduce(0, +) / n, p = wins / n
        let variance = valid.reduce(0.0) { $0 + pow($1.rate - mean, 2) }
        guard variance > 1e-12 else { return nil }
        let covariance = valid.reduce(0.0) { $0 + ($1.rate - mean) * (($1.won ? 1 : 0) - p) }
        return min(1, max(-1, covariance / sqrt(variance * n * p * (1 - p))))
    }
}
