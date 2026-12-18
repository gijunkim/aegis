import Foundation
import MayhemDomainCore
import MayhemLiveCore
import MayhemSubscriptionAI

extension MayhemLiveStore {
    struct OfferDecision: Hashable {
        let intent: MayhemBuildIntent
        let cards: Set<Int>
        let held: Set<Int>
        let heldCoverage: MayhemHeldAugmentCoverage?
        let spellRanks: [String: Int]?
        let hasMatchingGuide: Bool
        let hasMatchStats: Bool
        let tierEvidence: [MayhemCardTierComparison]
    }

    @MainActor final class ReviewState {
        var aiTask: Task<Void, Never>?
        var generation = UUID()
        var fingerprint = ""
        var requestedOffers: [OfferDecision: Date] = [:]
        var reviewFingerprint = ""
        var reviewTiers: [MayhemCardTierComparison] = []
        fileprivate var tierWaitTask: Task<Void, Never>?
        fileprivate var tierWaitExpired = false
        fileprivate var lastAIRequest = Date.distantPast
        var lastRequestedHeld = Set<Int>()

        func clearRequestHistory() {
            requestedOffers.removeAll()
            lastRequestedHeld.removeAll()
        }

        func clearFingerprints() {
            fingerprint = ""
            reviewFingerprint = ""
        }
    }

    func requestAutomaticReview() {
        guard automaticAI, canAskAI, aiReview == nil, reviewState.aiTask == nil, let sample = context else { return }
        if (3...4).contains(sample.offeredAugmentIDs.count) && augmentTierLookupPending && !reviewState.tierWaitExpired {
            // Public references commonly arrive together on the first offer. Give them a
            // brief chance to finish without making ChatGPT wait for an unavailable site.
            if reviewState.tierWaitTask == nil {
                reviewState.tierWaitTask = Task { [weak self] in
                    do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
                    guard let self else { return }
                    reviewState.tierWaitTask = nil
                    reviewState.tierWaitExpired = true
                    requestAutomaticReview()
                }
            }
            return
        }
        if !augmentTierLookupPending { resetTierWait() }
        if (3...4).contains(sample.offeredAugmentIDs.count) {
            let decision = offerDecision(for: sample)
            guard hasExpectedOfferCount, decision.cards.count == sample.offeredAugmentIDs.count,
                  !aiComparisonIncomplete, !data.isAwaitingFirstKit(sample.championKey),
                  Date().timeIntervalSince(reviewState.requestedOffers[decision] ?? .distantPast) >= 30 else { return }
            requestAI()
        } else if !augmentOnlyAI, sample.offeredAugmentIDs.isEmpty {
            let newPick = sample.heldSelectionConfirmed && !Set(sample.heldAugmentIDs).isSubset(of: reviewState.lastRequestedHeld)
            if newPick || Date().timeIntervalSince(reviewState.lastAIRequest) >= 30 { requestAI() }
        }
    }

    func resetTierWait() {
        reviewState.tierWaitTask?.cancel()
        reviewState.tierWaitTask = nil
        reviewState.tierWaitExpired = false
    }

    func invalidateAI() {
        let hadAI = aiReview != nil
        let wasReviewing = reviewState.aiTask != nil
        reviewState.generation = UUID(); reviewState.aiTask?.cancel(); reviewState.aiTask = nil; aiReview = nil
        aiComparisonIncomplete = false
        if (wasReviewing || hadAI), account?.planUsageEnabled == true {
            aiStatus = "Match state changed · waiting for a fresh review"
        }
        if hadAI { refreshOverlayPlan() }
    }

