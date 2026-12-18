import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct TeamPurchaseTests {
    private let guide = MayhemAugmentItemGuide.bundled
    private let priors = MayhemMetaPriors.bundled

    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        data.augments[3049] = .init(id: 3049, name: "Armored Impact",
            effect: "After casting an Ability, your next Attack deals bonus physical damage.", evidence: .source)
        data.augments[1029] = .init(id: 1029, name: "Ethereal Weapon",
            effect: "Abilities apply On-Hit effects.", evidence: .source)
        data.augments[1320] = .init(id: 1320, name: "Upgrade Collector", effect: "Upgrade The Collector.", evidence: .source)
        data.augments[1320]?.linkedItemIDs = [6676]
        data.augments[1002] = .init(id: 1002, name: "Apex Inventor", effect: "Gain item haste.", evidence: .source)
        data.augments[3081] = .init(id: 3081, name: "Weapon of Destiny",
            effect: "Your first Legendary Item gains stats on takedowns.", evidence: .source)
        data.augments[1205] = .init(id: 1205, name: "ADAPt",
            statConversion: .init(direction: .bonusADToAP, rate: 1.66666, destinationAmp: 0.15))
        data.augments[1206] = .init(id: 1206, name: "escAPADe",
            statConversion: .init(direction: .apToBonusAD, rate: 0.60, destinationAmp: 0.15))
        return data
    }

    private func purchase(_ state: MayhemContext, _ data: MayhemCatalog) throws -> MayhemItemRoute {
        let builds = priors.empiricalBuilds(for: state.championKey)
        let result = MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: builds.map(\.items),
            routeSampleCounts: Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max),
            empiricalItemPickRates: priors.empiricalItemPickRates(for: state.championKey),
            curatedSynergyItems: guide.plannerSynergyMap(catalog: data),
            chooseOneAugmentIDs: guide.chooseOneAugmentIDs(catalog: data), now: state.capturedAt)
        for route in result.itemRoutes {
            #expect(MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs, context: state, catalog: data, now: state.capturedAt),
                    "\(state.championKey) \(route.itemIDs)")
        }
        return try #require(result.itemRoutes.first)
    }

    private func roster(_ keys: [String], item: Int) -> [MayhemPlayer] {
        keys.map { .init(championKey: $0, name: $0, level: 11, items: [item]) }
    }

    @Test func bruiserMakesRoomForAlliedPenAndKeepsMutuallyExclusiveItemsSeparate() throws {
        let data = try catalog()
        for (champion, core) in [("wukong", 6610), ("aatrox", 6692), ("darius", 3078), ("jayce", 126697)] {
            var state = MayhemContext(championKey: champion, championName: champion, level: 11,
                allies: roster(["ashe", "jinx"], item: 3036), enemies: roster(["sion", "ornn"], item: 3075),
                ownedItemIDs: [core])
            let next = try purchase(state, data)
            #expect(next.itemIDs.prefix(2).contains(3071), "\(champion) \(next.itemIDs)")
            #expect(Set(next.itemIDs).isDisjoint(with: [3033, 3036, 6694]))
            state.ownedItemIDs.append(3036)
            #expect(try !purchase(state, data).itemIDs.contains(3071))
        }
    }

    @Test func repeatedMagicAndFrontlineAuraHaveSeparateUsers() throws {
        let data = try catalog()
        let allies = roster(["viktor", "ahri"], item: 3135)
        let enemies = roster(["sion", "ornn"], item: 2504)
        for (champion, core) in [("brand", 2503), ("singed", 6657), ("rumble", 6653), ("swain", 6657)] {
            var state = MayhemContext(championKey: champion, championName: champion, level: 11,
                allies: allies, enemies: enemies, ownedItemIDs: [core])
            let path = try purchase(state, data).itemIDs
            #expect(path.prefix(2).contains(8010), "\(champion) \(path)")
            #expect(Set(path).isDisjoint(with: [3135, 3137]))
            if champion == "brand" { #expect(!path.contains(8020)) }
            state.ownedItemIDs.append(3135)
            #expect(try !purchase(state, data).itemIDs.contains(8010))
        }
        let tank = MayhemContext(championKey: "amumu", championName: "Amumu", level: 11,
            allies: allies, enemies: enemies, ownedItemIDs: [3068])
        let route = try purchase(tank, data)
        #expect(route.itemIDs.prefix(2).contains(8020))
        #expect(!route.itemIDs.contains(8010))
    }

    @Test func sparseShopRowsStillRejectTwoPenetrationItemsOnOneHolder() throws {
        var data = try catalog()
        for id in [3071, 3036, 3302, 8010, 3135] { data.items[id]?.exclusiveGroups = [] }
        let state = MayhemContext(championKey: "jax", championName: "Jax", level: 14)
        for route in [[3071, 3036], [3071, 3302], [8010, 3135], [8010, 3302]] {
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: route, context: state, catalog: data))
        }
    }

    @Test func collectorRushRequiresItsUpgradeAgainstTwoFrontliners() throws {
        let data = try catalog()
        for key in ["aphelios", "draven", "caitlyn", "jinx"] {
            var state = MayhemContext(championKey: key, championName: key, level: 3,
                enemies: roster(["sion", "ornn"], item: 3075), heldAugmentIDs: [1320], heldSelectionConfirmed: false)
            #expect(try purchase(state, data).itemIDs.first != 6676)
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [6676], context: state, catalog: data))
            state.heldSelectionConfirmed = true
            #expect(MayhemCoachEngine.validateRoute(itemIDs: [6676], context: state, catalog: data))
            state.heldSelectionConfirmed = false
            state.enemies.removeLast()
            #expect(MayhemCoachEngine.validateRoute(itemIDs: [6676], context: state, catalog: data))
        }
    }

    @Test func impactBuildsArmorWithoutCritWhileButterfliesInvestInAllies() throws {
        let data = try catalog()
        for held in [[3049], [3049, 1029]] {
            let state = MayhemContext(championKey: "rammus", championName: "Rammus", level: 3,
                enemies: roster(["sion", "ornn"], item: 3075), heldAugmentIDs: held, heldSelectionConfirmed: true)
            let route = try purchase(state, data)
            let ids = route.itemIDs
            #expect(ids.prefix(2).contains(6665), "\(ids)")
            #expect(!Set(ids.prefix(2)).isDisjoint(with: [3075, 3110, 3143]), "\(ids)")
            #expect(Set(ids).isDisjoint(with: [3036, 3033]), "\(ids)")
            #expect(ids.filter { (data.items[$0]?.stats["FlatArmorMod"] ?? 0) >= 30 }.count >= 2)
            #expect(!ids.contains(3084))
        }
        for key in ["sona", "lulu", "nami"] {
            let state = MayhemContext(championKey: key, championName: key, level: 6,
                heldAugmentIDs: [3163, 1002], heldSelectionConfirmed: true)
            let route = try purchase(state, data)
            #expect(Set([6620, 6621]).isSubset(of: route.itemIDs.prefix(4)), "\(key) \(route.itemIDs)")
            #expect(!route.itemIDs.contains(3084))
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3084], context: state, catalog: data))
        }
    }

    @Test func conversionsPreserveAttackDeliveryAndDoNotInventMarksmageDamage() throws {
        let data = try catalog()
        let caster = MayhemContext(championKey: "ahri", championName: "Ahri", level: 12,
            heldAugmentIDs: [1205], heldSelectionConfirmed: true)
        let ap = try purchase(caster, data)
        #expect(Set(ap.itemIDs).isDisjoint(with: [3085, 3094, 3115, 3124, 3031]), "\(ap.itemIDs)")
        let manaless = MayhemContext(championKey: "vladimir", championName: "Vladimir",
            heldAugmentIDs: [1205], heldSelectionConfirmed: true)
        #expect(try !purchase(manaless, data).itemIDs.contains(3004))
        var attacker = MayhemContext(championKey: "kayle", championName: "Kayle", level: 12,
            heldAugmentIDs: [1129], heldSelectionConfirmed: true)
        #expect(try purchase(attacker, data).itemIDs.prefix(2).contains(3115))
        attacker.heldAugmentIDs.append(1206)
        let reverse = try purchase(attacker, data)
        #expect(Set(reverse.itemIDs).isDisjoint(with: [3003, 4633]))
        #expect(!reverse.reasons.contains { $0.contains("Confirmed Marksmage") || $0.contains("held Marksmage") })
    }

    @Test func firstLegendaryMatchesTheRoleAndStopsInfluencingLaterPurchases() throws {
        let data = try catalog()
        for (key, expected) in [("sona", 6621), ("ziggs", 4645), ("jinx", 3072), ("aatrox", 2517)] {
            var state = MayhemContext(championKey: key, championName: key, level: 3,
                heldAugmentIDs: [3081], heldSelectionConfirmed: true)
            let route = try purchase(state, data)
            #expect(route.itemIDs.first == expected, "\(key) \(route.itemIDs)")
            #expect(route.hudReason?.contains("first legendary") == true)
            state.ownedItemIDs = [expected]
            let next = try purchase(state, data)
            #expect(next.hudReason?.contains("first legendary") != true)
        }
    }

    @Test func holdTearToKeepTheFinishOpenAndRejectLateStackStarts() throws {
        var data = try catalog()
        var state = MayhemContext(championKey: "ryze", championName: "Ryze", level: 14, gameTime: 720)
        for id in [3084, 6657, 3003, 3004, 3119, 2526] {
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [id], context: state, catalog: data))
        }
        state.ownedItemIDs = [3070, 2503, 6653]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3003], context: state, catalog: data))
        state.gameTime = 530
        state.ownedItemIDs = [2503, 6653]
        for id in [3084, 6657, 3003, 126697] {
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [id], context: state, catalog: data))
        }
        state.ownedItemIDs = [2530]
        for id in [2526, 2530, 3003] { data.items[id]?.exclusiveGroups = [] }
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3003], context: state, catalog: data))
    }
}
