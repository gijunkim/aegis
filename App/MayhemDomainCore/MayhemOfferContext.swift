import Foundation
import MayhemLiveCore

/// The facts of one read. Confirmed picks can lead the server context by one
/// observation. Keep those IDs distinct from the inventory used in projections.
public struct MayhemOfferContext {
    let context: MayhemContext?
    let catalog: MayhemCatalog
    let heldIDs: [Int]
    let advice: [MayhemAugmentAdvice]

    public init(context: MayhemContext?, catalog: MayhemCatalog, confirmedHeldIDs: [Int],
                advice: [MayhemAugmentAdvice]) {
        self.context = context
        self.catalog = catalog
        self.heldIDs = confirmedHeldIDs
        self.advice = advice
    }

    public func championWarning(for id: Int) -> String? {
        guard let key = context?.championKey, let card = catalog.augments[id] else { return nil }
        return MayhemCompAugmentFit.championWarning(card, championKey: key)
    }

    private func triggerBlocked(_ id: Int) -> Bool {
        advice.first { $0.id == id }?.triggerBlocked == true
    }

    public func unsafe(_ id: Int) -> Bool {
        championWarning(for: id) != nil || curatedPair(for: id)?.isAntiSynergy == true || triggerBlocked(id)
    }

    /// Promote only an already eligible, verified shop item. This is a conditional
    /// interaction on the offered card, never a mutation of the held build.
    public func cardStrip(_ guide: MayhemAugmentItemGuide.ResolvedRecommendation, for id: Int,
                          itemGuide: MayhemAugmentItemGuide, conflicting: Bool)
        -> MayhemAugmentItemGuide.ResolvedRecommendation {
        var items = guide.items
        var pivot: String?
        if guide.origin == .curated, !conflicting, MayhemAugmentSemantics.pivotHintIDs.contains(id),
           let sample = context, let augment = catalog.augments[id],
           itemGuide.entry(for: id, catalog: catalog) != nil,
           championWarning(for: id) == nil, !triggerBlocked(id),
           !sample.heldAugmentIDs.contains(id) {
            let gear = sample.ownedItemIDs.compactMap { catalog.items[$0] }
            let hp = gear.reduce(0) { $0 + ($1.stats["FlatHPPoolMod"] ?? 0) }
            let key = MayhemCatalogDecoder.normalizeChampionKey(sample.championKey)
            let profile = MayhemBuildPlanner.profile(context: sample, catalog: catalog, guide: [])
            var projected = sample
            projected.heldAugmentIDs.append(id)
            projected.heldSelectionConfirmed = true
            let conversion = MayhemStatConversion.active(in: projected, catalog: catalog)
            let hint: (Int, String)?
            switch id {
            case MayhemAugmentID.adapt where augment.statConversion?.direction == .bonusADToAP && conversion == augment.statConversion &&
                (MayhemChampionTraits[key].has(.bloodmailConversion) || (hp >= 600 && profile.favorsAP)):
                hint = (MayhemItemID.overlordsBloodmail, "BLOODMAIL → AP")
            case MayhemAugmentID.escapade where augment.statConversion?.direction == .apToBonusAD && conversion == augment.statConversion && profile.favorsAD:
                hint = (MayhemItemID.rabadonsDeathcap, "DEATHCAP → AD")
            case MayhemAugmentID.etherealWeapon where MayhemChampionTraits[key].has(.etherealOnHit) || sample.ownedItemIDs.contains(MayhemItemID.nashorsTooth):
                hint = (MayhemItemID.duskAndDawn, "ON-HIT · DUSK & DAWN")
            case MayhemAugmentID.bigBrain where profile.favorsAP:
                hint = (MayhemItemID.rabadonsDeathcap, "DEATHCAP → SHIELD")
            default:
                hint = nil
            }
            if let (target, label) = hint, let index = items.firstIndex(where: { $0.id == target }),
               catalog.items[target]?.isMayhemShopVerified == true {
                let item = items.remove(at: index)
                items.insert(item, at: 0)
                pivot = label
            }
        }
        return .init(items: Array(items.prefix(5)), origin: guide.origin, avoid: guide.avoid, tip: guide.tip, pivot: pivot)
    }

    /// Resolve the final endorsement after local, imported and reviewed evidence
    /// have been merged. A warning vetoes the star without hiding the evidence.
    public func endorsements(_ initial: [Int: MayhemAugmentPresentation], offeredIDs: [Int],
                             ratings: [Int: MayhemAegisRating], freshComplete: Bool,
                             hasReview: Bool) -> [Int: MayhemAugmentPresentation] {
        var cards = initial
        // Align the live BEST PICK star strictly with the unified Aegis Rating whenever all cards are freshly read & rated.
        if freshComplete, ratings.count == offeredIDs.count {
            let ranked = offeredIDs.compactMap { id -> (id: Int, rating: MayhemAegisRating)? in
                guard let r = ratings[id], !unsafe(id) else { return nil }
                return (id, r)
            }.sorted { lhs, rhs in
                if lhs.rating.score != rhs.rating.score { return lhs.rating.score > rhs.rating.score }
                return lhs.id < rhs.id
            }
            if let top = ranked.first, !hasReview || top.rating.bonusTag == "PIVOT" {
                let second = ranked.dropFirst().first?.rating
                let gap = top.rating.score - (second?.score ?? 0)
                let clearWinner = top.rating.score >= 53 &&
                    (gap >= 3 || (top.rating.score >= 80 && top.rating.tier != second?.tier && gap >= 2))
                for id in offeredIDs {
                    if var existing = cards[id] {
                        let isWin = clearWinner && id == top.id
                        existing = MayhemAugmentPresentation(
                            source: isWin ? "Aegis" : existing.source,
                            label: isWin ? "Aegis \(top.rating.tier)" : existing.label,
                            detail: isWin ? top.rating.summary : existing.detail,
                            suggested: isWin
                        )
                        cards[id] = existing
                    }
                }
            }
        }
        // A broad statistical advantage can coexist with a specific kit conflict.
        // Keep the evidence visible but withhold an unqualified endorsement.
        for id in offeredIDs where cards[id]?.suggested == true {
            let interaction = curatedPair(for: id)
            if let warning = championWarning(for: id) ?? (interaction?.isAntiSynergy == true ? interaction?.summary : nil) {
                cards[id] = .init(source: "Local", label: "Check interaction", detail: warning)
            } else if triggerBlocked(id) {
                cards[id]?.suggested = false
            } else if let score = ratings[id]?.score, ratings.contains(where: { other, rating in
                rating.score >= 90 && rating.score > score && championWarning(for: other) == nil &&
                    curatedPair(for: other)?.isAntiSynergy != true
            }) {
                cards[id]?.suggested = false
            }
        }
        return cards
    }
}
