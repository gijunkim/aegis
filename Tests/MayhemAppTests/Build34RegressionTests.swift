import Foundation
import MayhemLiveCore
import RiftCore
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
        #expect(preferred { $0.ownedItemIDs = [3008, 1036, 2022] } == 6692)
        #expect(preferred { $0.offeredAugmentIDs = [1004, 1181] } == 6692)
        #expect(preferred { $0.ownedItemIDs.append(1033) } == nil)
        #expect(preferred { $0.ownedItemIDs = [6692, 1001] } == nil)
        #expect(preferred { $0.championKey = "xinzhao" } == nil)
        #expect(preferred { $0.buildIntent = .bruiser } == nil)
        #expect(preferred { $0.heldAugmentIDs = [1004]; $0.heldSelectionConfirmed = true } == nil)
    }

    @Test func gwenUsesAPDefensesNotTankCountersAndKeepsActiveCounterThroughComponents() throws {
        let store = try makeStore()
        let enemies = [
            MayhemPlayer(championKey: "pantheon", name: "Pantheon", level: 7, items: [3134], kills: 2),
            MayhemPlayer(championKey: "thresh", name: "Thresh", level: 7, items: [1029], kills: 1),
            MayhemPlayer(championKey: "volibear", name: "Volibear", level: 8, items: [1042, 1042], kills: 4, keystone: "Lethal Tempo"),
            MayhemPlayer(championKey: "renekton", name: "Renekton", level: 7, items: [1036], kills: 1),
            MayhemPlayer(championKey: "karthus", name: "Karthus", level: 8, items: [3802], kills: 3)
        ]
        var gwen = MayhemContext(
            championKey: "gwen", championName: "Gwen", gold: 900, level: 8, gameTime: 203,
            allies: ["sett", "maokai", "zeri", "sona"].map { .init(championKey: $0, name: $0, level: 7) },
            enemies: enemies,
            ownedItemIDs: [2510, 1001],
            heldAugmentIDs: [1054], heldSelectionConfirmed: true,
            momentum: .init(hotEnemyChampionKey: "volibear", hotEnemyRecentKills: 3)
        )
        // AP skirmisher Gwen must answer a hot physical attacker with Zhonya's, never zero-AP Frozen Heart.
        let first = try update(store, gwen)
        #expect(first == 3157)
        #expect(store.analysis?.itemRoutes.first?.itemIDs.contains(3110) == false)

        // Buying Cloth Armor for the recommended Zhonya's must not trigger the transient deferral bug.
        gwen.gameTime = 215
        gwen.gold = 300
        gwen.ownedItemIDs = [2510, 1001, 1029]
        #expect(try update(store, gwen) == 3157)

        // Upgrading Boots while mid-component must preserve ActivePlan too.
        gwen.gameTime = 225
        gwen.ownedItemIDs = [2510, 3008, 1029]
        #expect(try update(store, gwen) == 3157)

        // Even if the hot streak fades right after buying Cloth Armor, keep Zhonya's
        // instead of stranding the component in favor of Riftmaker.
        gwen.gameTime = 240
        gwen.momentum = nil
        #expect(try update(store, gwen) == 3157)

        // Buying a different core's component (Haunting Guise) still allows an explicit pivot.
        gwen.gameTime = 250
        gwen.ownedItemIDs = [2510, 3008, 1029, 3147]
        #expect(try update(store, gwen) == 4633)

        // Against a hot AP carry, AP fighter Gwen uses Banshee's Veil rather than zero-AP Force of Nature.
        store.resetSelections()
        gwen.ownedItemIDs = [2510, 3008]
        gwen.momentum = .init(hotEnemyChampionKey: "karthus", hotEnemyRecentKills: 3)
        #expect(try update(store, gwen) == 3102)
        #expect(store.analysis?.itemRoutes.first?.itemIDs.contains(4401) == false)
    }

    @Test func tankBuyingClothArmorForRecommendedFrozenHeartDoesNotStrandComponentsWhenHotFades() throws {
        let store = try makeStore()
        var ornn = MayhemContext(
            championKey: "ornn", championName: "Ornn", gold: 1000, level: 11, gameTime: 420,
            allies: ["ahri", "jinx", "lulu", "vi"].map { .init(championKey: $0, name: $0, level: 11) },
            enemies: [
                .init(championKey: "vayne", name: "Vayne", level: 12, items: [3153, 3006], kills: 5),
                .init(championKey: "ahri", name: "Ahri", level: 11, items: [6655], kills: 3),
                .init(championKey: "shen", name: "Shen", level: 11, items: [3084], kills: 2),
                .init(championKey: "lulu", name: "Lulu", level: 11, items: [6617], kills: 1),
                .init(championKey: "ashe", name: "Ashe", level: 11, items: [3087], kills: 2)
            ],
            ownedItemIDs: [3084, 3111],
            momentum: .init(hotEnemyChampionKey: "vayne", hotEnemyRecentKills: 3)
        )
        #expect(try update(store, ornn) == 3110)

        // Buying two Cloth Armors (600g) keeps Frozen Heart while Vayne is hot.
        ornn.gameTime = 430
        ornn.ownedItemIDs = [3084, 3111, 1029, 1029]
        #expect(try update(store, ornn) == 3110)

        // When the hot streak fades, the next item must still consume both Cloth Armors
        // (Frozen Heart, Randuin's, or Thornmail) rather than pivoting to Warmog's.
        ornn.gameTime = 450
        ornn.momentum = nil
        let afterFade = try update(store, ornn)
        #expect([3110, 3143, 3075].contains(afterFade), "unexpected pivot \(afterFade)")

        // Buying Glacial Buckler (900g unique to Frozen Heart) keeps Frozen Heart locked.
        store.resetSelections()
        ornn.momentum = .init(hotEnemyChampionKey: "vayne", hotEnemyRecentKills: 3)
        #expect(try update(store, ornn) == 3110)
        ornn.gameTime = 460
        ornn.ownedItemIDs = [3084, 3111, 3024]
        ornn.momentum = nil
        #expect(try update(store, ornn) == 3110)
    }

    @Test func manalessRengarAvoidsFrozenHeartAndKeepsClothArmorOverTransientMaw() throws {
        let store = try makeStore()
        var rengar = MayhemContext(
            championKey: "rengar", championName: "Rengar", gold: 860, level: 8, gameTime: 229,
            allies: ["senna", "jax", "yunara", "twistedfate"].map { .init(championKey: $0, name: $0, level: 8) },
            enemies: [
                .init(championKey: "smolder", name: "Smolder", level: 8, items: [3057, 3070, 3008, 1018, 1036], kills: 3),
                .init(championKey: "ivern", name: "Ivern", level: 8, items: [3070, 4642, 3067], kills: 2),
                .init(championKey: "syndra", name: "Syndra", level: 8, items: [6655, 1001], kills: 1),
                .init(championKey: "rumble", name: "Rumble", level: 8, items: [3147, 2508], kills: 4),
                .init(championKey: "lux", name: "Lux", level: 8, items: [2508, 3070, 3147], kills: 4)
            ],
            ownedItemIDs: [3084],
            heldAugmentIDs: [1041], heldSelectionConfirmed: true,
            momentum: .init(hotEnemyChampionKey: "smolder", hotEnemyRecentKills: 3)
        )
        // Manaless non-tank Rengar must never be pushed into 400-Mana Frozen Heart.
        let physicalCounter = try update(store, rengar)
        #expect(physicalCounter == 6333)
        #expect(store.analysis?.itemRoutes.first?.itemIDs.contains(3110) == false)

        // Buying Cloth Armor (300g) for Death's Dance must hold steady even when a
        // transient AP streak (Hot Rumble) triggers Maw with 0g owned credit.
        rengar.gameTime = 240
        rengar.ownedItemIDs = [3084, 1001, 1029]
        #expect(try update(store, rengar) == 6333)
        rengar.gameTime = 256
        rengar.momentum = .init(hotEnemyChampionKey: "rumble", hotEnemyRecentKills: 3)
        #expect(try update(store, rengar) == 6333)

        // Conversely, buying Null-Magic Mantle + Glowing Mote (650g for Maw) while
        // Hot Rumble is active must switch to Maw rather than falling back to Hubris.
        store.resetSelections()
        rengar.gameTime = 229
        rengar.ownedItemIDs = [3084, 1001]
        rengar.momentum = .init(hotEnemyChampionKey: "smolder", hotEnemyRecentKills: 3)
        #expect(try update(store, rengar) == 6333)
        rengar.gameTime = 243
        rengar.ownedItemIDs = [3084, 1001, 1033, 2022]
        rengar.momentum = .init(hotEnemyChampionKey: "rumble", hotEnemyRecentKills: 3)
        #expect(try update(store, rengar) == 3156)
    }

    @Test func ultraHydraQuestPlansAllThreeHydrasWithoutMidBuildPivots() throws {
        let store = try makeStore()
        var ultraAugment = MayhemAugment(
            id: MayhemAugmentID.ultraHydra,
            name: "Ultra Hydra",
            effect: "Quest: Own Ravenous Hydra, Profane Hydra, and Titanic Hydra to combine them into Ultra Hydra.",
            tags: [.attackDamage, .health],
            evidence: .inferred
        )
        ultraAugment.linkedItemIDs = [MayhemItemID.ravenousHydra, MayhemItemID.profaneHydra, MayhemItemID.titanicHydra]
        store.data.catalog.augments[MayhemAugmentID.ultraHydra] = ultraAugment
        store.data.revision += 1

        let allies = ["nautilus", "tristana", "missfortune", "blitzcrank"].map {
            MayhemPlayer(championKey: $0, name: $0, level: 9)
        }
        let enemies = [
            MayhemPlayer(championKey: "rammus", name: "Rammus", level: 9, items: [3075, 3111], kills: 1, summonerSpells: ["Flash", "Mark"]),
            MayhemPlayer(championKey: "caitlyn", name: "Caitlyn", level: 9, items: [3031, 3006], kills: 2, summonerSpells: ["Flash", "Barrier"]),
            MayhemPlayer(championKey: "kayle", name: "Kayle", level: 9, items: [3153, 3006], kills: 2, summonerSpells: ["Flash", "Heal"]),
            MayhemPlayer(championKey: "vladimir", name: "Vladimir", level: 9, items: [4646, 3020], kills: 5, summonerSpells: ["Flash", "Mark"]),
            MayhemPlayer(championKey: "shyvana", name: "Shyvana", level: 9, items: [6631, 3008], kills: 4, summonerSpells: ["Flash", "Mark"])
        ]
        var yi = MayhemContext(
            championKey: "masteryi", championName: "Master Yi", gold: 1400, level: 3, gameTime: 29,
            allies: allies, enemies: enemies, ownedItemIDs: [],
            heldAugmentIDs: [MayhemAugmentID.ultraHydra], heldSelectionConfirmed: true
        )

        // Fresh pick: all three quest Hydras must appear in the planned route.
        let first = try update(store, yi)
        #expect(MayhemItemTaxonomy.ultraHydraQuest.contains(first))
        let initialRoute = store.analysis?.itemRoutes.first?.itemIDs ?? []
        #expect(MayhemItemTaxonomy.ultraHydraQuest.ids.isSubset(of: Set(initialRoute)), "route=\(initialRoute)")

        // Stridebreaker is NOT part of Ultra Hydra and must remain blocked once a Hydra is owned.
        let stridebreaker = try #require(store.data.catalog.items[MayhemItemID.stridebreaker])
        #expect(MayhemCoachEngine.inventoryAfterPurchase(
            stridebreaker, inventory: [MayhemItemID.ravenousHydra],
            catalog: store.data.catalog, allowMultiHydra: true
        ) == nil)

        // After finishing Ravenous Hydra + receiving free Tiamat (even while Vladimir is hot),
        // Aegis must stay on the next Hydra instead of pivoting to Collector or Wit's End.
        yi.level = 8
        yi.gameTime = 255
        yi.gold = 900
        yi.ownedItemIDs = [MayhemItemID.ravenousHydra, MayhemItemID.tiamat]
        yi.momentum = .init(hotEnemyChampionKey: "vladimir", hotEnemyRecentKills: 3)
        let second = try update(store, yi)
        #expect([MayhemItemID.titanicHydra, MayhemItemID.profaneHydra].contains(second), "pivoted to \(second)")
        #expect(store.buyPoint != nil)

        // Buying Ruby Crystal + Pickaxe (Tiamat + Pickaxe = 2075g for Profane Hydra) must lock
        // Profane Hydra rather than pivoting to Black Cleaver (1275g).
        yi.gameTime = 309
        yi.ownedItemIDs = [MayhemItemID.ravenousHydra, MayhemItemID.tiamat, MayhemItemID.rubyCrystal, 1037]
        #expect(try update(store, yi) == MayhemItemID.profaneHydra)

        // After finishing Profane Hydra + receiving the second free Tiamat with Ruby Crystal,
        // Aegis must lock Titanic Hydra rather than pivoting to Mortal Reminder.
        yi.gameTime = 370
        yi.momentum = nil
        yi.ownedItemIDs = [MayhemItemID.ravenousHydra, MayhemItemID.profaneHydra, MayhemItemID.rubyCrystal, MayhemItemID.tiamat]
        #expect(try update(store, yi) == MayhemItemID.titanicHydra)

        // Full 6-slot inventory holding Ravenous + Profane + Tiamat + Tunneler + Boots + Ruby Crystal:
        // Titanic Hydra consumes Tiamat + Tunneler + Ruby Crystal and must beat Experimental Hexplate.
        yi.gameTime = 438
        yi.gold = 550
        yi.ownedItemIDs = [
            MayhemItemID.ravenousHydra, MayhemItemID.profaneHydra, MayhemItemID.tiamat,
            MayhemItemID.tunneler, MayhemItemID.boots, MayhemItemID.rubyCrystal
        ]
        #expect(try update(store, yi) == MayhemItemID.titanicHydra)
        #expect(store.buyPoint?.detail.contains("Titanic Hydra") == true)

        // Once fused into Ultra Hydra (226668), CleaveItems re-locks and none of the three Hydras can be planned.
        yi.gameTime = 583
        yi.ownedItemIDs = [MayhemItemID.ultraHydra, MayhemItemID.boots]
        let postFusion = try update(store, yi)
        #expect(!MayhemItemTaxonomy.ultraHydraQuest.contains(postFusion))
        let postRoute = store.analysis?.itemRoutes.first?.itemIDs ?? []
        #expect(MayhemItemTaxonomy.ultraHydraQuest.ids.isDisjoint(with: Set(postRoute)))

        // Non-assassin melee fighters (e.g., Darius) with Ultra Hydra must not have Profane Hydra excluded.
        store.resetSelections()
        let darius = MayhemContext(
            championKey: "darius", championName: "Darius", gold: 1400, level: 8, gameTime: 250,
            allies: allies, enemies: enemies,
            ownedItemIDs: [MayhemItemID.ravenousHydra, MayhemItemID.tiamat],
            heldAugmentIDs: [MayhemAugmentID.ultraHydra], heldSelectionConfirmed: true
        )
        let dariusNext = try update(store, darius)
        #expect([MayhemItemID.titanicHydra, MayhemItemID.profaneHydra].contains(dariusNext))
        let dariusRoute = store.analysis?.itemRoutes.first?.itemIDs ?? []
        #expect(dariusRoute.contains(MayhemItemID.profaneHydra))
        #expect(dariusRoute.contains(MayhemItemID.titanicHydra))
    }

    @Test func summonerStabilizerPreventsSnowballRecastAndDeathTimerFlicker() throws {
        // 1. LiveSummonerSpells recognizes KIWI / Dash / Snowball recast variants as Mark.
        let json = """
        {
          "summonerSpellOne": {"rawDisplayName": "GeneratedTip_SummonerSpell_SummonerFlash_DisplayName", "displayName": "Flash"},
          "summonerSpellTwo": {"rawDisplayName": "GeneratedTip_SummonerSpell_SnowballFollowup_DisplayName", "displayName": "Snowball Dash"}
        }
        """
        let spells = try JSONDecoder().decode(LiveSummonerSpells.self, from: Data(json.utf8))
        #expect(spells.recognizedSpells == ["Flash", "Mark"])

        // 2. Transient live dropouts and death timers never drop Mark; permanent overrides expire after grace.
        var stabilizer = MayhemSummonerStabilizer(aliveGraceSeconds: 8)
        func frame(time: Double, rammusSpells: [String], rammusDead: Bool = false) -> MayhemContext {
            MayhemContext(
                championKey: "masteryi", championName: "Master Yi", gold: 500, level: 8, gameTime: time,
                allies: [],
                enemies: [
                    .init(championKey: "rammus", name: "Rammus", level: 8, summonerSpells: rammusSpells, isDead: rammusDead),
                    .init(championKey: "vladimir", name: "Vladimir", level: 8, summonerSpells: ["Flash", "Mark"], isDead: false),
                    .init(championKey: "shyvana", name: "Shyvana", level: 8, summonerSpells: ["Flash", "Mark"], isDead: false)
                ],
                summonerSpells: ["Flash", "Mark"]
            )
        }
        var sample = frame(time: 10, rammusSpells: ["Flash", "Mark"])
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])

        // Snowball in flight / Dash recast for 3.2s while alive: Mark stays latched.
        sample = frame(time: 47.4, rammusSpells: ["Flash"])
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])
        sample = frame(time: 50.6, rammusSpells: ["Flash"])
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])

        // Rammus dies mid-Dash for 35 seconds: Mark stays latched throughout the death timer.
        sample = frame(time: 496.0, rammusSpells: ["Flash"], rammusDead: true)
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])
        sample = frame(time: 528.0, rammusSpells: ["Flash"], rammusDead: true)
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])

        // Rammus respawns with Mark restored.
        sample = frame(time: 529.2, rammusSpells: ["Flash", "Mark"], rammusDead: false)
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])

        // Permanent augment replacement while alive (e.g. Blade Waltz): drops after 8s alive.
        sample = frame(time: 600.0, rammusSpells: ["Flash"], rammusDead: false)
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Mark"])
        sample = frame(time: 608.5, rammusSpells: ["Flash"], rammusDead: false)
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash"])

        // Genuine two-spell swap (e.g. Summoner's Roulette): updates immediately.
        sample = frame(time: 620.0, rammusSpells: ["Flash", "Ignite"], rammusDead: false)
        stabilizer.stabilize(&sample)
        #expect(sample.enemies[0].summonerSpells == ["Flash", "Ignite"])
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
