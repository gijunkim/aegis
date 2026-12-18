import Foundation
import MayhemLiveCore

/// Preview a clean inventory for the current lock-in. The recommended bench
/// pick can differ and must never supply the player's plan.
public struct MayhemDraftGameplan: Equatable, Sendable {
    public init(champion: String, intent: MayhemBuildIntent, patch: String?, core: [Core], hunt: [Hunt]) {
        self.champion = champion
        self.intent = intent
        self.patch = patch
        self.core = core
        self.hunt = hunt
    }

    public struct Core: Identifiable, Equatable, Sendable {
        public init(id: Int, name: String) {
            self.id = id
            self.name = name
        }

        public let id: Int
        public let name: String
    }
    public struct Hunt: Identifiable, Equatable, Sendable {
        public init(id: Int, name: String, rarity: String?, icon: URL?) {
            self.id = id
            self.name = name
            self.rarity = rarity
            self.icon = icon
        }

        public let id: Int
        public let name: String
        public let rarity: String?
        public let icon: URL?
    }
    public let champion: String
    public let intent: MayhemBuildIntent
    public let patch: String?
    public let core: [Core]
    public let hunt: [Hunt]
}

extension MayhemChampSelectAdvisor {
    public static func gameplan(key: String, intent: MayhemBuildIntent, catalog: MayhemCatalog,
                         icons: [MayhemAugmentIcon], routes: [[Int]], counts: [[Int]: Int],
                         priors: MayhemMetaPriors?, hints: MayhemPivots.Hints) -> MayhemDraftGameplan? {
        guard let kit = catalog.champions[key] else { return nil }
        let state = MayhemContext(championKey: key, championName: kit.name, level: 3, buildIntent: intent)
        let matched = priors?.matches(patch: catalog.patch) == true ? priors : nil
        let analysis = MayhemCoachEngine.analyze(context: state, catalog: catalog, routeCandidates: routes,
            routeSampleCounts: counts, empiricalItemPickRates: matched?.empiricalItemPickRates(for: key) ?? [:],
            curatedSynergyItems: hints.map, chooseOneAugmentIDs: hints.chooseOne, now: state.capturedAt)
        guard let route = analysis.itemRoutes.first, MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs,
            context: state, catalog: catalog, now: state.capturedAt) else { return nil }
        let core = route.itemIDs.compactMap { id -> MayhemDraftGameplan.Core? in
            guard let item = catalog.items[id], item.isFinished, item.occupiesBuildSlot,
                  item.isMayhemShopVerified, item.purchasable, !item.isBoot else { return nil }
            return .init(id: id, name: item.name)
        }.prefix(3)
        let ids = Set(core.map(\.id))
        // Rank first-slot candidates using observed champion lift, timing, the
        // actual opening and the plan's opening affinities.
        var ranked: [(id: Int, score: Double)] = []
        for (id, card) in catalog.augments {
            guard id == card.id, !card.name.isEmpty, !MayhemAugmentSemantics.empowerments.keys.contains(id),
                  matched?.canHunt(card, championKey: key, slot: 1) != false,
                  MayhemCompAugmentFit.championWarning(card, championKey: key) == nil else { continue }
            let lift = matched?.empiricalAugmentDelta(for: id, championKey: key, minimumGames: 100)?.delta
            let shared = ids.intersection(hints.map[id] ?? []).count
            let fit = MayhemAugmentSemantics.adjustment(for: card, intent: intent, live: false)
            let kitFit = Set(card.tags).intersection(kit.tags).count
            guard (lift ?? 0) >= -2.5, lift != nil || shared > 0 || fit > 0 || kitFit > 0 else { continue }
            let early = matched?.slotTimingSignal(for: id, slot: 1)?.scoreDelta ?? 0
            let score = min(6, lift ?? 0) + Double(fit) + Double(min(2, shared)) * 1.5
                + Double(min(2, kitFit) + early) * 0.6
            guard score > 0 else { continue }
            ranked.append((id, score))
        }
        ranked.sort { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
        // Check prerequisite blocks in normal hands. Never manufacture an
        // offer, a held card or a compatible icon for an absent catalog entry.
        var chase: [MayhemDraftGameplan.Hunt] = []
        let family = catalog.patch?.split(separator: ".").prefix(2).joined(separator: ".")
        for offset in stride(from: 0, to: ranked.count, by: 8) {
            let batch = ranked.dropFirst(offset).prefix(8).map(\.id)
            let hands = stride(from: 0, to: batch.count, by: 4).map { Array(batch.dropFirst($0).prefix(4)) }
            let checks = MayhemCoachEngine.analyzeOfferSets(context: state, catalog: catalog, offerSets: hands,
                curatedSynergyItems: hints.map, reusedRoutes: analysis.itemRoutes, now: state.capturedAt)
            let eligible = Set(checks.flatMap(\.augmentAdvice).filter {
                $0.eligible && $0.triggerBlocked != true && $0.score >= 0
            }.map(\.id))
            for id in batch where eligible.contains(id) {
                guard let card = catalog.augments[id] else { continue }
                let art = icons.first { $0.id == id && $0.url.pathComponents.dropFirst().first == family }?.url
                chase.append(.init(id: id, name: card.name, rarity: card.rarity, icon: art))
                if chase.count == 4 { break }
            }
            if chase.count == 4 { break }
        }
        return .init(champion: kit.name, intent: intent, patch: catalog.patch, core: Array(core), hunt: chase)
    }
}
