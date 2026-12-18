import Foundation
@testable import MayhemLiveCore
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct FullRosterSanityAuditTests {
    private let priors = MayhemMetaPriors.bundled

    // The decoded 16.23.1 champion summary and 16.23 KIWI shop include recipes,
    // evolved items and exclusivity groups as seen before live kit enrichment.
    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        return try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
    }

    private func routes(_ state: MayhemContext, in catalog: MayhemCatalog, pickRateOverrides: [Int: Double] = [:]) -> [MayhemItemRoute] {
        let builds = priors.empiricalBuilds(for: state.championKey)
        let counts = Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max)
        let guide = MayhemAugmentItemGuide.bundled
        let rates = priors.empiricalItemPickRates(for: state.championKey).merging(pickRateOverrides) { _, new in new }
        return MayhemCoachEngine.analyze(context: state, catalog: catalog, routeCandidates: builds.map(\.items),
            routeSampleCounts: counts, empiricalItemPickRates: rates,
            curatedSynergyItems: guide.plannerSynergyMap(catalog: catalog),
            chooseOneAugmentIDs: guide.chooseOneAugmentIDs(catalog: catalog), now: state.capturedAt).itemRoutes
    }

    @Test func bigBrainZiggsBuildsDeathcapAfterAnAPCore() throws {
        let data = try catalog()
        #expect(MayhemAugmentItemGuide.bundled.entry(for: 1180, catalog: data)?.items.first == 3089)
        let state = MayhemContext(championKey: "ziggs", championName: "Ziggs", level: 3,
                                  heldAugmentIDs: [1180], heldSelectionConfirmed: true)
        let plan = try #require(routes(state, in: data).first).itemIDs
        #expect(plan.first == 6655, "\(plan)")
        #expect(plan.dropFirst().prefix(2).contains(3089), "\(plan)")
    }

    @Test func escapadeCaitlynBuildsDeathcapAfterInfinityEdge() throws {
        var data = try catalog()
        data.augments[1206] = .init(id: 1206, name: "escAPADe",
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        var state = MayhemContext(championKey: "caitlyn", championName: "Caitlyn",
                                  enemies: [.init(championKey: "twistedfate", name: "Twisted Fate", items: [3089])],
                                  heldAugmentIDs: [1206], heldSelectionConfirmed: true)
        let opening = try #require(routes(state, in: data).first).itemIDs
        #expect([3031, 6676].contains(opening.first ?? 0), "\(opening)")
        state.ownedItemIDs = [3031, 3006]
        let plan = try #require(routes(state, in: data).first).itemIDs
        #expect(plan.first == 3089, "\(plan)")
    }

    @Test func pantheonConversionKeepsFighterItemsDespiteCritGear() throws {
        var data = try catalog()
        data.augments[1206] = .init(id: 1206, name: "escAPADe",
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        let enemies = ["vayne", "jhin", "riven", "jinx", "shen"].map {
            MayhemPlayer(championKey: $0, name: $0, level: 12, items: $0 == "shen" ? [3084] : [3031])
        }
        var state = MayhemContext(championKey: "pantheon", championName: "Pantheon", level: 12, gameTime: 615,
            enemies: enemies, ownedItemIDs: [6676, 3158], heldAugmentIDs: [1206], heldSelectionConfirmed: true)
        let plans = routes(state, in: data, pickRateOverrides: [3087: 85])
        let plan = try #require(plans.first).itemIDs
        #expect(plans.allSatisfy { !$0.itemIDs.contains(3087) })
        #expect(plan.contains(3089) && plan.contains(3157), "\(plan)")
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3087], context: state, catalog: data))
        for (id, name) in [(1225, "Dual Wield"), (3078, "The Boom and the Bass")] {
            data.augments[id] = .init(id: id, name: name)
            state.heldAugmentIDs = [1206, id]
            #expect(MayhemCoachEngine.validateRoute(itemIDs: [3087], context: state, catalog: data))
            state.heldSelectionConfirmed = false
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3087], context: state, catalog: data))
            state.heldSelectionConfirmed = true
        }
    }

    @Test func standoutCarryMovesMatchingDefenseAheadOfOrdinaryGuideItems() throws {
        let data = try catalog()
        for (key, gear, carry, counter) in [
            ("ornn", [3084, 3111], "vayne", 3110),
            ("pantheon", [6610, 3158], "jhin", 3143),
            ("lux", [6655, 3020], "jhin", 3157),
            ("pantheon", [6610, 3158], "leblanc", 3156),
            ("ornn", [3084, 3047], "leblanc", 4401),
            ("vayne", [3153, 3006], "leblanc", 3091)
        ] {
            let enemies = [carry, "ashe", "ahri", "shen", "lulu"].map {
                MayhemPlayer(championKey: $0, name: $0, level: 13, kills: $0 == carry ? 12 : 3)
            }
            var state = MayhemContext(championKey: key, championName: key, level: 13, gameTime: 610,
                enemies: enemies, ownedItemIDs: gear)
            for hot in [false, true] {
                if hot {
                    state.enemies[0].kills = 4
                    state.momentum = .init(hotEnemyChampionKey: carry, hotEnemyRecentKills: 3)
                }
                let route = try #require(routes(state, in: data).first)
                #expect(route.itemIDs.first == counter, "\(key) vs \(carry) hot=\(hot) \(route.itemIDs)")
                #expect(route.reasons.first?.contains(data.champions[carry]!.name) == true)
            }
            state.ownedItemIDs.append(counter)
            let covered = try #require(routes(state, in: data).first)
            #expect(covered.reasons.first?.contains("against " + data.champions[carry]!.name) == false)
        }
    }

    @MainActor @Test func hotEnemyChangeInvalidatesCachedRoutes() throws {
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = try catalog()
        store.data.loaded = true
        store.context = .init(championKey: "pantheon", championName: "Pantheon", level: 13, gameTime: 610,
            enemies: [.init(championKey: "leblanc", name: "LeBlanc"), .init(championKey: "jhin", name: "Jhin")],
            ownedItemIDs: [6610, 3158])
        for (key, item) in [("leblanc", 3156), ("jhin", 3143)] {
            store.context?.momentum = .init(hotEnemyChampionKey: key, hotEnemyRecentKills: 3)
            store.reanalyze()
            #expect(store.analysis?.itemRoutes.first?.itemIDs.first == item)
        }
    }

    @Test func escapePlanLilliaKeepsHerAPBuild() throws {
        var data = try catalog()
        data.augments[1333] = .init(id: 1333, name: "Escape Plan")
        let enemies = ["leesin", "sett", "ashe", "kogmaw", "soraka"].map {
            MayhemPlayer(championKey: $0, name: $0, items: ["kogmaw", "soraka"].contains($0) ? [3089] : [])
        }
        let state = MayhemContext(championKey: "lillia", championName: "Lillia", level: 14,
            enemies: enemies, ownedItemIDs: [2503, 3020, 6653, 4645], heldAugmentIDs: [1333], heldSelectionConfirmed: true)
        let plan = try #require(routes(state, in: data).first).itemIDs
        #expect(plan.count == 2 && !plan.contains(3065), "\(plan)")
    }

    @Test func steadfasterPoppyBuildsMagicResistIntoXerathAndHwei() throws {
        var data = try catalog()
        data.augments[3263] = .init(id: 3263, name: "Steadfaster Presence")
        #expect(MayhemAugmentItemGuide.bundled.entry(for: 3263, catalog: data)?.items == [6665, 2504, 4401, 3075, 3143])
        let enemies = ["akshan", "xerath", "ashe", "braum", "hwei"].map {
            MayhemPlayer(championKey: $0, name: $0, items: ["xerath", "hwei"].contains($0) ? [3089] : [])
        }
        for immolate in [3068, 223069] {
            let state = MayhemContext(championKey: "poppy", championName: "Poppy", level: 15, enemies: enemies,
                ownedItemIDs: [3084, immolate, 3111, 2502], heldAugmentIDs: [3263], heldSelectionConfirmed: true)
            let plan = try #require(routes(state, in: data).first).itemIDs
            #expect([2504, 4401, 6665].contains(plan.first ?? 0), "\(immolate) -> \(plan)")
        }
    }

    @Test func amumuWithMercurysTreadsBuysFullMagicResistIntoMagicDamage() throws {
        let enemies = ["singed", "yuumi", "senna", "brand", "nami"].map {
            MayhemPlayer(championKey: $0, name: $0, items: ["singed", "brand", "nami"].contains($0) ? [3089] : [])
        }
        let state = MayhemContext(championKey: "amumu", championName: "Amumu", level: 14, enemies: enemies,
                                  ownedItemIDs: [3084, 3111, 3119, 3068])
        let plan = try #require(routes(state, in: try catalog()).first).itemIDs
        #expect([8020, 2504, 4401, 3065].contains(plan.first ?? 0), "\(plan)")
    }

    @Test func critBuildsPreferMortalReminderAgainstVladimirsKit() throws {
        var data = try catalog()
        data.augments[3018] = .init(id: 3018, name: "Big Shot")
        data.augments[1048] = .init(id: 1048, name: "Jeweled Gauntlet")
        for (key, core) in [("caitlyn", [3031, 3006, 6676]), ("gangplank", [3031, 3158, 3508, 6676])] {
            for opponent in ["vladimir", "xerath"] {
                let state = MayhemContext(championKey: key, championName: key, level: 14,
                    enemies: [.init(championKey: opponent, name: opponent, items: [3089, 3157])], ownedItemIDs: core,
                    heldAugmentIDs: key == "gangplank" ? [3018, 1048] : [], heldSelectionConfirmed: true)
                let plan = try #require(routes(state, in: data).first).itemIDs
                #expect(plan.first == (opponent == "vladimir" ? 3033 : 3036), "\(key) vs \(opponent): \(plan)")
            }
        }
    }

    @Test func mageAntiHealPriorityDependsOnKitThreatAndCoreProgress() throws {
        let shop = try catalog()
        func score(against enemies: [String], owned: [Int]) throws -> Int {
            // Keep one eligible purchase to compare its counter value across enemy lineups.
            var data = shop
            data.items = data.items.filter { owned.contains($0.key) || $0.key == 3165 }
            let state = MayhemContext(championKey: "ahri", championName: "Ahri", level: 14,
                enemies: enemies.map { .init(championKey: $0, name: $0) }, ownedItemIDs: owned)
            let plan = try #require(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first)
            #expect(plan.itemIDs == [3165])
            return plan.score
        }
        for owned in [[6655], [6655, 3089]] {
            let single = try score(against: ["nami"], owned: owned)
            for enemies in [["soraka"], ["vladimir"], ["Dr. Mundo"], ["nami", "yuumi"]] {
                let stronger = try score(against: enemies, owned: owned)
                #expect(owned.count == 2 ? stronger > single : stronger == single, "\(enemies), owned \(owned)")
            }
        }
    }

    @Test func butterflySonaOpensMoonstoneAndKeepsLucidityBoots() throws {
        let data = try catalog()
        #expect(MayhemAugmentItemGuide.bundled.entry(for: 3163, catalog: data)?.items.first == 6621)
        let state = MayhemContext(championKey: "sona", championName: "Sona", level: 3,
                                  heldAugmentIDs: [3163], heldSelectionConfirmed: true)
        let plan = try #require(routes(state, in: data).first).itemIDs
        #expect(plan.count == 6)
        #expect(plan.first == 6617, "\(plan)")
        #expect(plan.dropFirst().contains(6621), "\(plan)")
        #expect(plan.contains(3158), "\(plan)")
    }

    @Test func tankMageOpeningsFollowTheirEmpiricalCore() throws {
        let data = try catalog()
        for (key, opening) in [("galio", [3084, 6664, 3075]), ("chogath", [3084, 3083, 3075]),
                               ("malphite", [3118, 4646, 4645]), ("nunu", [6655, 4646, 4645]),
                               ("singed", [6657, 3116, 6653])] {
            let state = MayhemContext(championKey: key, championName: key, level: 1)
            let profile = MayhemBuildPlanner.profile(context: state, catalog: data, guide: opening)
            let plan = try #require(routes(state, in: data).first).itemIDs
            let tankOpening = opening.first == 3084
            #expect(profile.tank == tankOpening && profile.carry != tankOpening, "\(key)")
            #expect(plan.first == opening.first, "\(key) \(plan)")
            if tankOpening {
                let core = plan.filter { data.items[$0]?.isBoot == false }
                #expect(Array(core.prefix(2)) == Array(opening.prefix(2)), "\(key) \(plan)")
                #expect([2502, 3075].contains(core.dropFirst(2).first ?? 0), "\(key) \(plan)")
            }
        }
    }

    @Test func offensiveAPInvestmentCanOverrideGaliosTankGuide() throws {
        let data = try catalog()
        let guide = [3084, 6664, 3075]
        for (owned, pivots) in [([1026], false), ([6655], true), ([3084, 6655], false),
                                ([3084, 6655, 4645], true)] {
            let state = MayhemContext(championKey: "galio", championName: "Galio", ownedItemIDs: owned)
            let profile = MayhemBuildPlanner.profile(context: state, catalog: data, guide: guide)
            #expect(profile.tank != pivots && profile.carry == pivots && profile.favorsAP == pivots, "\(owned)")
            if pivots {
                let plan = try #require(routes(state, in: data).first)
                let next = try #require(plan.itemIDs.first { data.items[$0]?.isBoot == false })
                #expect((data.items[next]?.stats["FlatMagicDamageMod"] ?? 0) > 0, "\(owned) -> \(plan.itemIDs)")
            }
        }
    }

    @Test func physicalAttackLineupFavorsSteelcapsOnFrontliners() throws {
        let data = try catalog()
        for gear in [[], [3078]] {
            let level = gear.isEmpty ? 1 : 10
            let enemies = ["milio", "camille", "ashe", "ezreal", "senna"].map {
                MayhemPlayer(championKey: $0, name: $0, level: level, items: $0 == "milio" ? [] : gear)
            }
            for key in ["galio", "singed"] {
                let state = MayhemContext(championKey: key, championName: key, level: level, enemies: enemies)
                let plan = try #require(routes(state, in: data).first).itemIDs
                #expect(plan.filter { data.items[$0]?.isBoot == true } == [3047], "\(key) \(gear) \(plan)")
                if !gear.isEmpty {
                    let rare = try #require(routes(state, in: data, pickRateOverrides: [3047: 1]).first).itemIDs
                    #expect(rare.contains(3047), "\(key) \(rare)")
                }
            }
        }
    }

    @Test func ivernBootsReflectPuristCasterHaste() throws {
        var data = try catalog()
        var state = MayhemContext(championKey: "ivern", championName: "Ivern", level: 1, heldSelectionConfirmed: true)
        let normal = try #require(routes(state, in: data).first).itemIDs
        #expect(normal.filter { data.items[$0]?.isBoot == true } == [3158], "\(normal)")
        state.heldAugmentIDs = [2018]
        func checkBoot(haste: String, pickRateOverrides: [Int: Double] = [:]) throws {
            var shopping = state
            let plan = try #require(routes(shopping, in: data, pickRateOverrides: pickRateOverrides).first).itemIDs
            let bootSlot = try #require(plan.firstIndex { data.items[$0]?.isBoot == true })
            #expect(plan[bootSlot] == 3006, "\(plan)")
            shopping.ownedItemIDs = Array(plan.prefix(bootSlot))
            let next = try #require(routes(shopping, in: data, pickRateOverrides: pickRateOverrides).first)
            #expect(next.itemIDs.first == 3006, "\(next.itemIDs)")
            #expect(next.hudReason == "Purist - Caster converts its attack speed into +\(haste) ability haste.")
        }
        try checkBoot(haste: "19.5")
        data.items[3006]?.stats["PercentAttackSpeedMod"] = 0.25
        let consumer = try #require(data.augments[2018]?.statRules?.firstIndex { $0.kind == .consumeSource })
        data.augments[2018]?.statRules?[consumer].rate = 1
        try checkBoot(haste: "25", pickRateOverrides: [3006: 1])
    }

    @Test func singedKeepsDurabilityAndMovementBootsBeforeAndAfterHisCore() throws {
        let data = try catalog()
        for inventory in [[], [6657, 6653, 3116]] {
            let state = MayhemContext(championKey: "singed", championName: "Singed",
                                      level: inventory.isEmpty ? 1 : 12, ownedItemIDs: inventory)
            let plan = try #require(routes(state, in: data).first).itemIDs
            #expect(!Set(plan).isDisjoint(with: [3009, 3111]), "\(plan)")
            #expect(!Set(plan).isDisjoint(with: [4633, 4401, 3742]), "\(plan)")
            #expect(Set(plan).isDisjoint(with: [3020, 3089]), "\(plan)")
        }
    }

    @Test func xinZhaoOpensWithAnObservedBruiserCore() throws {
        let state = MayhemContext(championKey: "xinzhao", championName: "Xin Zhao", level: 1)
        let plan = try #require(routes(state, in: try catalog()).first).itemIDs
        // The most frequent guide opens with Shiv. Filter that carry
        // purchase while keeping its bruiser follow-up in order.
        #expect(Array(plan.prefix(2)) == [2510, 6333], "\(plan)")
        #expect(Set(plan).isDisjoint(with: [3087, 3115, 3089]), "\(plan)")
    }

    @Test func heartsteelVolibearKeepsBruiserItemsIntoHealing() throws {
        let state = MayhemContext(championKey: "volibear", championName: "Volibear", level: 10,
                                  enemies: [.init(championKey: "aatrox", name: "Aatrox", level: 11, items: [3072])],
                                  ownedItemIDs: [3084, 3111])
        let plans = routes(state, in: try catalog())
        let top = try #require(plans.first).itemIDs
        #expect(!Set(top).isDisjoint(with: [3065, 2502, 3075]), "\(top)")
        #expect(!top.contains(3089), "\(top)")
        #expect(plans.allSatisfy { !$0.itemIDs.contains(3165) })
    }

    @Test func mageAntiHealFallbackRespectsAnObservedAlternative() throws {
        var data = try catalog()
        // Isolate eligibility so another item's higher score cannot hide a counter leak.
        data.items = data.items.filter { [3165, 3072].contains($0.key) }
        for (key, expected) in [("mordekaiser", false), ("ahri", true)] {
            let state = MayhemContext(championKey: key, championName: key, level: 10,
                                      enemies: [.init(championKey: "aatrox", name: "Aatrox", items: [3072])])
            let rates = priors.empiricalItemPickRates(for: key)
            #expect(rates[3165, default: 0] < 1)
            let plans = MayhemCoachEngine.analyze(context: state, catalog: data, empiricalItemPickRates: rates).itemRoutes
            #expect(plans.contains { $0.itemIDs.contains(3165) } == expected, "\(key)")
        }
    }

    @MainActor @Test func bottomOfCardPicksCommitAcrossTheRerollBoundary() throws {
        let data = try catalog()
        let cards = zip([1037, 1028, 1180], [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55))
        }
        for (x, y, expected) in [(0.26, 0.310, []), (0.26, 0.315, [1037]),
                                 (0.26, 0.318, [1037]), (0.50, 0.330, [1028])] {
            let store = MayhemLiveStore()
            store.isPreview = true
            store.data.catalog = data
            let start = Date()
            store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: .init(x: x, y: y), now: start.addingTimeInterval(0.05))
            for delay in [0.2, 0.9] {
                store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(delay))
            }
            #expect(store.heldIDs == expected, "y = \(y)")
        }
    }

    @Test func patchCoversTheEntireRosterAndCanonicalAlias() throws {
        #expect(priors.version == 1 && priors.patch == "16.23")
        let keys = Set(priors.championWR.keys)
        #expect(keys.count == 173)
        #expect(Set(priors.championItems.keys) == keys)
        #expect(Set(priors.championBuilds.keys) == keys)
        #expect(Set(priors.championAugments.keys) == keys)
        for key in keys {
            #expect(priors.empiricalItemPickRates(for: key).count >= 18, "\(key)")
            #expect(!priors.empiricalBuilds(for: key).isEmpty, "\(key)")
            #expect(priors.championAugments[key, default: [:]].count >= 100, "\(key)")
        }
        #expect(MayhemCatalogDecoder.normalizeChampionKey("MonkeyKing") == "wukong")
        #expect(priors.empiricalItemPickRates(for: "MonkeyKing") == priors.empiricalItemPickRates(for: "wukong"))
        #expect(priors.empiricalBuilds(for: "MonkeyKing") == priors.empiricalBuilds(for: "wukong"))
    }

    @Test func bundledPriorsCarryOverForOneMinorPatch() {
        for patch in ["16.23", "16.23.1"] {
            #expect(priors.matches(patch: patch))
            #expect(!priors.isCarryover(for: patch))
        }
        for patch in ["16.24", "16.24.1"] {
            #expect(priors.matches(patch: patch))
            #expect(priors.isCarryover(for: patch))
        }
        for patch in [nil, "", "16", "16..23", "16.23.", "16.23.beta", "16.24.1.2", "16.22.1", "16.25.1", "17.1.1"] {
            #expect(!priors.matches(patch: patch))
            #expect(!priors.isCarryover(for: patch))
        }
    }

    @MainActor @Test func pendingCatalogKeepsChampSelectRatesAndEmpiricalVarusBuilds() async throws {
        var sources = try MayhemCatalogLoadingTests().sources()
        sources["https://ddragon.leagueoflegends.com/api/versions.json"] = Data(#"["16.24.1","16.23.1"]"#.utf8)
        sources["https://ddragon.leagueoflegends.com/cdn/16.23.1/data/en_US/champion.json"] = Data(
            #"{"version":"16.23.1","data":{"Varus":{"id":"Varus","key":"110","name":"Varus","tags":["Marksman","Mage"]}}}"#.utf8)
        let data = MayhemDataStore(fetch: { [sources] url in
            guard let bytes = sources[url] else { throw URLError(.fileDoesNotExist) }
            return bytes
        })
        await data.load()
        try #require(data.loaded && data.catalog.patch == "16.23.1")
        #expect(data.fallbackCatalogLabel == "Catalog 16.23 · 16.24 pending")
        #expect(data.allowsPatchMatchedStats)

        let store = MayhemLiveStore(data: data)
        store.isPreview = true
        store.setPreviewChampSelect(localKey: "varus", allyKeys: [], benchKeys: [])
        let pick = try #require(store.champSelectAdvice?.currentPick)
        #expect(pick.winRate == 49.11 && pick.reason.contains("49.1% WR"))

        // Exercise the planner with the complete decoded shop for the fallback patch.
        data.catalog.items = try catalog().items
        let state = MayhemContext(championKey: "varus", championName: "Varus", level: 1)
        store.context = state
        store.reanalyze()
        let plans = try #require(store.analysis?.itemRoutes)
        try #require(!plans.isEmpty)
        #expect(plans.map(\.itemIDs) == routes(state, in: data.catalog).map(\.itemIDs))
    }

    @Test func legacyPriorsAndGradeBoundaries() throws {
        let old = Data(#"{"version":1,"patch":"16.23","classCurves":{},"championWR":{},"slotTiming":{},"empiricalPairs":{}}"#.utf8)
        let decoded = try JSONDecoder().decode(MayhemMetaPriors.self, from: old)
        #expect(decoded.championItems.isEmpty && decoded.championBuilds.isEmpty && decoded.championAugments.isEmpty)
        #expect([4, 2, 0.5, -1.2, -3, -3.01].map(MayhemMetaPriors.grade(forDelta:)) == ["OP", "S", "A", "B", "C", "D"])
        let row = try #require(priors.empiricalAugmentDelta(for: 1068, championKey: "MonkeyKing"))
        #expect(priors.empiricalAugmentDelta(for: 1068, championKey: "wukong", minimumGames: row.games + 1) == nil)
    }

    @Test func sharedWandSupportsTheGuideAndCatalystCanStillStartRod() throws {
        let data = try catalog()
        var state = MayhemContext(championKey: "ryze", championName: "Ryze", level: 3, ownedItemIDs: [1026])
        let guide = 3118
        #expect(data.items[guide]?.componentIDs.contains(1026) == true)
        func firstPurchase(rates: [Int: Double] = [:]) -> Int? {
            MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: [[guide]],
                empiricalItemPickRates: rates, now: state.capturedAt).itemRoutes.first?.itemIDs.first
        }
        #expect(firstPurchase() == guide)
        state.ownedItemIDs = [3803]
        #expect(firstPurchase() == 6657)
        #expect(firstPurchase(rates: [guide: 10, 6657: 4.9]) == guide)
        #expect(firstPurchase(rates: [guide: 10, 6657: 5]) == 6657)
    }

    @Test func unfinishedAndConvertedAttackSpeedDoNotCreateAnAttackBuild() throws {
        let data = try catalog()
        var state = MayhemContext(championKey: "sona", championName: "Sona", ownedItemIDs: [6655, 1043],
                                  heldSelectionConfirmed: true)
        let probe = try #require(data.items[3094])
        func acceptsAttackItem() -> Bool {
            MayhemBuildPlanner.profile(context: state, catalog: data, guide: []).acceptsSynergy(probe)
        }
        #expect(!acceptsAttackItem())
        state.ownedItemIDs = [6655, 3115]
        #expect(acceptsAttackItem())
        state.heldAugmentIDs = [2018]
        #expect(!acceptsAttackItem())
    }

    @Test func everyOpeningRouteIsLegalAndChampionSupported() throws {
        let data = try catalog()
        #expect(Set(data.champions.keys) == Set(priors.championWR.keys))
        for key in priors.championWR.keys.sorted() {
            let state = MayhemContext(championKey: key, championName: key, level: 1)
            let builds = priors.empiricalBuilds(for: key)
            let cores = Set(builds.flatMap(\.items))
            // Match the shop purchase of a verified core (e.g. Diadem of Songs is bought as Whispering Circlet).
            let shopCores = Set(cores.map { data.items[$0]?.purchaseFormID ?? $0 })
            let rates = priors.empiricalItemPickRates(for: key)
            #expect(cores.union(rates.keys).isSubset(of: data.items.keys), "\(key) fixture coverage")
            let plans = routes(state, in: data)
            #expect(!plans.isEmpty, "\(key) has no opening route")
            for plan in plans {
                #expect(MayhemCoachEngine.validateRoute(itemIDs: plan.itemIDs, context: state, catalog: data, now: state.capturedAt), "\(key) \(plan.itemIDs)")
                for id in plan.itemIDs {
                    let item = try #require(data.items[id])
                    #expect(item.isBoot || rates[id, default: 0] >= 1 || shopCores.contains(id), "\(key) / \(item.name)")
                }
            }
        }
    }

    @Test func liveInventoriesAndHeldCardsExcludeOffBuildPurchases() throws {
        let data = try catalog()
        let cases: [(String, [Int], [Int], Set<Int>)] = [
            ("gwen", [1026], [], [6657]), ("kayle", [1026], [], [6657]),
            ("gwen", [], [1115], [3094]), ("kayle", [2510, 3115, 3089, 4646], [1129], [3087]),
            ("ambessa", [1018], [3078], [3087]), ("sona", [3040, 1043], [1056], [3119, 3115, 3087])
        ]
        for (key, inventory, held, excluded) in cases {
            let state = MayhemContext(championKey: key, championName: key, level: 11, ownedItemIDs: inventory,
                                      heldAugmentIDs: held, heldSelectionConfirmed: true)
            let plans = routes(state, in: data)
            #expect(!plans.isEmpty, "\(key) \(inventory)")
            #expect(Set(plans.flatMap(\.itemIDs)).isDisjoint(with: excluded), "\(key) \(inventory)")
            for card in held {
                let strip = try #require(MayhemAugmentItemGuide.bundled.recommend(for: card, context: state,
                    catalog: data, plannedItemIDs: Array(excluded), empiricalItemPickRates: priors.empiricalItemPickRates(for: key)))
                #expect(Set(strip.items.map(\.id)).isDisjoint(with: excluded), "\(key) card \(card)")
            }
        }
    }

    @MainActor @Test func sonaChangesFromMoonstoneToAnAPCoreAfterLudens() throws {
        let store = MayhemLiveStore()
        store.data.catalog = try catalog()
        store.data.loaded = true
        store.isPreview = true
        store.context = .init(championKey: "sona", championName: "Sona", level: 1)
        store.reanalyze()
        let opening = try #require(store.analysis?.itemRoutes.first)
        #expect(opening.itemIDs.first == 6617)
        store.context?.ownedItemIDs = [6655]
        store.reanalyze()
        let pivot = try #require(store.analysis?.itemRoutes.first)
        #expect([3100, 3003, 4645, 3089].contains(pivot.itemIDs.first ?? 0), "\(pivot.itemIDs)")
        #expect(Set(pivot.itemIDs).isDisjoint(with: [6617, 6621]))
    }

    @Test func globalItemRowsRespectChampionPickRatesAndOwnedItems() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try MayhemLocalMatchStatsTests.fixture(at: directory)
        let observed = Dictionary(uniqueKeysWithValues: ["3031", "3087", "3094"].map {
            ($0, ["games": 500, "pickRate": 10, "winRate": 55])
        })
        try JSONEncoder().encode(["68": observed]).write(to: directory.appendingPathComponent("augment_item_recent7.json"))
        let stats = try MayhemLocalMatchStats.load(from: directory)
        let data = try catalog()
        let state = MayhemContext(championKey: "jinx", championName: "Jinx", ownedItemIDs: [3094])
        let items = stats.topItems(for: 1068, context: state, catalog: data, eligibleIDs: [3031, 3087],
                                   empiricalItemPickRates: [3031: 1, 3087: 0.99])
        #expect(Set(items) == [3031, 3094])
    }

    @Test func tearExclusivitySurvivesMissingGroupsAndEvolvedInventory() throws {
        var data = try catalog()
        let tears = [3003, 3040, 3004, 3042, 3119, 3121]
        for id in tears {
            data.items[id]?.exclusiveGroups = []
            data.items[id]?.exclusiveGroup = nil
        }
        var state = MayhemContext(championKey: "sona", championName: "Sona", ownedItemIDs: [3040])
        #expect(Set(MayhemCoachEngine.allowedItemIDs(context: state, catalog: data)).isDisjoint(with: tears))
        state.ownedItemIDs = []
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3003, 3119], context: state, catalog: data))
    }

    @Test func allyClaimedIvernIsUnavailableEvenOnStaleCardsAndBench() throws {
        let session = MayhemChampSelectSession(localChampionID: 37, allyChampionIDs: [427], benchChampionIDs: [427, 10],
            personalCardIDs: [427, 887], timeLeftSeconds: 18, queueLabel: "ARAM Mayhem", isMayhemQueue: true)
        let result = MayhemChampSelectAdvisor.analyze(session: session, catalog: try catalog(),
            championKeyByID: { [37: "sona", 427: "ivern", 10: "kayle", 887: "gwen"][$0] },
            canonicalIDForKey: { $0.capitalized }, matchStats: nil)
        #expect(Set(result.candidates.map(\.championKey)) == ["sona", "kayle"])
        #expect(try #require(result.bestPick).championKey != "ivern")
    }

    @MainActor @Test func caitlynClickLockTracksRerollsAndPickerDismissal() {
        let cards = zip([2026, 1404, 1105], [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: HintAnchor(x: $0.1, y: 0.55))
        }
        // The live reroll, each independent release condition, and an unchanged closing frame.
        for (reroll, visibleAt, expected) in [(true, 0.8, 1105), (true, 0.2, 1105),
                                               (false, 1.5, 1105), (false, 1.49, 1404), (false, 0.55, 1404)] {
            let store = MayhemLiveStore()
            let start = Date(timeIntervalSinceReferenceDate: 0)
            store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.593, y: 0.356), now: start)
            var next = cards
            if reroll { next[0] = RecognizedCard(id: 2016, anchor: cards[0].anchor) }
            store.observeOfferedCards(next, choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(visibleAt))
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.705, y: 0.448), now: start.addingTimeInterval(1.6))
            for delay in [1.7, 2.4] {
                store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(delay))
            }
            #expect(store.heldIDs == [expected], "reroll=\(reroll), visible at \(visibleAt)")
        }
    }

    @MainActor @Test func continuousSampledPressKeepsThePickUnlessTheOfferRerolls() {
        let cards = zip([2026, 1404, 1105], [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: HintAnchor(x: $0.1, y: 0.55))
        }
        let start = Date()
        for reroll in [false, true] {
            let store = MayhemLiveStore()
            var offer = cards
            for delay in [0.0, 0.3, 0.6, 0.7, 1.4] {
                let visible = delay <= 0.6
                if reroll && delay == 0.3 { offer[0] = RecognizedCard(id: 2016, anchor: cards[0].anchor) }
                store.observeOfferedCards(visible ? offer : [], choiceVisible: visible, exactTriple: visible,
                    pointer: CGPoint(x: 0.50, y: 0.55), leftMouseDown: delay < 1, now: start.addingTimeInterval(delay))
            }
            #expect(store.heldIDs == (reroll ? [] : [1404]))
        }
    }

    @MainActor @Test func matchingEvidenceSurvivesRoutinePatchCheckAndBlendsSparseRows() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stats = try MayhemLocalMatchStatsTests.fixture(at: directory)
        let data = MayhemDataStore(fetch: { _ in throw URLError(.notConnectedToInternet) })
        data.catalog = try catalog()
        data.loaded = true
        let store = MayhemLiveStore(data: data, matchStats: stats)
        store.context = .init(championKey: "wukong", championName: "Wukong", level: 1)
        data.markPatchCheckPending()
        let local = try #require(stats.championAugmentGrade(for: 1068, championKey: "wukong", catalog: data.catalog))
        let patch = try #require(priors.empiricalAugmentDelta(for: 1068, championKey: "MonkeyKing"))
        let games = local.games + patch.games
        let delta = (local.delta * Double(local.games) + patch.delta * Double(patch.games)) / Double(games)
        let blend = try #require(store.aramMayhemBadgeRating(for: 1068))
        #expect(blend.value == MayhemMetaPriors.grade(forDelta: delta))
        #expect(blend.detail.contains("Blended patch estimate") && blend.detail.contains(games.formatted()))
        let localOnly = try #require(stats.championAugmentGrade(for: 1045, championKey: "wukong", catalog: data.catalog))
        #expect(store.aramMayhemBadgeRating(for: 1045)?.value == localOnly.grade)
        store.context?.championKey = "jinx"
        #expect(store.aramMayhemBadgeRating(for: 1068)?.detail.contains("Champion match model") == true)
        await data.refreshForMatch()
        #expect(store.aramMayhemBadgeRating(for: 1068) == nil)
        store.context?.championKey = "wukong"
        #expect(store.aramMayhemBadgeRating(for: 1045) == nil)
    }
}

