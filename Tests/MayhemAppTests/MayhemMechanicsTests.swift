import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemMechanicsTests {
    private let guide = MayhemAugmentItemGuide.bundled

    private func card(_ id: Int) throws -> MayhemAugment {
        .init(id: id, name: try #require(guide.entries[id]?.name))
    }

    private func shop() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        for id in [1029, 3049, 3081, 1225, 1054, 1134, 3086] {
            data.augments[id] = try card(id)
        }
        return data
    }

    @Test func allNamedPatchCardsHaveCompactTipsAndVerifiedShopReferences() throws {
        let data = try shop()
        let priors = MayhemMetaPriors.bundled
        let unsampled = [2080: "Snowblast", 2126: "Reload", 3170: "HEAVY", 3171: "POWER",
                         3172: "THRASH", 3173: "DOOM"]
        let patchEntries = guide.entries.values.filter { $0.id != 2134 }
        #expect(patchEntries.count == 240)
        for entry in patchEntries {
            #expect(entry.name == (priors.name(for: entry.id) ?? unsampled[entry.id]))
            let tip = try #require(entry.tip)
            #expect((1...140).contains(tip.count))
            #expect((entry.avoid?.count ?? 0) <= 28)
            #expect(tip.range(of: #"[0-9]+:[0-9]+|https?://|[{}]|[\r\n]"#, options: .regularExpression) == nil)
            #expect(entry.items.allSatisfy { data.items[$0]?.isMayhemShopVerified == true })
        }
        #expect(guide.entry(for: 2134, catalog: data) == nil)
        for items in guide.plannerSynergyMap(catalog: data).values {
            #expect(items.allSatisfy { data.items[$0]?.purchasable == true })
        }
    }

    @Test func failedKitTriggersOverrideItemAndTeamSynergies() throws {
        let data = try shop()
        let traps = [(1029, "Nasus"), (1029, "Camille"), (1029, "Talon"), (1029, "Ambessa"),
                     (1029, "Gangplank"), (1029, "Darius"), (1129, "Katarina"), (1004, "Kassadin"),
                     (3048, "Zeri"), (1104, "Malzahar"), (1170, "Azir"), (1071, "Azir"), (1115, "Azir")]
        for (id, champion) in traps {
            let state = MayhemContext(championKey: champion, championName: champion, enemies:
                ["Lux", "Jinx", "Ziggs", "Ashe"].map { MayhemPlayer(championKey: $0, name: $0) },
                ownedItemIDs: [3115, 3153])
            let fit = MayhemCompAugmentFit.evaluate(augment: try card(id), context: state, catalog: data)
            #expect(fit.delta <= -12 && fit.badgeTag == "CHAMP TRAP")
            if data.augments[id] != nil {
                let recommendation = try #require(guide.recommend(for: id, context: state, catalog: data))
                #expect(recommendation.items.isEmpty)
                #expect(recommendation.tip == fit.reasons.first)
            }
        }
        let reassigned = MayhemAugment(id: 1029, name: "Another Card")
        #expect(MayhemCompAugmentFit.championInteraction(augment: reassigned, championKey: "Talon") == nil)
        #expect(MayhemCompAugmentFit.championInteraction(augment: reassigned, championKey: "Kai'Sa") == nil)
    }

    @Test func mechanicsRewardTheRightKitAndDistinguishSimilarNames() throws {
        let matches = [(3049, "K'Sante"), (3163, "Sona"), (1029, "Kai'Sa"), (1029, "Teemo"),
                       (1054, "Xin Zhao"), (1058, "Hecarim"), (1104, "Heimerdinger"), (1225, "Vayne"),
                       (1048, "Smolder"), (1134, "Graves"), (1004, "Ryze"), (1045, "Lillia"),
                       (1310, "Viego"), (1081, "Ashe"), (1115, "Jinx"), (1129, "Azir"),
                       (1214, "Draven"), (2087, "Zilean"), (3086, "Braum"), (3048, "Jhin")]
        for (id, champion) in matches {
            let augment = try card(id)
            let fit = try #require(MayhemCompAugmentFit.championInteraction(augment: augment, championKey: champion))
            #expect(fit.delta >= 3 && fit.tag == "KIT SYNERGY", "\(id) × \(champion)")
            #expect(MayhemCompAugmentFit.championWarning(augment, championKey: champion) == nil)
        }
        let bounce = try card(3048)
        #expect(MayhemCompAugmentFit.championInteraction(augment: bounce, championKey: "Braum") == nil)
        let weapon = try card(1029)
        #expect(MayhemCompAugmentFit.championWarning(weapon, championKey: "Akali") == nil)
    }

    @Test func impactRespectsFrontlineIdentityAndEnemyShred() throws {
        let data = try shop()
        let card = try #require(data.augments[3049])
        var state = MayhemContext(championKey: "leona", championName: "Leona", enemies:
            ["Jinx", "Ezreal", "Caitlyn"].map { MayhemPlayer(championKey: $0, name: $0) })
        func ids() throws -> [Int] {
            try #require(guide.recommend(for: 3049, context: state, catalog: data, limit: 6,
                                         empiricalItemPickRates: [3084: 70])).items.map(\.id)
        }
        let early = try ids()
        #expect(Set(early) == [6665, 3075, 3110, 3143])
        let before = MayhemCompAugmentFit.evaluate(augment: card, context: state, catalog: data)
        state.enemies[0].items = [3071]
        let after = MayhemCompAugmentFit.evaluate(augment: card, context: state, catalog: data)
        #expect(after.delta < before.delta && after.reasons.contains { $0.contains("Black Cleaver") })
        state.enemies.append(.init(championKey: "soraka", name: "Soraka"))
        #expect(try Set(ids()).isDisjoint(with: [3033, 3036]))
        state.ownedItemIDs = [3078, 3153]
        let intoHealing = try ids()
        #expect(intoHealing.contains(3033) && !intoHealing.contains(3036))
        state.ownedItemIDs = [3071]
        #expect(try Set(ids()).isDisjoint(with: [3033, 3036]))
    }

    @Test func previewsPreserveRoleAndRejectUnavailableOrContradictoryItems() throws {
        var data = try shop()
        let sona = MayhemContext(championKey: "sona", championName: "Sona")
        let butterfly = try #require(guide.recommend(for: 3163, context: sona, catalog: data,
                                                     empiricalItemPickRates: [3084: 100]))
        #expect(butterfly.items.prefix(2).map(\.id) == [6620, 6621])
        #expect(!butterfly.items.contains { $0.id == 3084 })
        #expect(butterfly.tip?.contains("volume") == true)
        let weapon = try #require(guide.recommend(for: 3081, context: sona, catalog: data))
        #expect(weapon.items.map(\.id) == [6621])
        let mage = MayhemContext(championKey: "ziggs", championName: "Ziggs")
        let magic = try #require(guide.recommend(for: 3081, context: mage, catalog: data))
        #expect(magic.items.first?.id == 4645)
        let carry = MayhemContext(championKey: "jinx", championName: "Jinx")
        data.items[3153]?.isMayhemShopVerified = false
        let dual = try #require(guide.recommend(for: 1225, context: carry, catalog: data))
        #expect(dual.items.map(\.id) == [6672])
        #expect(carry.heldAugmentIDs.isEmpty && !carry.heldSelectionConfirmed)
    }

    @Test func aLockedFirstItemAndActiveConversionChangeTheNextCard() throws {
        var data = try shop()
        var state = MayhemContext(championKey: "jinx", championName: "Jinx", ownedItemIDs: [3153])
        let dual = try #require(guide.recommend(for: 1225, context: state, catalog: data))
        #expect(dual.items.map(\.id) == [3153])
        let weapon = try #require(guide.recommend(for: 3081, context: state, catalog: data))
        #expect(weapon.items.isEmpty && weapon.tip?.contains("takedowns") == true)
        data.augments[1129] = try card(1129)
        data.augments[1206] = MayhemAugment(id: 1206, name: "escAPADe",
                                            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: nil))
        state.heldSelectionConfirmed = true
        state.heldAugmentIDs = [1206]
        let marksmage = try #require(guide.recommend(for: 1129, context: state, catalog: data))
        #expect(marksmage.items.isEmpty && marksmage.avoid == "AP converted to AD")
    }
}
