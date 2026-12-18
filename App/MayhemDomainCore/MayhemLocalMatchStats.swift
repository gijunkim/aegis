import RiftCore
import Foundation
import MayhemLiveCore

/// Observations in the locally imported Korean match report. Percentages are on a 0–100 scale.
public struct MayhemLocalMatchEvidence: Codable, Equatable, Hashable, Sendable {
    public struct ChampionAugment: Codable, Equatable, Hashable, Sendable {
        public let augmentID: Int
        public let name: String
        public let games: Int
        public let winRatePercent: Double
        public let pickRatePercent: Double
    }
    public struct Pair: Codable, Equatable, Hashable, Sendable {
        public let augmentID: Int
        public let partnerID: Int
        public let games: Int
        public let winRatePercent: Double
    }
    public struct Item: Codable, Equatable, Hashable, Sendable {
        public enum Selection: String, Codable, Sendable { case owned, proposedRoute, frequentlyObservedEligible }
        public let augmentID: Int
        public let itemID: Int
        public let itemName: String
        public let selection: Selection
        public let games: Int
        public let winRatePercent: Double
        public let pickRatePercent: Double
    }
    public let source: String
    public let window: String
    public let catalogPatch: String
    public let startDay: String
    public let endDay: String
    public let championKey: String
    public let championAugments: [ChampionAugment]
    public internal(set) var augmentPairs: [Pair]
    public internal(set) var augmentItems: [Item]

    /// Drop lower-priority evidence without admitting any data that wasn't observed.
    public mutating func omitItems(_ selection: Item.Selection) {
        augmentItems.removeAll { $0.selection == selection }
    }

    public mutating func omitPairs() { augmentPairs.removeAll() }
}

public struct MayhemLocalMatchStats: Sendable {
    public static var installedDirectory: URL {
        AegisLocalConfig.current.matchStatsDirectory
    }

    private struct Identity: Decodable, Sendable {
        let gameID: Int
        let name: String
    }
    private struct Manifest: Decodable, Sendable {
        let source: String
        let queueID: Int
        let catalogPatch: String
        let window: String
        let startDay: String
        let endDay: String
        let augmentMap: [String: Identity]
    }
    private struct Rates: Decodable, Sendable {
        let games: Int
        let winRate: Double
        let pickRate: Double
        let baseGames: Int?

        var valid: Bool { games > 0 && (0...100).contains(winRate) && (0...100).contains(pickRate) }
    }
    private struct ChampionTotals: Decodable, Sendable {
        let games: Int
        let wins: Int

        var valid: Bool { games > 0 && wins >= 0 && wins <= games }
        var winRate: Double { Double(wins) * 100.0 / Double(games) }
    }
    public struct HeldSynergyMatch: Equatable, Sendable {
        init(partnerID: Int, partnerName: String, games: Int, winRate: Double?,
                    shrunkLift: Double, scoreDelta: Int, isAntiSynergy: Bool) {
            self.partnerID = partnerID
            self.partnerName = partnerName
            self.games = games
            self.winRate = winRate
            self.shrunkLift = shrunkLift
            self.scoreDelta = scoreDelta
            self.isAntiSynergy = isAntiSynergy
        }

        public let partnerID: Int
        public let partnerName: String
        public let games: Int
        public let winRate: Double?
        public let shrunkLift: Double
        public let scoreDelta: Int
        public let isAntiSynergy: Bool
    }

    private let manifest: Manifest
    private let sourceIDByGameID: [Int: String]
    private let byChampion: [String: [String: Rates]]
    private let championTotals: [String: ChampionTotals]
    private let augmentBaseWR: [String: Double]
    private let byItem: [String: [String: Rates]]
    private let pairs: [String: Rates]

