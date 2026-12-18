import Foundation
import Testing
@testable import MayhemLiveCore

struct OfferPrerequisiteTests {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var state: MayhemContext { MayhemContext(championKey: "example", championName: "Example", gold: 2000, level: 11, heldSelectionConfirmed: true, capturedAt: now) }
    func card(_ effect: String) -> MayhemAugment { MayhemAugment(id: 1, name: "Target", effect: effect, evidence: .source) }
    func judge(_ a: MayhemAugment, _ c: MayhemContext, _ lib: MayhemCatalog, plan: [Int] = []) throws -> MayhemOfferAssessment {
        try #require(MayhemOfferPrerequisites.assess(a, context: c, catalog: lib, plan: plan))
    }
    @Test func grantCrossesTheActualPurchaseThreshold() throws {
        let item = MayhemItem(id: 10, name: "Example", totalCost: 3000)
        let lib = MayhemCatalog(items: [10: item])
        let a = card("Receive 1750 Gold. Thanks chat! :)")
        var c = state
        #expect(try judge(a,c,lib).assessed == false)
        #expect(try judge(a,c,lib,plan:[10]).score == 6)
        c.gold = 400
        #expect(try judge(a,c,lib,plan:[10]).score == 2)
        c.gold = 3300
        #expect(try judge(a,c,lib,plan:[10]).score == 1)
    }
    @Test func possessionRequiresAllItemsAndAcquisitionNeedsHistory() throws {
        var a = card("QUEST: Possess First and Second. REWARD: Merge them.")
        a.linkedItemIDs = [10,11]
        let lib = MayhemCatalog(items:[10:MayhemItem(id:10,name:"First"),11:MayhemItem(id:11,name:"Second")])
        var c = state; c.ownedItemIDs = [10]
        #expect(try judge(a,c,lib).score == 0)
        #expect(try judge(a,c,lib,plan:[11]).score == 3)
        c.ownedItemIDs = [10,11]
        #expect(try judge(a,c,lib).score == 7)
        a.effect = "Quest: Gain First and Second."
        #expect(try !judge(a,c,lib).assessed)
    }
    @Test func unknownSpellBindingTakesPrecedenceOverTagsAndAdditionalClauses() throws {
        var a = card("Your [unknown selected ability] missile splits on hit.")
        a.requiresAbilityBinding = true; a.tags = [.onHit]; a.attackAPRatio = 0.5
        var c = state; c.offeredAugmentIDs = [1]
        let result = MayhemCoachEngine.analyze(context: c, catalog: MayhemCatalog(augments:[1:a]), now:now)
        let advice = try #require(result.augmentAdvice.first)
        #expect(!advice.isLocallyAssessed && advice.score == 0)
        a.boundAbilitySlot = "Q"; a.effect = "Your Q ability gains 100 Ability Haste. Deal additional damage per hit."
        #expect(try !judge(a,c,MayhemCatalog()).assessed)
    }
    @Test func boughtHeartsteelDoesNotDetermineItsStackCount() throws {
        var a = card("QUEST: Possess Heartsteel with 300+ stacks."); a.linkedItemIDs=[3084]
        var c = state; c.ownedItemIDs = [3084]; c.observedAugmentStacks = [1:400]
        #expect(try !judge(a,c,MayhemCatalog()).assessed)
    }
    @Test func damagingUltimateChecksSourceAndControlOverlap() throws {
        var a = card("Damaging with your Ultimate Polymorphs enemies for 2 seconds (15 second Cooldown).")
        a.tags = [.crowdControl]
        var champ = MayhemChampion(key:"example",name:"Example",evidence:.source)
        func forR(_ r:String) throws -> MayhemOfferAssessment {
            champ.ultimateDescription = r
            return try judge(a,state,MayhemCatalog(champions:["example":champ]))
        }
        #expect(try forR("A storm periodically does magic damage.").score == 5)
        #expect(try forR("Deals damage and charms enemies hit.").score == 3)
        #expect(try !forR("The first attack in this form deals additional magic damage.").assessed)
        #expect(try !forR("Reveals all enemy champions and opens a gate.").assessed)
    }
    @Test func abilityHasteSeparatesSelfProtectionFromUnobservedWeaponForms() throws {
        var a = card("Your W ability gains 100 Ability Haste.")
        a.requiresAbilityBinding = true; a.boundAbilitySlot = "W"
        var champion = MayhemChampion(key: "example", name: "Example", evidence: .source)
        func forSpell(_ description: String) throws -> MayhemOfferAssessment {
            champion.basicAbilities = ["W": MayhemBasicAbility(name: "Fixture", description: description, baseCooldownSecondsByRank: [7])]
            return try judge(a, state, MayhemCatalog(champions: ["example": champion]))
        }
        let shield = try forSpell("Rumble pulls up a shield, protecting him from damage and granting him a quick burst of speed.")
        #expect(shield.assessed && shield.reasons.joined().contains("self-shield"))
        let weapon = try forSpell("Aphelios has 5 different activated abilities, based on his main-hand weapon: Root all enemies slowed by this weapon.")
        #expect(!weapon.assessed && weapon.reasons.joined().contains("current weapon"))
        let stance = try forSpell("Hammer Stance: Deals damage. Cannon Stance: Deals magic damage.")
        #expect(!stance.assessed)
    }

