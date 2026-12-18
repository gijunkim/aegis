import Foundation
import MayhemLiveCore

extension MayhemLiveStore {
    var overlayThreats: [String] {
        guard isLive || isPreview, data.loaded, context != nil else { return [] }
        return planCache.livePressure?.callouts ?? []
    }
    /// Leave the full counter analysis intact. In the combat strip, a hot
    /// portrait with the same card already carries that warning.
    func compactCallouts(_ selection: MayhemTargetPriority.Selection?) -> [String] {
        guard let selection else { return overlayThreats }
        let dead = (context?.enemies ?? []).compactMap { player in
            player.isDead == true ? data.catalog.champions[player.championKey]?.name : nil
        }
        return overlayThreats.filter { text in
            let name = text.hasPrefix("Hot ") || text.hasPrefix("Fed ") ? String(text.dropFirst(4)) : text
            if dead.contains(where: { name == $0 || name.hasPrefix($0 + " · ") }) { return false }
            return !selection.marks.contains { mark in
                let target = mark.target
                guard !text.hasPrefix("Hot ") || target.hot else { return false }
                return name == target.name + " · " + target.reason ||
                    (target.hot && name == target.name && text.hasPrefix("Hot "))
            }
        }
    }

    var overlayHUDConcept: String? {
        guard overlayThreats.isEmpty, overlayBuildReason != nil, !overlayBuildItemIDs.isEmpty else { return nil }
        return overlayBuildConcept
    }

    var buyPoint: MayhemBuyPoint? {
        guard let context, let analysis, analysis.confidence != "Unavailable", isLive || isPreview,
              data.loaded else { return nil }
        return MayhemBuyPoint.make(context: context, future: overlayFutureItemIDs, catalog: data.catalog,
                                   shopping: fightClock?.order == .shop)
    }