    func reviewInput(for snapshot: MayhemContext, analysis local: MayhemAnalysis) throws -> SubscriptionReviewInput {
        let sample = MayhemReviewPrivacy.project(snapshot, catalog: data.catalog)
        let allowed = MayhemCoachEngine.allowedItemIDs(context: sample, catalog: data.catalog)
        var facts = data.catalog
        facts.source = "Game catalog"
        facts.patch = MayhemReviewPrivacy.patch(facts.patch)
        let playerEquipment = Set(allowed + sample.ownedItemIDs)
        let visibleItems = Set(sample.ownedItemIDs + sample.enemies.flatMap(\.items) + sample.allies.flatMap(\.items))
        facts.items = facts.items.filter { allowed.contains($0.key) || visibleItems.contains($0.key) }
        let championKeys = Set([sample.championKey] + sample.allies.map(\.championKey) + sample.enemies.map(\.championKey))
        facts.champions = facts.champions.filter { championKeys.contains($0.key) }
        // Other champions' full kit prose is already in effect. Only the player
        // needs the extra slot-indexed copy to evaluate a bound ability augment.
        for key in championKeys where key != sample.championKey { facts.champions[key]?.basicAbilities = nil }
        facts.augments = facts.augments.filter { sample.heldAugmentIDs.contains($0.key) || sample.offeredAugmentIDs.contains($0.key) }
        struct CuratedItemHint: Encodable {
            let augmentID: Int
            let itemIDs: [Int]
            let avoid: String?
            let note: String?
        }
        struct Payload: Encodable {
            let reviewScope: String
            let context: MayhemContext
            let catalog: MayhemCatalog
            let augmentTiers: [MayhemCardTierComparison]
            var localMatchEvidence: MayhemLocalMatchEvidence?
            var localMatchEvidenceCoverage: String
            var curatedAugmentItemGuide: [CuratedItemHint]?
            let guidePatch: String?
            let orderedChampionBuilds: [[Int]]
            let buildSampleCounts: [Int]
            let ownedEquipmentProjection: MayhemProjectedStats?
            let derivedEquipmentStats: [Int: [String: Double]]
            let marginalEquipmentStats: [Int: [String: Double]]
        }
        let conversion = MayhemStatConversion.active(in: sample, catalog: facts)
        var projections: [Int: [String: Double]] = [:]
        if let conversion {
            for item in facts.items.values where playerEquipment.contains(item.id) {
                let ad = item.stats["FlatPhysicalDamageMod", default: 0]
                let ap = item.stats["FlatMagicDamageMod", default: 0]
                guard ad > 0 || ap > 0 else { continue }
                let projected = conversion.project(bonusAD: ad, abilityPower: ap)
                projections[item.id] = ["effectiveBonusAD": (projected.bonusAD * 100).rounded() / 100,
                                        "effectiveAP": (projected.abilityPower * 100).rounded() / 100]
            }
        }
        let builds = championBuilds(for: sample).prefix(12)
        let rawRoutes = builds.map { $0.items.map(\.id) }
        let sourceCounts = Dictionary(zip(rawRoutes, builds.map(\.games)), uniquingKeysWith: max)
        let guides = MayhemCoachEngine.purchaseGuides(rawRoutes, sampleCounts: sourceCounts, context: sample, catalog: data.catalog)
        let hasRules = sample.heldSelectionConfirmed && sample.heldAugmentIDs.contains {
            !(facts.augments[$0]?.statRules ?? []).isEmpty || facts.augments[$0]?.attackAPRatio != nil
        }
        var derived: [Int: [String: Double]] = [:]
        if hasRules {
            for item in facts.items.values where playerEquipment.contains(item.id) {
                let result = MayhemStatProjection.item(item, context: sample, catalog: facts)
                let stats = ["attackSpeedPercent": result.attackSpeedPercent, "abilityHaste": result.abilityHaste,
                    "movementSpeedFlat": result.movementSpeedFlat, "movementSpeedPercent": result.movementSpeedPercent,
                    "attackPhysicalDamageFromAP": result.attackPhysicalDamageFromAP]
                    .filter { $0.value != 0 }.mapValues { ($0 * 100).rounded() / 100 }
                if !stats.isEmpty || result.consumesAttackSpeed && item.stats["PercentAttackSpeedMod", default: 0] > 0 {
                    derived[item.id] = stats
                }
            }
        }
        let cardsOnly = augmentOnlyAI && (3...4).contains(sample.offeredAugmentIDs.count)
        let proposed = local.itemRoutes.first?.itemIDs ?? guides.routes.first ?? []
        let evidence = activeMatchStats?.evidence(for: sample, catalog: data.catalog,
                                                   candidateItemIDs: allowed, proposedItemIDs: proposed)
        let activeAugmentIDs = Set(sample.heldAugmentIDs + sample.offeredAugmentIDs).sorted()
        let curatedHints: [CuratedItemHint] = activeAugmentIDs.compactMap { id in
            guard let entry = itemGuide.entry(for: id, catalog: data.catalog, context: sample) else { return nil }
            let relevant = entry.items.filter { playerEquipment.contains($0) }
            guard !relevant.isEmpty || entry.avoid != nil || entry.tip != nil else { return nil }
            return CuratedItemHint(augmentID: id, itemIDs: relevant, avoid: entry.avoid, note: entry.tip)
        }
        var scenario = Payload(reviewScope: cardsOnly ? "offeredAugmentsOnly" : "buildAndAugments",
                               context: sample, catalog: facts, augmentTiers: tierComparisons(for: sample), localMatchEvidence: evidence,
                               localMatchEvidenceCoverage: evidence == nil ? "unavailable" : "matchedRows",
                               curatedAugmentItemGuide: curatedHints.isEmpty ? nil : curatedHints,
                               guidePatch: guides.routes.isEmpty ? nil : MayhemReviewPrivacy.patch(guide.patch),
                               orderedChampionBuilds: guides.routes, buildSampleCounts: guides.routes.map { guides.sampleCounts[$0] ?? 0 },
                               ownedEquipmentProjection: hasRules ? MayhemStatProjection.owned(context: sample, catalog: facts) : nil,
                               derivedEquipmentStats: derived, marginalEquipmentStats: projections)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        var scenarioBytes = try encoder.encode(scenario)
        let limit = SubscriptionReviewInput.maximumScenarioBytes
        if var reduced = evidence, scenarioBytes.count > limit {
            // Keep the champion and confirmed-pair evidence ahead of speculative shop synergies.
            for selection in [MayhemLocalMatchEvidence.Item.Selection.frequentlyObservedEligible, .proposedRoute, .owned] {
                let previousCount = reduced.augmentItems.count
                reduced.omitItems(selection)
                if reduced.augmentItems.count == previousCount { continue }
                scenario.localMatchEvidence = reduced
                scenario.localMatchEvidenceCoverage = "trimmed"
                scenarioBytes = try encoder.encode(scenario)
                if scenarioBytes.count <= limit { break }
            }
            if scenarioBytes.count > limit, !reduced.augmentPairs.isEmpty, !reduced.championAugments.isEmpty {
                reduced.omitPairs()
                scenario.localMatchEvidence = reduced
                scenario.localMatchEvidenceCoverage = "trimmed"
                scenarioBytes = try encoder.encode(scenario)
            }
            if scenarioBytes.count > limit || (reduced.championAugments.isEmpty && reduced.augmentPairs.isEmpty && reduced.augmentItems.isEmpty) {
                scenario.localMatchEvidence = nil
                scenario.localMatchEvidenceCoverage = "sizeLimit"
                scenarioBytes = try encoder.encode(scenario)
            }
        }
        guard scenarioBytes.count <= limit else { throw SubscriptionAIError(.invalidInput) }
        return SubscriptionReviewInput(scenarioJSON: String(decoding: scenarioBytes, as: UTF8.self),
            baseAnalysisJSON: String(decoding: try encoder.encode(MayhemReviewBaseline(local)), as: UTF8.self),
            offeredChoiceIDs: sample.offeredAugmentIDs.map(String.init), allowedItemIDs: cardsOnly ? [] : allowed.map(String.init))
    }