extension FullRosterSanityAuditTests {
    @Test func draftProtectsTheOnlySustainedDamageAndDoesNotCountUtilityAsACarry() throws {
        var data = try catalog()
        data.patch = "16.24.1"
        func draft(_ pick: String, _ allies: [String], _ bench: [String]) -> MayhemChampSelectRecommendation {
            let keys = [pick] + allies + bench
            let session = MayhemChampSelectSession(localChampionID: 1, allyChampionIDs: allies.indices.map { 2 + $0 },
                benchChampionIDs: bench.indices.map { allies.count + 2 + $0 }, timeLeftSeconds: 20, queueLabel: "ARAM Mayhem")
            return MayhemChampSelectAdvisor.analyze(session: session, catalog: data,
                championKeyByID: { keys[$0 - 1] }, canonicalIDForKey: { $0 }, matchStats: nil, blendChampionPriors: true)
        }
        let team = ["morgana", "pyke", "swain", "sylas"]
        let jinx = draft("jinx", team, ["senna", "bard", "skarner", "ksante", "lillia", "gragas", "lulu", "orianna"])
        #expect(jinx.teamSummary.adCount == 1)
        #expect(!jinx.shouldSwap)
        #expect(jinx.currentPick?.reason.contains("prior 16.23") == true)
        let lillia = draft("lillia", team, ["jinx"])
        #expect(lillia.teamSummary.needs.contains("Needs Sustained DPS"))
        let poppy = draft("poppy", ["fiddlesticks", "leblanc", "anivia", "hwei"], ["janna"])
        #expect(poppy.teamSummary.adCount == 0)
        #expect(poppy.teamSummary.needs.contains("Needs AD"))
        #expect(poppy.currentPick?.compDelta == 2.4)
        let mageTeam = draft("janna", ["fiddlesticks", "leblanc", "anivia", "hwei"],
                             ["nami", "poppy", "wukong", "ryze", "reksai", "renekton"])
        #expect(mageTeam.shouldSwap && mageTeam.bestPick?.championKey == "reksai")
        let backline = ["leona", "braum", "ahri", "orianna"]
        let first = draft("jinx", backline, ["jhin"])
        let carry = try #require(first.currentPick)
        let jhin = try #require(first.candidates.first { $0.championKey == "jhin" })
        #expect(carry.compDelta > jhin.compDelta)
        let enchanter = draft("lulu", ["leona", "braum", "ahri", "orianna"], [])
        #expect(enchanter.currentPick?.fitTag != "+Sustain")
        #expect(draft("lulu", ["leona", "jinx", "ahri", "orianna"], []).currentPick?.fitTag == "+Sustain")
        #expect(draft("jinx", ["lulu"], []).currentPick?.compDelta == 0)
    }

