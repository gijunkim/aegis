import Testing
@testable import MayhemLiveCore

struct EquipmentOfferTests {
    private let manaEffect = "Mana from your items is converted into Ability Power . ( 10 Mana to 1 Ability Power ) Increase your total Ability Power by 15% . Bonus Ability Power: [unknown live counter: f1.1]"
    private let resistEffect = "Gain 20% Tenacity . Increase your bonus Armor and Magic Resist by 16%. Increased to 32% Armor , Magic Resist , and 40% Tenacity while below 40% maximum Health ."
    private let manaItem = MayhemItem(id: 3118, name: "Malignance", evidence: .source, stats: ["FlatMPPoolMod": 600, "FlatMagicDamageMod": 90])
    private let armorItem = MayhemItem(id: 2420, name: "Seeker's Armguard", evidence: .source, stats: ["FlatArmorMod": 25])

    @Test func drownedExchangeKeepsItsKnownCostWithAnUnknownLiveTotal() throws {
        let effect = "Bonus Health is converted into Lethality . ( 100 Health to 5 Lethality ) Gain [unknown value: Calc_BonusLethality] Lethality . Bonus Lethality: [unknown live counter: f1.1]"
        var card = MayhemAugment(id: 3063, name: "Gift of the Drowned", effect: effect, evidence: .inferred)
        let heart = MayhemItem(id: 3084, name: "Heartsteel", evidence: .source, stats: ["FlatHPPoolMod": 900])
        let data = MayhemCatalog(items: [3084: heart], augments: [3063: card])
        var state = MayhemContext(championKey: "nasus", championName: "Nasus", ownedItemIDs: [3084], offeredAugmentIDs: [3063])
        let row = try #require(MayhemCoachEngine.analyze(context: state, catalog: data).augmentAdvice.first)
        #expect(row.reasons.contains { $0.contains("100 bonus health per 5 lethality") })
        #expect(row.reasons.contains { $0.contains("900 flat bonus health") })
        #expect(row.tradeoffs.contains { $0.contains("additional lethality grant") } && !row.isLocallyAssessed)
        state.ownedItemIDs = [1234]
        let incomplete = try #require(MayhemEquipmentOffers.assess(card, context: state, catalog: data))
        #expect(incomplete.reasons.count == 1 && incomplete.reasons[0].contains("100 bonus health"))
        card.effect = effect.replacingOccurrences(of: "5 Lethality )", with: "8 Lethality )")
        #expect(MayhemEquipmentOffers.assess(card, context: state, catalog: data) == nil)
    }

    @Test func itemManaExchangePricesActualGearAndFlagsOtherConversions() throws {
        let card = MayhemAugment(id: 3059, name: "No Mana, No Problem", effect: manaEffect, evidence: .inferred)
        let other = MayhemAugment(id: 2, name: "Other", effect: "Convert AP to AD.", tags: [.convertsAPToAD], evidence: .inferred)
        let data = MayhemCatalog(items: [3118: manaItem, 2420: armorItem], augments: [2: other, 3059: card])
        var state = MayhemContext(championKey: "blitzcrank", championName: "Blitzcrank", ownedItemIDs: [3118], offeredAugmentIDs: [3059])
        let result = try #require(MayhemEquipmentOffers.assess(card, context: state, catalog: data))
        #expect(result.assessed && result.reasons.joined().contains("60 AP"))
        #expect(result.reasons.joined().contains("15% total AP bonus"))
        state.ownedItemIDs = [2420]
        let physical = try #require(MayhemEquipmentOffers.assess(card, context: state, catalog: data))
        #expect(physical.score < result.score)
        state.heldAugmentIDs = [2]
        state.heldSelectionConfirmed = true
        #expect(MayhemEquipmentOffers.assess(card, context: state, catalog: data)?.assessed == false)
        var changed = card
        changed.effect = manaEffect.replacingOccurrences(of: "10 Mana", with: "5 Mana")
        #expect(MayhemEquipmentOffers.assess(changed, context: state, catalog: data) == nil)
    }

