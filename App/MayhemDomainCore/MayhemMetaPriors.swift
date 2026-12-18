import Foundation
import MayhemLiveCore

enum MayhemBundledResource {
    static func json(named name: String) -> URL? {
        let app = Bundle.main
        if app.bundleURL.pathExtension == "app" {
            return app.url(forResource: name, withExtension: "json")
                ?? app.url(forResource: name, withExtension: "json", subdirectory: "Aegis_MayhemDomainCore.bundle")
                ?? app.url(forResource: name, withExtension: "json", subdirectory: "Aegis_Aegis.bundle")
        }
        return Bundle.module.url(forResource: name, withExtension: "json")
    }
}

public struct MayhemMetaPriors: Decodable, Sendable {
    /// Companion observations for the same patch. Each pair has a single
    /// outcome even when reported in both directions. The additional curves
    /// cover partial-slot cards with >= 1,000 picks and >= 10% slot share.
    /// They subtract each slot's full-curve median, then shrink by n/(n+1000).
    private struct Calibration: Decodable, Sendable {
        let patch: String
        let names: [String: String]
        let observedSlots: [String: [Int]]
        let additionalTiming: [String: [Double]]
        let pairWinRates: [String: Double]
    }
    private var calibration: Calibration?

    public struct EmpiricalBuild: Decodable, Equatable, Sendable {
        public init(items: [Int], games: Int) {
            self.items = items
            self.games = games
        }

        public let items: [Int]
        public let games: Int
    }

    struct ChampionEntry: Decodable, Sendable {
        let wr: Double
        let games: Int
        let primaryClass: String
    }

    public struct SlotTimingSignal: Equatable, Hashable, Sendable {
        public let slot: Int
        public let wrDelta: Double
        public let scoreDelta: Int
        public let badgeTag: String?
        public let isWarning: Bool
        public let summary: String
    }

    public let version: Int
    public let patch: String
    let classCurves: [String: [Double]]
    let championWR: [String: ChampionEntry]
    let slotTiming: [String: [Double]]
    let empiricalPairs: [String: [Double]]

    let championItems: [String: [String: Double]]
    let championBuilds: [String: [EmpiricalBuild]]
    let championAugments: [String: [String: [Double]]]

    init(version: Int, patch: String, classCurves: [String: [Double]], championWR: [String: ChampionEntry],
         slotTiming: [String: [Double]], empiricalPairs: [String: [Double]],
         championItems: [String: [String: Double]] = [:], championBuilds: [String: [EmpiricalBuild]] = [:],
         championAugments: [String: [String: [Double]]] = [:]) {
        self.version = version
        self.patch = patch
        self.classCurves = classCurves
        self.championWR = championWR
        self.slotTiming = slotTiming
        self.empiricalPairs = empiricalPairs
        self.championItems = championItems
        self.championBuilds = championBuilds
        self.championAugments = championAugments
    }

    private enum CodingKeys: String, CodingKey {
        case version, patch, classCurves, championWR, slotTiming, empiricalPairs, championItems, championBuilds, championAugments
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(version: values.decode(Int.self, forKey: .version), patch: values.decode(String.self, forKey: .patch),
            classCurves: values.decode([String: [Double]].self, forKey: .classCurves),
            championWR: values.decode([String: ChampionEntry].self, forKey: .championWR),
            slotTiming: values.decode([String: [Double]].self, forKey: .slotTiming),
            empiricalPairs: values.decode([String: [Double]].self, forKey: .empiricalPairs),
            championItems: values.decodeIfPresent([String: [String: Double]].self, forKey: .championItems) ?? [:],
            championBuilds: values.decodeIfPresent([String: [EmpiricalBuild]].self, forKey: .championBuilds) ?? [:],
            championAugments: values.decodeIfPresent([String: [String: [Double]]].self, forKey: .championAugments) ?? [:])
    }

    public func empiricalItemPickRates(for championKey: String) -> [Int: Double] {
        guard let items = championItems[MayhemCatalogDecoder.normalizeChampionKey(championKey)] else { return [:] }
        return items.reduce(into: [:]) { rates, entry in
            if let id = Int(entry.key) { rates[id] = entry.value }
        }
    }

    public func empiricalBuilds(for championKey: String) -> [EmpiricalBuild] {
        championBuilds[MayhemCatalogDecoder.normalizeChampionKey(championKey)] ?? []
    }

    /// Stored lift is (observed rate − matched base) × games / (games + 100).
    public func empiricalAugmentDelta(for augmentID: Int, championKey: String, minimumGames: Int = 20)
        -> (games: Int, delta: Double, winRate: Double)? {
        let key = MayhemCatalogDecoder.normalizeChampionKey(championKey)
        guard let row = championAugments[key]?[String(augmentID)], row.count == 3,
              let games = Int(exactly: row[1]), games >= max(1, minimumGames),
              (-100...100).contains(row[0]), (0...100).contains(row[2]) else { return nil }
        return (games, row[0], row[2])
    }

    public static func grade(forDelta delta: Double) -> String {
        switch delta {
        case 4...: return "OP"
        case 2...: return "S"
        case 0.5...: return "A"
        case (-1.2)...: return "B"
        case (-3.0)...: return "C"
        default: return "D"
        }
    }

    public static let empty = Self(version: 0, patch: "", classCurves: [:], championWR: [:], slotTiming: [:], empiricalPairs: [:])