    var overlayFutureItemIDs: [Int] {
        guard data.loaded, let analysis, context != nil, isLive || isPreview, analysis.confidence != "Unavailable" else { return [] }
        return planCache.cachedFutureItems
    }
    func refreshOverlayPlan() {
        offers.invalidate()
        defer { logBuildIfChanged() }
        planCache.cachedAIPurchaseCount = 0
        planCache.equippedSummary = nil
        planCache.livePressure = nil
        guard data.loaded, let analysis, let sample = context, isLive || isPreview, analysis.confidence != "Unavailable" else {
            planCache.cachedFutureItems = []; planCache.cachedBuildItems = []; return
        }
        planCache.livePressure = MayhemBuildPlanner.pressure(sample, data.catalog)
        var future = analysis.itemRoutes.first?.itemIDs ?? []
        if let route = aiReview?.itemRoutes.first {
            let guides = plannerGuides(external: championBuilds(for: sample), for: sample)
            let hints = plannerSynergyHints()
            let reviewed = MayhemBuildPlanner.reviewedRoute(route.itemIDs, replacing: future, context: sample,
                catalog: data.catalog, prefersWoundsPen: planCache.livePressure?.prefersWoundsPen == true) { ids in
                MayhemCoachEngine.completingRoute(ids, context: sample, catalog: data.catalog,
                    routeCandidates: guides.routes, routeSampleCounts: guides.counts,
                    empiricalItemPickRates: empiricalItemPickRates(for: sample.championKey),
                    curatedSynergyItems: hints.map, chooseOneAugmentIDs: hints.chooseOne)
            }
            if let reviewed {
                future = reviewed
                planCache.cachedAIPurchaseCount = route.itemIDs.count
            }
        }
        planCache.cachedFutureItems = future
        if !pivots.diffs.isEmpty { pivots.rebase(on: future, catalog: data.catalog, owned: sample.ownedItemIDs) }
        planCache.cachedBuildItems = MayhemCoachEngine.projectedBuild(itemIDs: future, context: sample, catalog: data.catalog)
        if !planCache.cachedBuildItems.isEmpty {
            MayhemItemIconCache.shared.prefetch(itemIDs: planCache.cachedBuildItems, patch: data.catalog.patch)
        }
        if future.isEmpty {
            planCache.equippedSummary = MayhemCoachEngine.equippedBuildSummary(context: sample, catalog: data.catalog,
                                                                     curatedSynergyItems: plannerSynergyHints().map)
        }
    }
    var overlayBuildItemIDs: [Int] {
        guard data.loaded, let analysis, context != nil, isLive || isPreview, analysis.confidence != "Unavailable" else { return [] }
        return planCache.cachedBuildItems
    }
    func isBootItem(_ itemID: Int) -> Bool {
        data.catalog.items[itemID]?.isBoot == true
    }
    /// Core items in build order, reserving a slot when boots are recommended.
    var overlayCoreItemIDs: [Int] {
        let cap = overlayRecommendedBootID == nil ? 6 : 5
        return Array(overlayBuildItemIDs.filter { !isBootItem($0) }.prefix(cap))
    }
    var overlayOwnedCoreCount: Int {
        guard let owned = context?.ownedItemIDs else { return 0 }
        let projectedCount = overlayCoreItemIDs.filter { owned.contains($0) }.count
        let finishedCount = owned.filter { id in
            guard let item = data.catalog.items[id] else { return false }
            return item.isFinishedCore
        }.count
        return max(projectedCount, finishedCount)
    }
    var overlayVisibleCoreItemIDs: [Int] {
        // The full core list already reserves the boots slot and caps bootless builds at six.
        Array(overlayCoreItemIDs.prefix(max(3, overlayOwnedCoreCount + 2)))
    }
    /// Recommended or owned boots are displayed in a dedicated slot.
    var overlayRecommendedBootID: Int? {
        if let ownedBoot = context?.ownedItemIDs.first(where: { isBootItem($0) && data.catalog.items[$0]?.isFinished == true }) {
            return ownedBoot
        }
        return overlayBuildItemIDs.first(where: { isBootItem($0) })
    }
    /// Next non-boot core purchase (falls back to boots only once all 5 core slots are finished).
    var overlayNextCoreItemID: Int? {
        overlayFutureItemIDs.first(where: { !isBootItem($0) }) ?? overlayFutureItemIDs.first
    }
    var overlayCorePurchaseTitle: String {
        if let next = overlayNextCoreItemID { return name(next) }
        return overlayPurchaseTitle
    }
    var overlayCoreGoldShortfall: Int? {
        guard let id = overlayNextCoreItemID, let item = data.catalog.items[id], let sample = context,
              sample.gold.isFinite, sample.gold >= 0,
              let cost = MayhemCoachEngine.completionCost(item: item, owned: sample.ownedItemIDs, catalog: data.catalog)
        else { return nil }
        return max(0, cost - Int(min(sample.gold, 1_000_000)))
    }
    var overlayNextItemID: Int? { overlayFutureItemIDs.first }
    var overlayPurchaseTitle: String {
        if let next = overlayNextItemID { return name(next) }
        if data.loaded, isLive || isPreview, let analysis, analysis.confidence != "Unavailable", let context {
            let finished = context.ownedItemIDs.compactMap { data.catalog.items[$0] }.filter { $0.isFinished && $0.occupiesBuildSlot }
            if finished.count == 6 { return "Build complete" }
            let occupied = context.ownedItemIDs.filter { data.catalog.items[$0]?.occupiesInventorySlot != false }
            if occupied.count >= 6 { return "Inventory full" }
        }
        return "Waiting for a route"
    }
    var overlayBuildSource: String {
        guard planCache.cachedAIPurchaseCount > 0 else { return "LOCAL" }
        return planCache.cachedAIPurchaseCount == planCache.cachedFutureItems.count ? "AI" : "AI + Local"
    }
    var overlayBuildConcept: String {
        if planCache.cachedAIPurchaseCount > 0, let concept = aiReview?.itemRoutes.first?.buildConcept { return concept }
        return analysis?.itemRoutes.first?.buildConcept ?? planCache.equippedSummary?.concept ?? "Adaptive build"
    }

    var overlayBuildReason: String? {
        guard let next = overlayNextItemID else { return overlayBuildItemIDs.isEmpty ? nil : planCache.equippedSummary?.reason }
        if let core = overlayNextCoreItemID, core != next {
            if planCache.cachedAIPurchaseCount > 0 { return "After \(name(next)), build \(name(core))." }
            return analysis?.itemRoutes.first?.nextCoreReason
        }
        if planCache.cachedAIPurchaseCount > 0, let text = aiReview?.itemRoutes.first?.explanation {
            return text.components(separatedBy: ". ").first
        }
        let route = analysis?.itemRoutes.first
        return route?.hudReason ?? route?.reasons.first
    }
    var overlayGoldShortfall: Int? {
        guard let id = overlayNextItemID, let item = data.catalog.items[id], let sample = context,
              sample.gold.isFinite, sample.gold >= 0,
              let cost = MayhemCoachEngine.completionCost(item: item, owned: sample.ownedItemIDs, catalog: data.catalog)
        else { return nil }
        return max(0, cost - Int(min(sample.gold, 1_000_000)))
    }
}
