import Foundation
import MayhemLiveCore

/// The live plan stays fixed. Each counterfactual gets an independent copy
/// of the same inventory, known held cards and route evidence.
public struct MayhemPivots: Equatable {
    public struct Diff: Equatable {
        public let before: [Int]
        public let after: [Int]
        public let label: String
        public let deltaGold: Int
        public let strandedGold: Int
        public func itemLabel(intent: MayhemBuildIntent) -> String {
            intent == .auto ? label : label.replacingOccurrences(of: "PIVOT", with: "BUILD")
        }
        public var added: [Int] { after.filter { !before.contains($0) } }
        public var removed: [Int] { before.filter { !after.contains($0) } }

        public static func compare(_ before: [Int], _ after: [Int], catalog: MayhemCatalog, owned: [Int] = []) -> Self? {
            guard !before.isEmpty, !after.isEmpty, before != after else { return nil }
            let additions = after.filter { !before.contains($0) }
            let promoted = after.enumerated().first { index, id in
                guard let oldIndex = before.firstIndex(of: id) else { return false }
                return oldIndex > index
            }
            // Lead with a genuine new core item, then a boot change or reorder.
            let new = additions.first { catalog.items[$0]?.isBoot == false } ?? additions.first
            guard let id = new ?? promoted?.element, let item = catalog.items[id], item.isMayhemShopVerified else { return nil }
            let change = new == nil ? "PIVOT ↑ " : "PIVOT → +"
            let old = before.lazy.compactMap { catalog.items[$0] }.first { !$0.isBoot }
            let next = after.lazy.compactMap { catalog.items[$0] }.first { !$0.isBoot }
            var delta = 0, stranded = 0
            var suffix = ""
            if let old, let next, old.id != next.id, next.totalCost > 0,
               let staying = MayhemCoachEngine.completionCost(item: old, owned: owned, catalog: catalog) {
                let recipe = MayhemCoachEngine.applyRecipe(next, owned: owned, catalog: catalog)
                delta = max(0, next.totalCost - recipe.credit) - staying
                stranded = recipe.remaining.compactMap { catalog.items[$0] }
                    .filter { !$0.isFinished && !$0.isBoot && $0.occupiesBuildSlot && $0.occupiesInventorySlot }
                    .reduce(0) { $0 + max(0, $1.totalCost) }
                // Never add stranded gold to the delta; lost recipe credit
                // is already reflected in the price of the next spike.
                if delta >= 250 { suffix = " · +\(delta)g" }
                else if stranded >= 250 && delta > 0 { suffix = " · strands \(stranded)g" }
            }
            return .init(before: before, after: after, label: change + item.name + suffix,
                         deltaGold: delta, strandedGold: stranded)
        }
    }

    public struct Target: Equatable, Identifiable {
        public let id: Int
        public let name: String
        public let reason: String

        public init(id: Int, name: String, reason: String) {
            self.id = id
            self.name = name
            self.reason = reason
        }

        public var compactName: String {
            if MayhemAugmentSemantics.resolve(name: name, matching: .exact) == .upgradeSwordOfBlossomingDawn { return "↑ Blossoming Dawn" }
            guard name.hasPrefix("Upgrade ") else { return name }
            return "↑ " + name.dropFirst("Upgrade ".count)
        }
    }

    public private(set) var diffs: [Int: Diff]
    public private(set) var hunt: [Target]
    private var routeKey: String?
    private var ranked: [Target] = []
    private var simulated: Set<Int> = []
    private var baseline: [Int] = []

    public init(diffs: [Int: Diff] = [:], hunt: [Target] = []) {
        self.diffs = diffs
        self.hunt = hunt
    }

    // An asynchronous plan may change the displayed baseline without
    // changing the offered hand. Never present a diff against a hidden route.
    public mutating func rebase(on future: [Int], catalog: MayhemCatalog, owned: [Int]) {
        guard future != baseline else { return }
        diffs = diffs.compactMapValues { Diff.compare(future, $0.after, catalog: catalog, owned: owned) }
        baseline = future
        routeKey = nil
    }

    public typealias Hints = (map: [Int: [Int]], chooseOne: Set<Int>)
    public typealias Synergy = (Int) -> MayhemAegisRating.SynergySignal?

    /// The name only requests a simulation when a guide row is absent.
    /// The planner must still produce a verified change to display anything.
    static func shouldSimulate(_ card: MayhemAugment, hints: Hints) -> Bool {
        if card.statConversion != nil || card.statRules?.isEmpty == false || card.attackAPRatio != nil ||
            card.linkedItemIDs?.isEmpty == false || hints.map[card.id]?.isEmpty == false { return true }
        return MayhemAugmentSemantics.hasTrait(.simulatesPivot, name: card.name, matching: .letters)
    }

