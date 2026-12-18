import Testing
@testable import MayhemLiveCore

struct MayhemRegistryTests {
    typealias Items = MayhemItemTaxonomy
    typealias ID = MayhemItemID
    typealias Augment = MayhemAugmentID
    typealias Rules = MayhemAugmentSemantics

    @Test func catalogIdentitiesAndEvidenceStandards() {
        for effect in MayhemAugmentEffect.allCases {
            #expect(Rules.resolve(name: effect.rawValue, matching: .exact) == effect)
            #expect(Rules.resolve(name: effect.rawValue.uppercased(), matching: .caseInsensitive) == effect)
            #expect(Rules.resolve(name: effect.rawValue) == effect)
        }
        #expect(Rules.resolve(name: " Draw-your Sword! ") == .drawYourSword)
        #expect(Rules.resolve(name: " Draw-your Sword! ", matching: .caseInsensitive) == nil)
        #expect(Rules.resolve(name: "adapt", matching: .exact) == nil)
        #expect(Rules.verified(id: Augment.adapt, name: "ADAPt") == .adapt)
        #expect(Rules.verified(id: Augment.adapt, name: "escAPADe") == nil)
        #expect(Rules.verified(id: Augment.adapt, name: "adapt") == nil)
        #expect(Rules.verified(id: Augment.adapt, name: "adapt", matching: .normalized) == .adapt)
        #expect(Rules.verified(id: nil, name: "ADAPt") == nil)
        #expect(Rules.reaction(id: Augment.goliath, name: nil)?.kinds == [.health])
        #expect(Rules.reaction(id: Augment.goliath, name: "GOLIATH")?.kinds == [.health])
        #expect(Rules.reaction(id: Augment.goliath, name: "Executioner") == nil)
        #expect(Rules.reaction(id: -1, name: "Executioner")?.kinds == [.burst])
        #expect(Rules.resolve(name: "Marksmage II") == nil)
        #expect(Rules.resolve(name: "unknown") == nil)
        #expect(Rules.isSkillEmpowerment(Augment.heavy, name: nil))
        #expect(Rules.isSkillEmpowerment(Augment.heavy, name: "heavy"))
        #expect(!Rules.isSkillEmpowerment(Augment.heavy, name: "Reassigned card"))
    }

    @Test func numericOverlapCannotMixItemsWithAugments() {
        #expect(ID.trinityForce == 3078)
        #expect(Augment.theBoomAndTheBass == 3078)
        #expect(Items.spellblade.contains(ID.trinityForce))
        #expect(Rules.hasTrait(.attackPayoff, name: "The Boom and the Bass"))
        #expect(!Rules.hasTrait(.attackPayoff, name: "Trinity Force"))
    }

    @Test func healingCutsAndCoreDefinitions() {
        #expect(Items.proactiveWounds.ids.isDisjoint(with: Items.reactiveWounds.ids))
        #expect(Items.allWounds.ids == Items.proactiveWounds.ids.union(Items.reactiveWounds.ids))
        #expect(Items.finishedWounds.ids.isSubset(of: Items.allWounds.ids))
        #expect(Items.critPenetration.ids.intersection(Items.finishedWounds.ids) == [ID.mortalReminder])
        #expect(!Items.finishedWounds.contains(ID.brambleVest))
        #expect(Items.shieldCut.intersects([ID.serpentsFang]))
        var gear = MayhemItem(id: 1, name: "Core", totalCost: 1499)
        #expect(gear.isFinishedCore && !gear.establishesRole)
        gear.totalCost += 1
        #expect(gear.establishesRole)
        gear.exclusiveGroups = ["Boots"]
        #expect(gear.isBoot && !gear.isFinishedCore && !gear.establishesRole)
        gear.exclusiveGroups = []
        gear.occupiesBuildSlot = false
        #expect(!gear.isFinishedCore)
    }

    @Test func championOverridesAreIndependentAndUnknownKeysStayNeutral() {
        typealias Traits = MayhemChampionTraits
        #expect(Traits["kayle"].attackForm == .rangedAfterSix)
        #expect(Traits["jayce"].attackForm == .stance)
        #expect(Traits["nilah"].attackForm == .melee)
        #expect(Traits["nilah"].has(.meleeMarksman) && !Traits["nilah"].has(.sustainedRanged))
        #expect(Traits["sona"].has(.allyHeals) && Traits["sona"].has(.allyShields))
        #expect(Traits["volibear"].intents == [.tank, .bruiser, .onHit])
        #expect(Traits["xinzhao"].sustain == .repeatable)
        #expect(Traits["unknown"].intents == nil && Traits["unknown"].attackForm == .catalog)
        #expect(!Traits["unknown"].has(.waveclear))
    }

