import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

/// December 15 checkpoints. Only champion, equipment and game-state facts
/// are needed. The tests run entirely against the bundled offline shop.
@MainActor struct Build34RegressionTests {
    private func makeStore() throws -> MayhemLiveStore {
        let store = MayhemLiveStore()
        store.isPreview = true
        var data = try OfflineDecisionAuditTests.catalog()
        for (id, card) in MayhemAugmentItemGuide.bundled.entries where data.augments[id] == nil {
            data.augments[id] = .init(id: id, name: card.name)
        }
        store.data.catalog = data
        store.data.loaded = true
        return store
    }

    private func update(_ store: MayhemLiveStore, _ sample: MayhemContext) throws -> Int {
        store.context = sample
        store.heldIDs = sample.heldAugmentIDs
        store.heldConfirmed = sample.heldSelectionConfirmed
        store.reanalyze()
        let plan = try #require(store.analysis?.itemRoutes.first?.itemIDs)
        #expect(MayhemCoachEngine.validateRoute(itemIDs: plan, context: sample, catalog: store.data.catalog))
        return try #require(store.overlayNextCoreItemID)
    }

    @Test func ambessaEclipseThroughWarhammerAndSword() throws {
        let store = try makeStore()
        let data = store.data.catalog
        var c = MayhemContext(championKey: "ambessa", championName: "Ambessa",
            allies: ["ornn", "sivir", "soraka", "missfortune"].map { .init(championKey: $0, name: $0) },
            enemies: ["fiddlesticks", "nami", "smolder", "rell", "cassiopeia"].map { .init(championKey: $0, name: $0) })
        #expect(try update(store, c) == 6692)
        #expect(store.analysis?.itemRoutes.first?.itemIDs.prefix(4) == [6692, 3161, 6333, 3008])
        c.gameTime = 37
        c.level = 3
        c.gold = 1400
        c.heldAugmentIDs = [2107]
        c.heldSelectionConfirmed = true
        for i in c.allies.indices { c.allies[i].level = 3 }
        c.allies[0].items = [1011, 1006, 2031]
        c.allies[2].items = [3070, 4642]
        c.allies[3].items = [3802, 2031]
        c.enemies[1].level = 3
        c.enemies[1].items = [3802, 2031]
        c.enemies[3].level = 3
        c.enemies[3].items = [3070, 1011, 2003]
        #expect(try update(store, c) == 6692)
        c.gameTime = 44
        c.gold = 0
        c.ownedItemIDs = [3133, 1036]
        for id in [6692, 3179] {
            let item = try #require(data.items[id])
            #expect(MayhemCoachEngine.applyRecipe(item, owned: c.ownedItemIDs, catalog: data).credit == 1400)
        }
        #expect(try update(store, c) == 6692)
        // Cold start must also break shared-credit ties by the stronger guide.
        store.resetSelections()
        #expect(try update(store, c) == 6692)
        // Dirk distinguishes the lethality branch. Hubris also has this
        // exact recipe, so isolate the two competing finishes here.
        c.ownedItemIDs = [3133, 3134]
        var pair = data
        pair.items = data.items.filter { !$0.value.isFinished || [6692, 3179].contains($0.key) }
        let branch = MayhemCoachEngine.analyze(context: c, catalog: pair, routeCandidates: [[6692], [3179]],
                                               preferredFirstItemID: 6692)
        #expect(branch.itemRoutes.first?.itemIDs.first == 3179)
    }

    private typealias Row = (level: Int, kills: Int, gear: [Int])

    private func xin(_ second: Double, _ level: Int, _ gold: Double, _ hot: String?,
                     _ allies: [Row], _ enemies: [Row]) -> MayhemContext {
        func team(_ names: [String], _ rows: [Row]) -> [MayhemPlayer] {
            zip(names, rows).map { name, row in
                .init(championKey: name, name: name, level: row.level, items: row.gear, kills: row.kills)
            }
        }
        return MayhemContext(championKey: "xinzhao", championName: "Xin Zhao", gold: gold, level: level, gameTime: second,
            allies: team(["caitlyn", "lulu", "volibear", "vayne"], allies),
            enemies: team(["seraphine", "nilah", "teemo", "sion", "kaisa"], enemies),
            ownedItemIDs: [6610, 1033, 1001, 2022], heldAugmentIDs: [1004], heldSelectionConfirmed: true,
            momentum: hot.map { .init(hotEnemyChampionKey: $0, hotEnemyRecentKills: 3) })
    }

