import Foundation
import MayhemLiveCore

/// Public observations only. Dates identify the published report, not the time of a cache read.
struct MayhemAugmentTierEvidence: Codable, Hashable {
    enum Scope: String, Codable { case champion, overall }
    let scope: Scope
    var patch: String? = nil
    var grade: String? = nil
    var rank: Int? = nil
    var rankMetric: String? = nil
    var sampleCount: Int? = nil
    var asOf: String? = nil
    var region: String? = nil
    var origin: String? = nil
    var patchInTable: Bool? = nil
    var scopeInTable: Bool? = nil
    var sourceWindow: String? = nil
    var windowStart: String? = nil
    var windowEnd: String? = nil
}

public struct MayhemCardTierComparison: Codable, Hashable {
    let augmentID: Int
    let pairing: MayhemAugmentTierEvidence?
    let aramMayhem: MayhemAugmentTierEvidence?

    public static func make(for sample: MayhemContext, pairingPatch: String?,
                            pairingRow: (Int) -> MayhemPairingGuide.Row?,
                            importedTier: (Int) -> ARAMTierEvidence?) -> [Self] {
        let held = sample.heldSelectionConfirmed ? sample.heldAugmentIDs : []
        return Set(sample.offeredAugmentIDs + held).sorted().map { id in
            let row = pairingRow(id)
            let pairing = row?.championTier.map {
                MayhemAugmentTierEvidence(scope: .champion, patch: pairingPatch, grade: $0,
                    sampleCount: row?.championPicks, region: "KR", origin: "publishedGuide")
            }
            let aram = importedTier(id).map {
                MayhemAugmentTierEvidence(scope: $0.championKey == nil ? .overall : .champion,
                    patch: $0.patch, grade: $0.grade, sampleCount: $0.sampleCount, asOf: $0.asOf,
                    region: $0.sourceSnapshot ? "KR" : nil, origin: $0.sourceSnapshot ? "localPublisherReport" : "userImport",
                    patchInTable: $0.sourceSnapshot ? nil : $0.patchInTable, scopeInTable: $0.sourceSnapshot ? nil : $0.scopeInTable,
                    sourceWindow: $0.sourceWindow, windowStart: $0.windowStart, windowEnd: $0.windowEnd)
            }
            return MayhemCardTierComparison(augmentID: id, pairing: pairing, aramMayhem: aram)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(augmentID, forKey: .augmentID)
        try fields.encode(pairing, forKey: .pairing)
        try fields.encode(aramMayhem, forKey: .aramMayhem)
    }
}

extension MayhemMetaPriors {
    /// Future hunt projections start at slot two even during the opening offer.
    public static func slot(level: Int?, heldCount: Int, minimum: Int = 1) -> Int {
        guard let level else { return minimum }
        let levelSlot = level <= 5 ? 1 : (level <= 9 ? 2 : (level <= 13 ? 3 : 4))
        return min(4, max(minimum, heldCount + 1, levelSlot))
    }

    public typealias ChampionEstimate = (grade: String, games: Int, winRate: Double, delta: Double, detail: String)

    public static func estimate(for id: Int, championKey: String, catalog: MayhemCatalog,
                                stats: MayhemLocalMatchStats?, priors: MayhemMetaPriors?) -> ChampionEstimate? {
        let local = stats?.championAugmentGrade(for: id, championKey: championKey, catalog: catalog)
        guard let priors,
              let patch = priors.empiricalAugmentDelta(for: id, championKey: championKey) else { return local }
        let carryover = priors.isCarryover(for: catalog.patch)
        var (games, delta, winRate) = patch
        let source: String
        if let local {
            guard !carryover, local.games < 150, patch.games >= 150 else { return local }
            // A shorter reporting window can overlap the patch sample. Use the
            // larger cohort for confidence and the sum only for relative weights.
            let observations = patch.games + local.games
            delta = (local.delta * Double(local.games) + patch.delta * Double(patch.games)) / Double(observations)
            winRate = (local.winRate * Double(local.games) + patch.winRate * Double(patch.games)) / Double(observations)
            games = max(patch.games, local.games)
            source = "Blended patch estimate · \(observations.formatted()) observations, windows may overlap"
        } else {
            source = carryover ? "Previous patch estimate" : "Champion match model"
        }
        let grade = MayhemMetaPriors.grade(forDelta: delta)
        return (grade, games, winRate, delta, "\(source) · \(catalog.champions[championKey]?.name ?? championKey) · \(grade) · \(games.formatted()) games")
    }
}