    @Test func carryAnswersOverwhelmingMagicWithoutGivingUpTheOpeningCore() throws {
        let data = try catalog()
        let builds = [("zyra", [6653, 3116]), ("zilean", [6655, 3157]), ("shaco", [6655, 6653]),
                      ("chogath", [3143, 3083]), ("taliyah", [6655, 3089])]
        var state = MayhemContext(championKey: "jinx", championName: "Jinx", level: 14,
            enemies: builds.map { .init(championKey: $0.0, name: $0.0, level: 14, items: $0.1) })
        let resistance: Set<Int> = [3156, 3139, 3091]
        let opening = try #require(routes(state, in: data).first)
        #expect(resistance.isDisjoint(with: opening.itemIDs.prefix(2)))
        state.ownedItemIDs = [3032, 3031, 3006, 3036]
        let late = try #require(routes(state, in: data).first)
        #expect(!resistance.isDisjoint(with: late.itemIDs), "\(late.itemIDs)")
        state.ownedItemIDs.append(6673)
        let shieldbow = try #require(routes(state, in: data).first)
        #expect(!shieldbow.itemIDs.contains(3156))
        #expect(!resistance.isDisjoint(with: shieldbow.itemIDs), "\(shieldbow.itemIDs)")
        #expect(shieldbow.hudReason?.contains("magic") == true)
        state.enemies = builds.map { .init(championKey: $0.0, name: $0.0, items: [1052]) }
        let components = try #require(routes(state, in: data).first)
        #expect(resistance.isDisjoint(with: components.itemIDs), "\(components.itemIDs)")
    }