    public static let bundled: Self = {
        guard let url = MayhemBundledResource.json(named: "mayhem-meta-priors"),
              let data = try? Data(contentsOf: url),
              var priors = try? JSONDecoder().decode(Self.self, from: data), priors.version == 1,
              let calibrationURL = MayhemBundledResource.json(named: "mayhem-augment-calibration"),
              let observations = try? Data(contentsOf: calibrationURL),
              let calibration = try? JSONDecoder().decode(Calibration.self, from: observations),
              calibration.patch == priors.patch else {
            return .empty
        }
        priors.calibration = calibration
        return priors
    }()

    public func name(for id: Int) -> String? { calibration?.names[String(id)] }

    /// Reassigned IDs must not inherit the previous card's statistics.
    public func matches(_ card: MayhemAugment) -> Bool {
        guard let calibration else { return true }
        return calibration.names[String(card.id)] == card.name
    }

    /// The bundled roster partitions all 234 sampled cards into observed
    /// and unavailable IDs for each champion. Apply this to speculative
    /// targets only. A real offer always takes priority over absence in data.
    public func canHunt(_ card: MayhemAugment, championKey: String, slot: Int) -> Bool {
        guard let calibration else { return true }
        let id = String(card.id)
        guard matches(card), calibration.observedSlots[id]?.contains(slot) != false else { return false }
        let key = MayhemCatalogDecoder.normalizeChampionKey(championKey)
        return championAugments[key]?[id] != nil
    }

    public func matches(patch catalogPatch: String?) -> Bool {
        guard let distance = minorPatchDistance(to: catalogPatch) else { return false }
        return (0...1).contains(distance)
    }

    public func isCarryover(for catalogPatch: String?) -> Bool {
        minorPatchDistance(to: catalogPatch) == 1
    }

    private func minorPatchDistance(to catalogPatch: String?) -> Int? {
        let family = #/([0-9]{1,3})\.([0-9]{1,3})(?:\.[0-9]{1,3})?/#
        guard let catalogPatch, let source = patch.wholeMatch(of: family),
              let catalog = catalogPatch.wholeMatch(of: family), source.1 == catalog.1,
              let sourceMinor = Int(source.2), let catalogMinor = Int(catalog.2) else { return nil }
        return catalogMinor - sourceMinor
    }

    public func slotTimingSignal(for augmentID: Int, slot: Int) -> SlotTimingSignal? {
        let id = String(augmentID)
        guard let curve = slotTiming[id] ?? calibration?.additionalTiming[id], curve.count == 4 else { return nil }
        let slot = min(4, max(1, slot))
        let delta = curve[slot - 1]
        guard abs(delta) >= 0.75 else { return nil }
        let score = Int(max(-4, min(4, (delta * 1.45).rounded())))
        guard score != 0 else { return nil }
        let badge: String?
        let summary: String
        switch (slot, delta) {
        case (1, 1.4...): (badge, summary) = ("EARLY SPIKE", "Strong first augment")
        case (1, ...(-1.4)): (badge, summary) = ("EARLY TRAP", "Weak opener · take it later")
        case (3...4, 1.4...): (badge, summary) = ("LATE SPIKE", "High-value late-game capstone")
        case (3...4, ...(-1.4)): (badge, summary) = ("LATE TRAP", "Falls off hard in late slots")
        default:
            badge = nil
            summary = delta > 0 ? "Fits this game stage well" : "Better in an earlier/later augment slot"
        }
        return SlotTimingSignal(slot: slot, wrDelta: delta, scoreDelta: score, badgeTag: badge,
                                isWarning: delta < 0, summary: summary)
    }

    /// Pair lifts already include 180 neutral games in the patch table.
    func empiricalPair(firstID: Int, secondID: Int) -> (diff: Double, games: Int)? {
        let key = "\(min(firstID, secondID))|\(max(firstID, secondID))"
        guard firstID != secondID, let pair = empiricalPairs[key], pair.count == 2,
              let games = Int(exactly: pair[1]), games > 0, (-100...100).contains(pair[0]) else { return nil }
        return (pair[0], games)
    }

    /// A large improvement on a weak baseline can still lose most games.
    /// Never promote those pairs in either the live hand or the hunt.
    public func pairSignal(firstID: Int, secondID: Int) -> (diff: Double, games: Int, winRate: Double?, points: Int)? {
        guard let pair = empiricalPair(firstID: firstID, secondID: secondID), pair.games >= 200 else { return nil }
        let key = "\(min(firstID, secondID))|\(max(firstID, secondID))"
        let winRate = calibration?.pairWinRates[key]
        if calibration != nil && winRate == nil { return nil }
        let points: Int
        switch pair.diff {
        case 7...: points = 8
        case 4.5...: points = 6
        case 3...: points = 4
        case ...(-4.5): points = -5
        case ...(-2.5): points = -3
        default: return nil
        }
        var adjusted = points
        if points > 0, let winRate {
            guard winRate >= 50.5 else { return nil }
            if winRate < 52.5 || pair.games < 400 { adjusted = min(adjusted, 4) }
            else if winRate < 55 || pair.games < 500 { adjusted = min(adjusted, 6) }
        }
        return (pair.diff, pair.games, winRate, adjusted)
    }

    public func championBaseline(for key: String) -> (wr: Double, games: Int, primaryClass: String)? {
        guard let entry = championWR[MayhemCatalogDecoder.normalizeChampionKey(key)] else { return nil }
        return (entry.wr, entry.games, entry.primaryClass)
    }

    func marginalClassDelta(primaryClass: String, existingCount: Int) -> Double {
        guard let curve = classCurves[primaryClass], curve.count == 6 else { return 0 }
        let count = min(5, max(0, existingCount))
        return curve[min(5, count + 1)] - curve[count]
    }
}