    public static func make(context: MayhemContext, catalog: MayhemCatalog, analysis: MayhemAnalysis,
                     routes: [[Int]], counts: [[Int]: Int], hints: Hints, priors: MayhemMetaPriors?,
                     baseline: [Int]? = nil, routeKey: String? = nil, previous: Self? = nil,
                     synergy: Synergy, now: Date = Date()) -> Self {
        let age = now.timeIntervalSince(context.capturedAt)
        guard analysis.confidence != "Unavailable", (-5...8).contains(age),
              !context.offeredAugmentIDs.isEmpty || context.heldSelectionConfirmed else { return .init() }
        var result = Self()
        result.baseline = baseline ?? analysis.itemRoutes.first?.itemIDs ?? []
        result.routeKey = routeKey
        // The store's route key includes catalog revision, build evidence,
        // inventory and game-state fingerprint, but excludes the offered IDs.
        let reuse = routeKey != nil && previous?.routeKey == routeKey && previous?.baseline == result.baseline
        let held = context.heldSelectionConfirmed ? Set(context.heldAugmentIDs) : []
        if (1...3).contains(held.count) {
            if reuse, let previous {
                result.ranked = previous.ranked
            } else {
                result.ranked = targets(context: context, catalog: catalog, held: held, hints: hints,
                                        priors: priors, analysis: analysis, synergy: synergy, now: now)
            }
            result.hunt = Array(result.ranked.lazy.filter { !context.offeredAugmentIDs.contains($0.id) }.prefix(4))
        }
        guard !result.baseline.isEmpty, !context.offeredAugmentIDs.isEmpty else { return result }
        let rates = priors?.empiricalItemPickRates(for: context.championKey) ?? [:]
        for choice in analysis.augmentAdvice where choice.eligible && choice.triggerBlocked != true {
            let id = choice.id
            guard context.offeredAugmentIDs.contains(id), !held.contains(id),
                  let card = catalog.augments[id], card.id == id,
                  shouldSimulate(card, hints: hints),
                  MayhemCompAugmentFit.championWarning(card, championKey: context.championKey) == nil,
                  synergy(id)?.isAntiSynergy != true else { continue }
            result.simulated.insert(id)
            if reuse, let previous, previous.simulated.contains(id) {
                result.diffs[id] = previous.diffs[id]
                continue
            }
            var projected = context
            projected.offeredAugmentIDs = []
            projected.heldAugmentIDs = (context.heldSelectionConfirmed ? context.heldAugmentIDs : []) + [id]
            projected.heldSelectionConfirmed = true
            if projected.heldAugmentCoverage == .unknown { projected.heldAugmentCoverage = .partial }
            guard supportsConversion(card, projected: projected, catalog: catalog) else { continue }
            let plan = MayhemCoachEngine.analyze(context: projected, catalog: catalog, routeCandidates: routes,
                routeSampleCounts: counts, empiricalItemPickRates: rates, curatedSynergyItems: hints.map,
                chooseOneAugmentIDs: hints.chooseOne, now: now)
            guard let after = plan.itemRoutes.first?.itemIDs,
                  MayhemCoachEngine.validateRoute(itemIDs: after, context: projected, catalog: catalog, now: now) else { continue }
            result.diffs[id] = Diff.compare(result.baseline, after, catalog: catalog, owned: context.ownedItemIDs)
        }
        return result
    }

    private static func supportsConversion(_ card: MayhemAugment, projected: MayhemContext, catalog: MayhemCatalog) -> Bool {
        guard card.statConversion != nil || MayhemAugmentSemantics.conversionIDs.contains(card.id) ||
              card.tags.contains(.convertsADToAP) || card.tags.contains(.convertsAPToAD) else { return true }
        guard let conversion = card.statConversion, conversion.rate.isFinite, conversion.rate > 0 else { return false }
        return MayhemStatConversion.active(in: projected, catalog: catalog) == conversion
    }