    @Test func intentMatchesPrecedeTagConflicts() {
        var card = MayhemAugment(id: 1, name: "Unknown", tags: [.attackDamage])
        #expect(MayhemBuildIntent.auto.adjustment(for: card) == 0)
        #expect(MayhemBuildIntent.tank.adjustment(for: card) == -2)
        card.tags.append(.haste)
        #expect(MayhemBuildIntent.tank.adjustment(for: card) == 0)
        card.tags.append(.armor)
        #expect(MayhemBuildIntent.tank.adjustment(for: card) == 4)
        card.name = "TANK ENGINE"
        #expect(MayhemBuildIntent.tank.adjustment(for: card) == 6)
        card.name = "Bread and Anything"
        #expect(MayhemBuildIntent.lethality.adjustment(for: card) == 6)
    }

    @Test func anvilEvidenceRejectsMismatchedOrUnconfirmedIdentities() {
        var sample = MayhemContext(championKey: "test", championName: "Test",
                                   heldAugmentIDs: [Augment.marksmage, Augment.tankEngine])
        var catalog = MayhemCatalog()
        #expect(Rules.heldEffects(sample, catalog).isEmpty)
        sample.heldSelectionConfirmed = true
        #expect(Rules.heldEffects(sample, catalog) == [.marksmage, .tankEngine])
        catalog.augments[Augment.marksmage] = .init(id: Augment.marksmage, name: "Reassigned card")
        #expect(Rules.heldEffects(sample, catalog) == [.tankEngine])
        #expect(Rules.Marginal.fallbackConversion([.adapt, .escapade]) == nil)
        #expect(Rules.Marginal.bigShotMultiplier([.bigShot], patch: "16.23.1") == 1.25)
        #expect(Rules.Marginal.bigShotMultiplier([.bigShot], patch: "16.24.1") == 1.10)
        #expect(Rules.Marginal.healthMultiplier([.tankEngine], stacks: [Augment.tankEngine: -2]) == 1)
    }

    @Test func pairRulesRetainOrderPatchAndItemConditions() {
        func pair(_ offer: Int, _ held: Int, patch: String? = nil, inventory: [Int] = []) -> Rules.PairImpact? {
            Rules.pairImpact(offered: offer, held: held, inventory: inventory, patch: patch)
        }
        #expect(pair(Augment.puristCaster, Augment.oneHitWonder)?.orderConflict == true)
        #expect(pair(Augment.oneHitWonder, Augment.puristCaster)?.points == 9)
        #expect(pair(Augment.oneHitWonder, Augment.breadAndButter, patch: "16.24.1")?.points == 9)
        #expect(pair(Augment.breadAndButter, Augment.oneHitWonder)?.points == 3)
        #expect(pair(Augment.apexInventor, Augment.enchantingButterflies) == nil)
        #expect(pair(Augment.enchantingButterflies, Augment.apexInventor, inventory: [ID.redemption])?.points == 6)
        #expect(pair(Augment.adapt, Augment.escapade) == pair(Augment.escapade, Augment.adapt))
        #expect(pair(Augment.adapt, Augment.escapade)?.points == -12)
    }

    @Test func reviewVetoPreservesWoundsAndDeclaredPurchases() {
        let local = [ID.infinityEdge, ID.mortalReminder, ID.phantomDancer]
        var sample = MayhemContext(championKey: "jinx", championName: "Jinx", buildIntent: .crit)
        var completions = 0
        func review(_ ids: [String]) -> [Int]? {
            MayhemBuildPlanner.reviewedRoute(ids, replacing: local, context: sample, catalog: .init(),
                                             prefersWoundsPen: true) { completions += 1; return $0 }
        }
        #expect(review(["invalid"]) == nil)
        #expect(review([String(ID.lordDominiksRegards)]) == nil)
        #expect(completions == 0)
        #expect(review([String(ID.statikkShiv)]) == nil)
        #expect(review(local.map(String.init)) == local)
        sample.buildIntent = .auto
        #expect(review([String(ID.statikkShiv)]) == [ID.statikkShiv])
        #expect(completions == 3)
    }
}
