import Foundation
import Testing
@testable import MayhemLiveCore

struct CriticalBuildTests {
    private func card(_ id: Int, _ text: String) -> MayhemAugment {
        MayhemAugment(id: id, name: "Augment \(id)", effect: text, tags: [], evidence: .inferred)
    }

    @Test func onlyKnownPermanentChanceGrantsContribute() {
        #expect(MayhemCriticalStrike.grantedChance(card(1077,
            "Gain 25% Crit Chance and 12% Lifesteal on Critical Strikes . Total Healing Done: [unknown live counter: f2]")) == 0.25)
        #expect(MayhemCriticalStrike.grantedChance(card(1328,
            "Your basic Attack stacks 6% Attack Speed on Critical Strikes up to 10 stacks. Gain 25% Crit chance .")) == 0.25)
        for text in ["Gain 25% crit chance for 5 seconds.", "On a takedown, gain 25% crit chance.",
                     "Gain [unknown value: CritGranted] Crit Chance.", "Gain 101% Crit Chance."] {
            #expect(MayhemCriticalStrike.grantedChance(card(1, text)) == 0)
        }
    }

    @Test func chanceSaturatesButCritDamageStillBenefitsFromExistingChance() {
        func fit(_ chance: Double, _ added: Double, _ damage: Double, triggered: Bool = false) -> Double {
            MayhemCriticalStrike.fit(chance: chance, bonusDamage: 0, addedChance: added, addedDamage: damage,
                                     rewardsCriticalAttacks: triggered)
        }
        #expect(fit(0.5, 0.25, 0) > fit(0.90, 0.25, 0))
        #expect(fit(1, 0.25, 0, triggered: true) == 0)
        #expect(fit(1, 0.25, 0.30) > fit(0, 0.25, 0.30))
        #expect(fit(0.50, 0.25, 0, triggered: true) > fit(0.50, 0.25, 0))
    }

    @Test func shopRequiresANumericCritDamageModifier() throws {
        let map = #"{"Maps/Shipping/Map12/Modes/KIWI":{"itemLists":["list"]},"list":{"__type":"GameModeItemList","mItems":["Items/1","Items/2"]}}"#
        let definitions = #"{"Items/1":{"__type":"ItemData","mFlatCritDamageMod":0.3},"Items/2":{"__type":"ItemData","mFlatCritDamageMod":true}}"#
        let catalog = try MayhemCatalogDecoder.applyingKiwiShop(items: [1: .init(id: 1, name: "A"), 2: .init(id: 2, name: "B")],
            mapData: Data(map.utf8), itemData: Data(definitions.utf8))
        #expect(catalog[1]?.stats["FlatCritDamageMod"] == 0.3)
        #expect(catalog[2]?.stats["FlatCritDamageMod"] == nil)
    }

    @Test func healthThresholdNeedsBothPatchConstantsAndMatchingEffect() throws {
        let effect = "Deal up to 15% bonus damage against champions based on their bonus Health. Maximum damage bonus reached at 1500 bonus Health."
        let definitions = #"{"Items/1":{"__type":"ItemData","mDataValues":[{"mName":"MaxBonusDamagePercent","mValue":0.15},{"mName":"MaxBonusHealth","mValue":1500}]},"Items/2":{"__type":"ItemData","mDataValues":[{"mName":"MaxBonusDamagePercent","mValue":0.15},{"mName":"MaxBonusHealth","mValue":1500}]}}"#
        let map = #"{"Maps/Shipping/Map12/Modes/KIWI":{"itemLists":["list"]},"list":{"__type":"GameModeItemList","mItems":["Items/1","Items/2"]}}"#
        let catalog = try MayhemCatalogDecoder.applyingKiwiShop(items: [
            1: .init(id: 1, name: "Matching effect", effect: effect),
            2: .init(id: 2, name: "Different effect", effect: "Provides additional health.")],
            mapData: Data(map.utf8), itemData: Data(definitions.utf8))
        #expect(catalog[1]?.stats["TargetBonusHealthThreshold"] == 1500)
        #expect(catalog[1]?.stats["MaxBonusDamageVsHealth"] == 0.15)
        #expect(catalog[2]?.stats["MaxBonusDamageVsHealth"] == nil)
    }

    @Test func completingCritItemConsumesItsOwnedCritComponent() throws {
        let component = MayhemItem(id: 1, name: "Crit component", isFinished: false, stats: ["FlatCritChanceMod": 0.15])
        let upgrade = MayhemItem(id: 2, name: "Crit damage completion", effect: "Attack damage and critical strike chance.",
            tags: [.attackDamage], evidence: .source, totalCost: 3500, componentIDs: [1],
            stats: ["FlatPhysicalDamageMod": 75, "FlatCritChanceMod": 0.25, "FlatCritDamageMod": 0.3],
            isMayhemShopVerified: true)
        let data = MayhemCatalog(items: [1: component, 2: upgrade],
            augments: [10: card(10, "Gain 50% Crit Chance.")],
            champions: ["fixture": .init(key: "fixture", name: "Marksman", tags: [.marksman])])
        let context = MayhemContext(championKey: "fixture", championName: "Marksman", ownedItemIDs: [1],
            heldAugmentIDs: [10], heldSelectionConfirmed: true)
        let route = try #require(MayhemCoachEngine.analyze(context: context, catalog: data).itemRoutes.first)
        #expect(route.itemIDs == [2])
        #expect(route.reasons.first?.contains("75% listed crit chance") == true)
    }

    @Test(arguments: ["kayle", "twistedfate"])
    func hybridMagesNeedAnAttackCritCommitment(champion: String) throws {
        // 16.22.1 source classes and item stats, with the distinct attack
        // mechanics that establish each champion can use attack speed.
        let kit = champion == "kayle" ? "Kayle's attacks are empowered by the heavens as she levels up."
            : "Every 4 attacks, Twisted Fate deals bonus damage. In addition, his Attack Speed is increased."
        let shiv = MayhemItem(id: 3087, name: "Statikk Shiv", effect: "Your Energized Attacks fire chain lightning, applying On-Hit effects and dealing magic damage.",
            tags: [.attackSpeed, .abilityPower, .attackDamage], evidence: .source, totalCost: 2700,
            stats: ["FlatPhysicalDamageMod": 45, "FlatMagicDamageMod": 45, "PercentAttackSpeedMod": 0.30], isMayhemShopVerified: true)
        let nashor = MayhemItem(id: 3115, name: "Nashor's Tooth", effect: "Attacks deal bonus magic damage On-Hit.",
            tags: [.abilityPower, .attackSpeed], evidence: .source, totalCost: 3000,
            stats: ["FlatMagicDamageMod": 80, "PercentAttackSpeedMod": 0.50], isMayhemShopVerified: true)
        let edge = MayhemItem(id: 3031, name: "Infinity Edge", effect: "Critical strike damage.",
            tags: [.criticalStrike, .attackDamage], evidence: .source, totalCost: 3500,
            stats: ["FlatPhysicalDamageMod": 75, "FlatCritChanceMod": 0.25, "FlatCritDamageMod": 0.30], isMayhemShopVerified: true)
        let collector = MayhemItem(id: 6676, name: "The Collector", effect: "Critical strike chance.",
            tags: [.criticalStrike, .attackDamage], evidence: .source, totalCost: 3000,
            stats: ["FlatPhysicalDamageMod": 50, "FlatCritChanceMod": 0.25], isMayhemShopVerified: true)
        let source = MayhemCatalog(items: [3087: shiv, 3115: nashor, 3031: edge, 6676: collector],
            augments: [1077: card(1077, "Gain 25% Crit Chance and 12% Lifesteal on Critical Strikes."),
                       9: card(9, "Your healing and shields can critically strike. Gain 25% Crit Chance.")],
            champions: [champion: .init(key: champion, name: champion, effect: kit, tags: [.mage, .marksman], evidence: .source)])
        var context = MayhemContext(championKey: champion, championName: champion, level: 11, heldSelectionConfirmed: true)
        func first(_ guides: [[Int]] = []) throws -> Int {
            try #require(MayhemCoachEngine.analyze(context: context, catalog: source, routeCandidates: guides).itemRoutes.first?.itemIDs.first)
        }
        #expect(try [shiv.id, nashor.id].contains(first()))
        context.heldAugmentIDs = [9]
        #expect(try [shiv.id, nashor.id].contains(first()))
        context.heldAugmentIDs = [1077]
        #expect(try first() == edge.id)
        context.heldAugmentIDs = []
        context.ownedItemIDs = [collector.id]
        #expect(try first() == edge.id)
        context.ownedItemIDs = []
        #expect(try first([[edge.id, collector.id]]) == edge.id)
    }

    @Test func afterKrakenHeldUpgradesCritAndArmorChangeTheNextBuy() throws {
        func item(_ id: Int, _ name: String, ad: Double, extra: [String: Double] = [:],
                  tags: [MechanicTag] = []) -> MayhemItem {
            var stats = extra
            stats["FlatPhysicalDamageMod"] = ad
            return MayhemItem(id: id, name: name, effect: "Provides listed attack damage.", tags: [.attackDamage] + tags, evidence: .source, totalCost: 3000,
                stats: stats, isMayhemShopVerified: true)
        }
        let kraken = item(6672, "Kraken Slayer", ad: 45, extra: ["PercentAttackSpeedMod": 0.40], tags: [.onHit])
        let collector = item(6676, "The Collector", ad: 50, extra: ["FlatCritChanceMod": 0.25])
        let infinity = item(3031, "Infinity Edge", ad: 75, extra: ["FlatCritChanceMod": 0.25, "FlatCritDamageMod": 0.30])
        let dance = item(6333, "Death's Dance", ad: 60, extra: ["FlatArmorMod": 50], tags: [.armor])
        let dominik = item(3036, "Lord Dominik's Regards", ad: 35,
            extra: ["FlatCritChanceMod": 0.25, "ArmorPenetrationFraction": 0.35], tags: [.armorPenetration])
        var enemyArmor = item(9000, "Enemy armor fixture", ad: 0, extra: ["FlatArmorMod": 100], tags: [.armor])
        enemyArmor.purchasable = false
        var upgrade = card(1320, "Executing enemies with The Collector increases its execute threshold.")
        upgrade.linkedItemIDs = [collector.id]
        var defensive = card(2, "Improve Death's Dance.")
        defensive.linkedItemIDs = [dance.id]
        let soul = card(1077, "Gain 25% Crit Chance and 12% Lifesteal on Critical Strikes.")
        let rhythm = card(1328, "Your basic Attack stacks 6% Attack Speed on Critical Strikes up to 10 stacks. Gain 25% Crit chance.")
        let data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: [kraken, collector, infinity, dance, dominik, enemyArmor].map { ($0.id, $0) }),
            augments: [soul.id: soul, rhythm.id: rhythm, upgrade.id: upgrade, defensive.id: defensive],
            champions: ["draven": .init(key: "draven", name: "Draven", effect: "Next attack deals bonus physical damage.", tags: [.marksman])])
        var state = MayhemContext(championKey: "draven", championName: "Draven", level: 13,
            enemies: ["Shen","Garen","Malzahar","Samira","Zeri"].map { .init(championKey: $0.lowercased(), name: $0) },
            ownedItemIDs: [kraken.id], heldAugmentIDs: [soul.id, rhythm.id], heldSelectionConfirmed: true)
        func route() throws -> MayhemItemRoute {
            try #require(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first)
        }
        state.offeredAugmentIDs = [upgrade.id]
        #expect(try route().itemIDs.first == infinity.id)
        state.offeredAugmentIDs = []
        state.heldAugmentIDs.append(upgrade.id)
        #expect(try route().itemIDs.prefix(2) == [collector.id, infinity.id])
        state.ownedItemIDs.append(collector.id)
        #expect(try route().reasons.first?.contains("100% listed crit chance") == true)
        state.ownedItemIDs.append(infinity.id)
        state.enemies[0].items = [enemyArmor.id, enemyArmor.id]
        #expect(try route().itemIDs.first == dominik.id)
        state.ownedItemIDs = [kraken.id]
        state.heldAugmentIDs = [defensive.id]
        state.enemies[3].items = [collector.id]
        #expect(try route().itemIDs.first == dance.id)
    }
}
