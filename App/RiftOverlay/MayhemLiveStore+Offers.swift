import Foundation
import MayhemDomainCore
import MayhemLiveCore

struct OverlayOfferSnapshot: Equatable {
    let ratings: [Int: MayhemAegisRating]
    let presentations: [Int: MayhemAugmentPresentation]
    let reroll: MayhemRerollHistory.Decision
    let rarities: [Int: String]
    var rerollID: Int? { reroll.target }
    var shouldConsiderReroll: Bool { rerollID != nil }
    let recommendations: [Int: MayhemAugmentItemGuide.ResolvedRecommendation]
    let heldPartners: [Int: String]
}

extension MayhemLiveStore {
    fileprivate struct DrawPoolKey: Equatable {
        let champion: String
        let intent: MayhemBuildIntent
        let revision: Int
        let slot: Int
        let excluded: Set<Int>
        let held: Set<Int>
        let items: Set<Int>
    }

    @MainActor final class OfferCache {
        fileprivate var cachedDrawPool: (key: DrawPoolKey, pool: [String: [MayhemRerollHistory.Draw]])?
        fileprivate var offerSnapshot: OverlayOfferSnapshot?

        func invalidate() { offerSnapshot = nil }
        func invalidateDrawPool() { cachedDrawPool = nil }
    }

    func aegisRating(for augmentID: Int) -> MayhemAegisRating? {
        if offeredIDs.contains(augmentID) { return cachedOfferSnapshot.ratings[augmentID] }
        return evaluateRating(for: augmentID, recommendation: recommendedItems(for: augmentID, limit: 6),
                       synergySignal: heldSynergySignal(for: augmentID))
    }