    /// Load off the main actor. The installer establishes single-patch date coverage before writing the manifest.
    public static func load(from directory: URL) throws -> Self {
        guard directory.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let snapshotURL = directory.resolvingSymlinksInPath()
        func read<T: Decodable>(_ file: String, _ type: T.Type, maxBytes: Int) throws -> T {
            let fileURL = snapshotURL.appendingPathComponent(file)
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize, (1...maxBytes).contains(size) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: maxBytes + 1), data.count == size else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return try JSONDecoder().decode(type, from: data)
        }
        let manifest = try read("manifest.json", Manifest.self, maxBytes: 256_000)
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        day.timeZone = TimeZone(secondsFromGMT: 0)
        guard PublicOrigins.acceptsReport(manifest.source), manifest.queueID == 2400,
              manifest.window == "recent7", patchFamily(manifest.catalogPatch) == manifest.catalogPatch,
              let start = day.date(from: manifest.startDay), day.string(from: start) == manifest.startDay,
              let end = day.date(from: manifest.endDay), day.string(from: end) == manifest.endDay,
              end.timeIntervalSince(start) == 6 * 86_400, !manifest.augmentMap.isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var sourceIDs: [Int: String] = [:]
        for (id, identity) in manifest.augmentMap {
            guard let numericID = Int(id), numericID > 0, String(numericID) == id, identity.gameID > 0,
                  !identity.name.isEmpty, identity.name.utf8.count <= 240,
                  sourceIDs.updateValue(id, forKey: identity.gameID) == nil else { throw CocoaError(.fileReadCorruptFile) }
        }
        let champ = try read("champion_augment_recent7.json", [String: [String: Rates]].self, maxBytes: 12_000_000)
        var canonical: [String: [String: Rates]] = [:]
        for (key, observations) in champ {
            let normalized = MayhemCatalogDecoder.normalizeChampionKey(key)
            guard !normalized.isEmpty, canonical.updateValue(observations, forKey: normalized) == nil else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        var canonicalTotals: [String: ChampionTotals] = [:]
        if let rawTotals = try? read("champions_recent7.json", [String: ChampionTotals].self, maxBytes: 512_000) {
            for (key, row) in rawTotals where row.valid {
                let normalized = MayhemCatalogDecoder.normalizeChampionKey(key)
                if !normalized.isEmpty { canonicalTotals[normalized] = row }
            }
        }
        var augAgg: [String: (games: Int, weightedWR: Double)] = [:]
        for table in canonical.values {
            for (siteID, row) in table where row.valid {
                let prev = augAgg[siteID] ?? (0, 0.0)
                augAgg[siteID] = (prev.games + row.games, prev.weightedWR + row.winRate * Double(row.games))
            }
        }
        var baseWR: [String: Double] = [:]
        for (siteID, agg) in augAgg where agg.games >= 50 {
            baseWR[siteID] = agg.weightedWR / Double(agg.games)
        }
        return Self(manifest: manifest, sourceIDByGameID: sourceIDs, byChampion: canonical,
            championTotals: canonicalTotals, augmentBaseWR: baseWR,
            byItem: try read("augment_item_recent7.json", [String: [String: Rates]].self, maxBytes: 12_000_000),
            pairs: try read("augment_pairs_recent7.json", [String: Rates].self, maxBytes: 8_000_000))
    }

    public func matches(patch: String?) -> Bool { Self.patchFamily(patch) == manifest.catalogPatch }

