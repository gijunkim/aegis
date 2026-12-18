import Foundation
import Testing
@testable import MayhemLiveCore

struct UltimateDefenseTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    // Source excerpts fetched 2026-11-17 from exact patch16.22.1 DDragon:
    // https://ddragon.leagueoflegends.com/cdn/16.22.1/data/en_US/champion/Katarina.json
    // .../Jinx.json, .../Kayle.json, .../Karthus.json, .../MissFortune.json
    static let katarinaR = "Katarina becomes a flurry of blades, dealing massive magic damage while she channels to the 3 nearest enemy champions."
    static let jinxR = "Jinx fires a super rocket across the map that gains damage as it travels. The rocket will explode upon colliding with an enemy champion, dealing damage to it and surrounding enemies based on their missing Health."
    static let kayleR = "Kayle makes an ally invulnerable and calls upon former Aspects of Justice to purify the area around her target with a holy rain of swords."
    static let karthusR = "After channeling for 3 seconds, Karthus deals damage to all enemy champions."
    static let missFortuneR = "Miss Fortune channels a barrage of bullets into a cone in front of her, dealing large amounts of damage to enemies. Each wave of Bullet Time can critically strike"
    // Additional exact16.22.1 DDragon R excerpts: Viktor.json, Rumble.json, Kennen.json.
    static let viktorR = "Viktor conjures an Arcane Storm on the field, dealing magic damage and interrupting enemy channels. The storm periodically does magic damage to all nearby enemies and can be redirected by Viktor. Augment: The Arcane Storm moves 25% faster, and whenever champions die after taking damage from it, the storm grows and increases in its duration."
    static let rumbleR = "Rumble fires off a group of rockets, creating a wall of flames that damages and slows enemies."
    static let kennenR = "Kennen summons a storm that strikes at nearby enemy champions for magical damage."
    static let nocturneR = "Nocturne reduces the sight radius of all enemy champions and removes their ally vision in the process. He can then launch himself at a nearby enemy champion."
    static let twistedFateR = "Twisted Fate predicts the fortunes of his foes, revealing all enemy champions and enabling the use of Gate, which teleports Twisted Fate to any target location in 1.5 seconds."

    // Bounded real KIWI record/constant/string excerpts, patch16.22:
    // https://raw.communitydragon.org/16.22/game/maps/modespecificdata/kiwi.bin.json
    // https://raw.communitydragon.org/16.22/game/en_us/data/menu/en_us/lol.stringtable.json
    func cantTouchThis() throws -> MayhemAugment {
        let game = #"""
        {"pool":{"AugmentList":["augment"]},"augment":{"__type":"AugmentData","Enabled":true,"AugmentPlatformId":1011,"AugmentNameId":"ARAM_CantTouchThis","NameTra":"Kiwi_ARAM_CantTouchThis_Name","AugmentTooltipTra":"Cherry_CantTouchThis_Tooltip","RootSpell":"spell"},"spell":{"mSpell":{"DataValues":[{"name":"Cooldown","values":[8,8,8,8,8,8,8]},{"name":"InvulnDuration","values":[2,2,2,2,2,2,2]}]}}}
        """#
        let strings = #"""
        {"entries":{"kiwi_aram_canttouchthis_name":"Can't Touch This","cherry_canttouchthis_tooltip":"Casting your <attention>Ultimate</attention> makes you <status>Invulnerable</status> for @InvulnDuration@ seconds (@Cooldown@s Cooldown)."}}
        """#
        return try #require(MayhemCatalogDecoder.kiwiAugments(gameData: Data(game.utf8), strings: Data(strings.utf8))[1011])
    }
    func heldSourceAugment(sealing: Bool) throws -> MayhemAugment {
        // Exact tooltip/constant excerpts from the same16.22 KIWI sources above.
        let id = sealing ? 1004 : 1088
        let tooltip = sealing
            ? "Your Ultimate Ability is sealed. Gain @DamageAmp*100@% Ability Damage, <healing>Healing</healing>, <shield>Shielding</shield>, and <scaleAbilityHaste>@Haste@ Ability Haste</scaleAbilityHaste>."
            : "Refresh your <attention>Ultimate</attention> after casting it (@Cooldown@ seconds Cooldown or reset on death)."
        let constants: [String: Double] = sealing ? ["DamageAmp": 0.3499999940395355, "Haste": 70] : ["Cooldown": 75]
        let game: [String: Any] = ["pool": ["AugmentList": ["augment"]],
            "augment": ["__type": "AugmentData", "Enabled": true, "AugmentPlatformId": id,
                        "NameTra": "name", "AugmentTooltipTra": "tooltip", "RootSpell": "spell"],
            "spell": ["mSpell": ["DataValues": constants.map { ["name": $0.key, "values": Array(repeating: $0.value, count: 7)] as [String: Any] }]]]
        let strings = ["entries": ["name": sealing ? "Back To Basics" : "Ultimate Revolution", "tooltip": tooltip]]
        return try #require(MayhemCatalogDecoder.kiwiAugments(gameData: JSONSerialization.data(withJSONObject: game),
            strings: JSONSerialization.data(withJSONObject: strings))[id])
    }
    func stuckInHereWithMe() throws -> MayhemAugment {
        // Bounded source markup with a single numeric mitigation formula.
        let tooltip = "After using your <keywordMajor>Ultimate</keywordMajor>, gain @DamageMitigation@ damage reduction for @TauntChannelTime@ seconds, after which you <status>Taunt</status> enemies inside for @TauntDuration@ seconds. <br><br>Gain @UltimateHaste@ Ultimate Ability Haste."
        let constants = ["TauntChannelTime": 2.0, "TauntDuration": 2.0, "TauntRadius": 500.0, "UltimateHaste": 30.0, "AugmentCooldown": 30.0]
        let game: [String: Any] = ["pool": ["AugmentList": ["augment"]],
            "augment": ["__type": "AugmentData", "Enabled": true, "AugmentPlatformId": 1413, "AugmentNameId": "ARAM_StuckInHereWithMe", "NameTra": "name", "AugmentTooltipTra": "tooltip", "RootSpell": "spell"],
            "spell": ["mSpell": ["DataValues": constants.map { ["name": $0.key, "values": Array(repeating: $0.value, count: 7)] as [String: Any] },
                "mSpellCalculations": ["DamageMitigation": ["__type": "GameCalculation", "mDisplayAsPercent": true, "mFormulaParts": [["__type": "NumberCalculationPart", "mNumber": 0.5]]]]]]]
        let strings = ["entries": ["name": "Stuck In Here With Me", "tooltip": tooltip]]
        return try #require(MayhemCatalogDecoder.kiwiAugments(gameData: JSONSerialization.data(withJSONObject: game),
            strings: JSONSerialization.data(withJSONObject: strings))[1413])
    }
    func fixture(_ ultimate: String?, augment: MayhemAugment? = nil) throws -> (MayhemContext, MayhemCatalog) {
        var champion = MayhemChampion(key: "example", name: "Example", effect: "Source classes: Marksman", tags: [.marksman], evidence: .source)
        champion.ultimateDescription = ultimate
        let choice = try augment ?? cantTouchThis()
        return (MayhemContext(championKey: "example", championName: "Example", level: 11,
                              offeredAugmentIDs: [choice.id], heldSelectionConfirmed: true,
                              patch: "16.22.1", capturedAt: now),
                MayhemCatalog(augments: [choice.id: choice], champions: ["example": champion], patch: "16.22.1"))
    }
    func advice(_ pair: (MayhemContext, MayhemCatalog)) throws -> MayhemAugmentAdvice {
        try #require(MayhemCoachEngine.analyze(context: pair.0, catalog: pair.1, now: now).augmentAdvice.first)
    }

    @Test func realSourceDefenseGetsConditionalTimingInsteadOfEmptyTagAbstention() throws {
        let augment = try cantTouchThis()
        #expect(augment.tags.isEmpty)
        #expect(augment.effect.contains("2 seconds (8s Cooldown)"))
        let nearby = try advice(fixture(Self.katarinaR))
        let remote = try advice(fixture(Self.jinxR))
        #expect(nearby.fitLabel == "Contextual fit" && nearby.score > 0)
        #expect(remote.fitLabel == "Timing-dependent fit" && remote.score < 0)
        #expect(nearby.score > remote.score)
        #expect(nearby.isLocallyAssessed && remote.isLocallyAssessed)
        #expect(nearby.reasons.joined().contains("first 2 seconds"))
        #expect(nearby.tradeoffs.joined().contains("still interrupt a channel"))
        #expect(nearby.tradeoffs.joined().contains("8-second internal cooldown"))
        #expect(!remote.reasons.joined().contains("affecting enemies near you"))
    }
    @Test func missingRStaysUnassessedEvenWithGenericTagsOrChampionName() throws {
        var augment = try cantTouchThis(); augment.tags = [.attackDamage]
        var pair = try fixture(nil, augment: augment)
        pair.1.champions["example"]?.name = "Katarina"
        pair.1.champions["example"]?.effect += " Death Lotus: " + Self.katarinaR
        let result = try advice(pair)
        #expect(result.fitLabel == "Needs review" && result.score == 0)
        #expect(!result.isLocallyAssessed)
        #expect(result.reasons.joined().contains("separate source description"))
    }
    @Test func enemyChannelInterruptionIsNotCasterChanneling() throws {
        let result = try advice(fixture("Viktor creates a storm at a target location, interrupting enemy channels and dealing damage around the singularity."))
        #expect(result.fitLabel == "Needs review" && result.score == 0)
        #expect(!result.reasons.joined().contains("explicitly channels"))
    }
    @Test func unrelatedDefensiveSentenceDoesNotBecomeAnUltimateTrigger() throws {
        let augment = MayhemAugment(id: 31, name: "Separate effects",
            effect: "After using your Ultimate, gain movement speed. At low health, gain damage reduction.", evidence: .source)
        let pair = try fixture(Self.katarinaR, augment: augment)
        #expect(MayhemUltimateDefense.assess(augment: augment, context: pair.0, catalog: pair.1) == nil)
    }
    @Test func globalChannelIsNotAutomaticCloseCombatSynergy() throws {
        let global = try advice(fixture(Self.karthusR)), aimed = try advice(fixture(Self.missFortuneR))
        #expect(global.score < aimed.score)
        #expect(global.fitLabel == "Timing-dependent fit")
        #expect(global.tradeoffs.joined().contains("If enemies reach you"))
    }
    @Test func placedAndRedirectedAreasAreAssessedWithoutInventingCasterDistance() throws {
        let field = try advice(fixture(Self.viktorR)), wall = try advice(fixture(Self.rumbleR))
        let nearCaster = try advice(fixture(Self.kennenR))
        #expect(field.isLocallyAssessed && wall.isLocallyAssessed)
        #expect(field.score == 0 && wall.score == 0)
        #expect(field.fitLabel == "Timing-dependent fit")
        #expect(field.reasons.joined().contains("protects the caster, not the field"))
        #expect(field.reasons.joined().contains("distance from enemies is unknown"))
        #expect(field.tradeoffs.joined().contains("does not mean that you channel"))
        #expect(nearCaster.score > field.score && nearCaster.fitLabel == "Contextual fit")
        #expect(!nearCaster.reasons.joined().contains("separately placed"))
        let unspecifiedArea = try advice(fixture("Deal damage in an area."))
        #expect(unspecifiedArea.fitLabel == "Needs review")
    }
    @Test func globalVisionAndLaterMovementAreNotRemoteDamageOrImmediateEngage() throws {
        for description in [Self.nocturneR, Self.twistedFateR] {
            let result = try advice(fixture(description))
            #expect(result.isLocallyAssessed && result.score == 0)
            #expect(result.fitLabel == "Timing-dependent fit")
            #expect(result.reasons.joined().contains("later movement"))
            #expect(result.tradeoffs.joined().contains("Global sight is not global damage"))
            #expect(!result.reasons.joined().contains("remote damage delivery"))
            #expect(!result.reasons.joined().contains("Your engage can expose you"))
        }
    }
    @Test func allyProtectionDoesNotBecomeAutomaticSelfOverlap() throws {
        let result = try advice(fixture(Self.kayleR))
        #expect(result.fitLabel == "Conditional fit" && result.score > 0)
        #expect(result.reasons.joined().contains("different players"))
        #expect(result.tradeoffs.joined().contains("R target is not observed"))
    }
    @Test func ownedUltimateHasteAndObservedOffenseAffectSupportedTimingOnly() throws {
        var pair = try fixture(Self.katarinaR)
        let base = try advice(pair)
        pair.1.items[1] = .init(id: 1, name: "Source ultimate item", effect: "Gain 20 Ultimate Ability Haste.", evidence: .source)
        pair.1.items[2] = .init(id: 2, name: "Source enemy item", effect: "Attack Damage", evidence: .source, stats: ["FlatPhysicalDamageMod": 50])
        pair.0.ownedItemIDs = [1]
        pair.0.enemies = [.init(championKey: "enemy", name: "Enemy", items: [2])]
        let supported = try advice(pair)
        #expect(supported.score == base.score + 2)
        #expect(supported.reasons.joined().contains("ultimate haste"))
        #expect(supported.reasons.joined().contains("does not establish incoming damage"))
        pair.1.champions["example"]?.ultimateDescription = Self.jinxR
        #expect(try advice(pair).score < 0)
    }
    @Test func stasisIsAnUncertainAlternativeNotAssumedReady() throws {
        var pair = try fixture(Self.katarinaR); let base = try advice(pair)
        pair.1.items[1] = .init(id: 1, name: "Source stasis item", effect: "Enter Stasis.", evidence: .source)
        pair.0.ownedItemIDs = [1]
        let result = try advice(pair)
        #expect(result.score == base.score - 1)
        #expect(result.tradeoffs.joined().contains("readiness and overlap are unknown"))
    }
    @Test func unlearnedAndLongBaseCooldownAreTimingLimitsNotLiveTimers() throws {
        var pair = try fixture(Self.missFortuneR)
        pair.0.ultimateRank = 0
        let unlearned = try advice(pair)
        #expect(unlearned.score > 0 && unlearned.tradeoffs.joined().contains("potential later fit"))
        pair.0.ultimateRank = 1
        pair.1.champions["example"]?.ultimateBaseCooldownSecondsByRank = [120, 110, 100]
        let learned = try advice(pair)
        #expect(learned.tradeoffs.joined().contains("120 seconds"))
        #expect(learned.tradeoffs.joined().contains("not R's live remaining cooldown"))
        pair.0.ultimateRank = nil
        #expect(try !advice(pair).tradeoffs.joined().contains("source base cooldown"))
    }
    @Test func similarPostUltimateDefenseSeparatesReductionFromInvulnerability() throws {
        let augment = try stuckInHereWithMe()
        #expect(augment.effect.contains("Ultimate , gain"))
        #expect(augment.effect.contains("50% damage reduction"))
        let supported = try advice(fixture(Self.katarinaR, augment: augment))
        #expect(supported.fitLabel == "Needs review" && !supported.isLocallyAssessed)
        #expect(supported.score == 0)
        #expect(supported.tradeoffs.joined().contains("Damage reduction is not invulnerability"))
        #expect(supported.tradeoffs.joined().contains("Later control effects"))
        #expect(supported.reasons.joined().contains("grants 30 ultimate ability haste without requiring a cast"))
        #expect(supported.reasons.joined().contains("reliability is unassessed"))
        let lead = supported.reasons.first { !$0.hasPrefix("Effect:") }
        #expect(lead == "The later taunt's reliability can change this pick.")
        #expect(try advice(fixture(nil, augment: augment)).fitLabel == "Needs review")
    }
    @Test func evenKnownReductionDoesNotCompleteAConditionalTauntComparison() throws {
        let augment = try stuckInHereWithMe()
        let result = try advice(fixture(Self.katarinaR, augment: augment))
        #expect(!result.isLocallyAssessed && result.score == 0)
        #expect(result.reasons.joined().contains("numeric damage-reduction percentage"))
        #expect(result.reasons.joined().contains("taunt's reliability"))
    }
    @Test func unresolvedMagnitudeWithoutExtraClausesStillBlocksOverallRanking() throws {
        let augment = MayhemAugment(id: 101, name: "Unresolved reduction",
            effect: "After using your Ultimate, gain [unknown value: Mitigation] damage reduction for 2 seconds.", evidence: .source)
        let result = try advice(fixture(Self.katarinaR, augment: augment))
        #expect(!result.isLocallyAssessed && result.score == 0)
        #expect(result.reasons.joined().contains("magnitude is unresolved"))
    }
    @Test func itemLinkedAssessmentDoesNotRequireUnrelatedGenericTags() throws {
        var augment = MayhemAugment(id: 42, name: "Item upgrade", effect: "Upgrade Source item.", evidence: .source)
        augment.linkedItemIDs = [1]
        var pair = try fixture(nil, augment: augment); pair.0.ownedItemIDs = [1]
        #expect(try advice(pair).fitLabel != "Needs review")
    }
    @Test func sameThreeOffersHaveDifferentSupportedWinnerForDifferentRContexts() throws {
        let defense = try cantTouchThis()
        let speed = MayhemAugment(id: 201, name: "Attack speed option", effect: "Gain 50% Attack Speed.", tags: [.attackSpeed], evidence: .inferred)
        let power = MayhemAugment(id: 202, name: "Ability power option", effect: "Gain 40 Ability Power.", tags: [.abilityPower], evidence: .inferred)
        var kata = MayhemChampion(key: "katarina", name: "Katarina", effect: "Source classes: Assassin, Mage", tags: [.assassin, .mage], evidence: .source)
        kata.ultimateDescription = Self.katarinaR
        var jinx = MayhemChampion(key: "jinx", name: "Jinx", effect: "Source classes: Marksman", tags: [.marksman], evidence: .source)
        jinx.ultimateDescription = Self.jinxR
        let catalog = MayhemCatalog(augments: [1011: defense, 201: speed, 202: power], champions: ["katarina": kata, "jinx": jinx], patch: "16.22.1")
        func choices(_ champion: MayhemChampion) -> [MayhemAugmentAdvice] {
            let context = MayhemContext(championKey: champion.key, championName: champion.name, level: 11,
                offeredAugmentIDs: [1011, 201, 202], heldSelectionConfirmed: true, patch: "16.22.1", capturedAt: now)
            return MayhemCoachEngine.analyze(context: context, catalog: catalog, now: now).augmentAdvice
        }
        let near = choices(kata), remote = choices(jinx)
        #expect(near.allSatisfy(\.isLocallyAssessed) && remote.allSatisfy(\.isLocallyAssessed))
        #expect(near.first?.id == 1011)
        #expect(remote.first?.id == 201)
        #expect(remote.first?.id != near.first?.id)
    }
    @Test func confirmedUltimateSealingOverridesPositiveTimingAndMissingR() throws {
        let sealing = try heldSourceAugment(sealing: true)
        #expect(sealing.effect.contains("Your Ultimate Ability is sealed"))
        for ultimate in [Self.katarinaR, nil] as [String?] {
            var pair = try fixture(ultimate)
            pair.1.augments[1004] = sealing
            pair.0.heldAugmentIDs = [1004]; pair.0.ultimateRank = 2
            let result = try advice(pair)
            #expect(result.score == -6 && result.fitLabel == "Trigger unavailable")
            #expect(result.isLocallyAssessed)
            #expect(result.reasons.joined().contains("Confirmed held Back To Basics"))
            #expect(!result.reasons.joined().contains("cannot support a local comparison"))
        }
    }
    @Test func offeredOrUnconfirmedSealingDoesNotDisableUltimate() throws {
        var pair = try fixture(Self.katarinaR)
        let baseline = try advice(pair)
        pair.1.augments[1004] = try heldSourceAugment(sealing: true)
        pair.0.heldAugmentIDs = [1004]; pair.0.heldSelectionConfirmed = false
        #expect(try advice(pair).score == baseline.score)
        pair.0.heldAugmentIDs = []; pair.0.heldSelectionConfirmed = true
        pair.0.offeredAugmentIDs = [1011, 1004]
        let offered = try #require(MayhemCoachEngine.analyze(context: pair.0, catalog: pair.1, now: now).augmentAdvice.first { $0.id == 1011 })
        #expect(offered.score == baseline.score && offered.fitLabel == baseline.fitLabel)
    }
    @Test func genericBonusesCannotResurrectASealedTrigger() throws {
        var choice = try cantTouchThis(); choice.tags = [.health, .antiHeal]; choice.linkedItemIDs = [1]
        var pair = try fixture(Self.katarinaR, augment: choice)
        pair.1.augments[1004] = try heldSourceAugment(sealing: true)
        pair.0.heldAugmentIDs = [1004]; pair.0.ownedItemIDs = [1]
        pair.1.items[1] = .init(id: 1, name: "Owned ultimate haste", effect: "Gain Ultimate Ability Haste.", evidence: .source)
        pair.1.items[2] = .init(id: 2, name: "Visible healing", effect: "Healing and attack damage.", tags: [.healing], evidence: .source, stats: ["FlatPhysicalDamageMod": 50])
        pair.0.enemies = [.init(championKey: "enemy", name: "Enemy", items: [2])]
        pair.0.allies = [.init(championKey: "ally", name: "Ally")]
        let result = try advice(pair)
        #expect(result.score == -6)
        #expect(!result.reasons.joined().contains("anti-heal may address"))
        #expect(!result.reasons.joined().contains("durability could help"))
        #expect(!result.reasons.joined().contains("equipment named by this augment"))
    }
    @Test func sealedRDoesNotHardVetoAnIndependentResidualEffect() throws {
        var augment = try cantTouchThis()
        augment.effect += " Gain 40 Ability Power."
        var pair = try fixture(Self.katarinaR, augment: augment)
        pair.1.augments[1004] = try heldSourceAugment(sealing: true)
        pair.0.heldAugmentIDs = [1004]
        let result = try advice(pair)
        #expect(!result.isLocallyAssessed && result.score == 0)
        #expect(result.triggerBlocked == false)
        #expect(result.tradeoffs.joined().contains("entire card is not declared unusable"))
    }
    @Test func sealedMixedRCardIsBlockedOnlyWhenEveryClauseDependsOnUsableR() throws {
        let augment = try stuckInHereWithMe()
        var pair = try fixture(nil, augment: augment)
        pair.1.augments[1004] = try heldSourceAugment(sealing: true)
        pair.0.heldAugmentIDs = [1004]
        let blocked = try advice(pair)
        #expect(blocked.triggerBlocked == true && blocked.isLocallyAssessed)
        #expect(blocked.score == -6)
        #expect(blocked.reasons.joined().contains("grants 30 ultimate ability haste without requiring a cast"))
        #expect(blocked.tradeoffs.joined().contains("Ultimate-only haste cannot restore access"))
        pair.1.augments[1413]?.effect += " An unknown independent bonus remains."
        let residual = try advice(pair)
        #expect(residual.triggerBlocked == false && !residual.isLocallyAssessed)
    }
    @Test func strongEngageCannotMakeTheRealMixedCardACompleteLocalComparison() throws {
        var pair = try fixture("Malphite launches himself to a location at high speed, damaging enemies and knocking them into the air.")
        pair.1.augments[1413] = try stuckInHereWithMe()
        pair.1.augments[201] = .init(id: 201, name: "Attack speed", effect: "Gain 50% Attack Speed.", tags: [.attackSpeed], evidence: .inferred)
        pair.0.offeredAugmentIDs = [1011, 1413, 201]
        let rows = MayhemCoachEngine.analyze(context: pair.0, catalog: pair.1, now: now).augmentAdvice
        let simple = try #require(rows.first { $0.id == 1011 }), mixed = try #require(rows.first { $0.id == 1413 })
        #expect(simple.isLocallyAssessed && simple.score > 0)
        #expect(!mixed.isLocallyAssessed && mixed.score == 0)
        #expect(!rows.allSatisfy { $0.isLocallyAssessed })
    }
    @Test func confirmedResetIsAnOpportunityNotAnAutomaticSecondDefense() throws {
        var pair = try fixture(Self.katarinaR)
        let baseline = try advice(pair)
        pair.1.augments[1088] = try heldSourceAugment(sealing: false)
        pair.0.heldAugmentIDs = [1088]
        let reset = try advice(pair)
        #expect(reset.score == baseline.score)
        #expect(reset.reasons.joined().contains("another cast opportunity"))
        #expect(reset.tradeoffs.joined().contains("8-second internal cooldown"))
        #expect(reset.tradeoffs.joined().contains("No additional protected window"))
        pair.0.heldSelectionConfirmed = false
        #expect(try !advice(pair).reasons.joined().contains("another cast opportunity"))
        pair.0.heldSelectionConfirmed = true
        pair.1.augments[1004] = try heldSourceAugment(sealing: true)
        pair.0.heldAugmentIDs = [1088, 1004]
        let sealed = try advice(pair)
        #expect(sealed.fitLabel == "Trigger unavailable" && sealed.score == -6)
        #expect(!sealed.reasons.joined().contains("another cast opportunity"))
    }
    @Test func basicAbilityRefreshIsNotAnUltimateReset() throws {
        var pair = try fixture(Self.katarinaR)
        pair.1.augments[1349] = .init(id: 1349, name: "Ultimate Awakening", effect: "Gain 30 Ultimate Ability Haste. After using your Ultimate, refresh your basic abilities and gain 300 basic ability haste for 15s. (20s Cooldown)", evidence: .inferred)
        pair.0.heldAugmentIDs = [1349]
        #expect(try !advice(pair).reasons.joined().contains("another cast opportunity"))
    }
}
