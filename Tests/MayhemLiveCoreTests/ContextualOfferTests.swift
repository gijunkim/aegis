import Foundation
import Testing
@testable import MayhemLiveCore

struct ContextualOfferTests {
    private func context(_ key: String = "jinx", items: [Int] = []) -> MayhemContext {
        .init(championKey: key, championName: key, level: 11, ownedItemIDs: items)
    }
    private func assess(_ id: Int, _ context: MayhemContext, _ catalog: MayhemCatalog,
                        planned: [Int] = []) throws -> MayhemOfferAssessment {
        let augment = try #require(catalog.augments[id])
        return try #require(MayhemContextualOffers.assess(augment: augment, context: context,
            catalog: catalog, plannedItemIDs: planned))
    }

    @Test func itemHasteUsesAnActualItemCooldownInsteadOfASpellCooldownKeyword() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let zhonya = try assess(1002, context("kayle", items: [3157]), catalog)
        let flurry = try assess(1002, context(items: [3032]), catalog)
        let spellRefund = try assess(1002, context(items: [6675, 6696]), catalog)
        #expect(zhonya.assessed && zhonya.score > 0)
        #expect(zhonya.reasons.joined().contains("Zhonya"))
        #expect(flurry.assessed && flurry.score > 0)
        #expect(!spellRefund.assessed && spellRefund.score == 0)
        #expect(spellRefund.reasons.joined().contains("spell-cooldown refunds"))
    }

    @Test func anItemPlanHasLessImmediateSupportThanAlreadyOwnedCooldownEquipment() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let planned = try assess(1002, context("kayle"), catalog, planned: [3157])
        let owned = try assess(1002, context("kayle", items: [3157]), catalog)
        #expect(planned.assessed && planned.score < owned.score)
        #expect(planned.reasons.joined().contains("only after that purchase"))
        var unknown = catalog; unknown.items[3157]?.sourceCooldownSeconds = nil
        #expect(try !assess(1002, context("kayle", items: [3157]), unknown).assessed)
    }

    @Test func healthForDamageDistinguishesFrontlineInvestmentFromAttackDamageCost() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let frontline = try assess(1013, context("leona", items: [3083, 3075]), catalog)
        let carry = try assess(1013, context(items: [3031, 3032]), catalog)
        #expect(frontline.assessed && carry.assessed && frontline.score > carry.score)
        #expect(carry.reasons.joined().contains("damage penalty"))
        #expect(frontline.tradeoffs.joined().contains("Ally composition is unavailable"))
        #expect(frontline.tradeoffs.joined().contains("Enemy composition is unavailable"))
    }

    @Test func incompleteAllyRosterDoesNotInventAMissingFrontline() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let base = context("leona", items: [3083])
        var partial = base; partial.allies = [.init(championKey: "jinx", name: "Jinx")]
        let a = try assess(1013, base, catalog), b = try assess(1013, partial, catalog)
        #expect(a.score == b.score)
        #expect(!b.reasons.joined().contains("no other source-classified tank"))
    }

    @Test func confirmedHealthConsumptionBlocksAnOrdinaryDurabilityAssumption() throws {
        var catalog = try ContextualOfferFixtures.catalog()
        catalog.augments[3063] = .init(id: 3063, name: "Gift of the Drowned", effect: "Bonus Health is converted into Lethality. ([unknown value: Calc_HPtoLethality] Health to [unknown value: Calc_LethalitytoHP] Lethality) Gain [unknown value: Calc_BonusLethality] Lethality.", evidence: .source)
        var player = context("leona", items: [3083]); player.heldAugmentIDs = [3063]
        #expect(try assess(1013, player, catalog).assessed)
        player.heldSelectionConfirmed = true
        let result = try assess(1013, player, catalog)
        #expect(!result.assessed && result.score == 0)
        #expect(result.reasons.joined().contains("consumes bonus health"))
    }

    @Test func criticalChanceUsesAttackEvidenceAndHonorsAKnownCritException() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let attack = try assess(1047, context(items: [3031]), catalog)
        let caster = try assess(1047, context("seraphine", items: [3089]), catalog)
        let exception = try assess(1047, context("ashe", items: [3031]), catalog)
        #expect(attack.assessed && attack.score > 0)
        #expect(!caster.assessed && !exception.assessed)
        #expect(exception.reasons.joined().contains("changes critical strikes"))
    }

    @Test func unresolvedMeleeRangedRangeAmountDoesNotCreateACompleteRanking() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let result = try assess(1071, context("kayle", items: [3115]), catalog)
        #expect(!result.assessed && result.score == 0)
        #expect(result.reasons.joined().contains("amount is unresolved"))
    }

    @Test func actualSummonedUnitQualifiesButSummonedSwordDoesNot() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let pet = try assess(1104, context("heimerdinger"), catalog)
        let visual = try assess(1104, context("kayle"), catalog)
        #expect(pet.assessed && pet.score > 0)
        #expect(!visual.assessed && visual.score == 0)
    }

    @Test func allyPetNeverSubstitutesForYourSummons() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        var player = context("kayle")
        player.allies = [.init(championKey: "heimerdinger", name: "Heimerdinger")]
        #expect(try !assess(1104, player, catalog).assessed)
    }

    @Test func outgoingSlowAndHardControlHaveDistinctTriggers() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let control = try assess(1136, context("leona"), catalog)
        let attackSlow = try assess(1044, context("ashe"), catalog)
        let slowOnly = context("unavailable", items: [3143])
        let itemSlow = try assess(1044, slowOnly, catalog)
        let notImmobilize = try assess(1136, slowOnly, catalog)
        #expect(control.assessed && attackSlow.assessed && itemSlow.assessed)
        #expect(attackSlow.score > itemSlow.score)
        #expect(!notImmobilize.assessed)
    }

    @Test func onlyConfirmedHeldSlowContributesAndAllyControlDoesNot() throws {
        var catalog = try ContextualOfferFixtures.catalog()
        // Real source Hextech Soul effect; deliberately no hard-control grant.
        catalog.augments[1416] = .init(id: 1416, name: "Hextech Soul", effect: "Periodically your next damaging Ability or Attack triggers a lightning blast, chaining through enemies to deal damage and Slow.", evidence: .source)
        var player = context("unavailable"); player.heldAugmentIDs = [1416]
        player.allies = [.init(championKey: "leona", name: "Leona")]
        #expect(try !assess(1136, player, catalog).assessed)
        #expect(try !assess(1044, player, catalog).assessed)
        player.heldSelectionConfirmed = true
        #expect(try assess(1044, player, catalog).assessed)
        player.heldSelectionConfirmed = false
        #expect(try !assess(1044, player, catalog).assessed)
    }

    @Test func heldControlRewardsDoNotInventTheirOwnImmobilizeTrigger() throws {
        var catalog = try ContextualOfferFixtures.catalog()
        let realEffects: [(Int, String, String)] = [
            (1018, "Courage of the Colossus", "Gain [unknown value: TotalShield] Shield after Immobilizing or Grounding an enemy champion. Shields Generated: [unknown value: f2]"),
            (1323, "Cruelty", "On Immobilizing or Grounding an enemy champion, summon a comet above them. The comet lands after 1 second, dealing [unknown value: TotalDamage] magic damage to nearby enemies. This effect has a 6 seconds Cooldown per target per spell cast."),
            (1375, "Soul Eater", "Immobilizing an enemy champion grants 30 max Health. Total Health Gained: [unknown value: HealthGained]"),
            (2077, "Ravenous Bind", "Immobilizing or Grounding enemy champions with [unknown text reference] deals an additional [unknown value: Damage] magic damage and heals [unknown value: f3] Health.")
        ]
        for (id, name, effect) in realEffects {
            catalog.augments[id] = .init(id: id, name: name, effect: effect, evidence: .source)
            var player = context("kayle"); player.heldSelectionConfirmed = true; player.heldAugmentIDs = [id]
            let result = try assess(1136, player, catalog)
            #expect(!result.assessed && result.score == 0)
        }
    }

    @Test func ownedControlRewardsDoNotCreateTheControlTheyRequire() throws {
        var catalog = try ContextualOfferFixtures.catalog()
        catalog.items[2524] = .init(id: 2524, name: "Bandlepipes", effect: "200 Health 15 Ability Haste 20 Armor 20 Magic Resist Fanfare Slowing or Immobilizing an enemy champion grants Fanfare for seconds. Fanfare grants you 20 Move Speed. While you have Fanfare, nearby allies, including yourself, gain Attack Speed.", evidence: .source)
        catalog.items[4005] = .init(id: 4005, name: "Imperial Mandate", effect: "60 Ability Power 15 Ability Haste 150% Base Mana Regen Control Gain 20 Ability Haste for your abilities with Immobilizing effects. Command On Immobilizing an enemy champion, mark them as 7% Vulnerable for 4 seconds.", evidence: .source)
        for item in [2524, 4005] {
            #expect(try !assess(1136, context("kayle", items: [item]), catalog).assessed)
        }
    }

    @Test func summonerDependencySeparatesPresentAbsentAndPartialObservation() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        var player = context()
        #expect(try !assess(1116, player, catalog).assessed)
        player.summonerSpells = ["Mark"]
        #expect(try !assess(1116, player, catalog).triggerBlocked)
        player.summonerSpells = ["Mark", "Exhaust"]
        let absent = try assess(1116, player, catalog)
        #expect(absent.assessed && absent.triggerBlocked && absent.score < 0)
        player.summonerSpells = ["Mark", "Flash"]
        let present = try assess(1116, player, catalog)
        #expect(present.assessed && !present.triggerBlocked && present.score > 0)
    }

    @Test func explicitSpellGrantsNeverRequireAlreadyOwningTheSpell() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        var player = context(); player.summonerSpells = ["Exhaust", "Heal"]
        let extraFlash = try assess(1348, player, catalog)
        let grantsSnowball = try assess(2088, player, catalog)
        #expect(!extraFlash.triggerBlocked && !grantsSnowball.triggerBlocked)
        #expect(grantsSnowball.reasons.joined().contains("explicitly grants or replaces"))
    }

    @Test func additionalUnmodeledClauseCannotBeZeroedByAMissingSummoner() throws {
        var catalog = try ContextualOfferFixtures.catalog()
        catalog.augments[1116]?.effect += " Gain a separate shield."
        var player = context(); player.summonerSpells = ["Mark", "Exhaust"]
        let result = try assess(1116, player, catalog)
        #expect(!result.assessed && !result.triggerBlocked)
    }

    @Test func enemyResistanceInventoryChangesShredFitWithoutChangingPlayer() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let base = context(items: [3032])
        var armored = base; armored.enemies = [.init(championKey: "leona", name: "Leona", items: [3075])]
        let a = try assess(1028, base, catalog), b = try assess(1028, armored, catalog)
        #expect(!a.assessed && !b.assessed && a.score == 0 && b.score == 0)
        #expect(b.reasons.joined().contains("Visible enemies own armor"))
        #expect(!a.reasons.joined().contains("Visible enemies own"))
    }

    @Test func alliedPhysicalAndMagicSourceEffectsChangeDualShredFit() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        var physical = context(items: [3032])
        physical.allies = [.init(championKey: "unavailable", name: "Ally", items: [3153])]
        var mixed = physical
        mixed.allies.append(.init(championKey: "unavailable", name: "Other ally", items: [3115]))
        let a = try assess(1028, physical, catalog), b = try assess(1028, mixed, catalog)
        #expect(!a.assessed && !b.assessed)
        #expect(!a.reasons.joined().contains("beyond your own damage"))
        #expect(b.reasons.joined().contains("beyond your own damage"))
    }

    @Test func backlineHealthBurnIdentifiesOwnedHealthEvenWhenContactIsUnclear() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let withHealth = try assess(2102, context("kayle", items: [3083]), catalog)
        let empty = try assess(2102, context("kayle", items: []), catalog)
        #expect(!withHealth.assessed && !empty.assessed)
        #expect(withHealth.reasons != empty.reasons)
        #expect(withHealth.reasons.joined().contains("listed bonus health for the burn"))
    }

    @Test func nearbyHealthBurnRequiresBothContactEvidenceAndDurabilityInvestment() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let frontline = try assess(2102, context("leona", items: [3083]), catalog)
        let ranged = try assess(2102, context("jinx", items: [3032]), catalog)
        #expect(!frontline.assessed && frontline.score == 0)
        #expect(frontline.reasons.joined().contains("matches the burn"))
        #expect(frontline.reasons.joined().contains("partial trigger fit"))
        #expect(!ranged.assessed)
        #expect(frontline.tradeoffs.joined().contains("quest progress"))
    }

    @Test func namesAndGenericTagsCannotSubstituteForMechanicEvidence() throws {
        let catalog = try ContextualOfferFixtures.catalog()
        let nameOnly = MayhemAugment(id: 1002, name: "Apex Inventor", tags: [.haste], evidence: .source)
        #expect(MayhemContextualOffers.assess(augment: nameOnly, context: context(items: [3157]), catalog: catalog) == nil)
        var unresolved = try #require(catalog.augments[1044]); unresolved.effect += " [unknown text reference]"
        let result = try #require(MayhemContextualOffers.assess(augment: unresolved, context: context("ashe"), catalog: catalog))
        #expect(!result.assessed)
    }

    @Test func anExtraBurnSummaryClauseCannotBeIgnored() throws {
        var catalog = try ContextualOfferFixtures.catalog()
        let original = catalog.augments[2102]?.sourceSummary ?? ""
        catalog.augments[2102]?.sourceSummary = original + " Gain an additional unresolved effect."
        let result = try assess(2102, context("leona", items: [3083]), catalog)
        #expect(!result.assessed && result.score == 0)
        #expect(result.reasons.joined().contains("additional or unresolved clauses"))
    }
}