    private static func patchFamily(_ patch: String?) -> String? {
        guard let patch, patch.range(of: #"^[0-9]{1,3}\.[0-9]{1,3}(?:\.[0-9]{1,3})?$"#, options: .regularExpression) != nil else { return nil }
        return patch.split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// Callers supply eligible equipment and their local or guide route separately. Source IDs for augment data are
    /// distinct from the KIWI in-game IDs. Item observations require the exact shop ID, including variants.
    public func evidence(for context: MayhemContext, catalog: MayhemCatalog, candidateItemIDs: [Int],
                  proposedItemIDs: [Int] = []) -> MayhemLocalMatchEvidence? {
        guard matches(patch: catalog.patch),
              context.patch == nil || Self.patchFamily(context.patch) == manifest.catalogPatch else { return nil }
        let champion = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        guard catalog.champions[champion] != nil else { return nil }
        let offered = Set(context.offeredAugmentIDs.prefix(4))
        let held = context.heldSelectionConfirmed ? Set(context.heldAugmentIDs.prefix(5)) : []
        let selected = offered.union(held).sorted().compactMap { id -> (game: Int, site: String, name: String)? in
            guard let site = sourceIDByGameID[id], let card = catalog.augments[id],
                  card.id == id, manifest.augmentMap[site]?.name == card.name else { return nil }
            return (id, site, card.name)
        }
        guard !selected.isEmpty else { return nil }

        var cards: [MayhemLocalMatchEvidence.ChampionAugment] = []
        var pairRows: [MayhemLocalMatchEvidence.Pair] = []
        var items: [MayhemLocalMatchEvidence.Item] = []
        let owned = Set(context.ownedItemIDs.prefix(20))
        let eligible = Set(candidateItemIDs)
        for card in selected {
            if let row = byChampion[champion]?[card.site], row.valid {
                cards.append(.init(augmentID: card.game, name: card.name, games: row.games,
                                   winRatePercent: row.winRate, pickRatePercent: row.pickRate))
            }
            for partner in selected where held.contains(partner.game) && partner.game != card.game {
                // Never pair alternatives from one offer. Emit a confirmed held pair once.
                if held.contains(card.game) && card.game > partner.game { continue }
                let direct = pairs["\(card.site)|\(partner.site)"], reverse = pairs["\(partner.site)|\(card.site)"]
                guard (direct == nil) != (reverse == nil), let row = direct ?? reverse, row.valid else { continue }
                pairRows.append(.init(augmentID: card.game, partnerID: partner.game, games: row.games, winRatePercent: row.winRate))
            }
            guard let observed = byItem[card.site] else { continue }
            var used = Set<Int>()
            func add(_ ids: [Int], selection: MayhemLocalMatchEvidence.Item.Selection, limit: Int) {
                var added = 0
                for id in ids where !used.contains(id) {
                    guard let item = catalog.items[id], item.id == id, let row = observed[String(id)], row.valid else { continue }
                    used.insert(id)
                    items.append(.init(augmentID: card.game, itemID: id, itemName: item.name, selection: selection,
                                       games: row.games, winRatePercent: row.winRate, pickRatePercent: row.pickRate))
                    added += 1
                    if added == limit { break }
                }
            }
            add(owned.sorted(), selection: .owned, limit: 6)
            add(Array(proposedItemIDs.prefix(6)).filter(eligible.contains), selection: .proposedRoute, limit: 2)
            let frequent = observed.compactMap { key, row -> (id: Int, games: Int)? in
                guard let id = Int(key), !used.contains(id), eligible.contains(id), row.valid else { return nil }
                return (id, row.games)
            }.sorted { $0.games == $1.games ? $0.id < $1.id : $0.games > $1.games }
            add(frequent.map(\.id), selection: .frequentlyObservedEligible, limit: 2)
        }
        guard !cards.isEmpty || !pairRows.isEmpty || !items.isEmpty else { return nil }
        return .init(source: PublicOrigins.reportID, window: manifest.window, catalogPatch: manifest.catalogPatch,
                     startDay: manifest.startDay, endDay: manifest.endDay, championKey: champion,
                     championAugments: cards, augmentPairs: pairRows, augmentItems: items)
    }

    private func verifiedSiteID(for augmentID: Int, catalog: MayhemCatalog) -> String? {
        guard matches(patch: catalog.patch),
              let site = sourceIDByGameID[augmentID],
              let card = catalog.augments[augmentID],
              card.id == augmentID,
              manifest.augmentMap[site]?.name == card.name else { return nil }
        return site
    }

    /// Champion-specific observed match stats for a single augment on the active patch.
    public func championAugmentRating(for augmentID: Int, championKey: String,
                               catalog: MayhemCatalog) -> (games: Int, winRate: Double, pickRate: Double)? {
        guard let site = verifiedSiteID(for: augmentID, catalog: catalog) else { return nil }
        let champion = MayhemCatalogDecoder.normalizeChampionKey(championKey)
        guard let row = byChampion[champion]?[site], row.valid else { return nil }
        return (row.games, row.winRate, row.pickRate)
    }

    public func championBaselineWinRate(for championKey: String) -> Double? {
        // Only valid match totals are retained at load time.
        championTotals[MayhemCatalogDecoder.normalizeChampionKey(championKey)]?.winRate
    }

    /// Champion-specific letter grade (OP/S/A/B/C/D) and calibrated Bayesian delta against
    /// that champion's true match-level win rate (from `champions_recent7.json` when available,
    /// falling back to appearance-weighted mean when only augment rows are present).
    public func championAugmentGrade(for augmentID: Int, championKey: String, catalog: MayhemCatalog,
                              minimumGames: Int = 40) -> MayhemMetaPriors.ChampionEstimate? {
        guard let site = verifiedSiteID(for: augmentID, catalog: catalog) else { return nil }
        let champion = MayhemCatalogDecoder.normalizeChampionKey(championKey)
        guard let table = byChampion[champion], let row = table[site], row.valid, row.games >= minimumGames else {
            return nil
        }
        let baseline: Double
        if let winRate = championBaselineWinRate(for: champion) {
            baseline = winRate
        } else {
            var totalGames = 0
            var weightedSum = 0.0
            for candidate in table.values where candidate.valid && candidate.games >= minimumGames {
                totalGames += candidate.games
                weightedSum += candidate.winRate * Double(candidate.games)
            }
            baseline = totalGames > 0 ? weightedSum / Double(totalGames) : 50.0
        }
        let shrunk = (row.winRate * Double(row.games) + baseline * 100.0) / Double(row.games + 100)
        let delta = shrunk - baseline
        let grade = MayhemMetaPriors.grade(forDelta: delta)
        let champName = catalog.champions[champion]?.name ?? championKey
        let detail = "ARAM Mayhem champion tier \(grade) on \(champName) (\(row.games.formatted()) games · \(manifest.startDay) to \(manifest.endDay) · patch \(manifest.catalogPatch))."
        return (grade, row.games, row.winRate, delta, detail)
    }

    /// True champion-level ARAM Mayhem unique wins/games and calibrated tier (OP/S/A/B/C/D)
    /// from `champions_recent7.json`. Returns `nil` when unique match totals are unavailable
    /// (never averages multi-augment appearances as champion win rate).
    func championOverview(for championKey: String, catalogPatch: String? = nil) -> (games: Int, wins: Int, winRate: Double, tier: String)? {
        if let catalogPatch, let family = Self.patchFamily(catalogPatch), family != manifest.catalogPatch {
            return nil
        }
        let champion = MayhemCatalogDecoder.normalizeChampionKey(championKey)
        guard let totals = championTotals[champion], totals.valid, totals.games >= 40 else { return nil }
        let shrunkWR = (totals.winRate * Double(totals.games) + 50.0 * 100.0) / Double(totals.games + 100)
        return (totals.games, totals.wins, shrunkWR, Self.championTier(for: shrunkWR))
    }

    static func championTier(for winRate: Double) -> String {
        switch winRate {
        case 55.4...: return "OP"
        case 54.3..<55.4: return "S+"
        case 53.3..<54.3: return "S"
        case 52.3..<53.3: return "S-"
        case 51.6..<52.3: return "A+"
        case 50.9..<51.6: return "A"
        case 50.3..<50.9: return "A-"
        case 49.7..<50.3: return "B+"
        case 49.1..<49.7: return "B"
        case 48.3..<49.1: return "B-"
        case 47.4..<48.3: return "C+"
        case 46.4..<47.4: return "C"
        case 45.3..<46.4: return "C-"
        default: return "D"
        }
    }

    /// Best confirmed held-augment partner for an offered augment based on local match pair data.
    func heldPairSynergy(for augmentID: Int, heldIDs: [Int], catalog: MayhemCatalog,
                         minimumGames: Int = 35, minimumWinRate: Double = 52.0) -> (partnerID: Int, partnerName: String, games: Int, winRate: Double)? {
        guard let site = verifiedSiteID(for: augmentID, catalog: catalog) else { return nil }
        var best: (partnerID: Int, partnerName: String, games: Int, winRate: Double)?
        for heldID in heldIDs where heldID != augmentID {
            guard let partnerSite = verifiedSiteID(for: heldID, catalog: catalog),
                  let partnerName = catalog.augments[heldID]?.name else { continue }
            let direct = pairs["\(site)|\(partnerSite)"], reverse = pairs["\(partnerSite)|\(site)"]
            guard (direct == nil) != (reverse == nil), let row = direct ?? reverse, row.valid,
                  row.games >= minimumGames, row.winRate >= minimumWinRate else { continue }
            if best == nil || row.winRate > best!.winRate || (row.winRate == best!.winRate && row.games > best!.games) {
                best = (heldID, partnerName, row.games, row.winRate)
            }
        }
        return best
    }

    /// True empirical-Bayes synergy lift and anti-synergy detection across ALL confirmed held augments.
    /// Compares observed pair WR against expected independent WR (`wrA + wrB - 50`) so real combos
    /// like Echo Cast + Recoil (+13.8% lift) or Eureka + With Haste (+2.4% lift, 10k+ games) scale
    /// accurately while genuine anti-synergies (e.g. Skilled Sniper + Overflow, -8.5% lift) are flagged.
    func heldSynergyAnalysis(for augmentID: Int, heldIDs: [Int], catalog: MayhemCatalog) -> [HeldSynergyMatch] {
        guard let site = verifiedSiteID(for: augmentID, catalog: catalog) else { return [] }
        let baseA = augmentBaseWR[site] ?? 50.0
        var matches: [HeldSynergyMatch] = []
        for heldID in heldIDs where heldID != augmentID {
            guard let partnerSite = verifiedSiteID(for: heldID, catalog: catalog),
                  let partnerName = catalog.augments[heldID]?.name else { continue }
            let direct = pairs["\(site)|\(partnerSite)"], reverse = pairs["\(partnerSite)|\(site)"]
            guard (direct == nil) != (reverse == nil), let row = direct ?? reverse, row.valid,
                  row.games >= 50 else { continue }
            let baseB = augmentBaseWR[partnerSite] ?? 50.0
            let expected = baseA + baseB - 50.0
            let rawLift = row.winRate - expected
            let shrunkLift = (rawLift * Double(row.games)) / Double(row.games + 120)

            if shrunkLift >= 1.5 && row.winRate >= 50.5 {
                let delta: Int
                if shrunkLift >= 5.5 && row.winRate >= 55.0 { delta = 9 }
                else if shrunkLift >= 3.0 && row.winRate >= 52.5 { delta = 6 }
                else { delta = 4 }
                matches.append(HeldSynergyMatch(
                    partnerID: heldID, partnerName: partnerName,
                    games: row.games, winRate: row.winRate,
                    shrunkLift: shrunkLift, scoreDelta: delta, isAntiSynergy: false
                ))
            } else if shrunkLift <= -3.5 && row.games >= 200 {
                let delta = shrunkLift <= -6.0 ? -8 : -5
                matches.append(HeldSynergyMatch(
                    partnerID: heldID, partnerName: partnerName,
                    games: row.games, winRate: row.winRate,
                    shrunkLift: shrunkLift, scoreDelta: delta, isAntiSynergy: true
                ))
            }
        }
        return matches.sorted { lhs, rhs in
            if abs(lhs.scoreDelta) != abs(rhs.scoreDelta) { return abs(lhs.scoreDelta) > abs(rhs.scoreDelta) }
            return lhs.games > rhs.games
        }
    }

    /// Champion-compatible top observed items for generic augments that lack curated video item picks.
    /// Excludes boots and off-archetype items so recommendations stay high-signal.
    func topItems(for augmentID: Int, context: MayhemContext, catalog: MayhemCatalog,
                  eligibleIDs: Set<Int>, limit: Int = 4, empiricalItemPickRates: [Int: Double] = [:]) -> [Int] {
        guard let site = verifiedSiteID(for: augmentID, catalog: catalog),
              let observed = byItem[site], !observed.isEmpty else { return [] }
        let profile = MayhemBuildPlanner.profile(context: context, catalog: catalog, guide: [])
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let classes = catalog.champions[key]?.tags ?? []
        let apFighter = profile.favorsAP && classes.contains(.fighter)
        let gear = context.ownedItemIDs.compactMap { catalog.items[$0] }
        let favorsTank = classes.contains(.tank) &&
            gear.reduce(0) { $0 + ($1.stats["FlatMagicDamageMod"] ?? 0) } < 80 &&
            gear.reduce(0) { $0 + ($1.stats["FlatPhysicalDamageMod"] ?? 0) } < 60
        let owned = Set(context.ownedItemIDs)

        var scored: [(id: Int, score: Double, games: Int)] = []
        for (key, row) in observed {
            guard let id = Int(key), row.valid, row.games >= 40,
                  let item = catalog.items[id], item.id == id,
                  item.isFinished, item.occupiesBuildSlot,
                  eligibleIDs.contains(id) || owned.contains(id),
                  !item.isBoot else { continue }
            if !empiricalItemPickRates.isEmpty, profile.conversion == nil, !owned.contains(id),
               item.empiricalPickRate(in: empiricalItemPickRates) < 1 { continue }
            let (ad, ap) = profile.offensiveStats(for: item)
            let attackSpeed = item.stats["PercentAttackSpeedMod"] ?? 0
            let crit = item.stats["FlatCritChanceMod"] ?? 0
            let hp = item.stats["FlatHPPoolMod"] ?? 0
            let resists = (item.stats["FlatArmorMod"] ?? 0) + (item.stats["FlatSpellBlockMod"] ?? 0)
            let tags = Set(item.tags)

            guard profile.acceptsSynergy(item, usesAttackSpeed: apFighter) else { continue }
            if favorsTank && hp == 0 && resists == 0 { continue }
            if !favorsTank && !profile.isEnchanter {
                if profile.carry && ad == 0 && ap == 0 && attackSpeed == 0 && crit == 0 { continue }
                if profile.favorsAD && ad == 0 && attackSpeed == 0 && crit == 0 { continue }
                if profile.favorsAP && ap == 0 { continue }
            }

            // Bayesian shrinkage toward 50% WR weighted by log sample size.
            let shrunkWR = (row.winRate * Double(row.games) + 50.0 * 120.0) / Double(row.games + 120)
            let popularity = min(6.0, log10(Double(row.games)))
            var score = (shrunkWR - 45.0) * 1.4 + popularity
            if profile.favorsAP && ap > 0 { score += 2.0 }
            if profile.favorsAD && (ad > 0 || attackSpeed > 0 || crit > 0) { score += 2.0 }
            if favorsTank && (hp > 0 || resists > 0) { score += 2.0 }
            if profile.support && !tags.isDisjoint(with: [.healing, .shielding]) { score += 2.0 }
            scored.append((id, score, row.games))
        }
        return scored
            .sorted { $0.score == $1.score ? ($0.games == $1.games ? $0.id < $1.id : $0.games > $1.games) : $0.score > $1.score }
            .prefix(max(0, limit))
            .map(\.id)
    }
}