    private static func targets(context: MayhemContext, catalog: MayhemCatalog, held: Set<Int>, hints: Hints,
                                priors: MayhemMetaPriors?, analysis: MayhemAnalysis, synergy: Synergy, now: Date) -> [Target] {
        let intent = context.buildIntent.effective(in: context, catalog: catalog)
        let heldItems = Set(held.flatMap { hints.map[$0] ?? [] })
        let heldTags = Set(held.flatMap { catalog.augments[$0]?.tags ?? [] })
        let championKey = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let slot = MayhemMetaPriors.slot(level: context.level, heldCount: held.count, minimum: 2)
        var candidates: [(target: Target, value: Double)] = []
        for (id, card) in catalog.augments {
            guard card.id == id, !held.contains(id), !MayhemAugmentSemantics.empowerments.keys.contains(id),
                  priors?.canHunt(card, championKey: championKey, slot: slot) != false,
                  MayhemCompAugmentFit.championWarning(card, championKey: context.championKey) == nil else { continue }
            let curated = synergy(id)
            guard curated?.isAntiSynergy != true else { continue }
            let pairs = held.compactMap { partner -> (id: Int, value: Double)? in
                guard curated?.partnerIDs.contains(partner) != true,
                      let priors, let heldCard = catalog.augments[partner], priors.matches(heldCard),
                      let pair = priors.pairSignal(firstID: id, secondID: partner) else { return nil }
                return (partner, Double(pair.points))
            }.sorted { $0.value == $1.value ? $0.id < $1.id : $0.value > $1.value }
            guard pairs.allSatisfy({ $0.value > -2.5 }) else { continue }
            let estimate = priors?.empiricalAugmentDelta(for: id, championKey: championKey, minimumGames: 100)
            let champion = estimate?.delta ?? 0
            guard champion.isFinite, champion > -3 || (estimate?.games ?? 0) < 100 else { continue }
            let sharedItems = heldItems.intersection(hints.map[id] ?? []).filter { itemID in
                guard let item = catalog.items[itemID] else { return false }
                return context.ownedItemIDs.contains(itemID) ||
                    (item.isMayhemShopVerified && item.purchasable &&
                     MayhemPurchasePolicy.permitsForm(item, champion: catalog.champions[championKey], level: context.level))
            }
            let strongest = pairs.first?.value ?? 0
            let reason: String
            if let partner = curated?.positivePartner {
                reason = "Pairs with \(partner)"
            } else if let hit = pairs.first, hit.value > 0, let partner = catalog.augments[hit.id] {
                reason = "Pairs with \(partner.name)"
            } else if let key = sharedItems.sorted().first, let item = catalog.items[key], champion >= 0 {
                reason = "Shared build · \(item.name)"
            } else if champion >= 1.5, !heldTags.isDisjoint(with: card.tags) {
                reason = "Kit fit · \(context.championName)"
            } else {
                continue
            }
            var projected = context
            projected.heldAugmentIDs.append(id)
            guard supportsConversion(card, projected: projected, catalog: catalog) else { continue }
            // Never double-count a curated pair and the same empirical hit.
            // Additional partners have diminishing returns. Weak shared-build
            // fallbacks are only used to fill open slots after proven pairs.
            let curatedPoints = Double(curated?.delta ?? 0)
            let pair = max(curatedPoints, strongest)
            let secondary = max(min(curatedPoints, strongest), pairs.dropFirst().first?.value ?? 0) * 0.5
            let timing = priors?.slotTimingSignal(for: id, slot: slot)?.scoreDelta ?? 0
            let value = max(0, pair) * 2 + secondary + min(6, max(-6, champion * 1.5)) +
                Double(timing) * 0.5 + Double(min(2, sharedItems.count)) - (pair > 0 ? 0 : 20)
            candidates.append((.init(id: id, name: card.name, reason: reason), value + Double(intent.adjustment(for: card))))
        }
        candidates.sort { $0.value == $1.value ? $0.target.id < $1.target.id : $0.value > $1.value }
        // Four visible targets plus four possible exclusions after a reroll.
        // Reuse the current plan while checking unavailable triggers and kit
        // conflicts through the real offer engine, in legal batches of four.
        var result: [Target] = []
        for offset in stride(from: 0, to: candidates.count, by: 8) {
            let batch = candidates.dropFirst(offset).prefix(8).map(\.target)
            let hands = stride(from: 0, to: batch.count, by: 4).map { index in
                batch.dropFirst(index).prefix(4).map(\.id)
            }
            let checks = MayhemCoachEngine.analyzeOfferSets(context: context, catalog: catalog, offerSets: hands,
                curatedSynergyItems: hints.map, reusedRoutes: analysis.itemRoutes, now: now)
            let eligible = Set(checks.flatMap(\.augmentAdvice).filter {
                $0.eligible && $0.triggerBlocked != true && $0.score >= 0
            }.map(\.id))
            result += batch.filter { eligible.contains($0.id) }
            if result.count >= 8 { break }
        }
        return Array(result.prefix(8))
    }
}
