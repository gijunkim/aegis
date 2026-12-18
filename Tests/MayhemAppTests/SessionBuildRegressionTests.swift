import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct SessionBuildRegressionTests {
    private let guide = MayhemAugmentItemGuide.bundled
    private let priors = MayhemMetaPriors.bundled

    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        for id in [3081, 1034, 1088, 1206, 3018, 1029, 1051, 1118, 3004] {
            let entry = try #require(guide.entries[id])
            data.augments[id] = .init(id: id, name: entry.name)
        }
        data.augments[1029] = .init(id: 1029, name: "Ethereal Weapon", effect: "Abilities apply On-Hit effects.", tags: [.onHit], evidence: .inferred)
        data.augments[1051] = .init(id: 1051, name: "Light 'Em Up!", effect: "Every fourth attack deals magic damage.", tags: [.attack], evidence: .inferred)
        data.augments[1320] = .init(id: 1320, name: "Upgrade Collector", effect: "Upgrade The Collector.", evidence: .source)
        data.augments[1320]?.linkedItemIDs = [6676]
        return data
    }

    private func routes(_ state: MayhemContext, _ data: MayhemCatalog, firstGuide: [Int] = []) -> [[Int]] {
        let builds = priors.empiricalBuilds(for: state.championKey)
        let ordered = firstGuide.isEmpty ? builds.map(\.items) : [firstGuide] + builds.map(\.items)
        let counts = Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max)
        return MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: ordered,
            routeSampleCounts: counts, empiricalItemPickRates: priors.empiricalItemPickRates(for: state.championKey),
            curatedSynergyItems: guide.plannerSynergyMap(catalog: data),
            chooseOneAugmentIDs: guide.chooseOneAugmentIDs(catalog: data), now: state.capturedAt).itemRoutes.map(\.itemIDs)
    }

    @Test func kayleCommitsToAPBeforeTheFirstPurchaseAndFinishesSheenAfterEthereal() throws {
        let data = try catalog()
        let adGuide = [3153, 3124, 3302]
        var state = MayhemContext(championKey: "kayle", championName: "Kayle", gold: 150, level: 3, gameTime: 41,
            enemies: ["missfortune", "karthus", "masteryi", "jhin", "poppy"].map { .init(championKey: $0, name: $0) },
            heldAugmentIDs: [1051], heldSelectionConfirmed: true)
        // The first guide can be an AD route even though the shop purchases say otherwise.
        for inventory in [[1026, 1052], [1026, 1052, 2003], [1026, 1052, 2003, 1042]] {
            state.ownedItemIDs = inventory
            let path = try #require(routes(state, data, firstGuide: adGuide).first)
            #expect(path.first == 3115, "\(inventory) → \(path)")
            #expect(MayhemCoachEngine.validateRoute(itemIDs: path, context: state, catalog: data, now: state.capturedAt))
        }
        let sparse = MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: [adGuide],
            empiricalItemPickRates: priors.empiricalItemPickRates(for: state.championKey), now: state.capturedAt)
        let first = try #require(sparse.itemRoutes.first).itemIDs
        #expect(first.first == 3115, "\(first)")
        state.ownedItemIDs = [3115, 3057, 2003]
        state.heldAugmentIDs.append(1029)
        state.gameTime = 375
        state.level = 9
        state.gold = 2425
        state.enemies = [
            .init(championKey: "missfortune", name: "Miss Fortune", level: 9, items: [2503, 3147, 1052], kills: 2),
            .init(championKey: "karthus", name: "Karthus", level: 9, items: [2503, 3147], kills: 1),
            .init(championKey: "masteryi", name: "Master Yi", level: 8, items: [6676, 1043, 1053], kills: 4),
            .init(championKey: "jhin", name: "Jhin", level: 8, items: [6676, 3009, 1036, 1036, 2022], kills: 5),
            .init(championKey: "poppy", name: "Poppy", level: 8, items: [3084, 1001, 3070, 1028], kills: 1)
        ]
        let path = try #require(routes(state, data, firstGuide: adGuide).first)
        #expect(path.first == 2510, "\(path)")
        state.heldAugmentIDs = [1051]
        state.ownedItemIDs = [1053, 1037, 1042]
        #expect(routes(state, data, firstGuide: adGuide).first?.first == 3153)
    }

    @Test func nilahDefersInfinityEdgeUntilCritPenetrationAndKeepsOwnedPurchases() throws {
        let data = try catalog()
        var state = MayhemContext(championKey: "nilah", championName: "Nilah", gold: 180, level: 10, gameTime: 443,
            enemies: [
                .init(championKey: "brand", name: "Brand", items: [6653, 3070, 3020, 3802], kills: 3),
                .init(championKey: "singed", name: "Singed", items: [2508, 1001, 3147, 6657]),
                .init(championKey: "jhin", name: "Jhin", items: [6676, 3009, 3031], kills: 10),
                .init(championKey: "aphelios", name: "Aphelios", items: [3031, 1018, 1042, 1042], kills: 3),
                .init(championKey: "renata", name: "Renata", items: [3115, 3006])
            ], ownedItemIDs: [2517, 6676, 1042, 1001], heldAugmentIDs: [3081, 1320], heldSelectionConfirmed: true)
        for inventory in [[2517, 6676, 1042, 1001], [2517, 6676, 1042, 1001, 1038, 1018],
                          [2517, 6676, 3006, 1038, 1018], [2517, 6676, 3006, 1037, 1038, 1018]] {
            state.ownedItemIDs = inventory
            let plans = routes(state, data)
            let path = try #require(plans.first)
            #expect(path.first == 3036, "\(inventory) → \(plans)")
            #expect(path.contains(3031))
            for plan in plans {
                #expect(MayhemCoachEngine.validateRoute(itemIDs: plan, context: state, catalog: data, now: state.capturedAt))
            }
        }
        let card = try #require(guide.recommend(for: 3081, context: state, catalog: data))
        #expect(card.avoid == "Pen before IE")
        #expect(card.tip?.contains("Nilah") == true)
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3031], context: state, catalog: data, now: state.capturedAt))
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3036, 3031], context: state, catalog: data, now: state.capturedAt))
        state.ownedItemIDs = [2517, 6676, 3006, 3033]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3031], context: state, catalog: data, now: state.capturedAt))
        state.ownedItemIDs = [2517, 6676, 3006, 3031, 3036]
        state.gameTime = 935
        state.level = 17
        state.enemies = [
            .init(championKey: "brand", name: "Brand", level: 16, items: [6653, 3070, 3020, 3118, 4645, 3802], kills: 6),
            .init(championKey: "singed", name: "Singed", level: 18, items: [1052, 3742, 4401, 3111, 6653, 6657], kills: 5),
            .init(championKey: "jhin", name: "Jhin", level: 16, items: [6676, 3009, 3031, 3094, 3072, 3035], kills: 22),
            .init(championKey: "aphelios", name: "Aphelios", level: 16, items: [3031, 3085, 3006, 3087, 1018, 3134], kills: 3),
            .init(championKey: "renata", name: "Renata", level: 16, items: [3115, 3006, 3046, 3085, 1058, 1058], kills: 2)
        ]
        let late = try #require(routes(state, data).first)
        #expect(late == [6673], "\(late)")
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: late, context: state, catalog: data) == state.ownedItemIDs + [6673])
    }

    @Test func verifiedTrapsOverrideConflictingGuidesAndAIWithoutPenalizingUnrelatedCards() throws {
        var data = try catalog()
        var state = MayhemContext(championKey: "jinx", championName: "Jinx", level: 11, heldSelectionConfirmed: true)
        for (id, blocked) in [(3081, [3031]), (1034, [3814, 3102]), (1088, [3118]), (1206, [3003, 4633]), (3018, [3046]), (3004, [4004])] {
            state.heldAugmentIDs = [id]
            let plans = routes(state, data, firstGuide: blocked + [6676, 3036])
            #expect(!plans.isEmpty)
            #expect(Set(plans.joined()).isDisjoint(with: blocked))
            for item in blocked {
                #expect(!MayhemCoachEngine.validateRoute(itemIDs: [item], context: state, catalog: data))
            }
        }
        state.heldAugmentIDs = [3081]
        let card = try #require(guide.recommend(for: 3081, context: state, catalog: data))
        #expect(card.avoid == "Skip IE (trap)")
        let another = try #require(guide.recommend(for: 3018, context: state, catalog: data))
        #expect(!another.items.contains { $0.id == 3031 })
        state.heldSelectionConfirmed = false
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3031], context: state, catalog: data))
        state.heldSelectionConfirmed = true
        data.augments[3081]?.name = "Different card"
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3031], context: state, catalog: data))
        // No synergy for healing crits does not invalidate regular attack crits.
        state.heldAugmentIDs = [1118]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3031], context: state, catalog: data))
    }

    @Test func lateStackingIsFilteredBeforeGuideRankingAndAIValidationButAnOwnedTearCanFinish() throws {
        var data = try catalog()
        var normal = try #require(data.items[126697])
        normal.id = 6697
        data.items[6697] = normal
        var state = MayhemContext(championKey: "nilah", championName: "Nilah", level: 15, gameTime: 900,
            heldAugmentIDs: [3081], heldSelectionConfirmed: true)
        let expired = [126697, 6697, 3084, 6657, 3003, 3004, 3119, 2526]
        let plans = routes(state, data, firstGuide: [126697, 6697, 6676])
        #expect(!plans.isEmpty)
        #expect(Set(plans.joined()).isDisjoint(with: expired))
        for id in expired { #expect(!MayhemCoachEngine.validateRoute(itemIDs: [id], context: state, catalog: data)) }
        let card = try #require(guide.recommend(for: 3081, context: state, catalog: data, plannedItemIDs: [126697], limit: 10))
        #expect(!card.items.contains { $0.id == 126697 })
        state.ownedItemIDs = [3070]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3004], context: state, catalog: data))
        state.ownedItemIDs = []
        state.gameTime = 45
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [126697], context: state, catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [2517, 6676, 126697], context: state, catalog: data))
    }
}