    @Test func xinZhaoKeepsMawThroughSevenThreatChanges() throws {
        let store = try makeStore()
        // Previously Maw, Force, Maw, Mortal, Maw, Frozen Heart, Mortal.
        let frames = [
            xin(301, 8, 88.5576171875, nil,
                [(8, 1, [1038, 1018, 1001, 1037]), (9, 0, [6617, 3070, 1004]), (8, 3, [3087, 1052]), (8, 5, [3508, 3006])],
                [(8, 3, [6655, 2031, 3020]), (9, 4, [6676, 1001, 1042, 1042]), (9, 2, [6655, 2508, 1058]), (8, 0, [3075, 1028, 1001, 1028]), (8, 3, [3087, 1001])]),
            xin(327, 9, 502.594970703125, "seraphine",
                [(8, 1, [3031, 1018, 1001]), (9, 0, [6617, 3070, 3114, 3067]), (8, 3, [3087, 3145, 1036]), (8, 5, [3508, 3006, 3077])],
                [(9, 6, [6655, 2031, 3020]), (10, 4, [6676, 1001, 1042, 1042]), (9, 2, [6655, 2508, 1058]), (9, 1, [3075, 1028, 1001, 1028]), (9, 3, [3087, 1001])]),
            xin(396, 11, 1900.208984375, nil,
                [(9, 1, [3031, 1001, 1018]), (11, 0, [6617, 3070, 3114, 3067]), (10, 5, [3087, 3145, 1053, 1052]), (10, 5, [3508, 3006, 3077, 2022])],
                [(10, 6, [6655, 2031, 3020, 1058, 3145]), (12, 4, [6676, 3006, 1038, 1018]), (11, 3, [6655, 2508, 1058, 3147]), (11, 1, [3075, 3077, 1001, 1028, 1028]), (11, 3, [3087, 1001, 1043, 1037, 1052])]),
            xin(451, 12, 3005.6474609375, nil,
                [(11, 2, [3031, 1001, 1018, 1037, 1036, 1036]), (12, 0, [6617, 3070, 3114, 3067]), (11, 5, [3087, 3146, 1052]), (11, 6, [3508, 3006, 3077, 2022])],
                [(12, 7, [6655, 2031, 3020, 1058, 3145]), (13, 4, [6676, 3006, 1038, 1018, 1037]), (12, 3, [6655, 6653, 1058]), (11, 1, [3075, 3077, 1001, 2021, 1028]), (11, 4, [3087, 1001, 3124])]),
            xin(460, 12, 3100.1474609375, nil,
                [(11, 2, [3031, 1001, 1018, 1037, 3134]), (13, 0, [6617, 3070, 3114, 3067]), (11, 6, [3087, 3146, 1052]), (11, 6, [3508, 3006, 3077, 2022])],
                [(12, 7, [6655, 2031, 3020, 1058, 3145]), (13, 4, [6676, 3006, 1038, 1018, 1037]), (12, 3, [6655, 6653, 1058]), (11, 1, [3075, 3077, 1001, 2021, 1028]), (11, 4, [3087, 1001, 3124])]),
            xin(486, 13, 3433.1474609375, "kaisa",
                [(12, 3, [3031, 1001, 1018, 1037, 3134]), (13, 0, [6617, 3070, 3114, 3067]), (12, 7, [3087, 3146, 1052]), (12, 6, [3508, 3006, 6698, 3077, 1036])],
                [(12, 7, [6655, 2031, 3020, 1058, 3145]), (13, 4, [6676, 3006, 1038, 1018, 1037]), (13, 3, [6655, 6653, 1058]), (12, 1, [3075, 3077, 1001, 2021, 1028]), (12, 6, [3087, 1001, 3124])]),
            xin(495, 13, 3538.730712890625, nil,
                [(12, 4, [3031, 1001, 1018, 1037, 3134]), (14, 0, [6617, 3070, 3114, 3067]), (13, 7, [3087, 3146, 3145, 1052]), (12, 6, [3508, 3006, 6698, 3077, 1036])],
                [(12, 7, [6655, 2031, 3020, 1058, 3145]), (14, 6, [6676, 3006, 1038, 1018, 1037]), (13, 3, [6655, 6653, 1058]), (12, 1, [3075, 3077, 1001, 2021, 1028]), (12, 6, [3087, 1001, 3124])]),
        ]
        for frame in frames {
            #expect(try update(store, frame) == 3156, "t=\(frame.gameTime)")
        }
    }

