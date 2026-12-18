import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

/// The fast run exercises different kit types. The offline catalog run
/// repeats every hand on every kit, including deliberately bad conversions.
struct MayhemRosterPivotTests {
    @Test func crossKitPivotsUseOnlyTheHeldEconomy() throws {
        var data = try OfflineDecisionAuditTests.catalog()
        let extended = getenv("AEGIS_CATALOG") != nil
        let keys = extended ? data.champions.keys.sorted() : ["jinx", "shen", "karthus", "sona", "pantheon", "kayle"]
        if !extended {
            data.augments[1205] = .init(id: 1205, name: "ADAPt", tags: [.convertsADToAP],
                statConversion: .init(direction: .bonusADToAP, rate: 1 / 0.6, destinationAmp: 0.15))
            data.augments[1206] = .init(id: 1206, name: "escAPADe", tags: [.convertsAPToAD],
                statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
            data.augments[1129]?.attackAPRatio = 0.75
            for id in [1054, 1058, 1225] {
                data.augments[id] = .init(id: id, name: try #require(MayhemMetaPriors.bundled.name(for: id)))
            }
        }
        try #require(data.augments[1206]?.statConversion?.direction == .apToBonusAD)
        try #require(data.augments[1205]?.statConversion?.direction == .bonusADToAP)
        try #require((data.augments[1129]?.attackAPRatio ?? 0) > 0)
        let priors = MayhemMetaPriors.bundled, guide = MayhemAugmentItemGuide.bundled
        let hints = (map: guide.plannerSynergyMap(catalog: data), chooseOne: guide.chooseOneAugmentIDs(catalog: data))
        let hands: [(held: [Int], offered: [Int], gear: [Int])] = [
            ([1206], [1129, 1205, 1058, 1225], [6692]),
            ([1205, 1054], [1129, 1206, 1180], [3115]),
            ([1225, 1058], [1054, 1129, 1205, 1206], [3153, 3124]),
            ([1129, 1054, 1205], [1058, 1180, 1225], [3115, 3089])
        ]
        var states = 0, routes = 0, previews = 0, conflicts = 0, disagreements = 0, traps = 0, gaps = 0
        for key in keys {
            let champion = try #require(data.champions[key])
            let candidates = priors.empiricalBuilds(for: key)
            let builds = candidates.map(\.items)
            let counts = Dictionary(candidates.map { ($0.items, $0.games) }, uniquingKeysWith: max)
            let rates = priors.empiricalItemPickRates(for: key)
            let foes = ["jinx", "soraka", "mordekaiser", "karma", "lux", "vladimir"].filter { $0 != key }.prefix(5)
            let enemies = foes.enumerated().map { i, name in
                MayhemPlayer(championKey: name, name: name, level: 14,
                    items: i == 0 ? [3031, 3085, 3036] : [3111], kills: i == 0 ? 15 : 2)
            }
            func plan(_ sample: MayhemContext) -> MayhemAnalysis {
                MayhemCoachEngine.analyze(context: sample, catalog: data, routeCandidates: builds, routeSampleCounts: counts,
                    empiricalItemPickRates: rates, curatedSynergyItems: hints.map,
                    chooseOneAugmentIDs: hints.chooseOne, now: sample.capturedAt)
            }
            for hand in hands {
                let c = MayhemContext(championKey: key, championName: champion.name, gold: 1450, level: 14, gameTime: 715,
                    enemies: enemies, ownedItemIDs: hand.gear, heldAugmentIDs: hand.held,
                    offeredAugmentIDs: hand.offered, heldSelectionConfirmed: true)
                let analysis = plan(c)
                states += 1
                let before = analysis.itemRoutes.first?.itemIDs ?? []
                if before.isEmpty { gaps += 1 }
                for route in analysis.itemRoutes {
                    routes += 1
                    if !MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs, context: c, catalog: data, now: c.capturedAt) ||
                        !Set(route.itemIDs).isDisjoint(with: hand.gear) { conflicts += 1 }
                }
                let result = MayhemPivots.make(context: c, catalog: data, analysis: analysis, routes: builds, counts: counts,
                    hints: hints, priors: priors, synergy: { _ in nil }, now: c.capturedAt)
                if !Set(result.hunt.map(\.id)).isDisjoint(with: hand.held + hand.offered) { conflicts += 1 }
                if hand.held.contains(1206), hand.offered.contains(1129) {
                    if analysis.augmentAdvice.first(where: { $0.id == 1129 })?.triggerBlocked != true ||
                        result.diffs[1129] != nil { traps += 1 }
                }
                for (id, change) in result.diffs {
                    previews += 1
                    var chosen = c
                    chosen.offeredAugmentIDs = []
                    chosen.heldAugmentIDs.append(id)
                    let conversionCount = chosen.heldAugmentIDs.compactMap { data.augments[$0]?.statConversion }.count
                    if conversionCount > 1 || !hand.offered.contains(id) || !Set(change.added).isDisjoint(with: hand.gear) ||
                       !MayhemCoachEngine.validateRoute(itemIDs: change.after, context: chosen, catalog: data, now: c.capturedAt) {
                        conflicts += 1
                    }
                    let after = plan(chosen).itemRoutes.first?.itemIDs ?? []
                    if change != MayhemPivots.Diff.compare(before, after, catalog: data) { disagreements += 1 }
                }
            }
        }
        print("ROSTER AUDIT", keys.count, states, routes, previews, "conflicts", conflicts,
              "mismatches", disagreements, "AP traps", traps, "gaps", gaps)
        #expect(states == keys.count * hands.count && routes >= states && previews > 0)
        #expect(conflicts == 0 && disagreements == 0 && traps == 0 && gaps == 0)
    }
}