    @discardableResult func requestAI() -> Bool {
        guard canAskAI, let sample = context, let local = analysis, reviewState.aiTask == nil,
              isPreview || isLive else { return false }
        let token = reviewState.generation
        let patch = data.catalog.patch
        let decision = offerDecision(for: sample)
        let input: SubscriptionReviewInput
        do { input = try reviewInput(for: sample, analysis: local) }
        catch { aiStatus = "Could not prepare the match data for AI review"; return false }
        if coaching.liveTask != nil { cancelLiveTip() }
        let model = selectedModel
        reviewState.lastAIRequest = Date(); aiStatus = "AI is considering both teams, inventory and augments…"
        if sample.heldSelectionConfirmed { reviewState.lastRequestedHeld = Set(sample.heldAugmentIDs) }
        if (3...4).contains(sample.offeredAugmentIDs.count) {
            reviewState.requestedOffers[decision] = reviewState.lastAIRequest
        }
        reviewState.aiTask = Task {
            defer { if reviewState.generation == token { reviewState.aiTask = nil } }
            do {
                let result = try await reviewSnapshot(input, model)
                try Task.checkCancellation()
                guard reviewState.generation == token, data.loaded, data.catalog.patch == patch, isPreview || isLive else { return }
                if let preferred = result.alternatives.first(where: { $0.assessment == .preferred }),
                   local.augmentAdvice.contains(where: { String($0.id) == preferred.choiceID && $0.triggerBlocked == true }) {
                    throw SubscriptionAIError(.invalidResponse)
                }
                var current = context ?? sample
                if isPreview { current.capturedAt = Date() }
                let checked = result.filteringItemRoutes { route in
                    let ids = route.itemIDs.compactMap(Int.init)
                    return ids.count == route.itemIDs.count && MayhemCoachEngine.validateRoute(itemIDs: ids, context: current, catalog: data.catalog)
                }
                aiReview = checked
                aiComparisonIncomplete = false
                refreshOverlayPlan()
                aiStatus = "AI updated · \(Date().formatted(date: .omitted, time: .shortened))"
                if checked.itemRoutes.count < result.itemRoutes.count { aiStatus += " · incompatible item routes excluded" }
            } catch is CancellationError { }
            catch {
                if reviewState.generation == token {
                    if !sample.offeredAugmentIDs.isEmpty,
                       let error = error as? SubscriptionAIError,
                       error.reason == .incomplete || error.reason == .invalidResponse {
                        aiComparisonIncomplete = true
                        aiReview = nil
                        refreshOverlayPlan()
                    }
                    let issue = error as? SubscriptionAIError
                    if handleExpiredSession(issue) { return }
                    if issue?.reason == .usageLimit { pauseForLimit() }
                    if issue?.reason == .busy {
                        // A reroll may reach the client as the previous stream is unwinding.
                        reviewState.requestedOffers[decision] = nil
                        reviewState.lastAIRequest = .distantPast
                    }
                    aiStatus = issue?.localizedDescription ?? "Review unavailable"
                }
            }
        }
        return true
    }
}