    private func evaluateRating(for augmentID: Int, recommendation: MayhemAugmentItemGuide.ResolvedRecommendation?,
                                synergySignal: MayhemAegisRating.SynergySignal?) -> MayhemAegisRating? {
        let row = pairingRow(for: augmentID)
        let advice = analysis?.augmentAdvice.first { $0.id == augmentID }
        let championKey = context?.championKey
        let mayhemBadge = aramMayhemBadgeRating(for: augmentID)
        let mayhemDelta: (games: Int, delta: Double)? = championKey.flatMap { key in
            // A champion-specific tier imported by the user takes precedence over the patch estimate.
            guard importedTier(for: augmentID, championKey: key)?.championKey == nil else { return nil }
            return championAugmentEstimate(for: augmentID, championKey: key)
                .map { ($0.games, $0.delta) }
        }
        let overallMayhem: String? = championKey.flatMap { key in
            guard let tier = importedTier(for: augmentID, championKey: key),
                  tier.sourceSnapshot, tier.championKey == nil else { return nil }
            return tier.grade
        }
        let ownedCurated = recommendation?.origin == .curated
            ? recommendation?.items.prefix(6).filter(\.owned).count ?? 0 : 0
        let compFit: MayhemCompAugmentFit
        let offRoleSupportFallback: Bool
        if let sample = context, let augment = data.catalog.augments[augmentID] {
            let champion = data.catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(sample.championKey)]
            offRoleSupportFallback = champion?.tags.contains(.support) == false &&
                MayhemAugmentSemantics.hasTrait(.enchanter, name: augment.name, matching: .caseInsensitive)
            let credit = MayhemAegisRating.equipmentCredit(count: ownedCurated, itemFit: advice?.ownedItemFitScore ?? 0)
            compFit = MayhemCompAugmentFit.evaluate(augment: augment, context: sample, catalog: data.catalog,
                                                    matchProfile: compProfile(for: sample), equipmentCredit: credit)
        } else {
            compFit = .neutral
            offRoleSupportFallback = false
        }
        return MayhemAegisRating.evaluate(MayhemAegisRating.Input(
            advice: advice,
            pairingChampionGrade: row?.reliableChampionTier,
            pairingChampionPicks: row?.championPicks,
            pairingChampionWinRate: row?.reliableChampionTier != nil ? row?.championWinRate : nil,
            championBaselineWinRate: championKey.flatMap { key in
                activeMatchStats?.championBaselineWinRate(for: key) ?? currentMetaPriors?.championBaseline(for: key)?.wr
            },
            isOffRoleSupportFallback: offRoleSupportFallback,
            pairingOverallGrade: row?.overallTier,
            mayhemChampionDelta: mayhemDelta, deltaKind: .posterior,
            mayhemChampionGrade: mayhemBadge?.isChampionSpecific == true ? mayhemBadge?.value : nil,
            mayhemOverallGrade: overallMayhem,
            heldSynergyPartner: nil,
            synergySignal: synergySignal,
            ownedCuratedItemCount: ownedCurated,
            compFit: compFit,
            slotTiming: augmentPriors(for: augmentID)?.slotTimingSignal(for: augmentID, slot: currentAugmentSlot),
            championName: context?.championName
        ))
    }

    func rerollDecision(ratings: [Int: MayhemAegisRating], rarities: [Int: String], fresh: Bool,
                        history: MayhemRerollHistory) -> MayhemRerollHistory.Decision {
        guard fresh, aiReview?.alternatives.isEmpty != false else {
            return .init(spent: history.replaced.sorted(), reason: fresh ? "review" : "incomplete_offer")
        }
        let facts = offerContext
        let unsafe = Set(offeredIDs.filter(facts.unsafe))
        var pool: [String: [MayhemRerollHistory.Draw]] = [:]
        if rarities.count == offeredIDs.count, let priors = currentMetaPriors, let sample = context {
            let key = sample.championKey
            let excluded = history.seen.union(heldIDs).union(offeredIDs)
            let intent = sample.buildIntent.effective(in: sample, catalog: data.catalog)
            let identity = DrawPoolKey(champion: key, intent: intent, revision: data.revision, slot: currentAugmentSlot,
                                       excluded: excluded, held: heldConfirmed ? Set(heldIDs) : [], items: Set(sample.ownedItemIDs))
            if let cachedDrawPool = offers.cachedDrawPool, cachedDrawPool.key == identity {
                pool = cachedDrawPool.pool
            } else {
                let guide = activePairingKey != nil && activePairingKey == pairings.pairingKey ? pairingGuide : nil
                pool = facts.drawPool(excluding: excluded, intent: intent, slot: identity.slot, priors: priors, guide: guide)
                offers.cachedDrawPool = (identity, pool)
            }
        }
        return history.decision(in: offeredIDs, ratings: ratings, rarities: rarities, draws: pool, unsafe: unsafe)
    }

    var cachedOfferSnapshot: OverlayOfferSnapshot {
        if let offerSnapshot = offers.offerSnapshot { return offerSnapshot }
        var ratings: [Int: MayhemAegisRating] = [:]
        var recommendations: [Int: MayhemAugmentItemGuide.ResolvedRecommendation] = [:]
        var partners: [Int: String] = [:]
        var positivePartners: [Int: String] = [:]
        let facts = offerContext
        let offered = Set(offeredIDs)
        for id in offered.union(cards.map(\.id)) {
            let recommendation = recommendedItems(for: id, limit: MayhemAugmentSemantics.pivotHintIDs.contains(id) ? 16 : 6)
            let signal = heldSynergySignal(for: id)
            partners[id] = signal?.pillText
            positivePartners[id] = signal?.positivePartner
            if offered.contains(id) {
                ratings[id] = evaluateRating(for: id, recommendation: recommendation, synergySignal: signal)
            }
            if showRecommendedItems, let recommendation {
                recommendations[id] = facts.cardStrip(recommendation, for: id, itemGuide: itemGuide,
                                                      conflicting: signal?.isAntiSynergy == true)
            }
        }
        let fresh = hasFreshCompleteOffer
        let rarities = offeredIDs.reduce(into: [Int: String]()) { result, id in
            result[id] = (manualOffers ? nil : picker.visibleRarities[id]) ?? data.catalog.augments[id]?.rarity ?? pairingRow(for: id)?.rarity
        }
        if fresh { ratings = MayhemMixedTier.calibrate(ratings, offered: offeredIDs, rarities: rarities) }
        if fresh, let advice = analysis?.augmentAdvice, advice.contains(where: { $0.intentFitScore != nil }) {
            let safe = advice.filter { $0.eligible && $0.triggerBlocked != true && facts.championWarning(for: $0.id) == nil &&
                facts.curatedPair(for: $0.id)?.isAntiSynergy != true }
            MayhemAegisRating.markPivots(&ratings, advice: safe)
        }
        let reroll = rerollDecision(ratings: ratings, rarities: rarities, fresh: fresh,
                                    history: manualOffers ? MayhemRerollHistory() : picker.rerolls)
        let snapshot = OverlayOfferSnapshot(
            ratings: ratings, presentations: makePresentations(ratings: ratings, heldPairs: positivePartners,
                                                                freshComplete: fresh && reroll.target == nil),
            reroll: reroll, rarities: rarities,
            recommendations: recommendations, heldPartners: partners)
        offers.offerSnapshot = snapshot
        if canLogMatch { logOffer(snapshot, fresh: fresh) }
        return snapshot
    }

    var aegisRatings: [Int: MayhemAegisRating] { cachedOfferSnapshot.ratings }
    var shouldConsiderReroll: Bool { cachedOfferSnapshot.shouldConsiderReroll }
    var augmentPresentations: [Int: MayhemAugmentPresentation] { cachedOfferSnapshot.presentations }

    var hasExpectedOfferCount: Bool {
        if matchLaneCount == 4 { return offeredIDs.count == 4 }
        return manualOffers || !picker.lastChoiceVisible || offeredIDs.count == picker.stable.laneCount
    }

    var hasFreshCompleteOffer: Bool {
        let offered = Set(offeredIDs)
        guard (3...4).contains(offeredIDs.count), offered.count == offeredIDs.count, hasExpectedOfferCount,
              manualOffers || offered.isDisjoint(with: picker.pendingRerolls.keys),
              let analysis, manualOffers || (isPreview && !picker.lastChoiceVisible) || (cards.count == offered.count && Set(cards.map(\.id)) == offered)
        else { return false }
        let rows = analysis.augmentAdvice.filter { offered.contains($0.id) }
        return rows.count == offered.count && Set(rows.map(\.id)) == offered && rows.allSatisfy(\.eligible)
    }

    private func makePresentations(ratings: [Int: MayhemAegisRating], heldPairs: [Int: String],
                                   freshComplete: Bool) -> [Int: MayhemAugmentPresentation] {
        let rows = offeredIDs.reduce(into: [Int: MayhemPairingGuide.Row]()) { $0[$1] = pairingRow(for: $1) }
        let overall = offeredIDs.reduce(into: [Int: String]()) { result, id in
            guard let champion = context?.championKey, let tier = importedTier(for: id, championKey: champion),
                  tier.sourceSnapshot, tier.championKey == nil else { return }
            result[id] = tier.grade
        }
        var mayhemChampGrades: [Int: String] = [:]
        var mayhemChampDeltas: [Int: (games: Int, delta: Double)] = [:]
        var winRates: [Int: (games: Int, winRate: Double)] = [:]
        if let champion = context?.championKey {
            for id in offeredIDs {
                if let badge = aramMayhemBadgeRating(for: id), badge.isChampionSpecific {
                    mayhemChampGrades[id] = badge.value
                }
                if let graded = championAugmentEstimate(for: id, championKey: champion) {
                    mayhemChampDeltas[id] = (graded.games, graded.delta)
                    winRates[id] = (graded.games, graded.winRate)
                } else if let stats = activeMatchStats,
                          let rating = stats.championAugmentRating(for: id, championKey: champion, catalog: data.catalog) {
                    winRates[id] = (rating.games, rating.winRate)
                }
            }
        }
        let reliablePairing = rows.compactMapValues(\.reliableChampionTier)
        let overallPairing = rows.compactMapValues(\.overallTier)
        let cards = MayhemAugmentPresentation.make(offeredIDs: offeredIDs, advice: analysis?.augmentAdvice ?? [],
            review: aiReview, aiComparisonIncomplete: aiComparisonIncomplete,
            championGrades: reliablePairing, championName: context?.championName,
            championPicks: rows.compactMapValues(\.championPicks), championRarities: rows.compactMapValues(\.rarity),
            publisherOverallGrades: overall, pairingOverallGrades: overallPairing,
            mayhemChampionGrades: mayhemChampGrades, championMayhemDeltas: mayhemChampDeltas,
            championWinRates: winRates, heldPairPartners: heldPairs, freshCompleteRead: freshComplete)

        return offerContext.endorsements(cards, offeredIDs: offeredIDs, ratings: ratings,
                                         freshComplete: freshComplete, hasReview: aiReview?.alternatives.isEmpty == false)
    }
}
