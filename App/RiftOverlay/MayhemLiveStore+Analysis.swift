import Foundation
import MayhemDomainCore
import MayhemLiveCore
import RiftCore

extension MayhemLiveStore {
    @MainActor final class PlanCache {
        var livePressure: MayhemBuildPlanner.Pressure?
        var cachedCompProfile: (context: MayhemContext, revision: Int, value: MayhemCompAugmentFit.MatchProfile)?
        fileprivate var cachedPlannerSynergies: (revision: Int, map: [Int: [Int]], chooseOne: Set<Int>)?
        var decisions = MayhemDecisionTracker()
        private var routes: (key: String, items: [MayhemItemRoute])?

        func cachedRoutes(for key: String, stale: Bool) -> [MayhemItemRoute]? {
            guard !stale, let routes, routes.key == key else { return nil }
            return routes.items
        }

        func remember(_ analysis: MayhemAnalysis, key: String, stale: Bool) {
            if stale { clearRoutes() }
            else if analysis.confidence != "Unavailable", !analysis.itemRoutes.isEmpty {
                routes = (key, analysis.itemRoutes)
            }
        }

        func clearRoutes() { routes = nil }

        func clearIdleCaches() {
            routes = nil
            cachedCompProfile = nil
            cachedPlannerSynergies = nil
            prefetchedIconPatch = nil
        }

        var activePlan: ActivePlan?
        var cachedAIPurchaseCount = 0
        var cachedFutureItems: [Int] = []
        var cachedBuildItems: [Int] = []
        var equippedSummary: (concept: String, reason: String)?
        fileprivate var prefetchedIconPatch: String?
    }

    func plannerSynergyHints() -> (map: [Int: [Int]], chooseOne: Set<Int>) {
        if let cached = planCache.cachedPlannerSynergies, cached.revision == data.revision {
            return (cached.map, cached.chooseOne)
        }
        let map = itemGuide.plannerSynergyMap(catalog: data.catalog)
        let chooseOne = itemGuide.chooseOneAugmentIDs(catalog: data.catalog)
        planCache.cachedPlannerSynergies = (data.revision, map, chooseOne)
        return (map, chooseOne)
    }

    func prefetchIconsIfNeeded() {
        guard isLive || isPreview || champSelectSession != nil,
              let patch = data.catalog.patch, patch != planCache.prefetchedIconPatch else { return }
        planCache.prefetchedIconPatch = patch
        MayhemItemIconCache.shared.prefetch(itemIDs: itemGuide.allReferencedItemIDs, patch: patch)
    }

    func championBuilds(for sample: MayhemContext) -> [ItemBuild] {
        guard guide.championKey == sample.championKey, !guide.loading, guideMatchesCatalog else { return [] }
        return guide.itemBuilds
    }

    func plannerGuides(external: [ItemBuild], for sample: MayhemContext) -> MayhemRouteEvidence {
        let routes = external.map { MayhemMetaPriors.EmpiricalBuild(items: $0.items.map(\.id), games: $0.games) }
        return MayhemRouteEvidence(routes + (currentMetaPriors?.empiricalBuilds(for: sample.championKey) ?? []))
    }

    func offerDecision(for sample: MayhemContext) -> OfferDecision {
        // A better read of the same held IDs, a skill point, or newly available
        // reference data can change a pick during the same offer.
        OfferDecision(intent: sample.buildIntent, cards: Set(sample.offeredAugmentIDs), held: Set(sample.heldAugmentIDs),
                      heldCoverage: sample.heldAugmentCoverage, spellRanks: sample.spellRanks,
                      hasMatchingGuide: !championBuilds(for: sample).isEmpty, hasMatchStats: activeMatchStats != nil,
                      tierEvidence: tierComparisons(for: sample))
    }

    func reanalyze() {
        offers.invalidate()
        defer {
            recordActiveOffer()
            logBuildIfChanged()
        }
        if canLogMatch { logHeldIfChanged(source: "hud_panel") }
        guard var sample = context, data.loaded else { analysis = nil; clearTactics(); invalidateAI(); return }
        sample.heldAugmentIDs = heldIDs
        sample.offeredAugmentIDs = offeredIDs.filter { !heldIDs.contains($0) }
        sample.heldAugmentCoverage = heldCoverage
        sample.heldSelectionConfirmed = sample.heldAugmentCoverage != .unknown
        // The Live Client API does not supply a verified running patch.
        // Keep it unknown rather than relabeling the catalog as match evidence.
        sample.patch = nil
        if isPreview { sample.capturedAt = Date() }
        if context != sample { context = sample }
        let builds = championBuilds(for: sample)
        let evidence = plannerGuides(external: builds, for: sample)
        let keys = planCache.decisions.keys(for: sample, catalog: data.catalog, revision: data.revision,
            evidence: evidence, guidePatch: builds.isEmpty ? "" : guide.patch, priorsPatch: currentMetaPriors?.patch,
            hasLocalEvidence: activeMatchStats != nil)
        let changed = keys.analysis != reviewState.fingerprint
        let plan = ActivePlan(sample)
        let preferred = planCache.activePlan?.preference(for: plan, core: overlayNextCoreItemID, catalog: data.catalog)
        let tiers = tierComparisons(for: sample)
        if keys.review != reviewState.reviewFingerprint || tiers != reviewState.reviewTiers {
            reviewState.reviewFingerprint = keys.review
            reviewState.reviewTiers = tiers
            invalidateAI()
        }
        let age = Date().timeIntervalSince(sample.capturedAt)
        let stale = age > 8 || age < -5
        reviewState.fingerprint = keys.analysis
        // Poll timestamps and tiny gold ticks do not change the build. The
        // overlay's purchase price uses the latest exact gold independently.
        // Always re-evaluate stale state and recovery so cached advice cannot
        // remain active after a lost game connection.
        if changed || analysis == nil || stale || analysis?.confidence == "Unavailable" {
            let hints = plannerSynergyHints()
            let result = MayhemCoachEngine.analyze(
                context: sample, catalog: data.catalog, routeCandidates: evidence.routes,
                routeSampleCounts: evidence.counts, empiricalItemPickRates: empiricalItemPickRates(for: sample.championKey),
                curatedSynergyItems: hints.map,
                chooseOneAugmentIDs: hints.chooseOne,
                preferredFirstItemID: preferred,
                reusedRoutes: planCache.cachedRoutes(for: keys.route, stale: stale)
            )
            analysis = result
            planCache.activePlan = result.itemRoutes.isEmpty ? nil : plan
            planCache.remember(result, key: keys.route, stale: stale)
            if stale { invalidateAI() }
            refreshOverlayPlan()
            pivots = MayhemPivots.make(context: sample, catalog: data.catalog, analysis: result,
                routes: evidence.routes, counts: evidence.counts, hints: hints, priors: currentMetaPriors,
                baseline: planCache.cachedFutureItems, routeKey: keys.route, previous: pivots, synergy: offerContext.curatedPair(for:))
        }
        if !shardCards.isEmpty { refreshShards() }
        requestAutomaticReview()
    }
}