    @Test func upgradeImmolateFinishesTheMatchingResistEvenWithSparsePriors() throws {
        var data = try catalog()
        var card = MayhemAugment(id: 1319, name: "Upgrade Immolate",
            effect: "Upgrade Sunfire Aegis and Hollow Radiance.", evidence: .source)
        card.linkedItemIDs = [6664, 3068]
        data.augments[1319] = card
        for (item, expected) in [(3089, 6664), (3031, 3068)] {
            var state = MayhemContext(championKey: "volibear", championName: "Volibear", level: 13,
                enemies: ["lux", "kogmaw", "rumble"].map { .init(championKey: $0, name: $0, items: [item]) },
                ownedItemIDs: [2510, 3111, 3087, 6660], heldAugmentIDs: [1319], heldSelectionConfirmed: true)
            let plan = try #require(routes(state, in: data).first)
            #expect(plan.itemIDs.first == expected, "\(item) -> \(plan.itemIDs)")
            #expect(plan.itemIDs.filter { [6664, 3068].contains($0) }.count == 1)
            #expect(plan.hudReason?.contains("Immolate") == true)
            var completed = state
            completed.ownedItemIDs = [2510, 3111, 3087, expected]
            let strip = try #require(MayhemAugmentItemGuide.bundled.recommend(for: 1319, context: completed,
                catalog: data, plannedItemIDs: [6664, 3068]))
            #expect(strip.items.map(\.id) == [expected])
            #expect(strip.items.first?.owned == true)
            state.heldSelectionConfirmed = false
            let ordinary = try #require(routes(state, in: data).first)
            #expect(!ordinary.itemIDs.contains(expected))
        }
    }

    @Test func sustainCoverageChangesThePenetrationDecision() throws {
        let data = try catalog()
        var state = MayhemContext(championKey: "gangplank", championName: "Gangplank", level: 14,
            enemies: [.init(championKey: "vladimir", name: "Vladimir", items: [3089, 3157])],
            ownedItemIDs: [3031, 3158, 3508, 6676])
        func next() throws -> Int { try #require(routes(state, in: data).first?.itemIDs.first) }
        #expect(try next() == 3033)
        state.allies = [.init(championKey: "poppy", name: "Poppy", items: [3075])]
        #expect(try next() == 3033)
        state.allies = [.init(championKey: "brand", name: "Brand", items: [3165]),
                        .init(championKey: "ashe", name: "Ashe", items: [3033])]
        #expect(try next() == 3036)
        state.allies = []
        state.enemies = ["ashe", "jinx"].map { .init(championKey: $0, name: $0, items: [3072]) }
        #expect(try next() == 3033)
        state.enemies.append(.init(championKey: "draven", name: "Draven", items: [3072]))
        let skew = try #require(routes(state, in: data).first)
        #expect(Set(skew.itemIDs) == [6333, 3033], "\(skew.itemIDs)")
        state.enemies = [.init(championKey: "ashe", name: "Ashe", items: [3072, 3153, 3139])]
        #expect(try next() == 3036)
        state.enemies = [.init(championKey: "sion", name: "Sion", items: [3083, 3084])]
        #expect(try next() == 3036)
        state.enemies = ["ashe", "jinx"].map { .init(championKey: $0, name: $0, items: [3184, 2140]) }
        #expect(try next() == 3036)
        state.enemies = [.init(championKey: "draven", name: "Draven", items: [3072]),
                         .init(championKey: "darius", name: "Darius", items: [3156])]
        #expect(try next() == 3036)
        #expect(MayhemCompAugmentFit.profile(context: state, catalog: data).enemyHealing == 1)
    }

    @Test func magePreservesPenetrationAgainstIncidentalSustain() throws {
        let data = try catalog()
        let state = MayhemContext(championKey: "ryze", championName: "Ryze", level: 18, enemies: [
            .init(championKey: "hwei", name: "Hwei", items: [2503, 3070, 3020, 6653, 3089], kills: 7),
            .init(championKey: "corki", name: "Corki", items: [6653, 2031, 2503, 3008, 1018, 3031], kills: 10),
            .init(championKey: "draven", name: "Draven", items: [3006, 3072, 3094, 6676, 3031], kills: 18),
            .init(championKey: "xayah", name: "Xayah", items: [6675, 3031, 3046, 1001, 3123, 6695], kills: 9),
            .init(championKey: "darius", name: "Darius", items: [3071, 3111, 6333, 3156], kills: 4)
        ], ownedItemIDs: [6657, 2522, 3003])
        let plan = try #require(routes(state, in: data).first)
        #expect(plan.itemIDs.contains(3135))
        #expect(!plan.itemIDs.contains(3165))
    }

    @MainActor @Test func coreTitleGoldAndReasonReferToTheSameItemWhenBootsAreNext() throws {
        let store = MayhemLiveStore()
        let data = try catalog()
        store.data.catalog = data
        store.data.loaded = true
        store.isPreview = true
        store.context = .init(championKey: "ivern", championName: "Ivern", gold: 125, level: 10)
        store.setHeld(2018)
        store.context?.ownedItemIDs = Array(try #require(store.analysis?.itemRoutes.first).itemIDs.prefix { $0 != 3006 })
        store.reanalyze()
        let route = try #require(store.analysis?.itemRoutes.first)
        #expect(store.overlayNextItemID == 3006)
        #expect(route.hudReason?.contains("Purist") == true)
        let core = try #require(store.overlayNextCoreItemID.flatMap { data.items[$0] })
        #expect(core.id != 3006)
        #expect(store.overlayCorePurchaseTitle == core.name)
        #expect(store.overlayCoreGoldShortfall == core.totalCost - 125)
        let reason = try #require(store.overlayBuildReason)
        #expect(reason == route.nextCoreReason)
        #expect(reason != route.hudReason)
    }
}