    @Test func xinZhaoPenetrationDoesNotUnlockShiv() throws {
        let store = try makeStore()
        var first = xin(516, 13, 717.230712890625, nil,
                [(13, 4, [3031, 1001, 6676]), (14, 0, [6617, 3070, 124011]), (13, 7, [3087, 3146, 3145, 1052]), (13, 7, [3508, 3006, 6698, 3077, 1036])],
                [(12, 7, [6655, 2031, 3020, 4645, 1052]), (14, 6, [6676, 3006, 1038, 1018, 1037]), (14, 4, [6655, 6653, 1058]), (13, 1, [3075, 3748, 1001, 3077, 1036, 1036]), (13, 6, [3087, 1001, 3124])])
        first.ownedItemIDs.append(3033)
        first.heldAugmentIDs.append(1181)
        var final = xin(918, 21, 1709.37744140625, "nilah",
                [(21, 8, [3031, 3006, 3139, 6676, 6670, 1036]), (21, 3, [6617, 2530, 124011, 3124, 3006, 3113]), (21, 9, [3087, 3146, 4646, 4645]), (21, 9, [3508, 226668, 3086, 3006, 3144])],
                [(21, 9, [6655, 3089, 3020, 4645, 4646]), (21, 20, [6676, 3006, 3031, 6675, 3072, 1037]), (21, 5, [6655, 6653, 2022, 228002, 1052]), (21, 3, [3075, 226668, 3047, 3082]), (20, 13, [3087, 3006, 3124, 3115, 3302, 1052])])
        final.ownedItemIDs = [6610, 3065, 3047, 6333, 3033]
        final.heldAugmentIDs = [1004, 1181, 1170, 3131]
        var ldr = final
        ldr.ownedItemIDs[4] = 3036
        for frame in [first, final, ldr] {
            _ = try update(store, frame)
            let paths = try #require(store.analysis?.itemRoutes)
            #expect(paths.allSatisfy { !$0.itemIDs.contains(3087) })
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3087], context: frame, catalog: store.data.catalog))
        }
        final.gameTime = 920
        final.ownedItemIDs.append(3113)
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3087], context: final, catalog: store.data.catalog))
    }

    @Test func activePlanTracksOnlyMatchingInventoryAndConfirmedChoices() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let c = MayhemContext(championKey: "ambessa", championName: "Ambessa", ownedItemIDs: [1036, 2022, 1001])
        let plan = MayhemLiveStore.ActivePlan(c)
        func preferred(_ change: (inout MayhemContext) -> Void) -> Int? {
            var next = c
            change(&next)
            return plan.preference(for: .init(next), core: 6692, catalog: data)
        }
        #expect(preferred { $0.ownedItemIDs.reverse() } == 6692)
        #expect(preferred { $0.ownedItemIDs = [1001, 3133, 1036] } == 6692)
        #expect(preferred { $0.offeredAugmentIDs = [1004, 1181] } == 6692)
        #expect(preferred { $0.ownedItemIDs.append(1033) } == nil)
        #expect(preferred { $0.ownedItemIDs = [6692, 1001] } == nil)
        #expect(preferred { $0.championKey = "xinzhao" } == nil)
        #expect(preferred { $0.buildIntent = .bruiser } == nil)
        #expect(preferred { $0.heldAugmentIDs = [1004]; $0.heldSelectionConfirmed = true } == nil)
    }
}

extension Build34RegressionTests {
    @Test func combatRoleFollowsKitAndRange() throws {
        var data = try OfflineDecisionAuditTests.catalog()
        let backline = ["lux", "seraphine", "syndra", "xerath", "orianna", "hwei", "ahri", "velkoz", "ziggs", "viktor"]
        let divers = ["fizz", "diana", "akali", "katarina", "ekko", "kassadin", "sylas", "elise", "malphite"]
        let enemies = [MayhemPlayer(championKey: "jinx", name: "Jinx", level: 15, kills: 14, isDead: false),
                       MayhemPlayer(championKey: "zed", name: "Zed", level: 13, isDead: false)]
        for key in backline + divers {
            let sample = MayhemContext(championKey: key, championName: key, level: 14, enemies: enemies, buildIntent: .apBurst)
            let result = MayhemTargetPriority.rank(context: sample, catalog: data)
            #expect(result.role == (backline.contains(key) ? .backline : .dive))
            #expect(result.marks.map(\.call) == (backline.contains(key) ? [.focus, .watch] : [.focus]))
            #expect(result.marks.first?.id == "jinx")
        }
        for (key, intent, expected) in [("volibear", MayhemBuildIntent.tank, MayhemTargetPriority.Role.tank),
                                         ("sona", .enchanter, .enchanter)] {
            let c = MayhemContext(championKey: key, championName: key, buildIntent: intent)
            #expect(MayhemTargetPriority.role(for: c, catalog: data) == expected)
        }
        let caster = MayhemContext(championKey: "caster", championName: "Caster", buildIntent: .apBurst)
        data.champions["caster"] = .init(key: "caster", name: "Caster", tags: [.mage])
        data.champions["caster"]?.baseAttackRange = 550
        #expect(MayhemTargetPriority.role(for: caster, catalog: data) == .backline)
        data.champions["caster"]?.baseAttackRange = 150
        #expect(MayhemTargetPriority.role(for: caster, catalog: data) == .dive)
    }
}