    @Test func resistanceBonusUsesOnlyGearAndSeparatesLowHealthAndControl() throws {
        let card = MayhemAugment(id: 3263, name: "Steadfaster Presence", effect: resistEffect, evidence: .inferred)
        var enemy = MayhemChampion(key: "ashe", name: "Ashe")
        enemy.hasReducibleSpellCC = true
        let mr = MayhemItem(id: 3111, name: "Mercury's Treads", evidence: .source, stats: ["FlatSpellBlockMod": 20])
        let data = MayhemCatalog(items: [2420: armorItem, 3111: mr], augments: [3263: card], champions: ["ashe": enemy])
        var state = MayhemContext(championKey: "blitzcrank", championName: "Blitzcrank", ownedItemIDs: [2420, 3111])
        let plain = try #require(MayhemEquipmentOffers.assess(card, context: state, catalog: data))
        #expect(plain.reasons.joined().contains("4 armor and 3.2 MR"))
        #expect(plain.reasons.joined().contains("8 armor and 6.4 MR"))
        state.enemies = [MayhemPlayer(championKey: "ashe", name: "Ashe")]
        let control = try #require(MayhemEquipmentOffers.assess(card, context: state, catalog: data))
        #expect(control.score > plain.score && control.reasons.joined().contains("20% tenacity"))
        state.ownedItemIDs = [999999]
        #expect(MayhemEquipmentOffers.assess(card, context: state, catalog: data)?.assessed == false)
    }

    @Test func completePatchRulesReachOfferRowsWhileAnUnresolvedRateStaysUnderReview() throws {
        let mana = MayhemAugment(id: 3059, name: "No Mana, No Problem", effect: manaEffect, evidence: .inferred)
        let resist = MayhemAugment(id: 3263, name: "Steadfaster Presence", effect: resistEffect, evidence: .inferred)
        let unknown = MayhemAugment(id: 999, name: "Changed conversion",
            effect: manaEffect.replacingOccurrences(of: "10 Mana", with: "[unknown value: ManaPerAP] Mana"), evidence: .inferred)
        let data = MayhemCatalog(items: [3118: manaItem, 2420: armorItem], augments: [3059: mana, 3263: resist, 999: unknown])
        let state = MayhemContext(championKey: "blitzcrank", championName: "Blitzcrank", ownedItemIDs: [3118, 2420])
        let row = try #require(MayhemCoachEngine.analyzeOfferSets(context: state, catalog: data, offerSets: [[3059, 3263, 999]]).first)
        #expect(row.augmentAdvice.first { $0.id == 3059 }?.fitLabel == "AP item fit")
        #expect(row.augmentAdvice.first { $0.id == 3263 }?.fitLabel == "Resistance item fit")
        #expect(row.augmentAdvice.first { $0.id == 999 }?.isLocallyAssessed == false)
    }

    @Test func spellHasteRecognizesSourcedOverdriveAndSennaRootWithoutTreatingChargesAsOrdinaryCooldowns() throws {
        var card = MayhemAugment(id: 1150, name: "Bread And Jam", effect: "Your W ability gains 100 Ability Haste.", evidence: .inferred)
        card.requiresAbilityBinding = true
        card.boundAbilitySlot = "W"
        func advice(for name: String, description: String) throws -> MayhemAugmentAdvice {
            var champion = MayhemChampion(key: "example", name: "Example")
            champion.basicAbilities = ["W": MayhemBasicAbility(name: name, description: description, baseCooldownSecondsByRank: [15])]
            let state = MayhemContext(championKey: "example", championName: "Example", offeredAugmentIDs: [1150])
            let data = MayhemCatalog(augments: [1150: card], champions: ["example": champion])
            return try #require(MayhemCoachEngine.analyze(context: state, catalog: data).augmentAdvice.first)
        }
        let overdrive = "Blitzcrank super charges themself to get dramatically increased Move and Attack Speed. They are temporarily slowed after the effect ends."
        let speed = try advice(for: "Overdrive", description: overdrive)
        #expect(speed.isLocallyAssessed && speed.reasons.joined().contains("reposition"))
        #expect(speed.tradeoffs.joined().contains("slows you"))
        let charged = try advice(for: "Charged alternate", description: overdrive + " This ability stores two charges.")
        #expect(!charged.isLocallyAssessed)
        let root = try advice(for: "Last Embrace", description: "Senna sends forth a wave of Black Mist. If it hits an enemy it latches onto them hungrily, rooting them and everything nearby after a brief delay.")
        #expect(root.isLocallyAssessed && root.reasons.joined().contains("control tool"))
    }
}
