import Foundation
import Testing
@testable import MayhemLiveCore

struct StackAndManaOfferTests {
    private let id = 1056
    private let itemID = 3003
    private var card: MayhemAugment {
        var result = MayhemAugment(id: id, name: "Mind to Matter", effect: "Gain [unknown value: ManaToHealthCalc] Health .", evidence: .inferred)
        result.sourceSummary = "Increase max Health by half of your Mana ."
        return result
    }
    private var context: MayhemContext {
        var state = MayhemContext(championKey: "viktor", championName: "Viktor", level: 11, ownedItemIDs: [itemID],
                      offeredAugmentIDs: [id], heldSelectionConfirmed: true)
        state.heldAugmentCoverage = .complete
        return state
    }
    private var catalog: MayhemCatalog {
        let staff = MayhemItem(id: itemID, name: "Archangel's Staff", evidence: .source, stats: ["FlatMPPoolMod": 600])
        var viktor = MayhemChampion(key: "viktor", name: "Viktor", evidence: .source)
        viktor.resourceType = "Mana"
        return MayhemCatalog(items: [itemID: staff], augments: [id: card], champions: ["viktor": viktor])
    }
    private func judge(_ c: MayhemContext, _ lib: MayhemCatalog) throws -> MayhemAugmentAdvice {
        try #require(MayhemCoachEngine.analyze(context: c, catalog: lib, now: c.capturedAt).augmentAdvice.first)
    }

    @Test func itemManaConversionWithholdsTheSameManaFromHealthProjection() throws {
        var lib = catalog
        let conversion = MayhemAugment(id: 3059, name: "No Mana, No Problem",
            effect: "Mana from your items is converted into Ability Power . ( 10 Mana to 1 Ability Power ) Increase your total Ability Power by 15% .", evidence: .inferred)
        lib.augments[conversion.id] = conversion
        var c = context
        c.heldAugmentIDs = [conversion.id]
        let converted = try judge(c, lib)
        #expect(!converted.isLocallyAssessed)
        #expect(converted.reasons.contains { $0.contains("No Mana, No Problem converts mana") })
        #expect(!converted.reasons.contains { $0.contains("300 additional") })
        c.heldAugmentCoverage = .partial
        #expect(try judge(c, lib).reasons.contains { $0.contains("No Mana, No Problem converts mana") })
        c.heldAugmentIDs = []
        #expect(try !judge(c, lib).isLocallyAssessed)
        c.heldAugmentCoverage = nil
        #expect(try !judge(c, lib).isLocallyAssessed)
        c.heldAugmentCoverage = .complete
        #expect(try judge(c, lib).reasons.contains { $0.contains("300 additional") })
    }

    @Test func manaPurchasesContributeMarginalHealthOnly() throws {
        let answer = try judge(context, catalog)
        #expect(answer.isLocallyAssessed && answer.reasons.joined().contains("300 additional maximum health"))
        #expect(answer.tradeoffs.joined().contains("excludes base mana"))
        var c = context; c.ownedItemIDs = []
        let empty = try judge(c, catalog)
        #expect(!empty.isLocallyAssessed && empty.reasons.joined().contains("no listed flat mana"))
    }
    @Test func missingOrAlternativeResourceCannotUseItemManaAsHealth() throws {
        var lib = catalog
        for type: String? in ["Energy", nil] {
            lib.champions["viktor"]?.resourceType = type
            let answer = try judge(context, lib)
            #expect(!answer.isLocallyAssessed && !answer.reasons.joined().contains("300 additional"))
        }
        var c = context; c.ownedItemIDs.append(999)
        #expect(try !judge(c, catalog).isLocallyAssessed)
    }
    @Test func healthConversionAndIncompleteHeldDataBlockTheProjection() throws {
        var c = context; c.heldAugmentIDs = [3063]
        var lib = catalog
        lib.augments[3063] = MayhemAugment(id: 3063, name: "Gift of the Drowned", effect: "Bonus Health is converted into Lethality .", evidence: .inferred)
        let converted = try judge(c, lib)
        #expect(!converted.isLocallyAssessed && converted.reasons.joined().contains("conversion"))
        c.heldAugmentIDs = []; c.heldSelectionConfirmed = false
        #expect(try !judge(c, lib).isLocallyAssessed)
    }
    @Test func unnamedExtraSourceClauseCannotBecomeTheHalfManaRule() throws {
        var lib = catalog
        lib.augments[id]?.effect += " You gain 20% attack speed."
        #expect(try !judge(context, lib).isLocallyAssessed)
        lib = catalog; lib.augments[id]?.sourceSummary = "Gain some health from mana."
        #expect(try !judge(context, lib).isLocallyAssessed)
    }
    @Test func growingSpellPowerDiffersFromEvolutionCurrencyOrGold() throws {
        let a = MayhemAugment(id: 1204, name: "Stackosaurus Rex", effect: "When you gain permanent Stacks of an Ability, gain 100% more!", evidence: .inferred)
        var c = context; c.offeredAugmentIDs = [a.id]
        var lib = catalog; lib.augments[a.id] = a
        var kit = MayhemChampion(key: "example", name: "Example", evidence: .source)
        let q = "Nasus strikes his foe, dealing damage and increasing the power of his future Siphoning Strikes if he slays his target."
        kit.basicAbilities = ["Q": MayhemBasicAbility(name: "Siphoning Strike", description: q, baseCooldownSecondsByRank: nil)]
        c.championKey = kit.key; lib.champions[kit.key] = kit
        let stack = try judge(c, lib)
        #expect(stack.isLocallyAssessed && stack.reasons.joined().contains("Q (Siphoning Strike)"))
        kit.basicAbilities = [:]
        kit.effect = "With every 100 Hex Fragments he obtains, Viktor permanently augments an active ability."
        lib.champions[kit.key] = kit
        let evolution = try judge(c, lib)
        #expect(!evolution.isLocallyAssessed && evolution.reasons.joined().contains("fragments"))
        kit.effect = "Shoots target, plundering Gold for each enemy unit killed."
        lib.champions[kit.key] = kit
        let gold = try judge(c, lib)
        #expect(!gold.isLocallyAssessed && gold.reasons.joined().contains("gold"))
    }
}