    @Test func boundHasteUsesOnlyPublishedCooldownsForTheObservedSpellRank() throws {
        var a = card("Your W ability gains 100 Ability Haste.")
        a.requiresAbilityBinding = true
        a.boundAbilitySlot = "W"
        var champion = MayhemChampion(key: "example", name: "Example", evidence: .source)
        champion.basicAbilities = ["W": MayhemBasicAbility(name: "Shield", description: "Shields an ally.",
            baseCooldownSecondsByRank: [9, 5.5, 1.5])]
        let catalog = MayhemCatalog(champions: ["example": champion])
        func result(_ rank: Int?) throws -> MayhemOfferAssessment {
            var context = state
            context.spellRanks = rank.map { ["W": $0] }
            return try judge(a, context, catalog)
        }
        let learned = try result(2)
        #expect(learned.assessed && learned.tradeoffs.joined().contains("At rank 2, its listed base cooldown is 5.5s"))
        let unlearned = try result(0)
        #expect(unlearned.score < learned.score && unlearned.reasons.joined().contains("unlearned"))
        #expect(unlearned.tradeoffs.joined().contains("once you learn") && !unlearned.triggerBlocked)
        let unknown = try result(nil)
        #expect(!unknown.assessed && unknown.tradeoffs.joined().contains("1.5s–9s"))
        #expect(unknown.tradeoffs.joined().contains("rank is unknown"))
        let unmatched = try result(4)
        #expect(!unmatched.assessed && unmatched.reasons.joined().contains("no base cooldown"))
        #expect(!unmatched.tradeoffs.joined().contains("1.5s"))
    }
    @Test func incompleteSpinAndMixedBenefitsBlockTheEntireTrio() throws {
        for effect in ["Your spin Abilities gain 30 Ability Haste and deal 30% more damage.", "Reduce max Health by 30% . Deal [unknown value: split] damage as true damage.", "On ability damage, fire missiles that deal [unknown value: Damage]."] {
            let a = card(effect)
            #expect(try !judge(a,state,MayhemCatalog()).assessed)
        }
    }
    @Test func missileContactAndHealthPenaltiesDoNotBecomePositiveSynergies() {
        let split = MayhemCatalogDecoder.inferredTags(from: "Your spell missile splits into two on hit, at max range, or when recast.")
        #expect(!split.contains(.onHit))
        #expect(MayhemCatalogDecoder.inferredTags(from: "Your attacks apply on-hit effects.").contains(.onHit))
        #expect(!MayhemCatalogDecoder.inferredTags(from: "Reduce max Health by 30%.").contains(.health))
    }
    @Test func batchMatchesSingleForMalformedAndMixedOffers() {
        let c = state
        let sets = [[1,1,2], [], [3,4,5,6], [4]]
        let lib = MayhemCatalog(augments:[1:card("Receive 1750 Gold.")])
        let batch=MayhemCoachEngine.analyzeOfferSets(context:c,catalog:lib,offerSets:sets,now:now)
        let single=sets.map { hand in
            var next=c; next.offeredAugmentIDs=hand
            return MayhemCoachEngine.analyze(context:next,catalog:lib,now:now)
        }
        #expect(batch == single)
        #expect(MayhemCoachEngine.analyzeOfferSets(context:c,catalog:lib,offerSets:[],now:now).isEmpty)
    }
}
