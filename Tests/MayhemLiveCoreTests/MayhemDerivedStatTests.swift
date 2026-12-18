import Foundation
import Testing
@testable import MayhemLiveCore

// Bounded records from public CommunityDragon16.22 KIWI + en_US strings.
// These fixtures retain actual source keys, coefficients and descriptions.
private enum DerivedRuleFixtures {
    static let game = #"""
{"Maps/ModeSpecificData/Augments/ARAM_Recursion":{"AugmentNameId":"ARAM_Recursion","NameTra":"Kiwi_ARAM_Recursion_Name","DescriptionTra":"Cherry_Recursion_Summary","AugmentTooltipTra":"Cherry_Recursion_Summary","RootSpell":"Maps/ModeSpecificData/Augments/ARAM_Recursion/Augment_ARAM_Recursion","AugmentLargeIconPath":"assets/ux/cherry/augments/icons/recursion_large.tex","AugmentSmallIconPath":"assets/ux/cherry/augments/icons/recursion_small.tex","AugmentDisplayTags":[4],"rarity":1,"AugmentPlatformId":1068,"__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ARAM_Recursion/Augment_ARAM_Recursion":{"ObjectName":"Augment_ARAM_Recursion","objectPath":"Maps/ModeSpecificData/Augments/ARAM_Recursion/Augment_ARAM_Recursion","mScriptName":"Augment_ARAM_Recursion","mSpell":{"DataValues":[{"name":"AbilityHaste","values":[60.0,60.0,60.0,60.0,60.0,60.0,60.0],"__type":"SpellDataValue"}],"mImgIconName":["ASSETS/Spells/Icons2D/Terrify.dds"],"__type":"SpellDataResource"},"__type":"SpellObject"},"Maps/ModeSpecificData/Augments/ARAM_ADAPt":{"AugmentNameId":"ARAM_ADAPt","NameTra":"Kiwi_ARAM_ADAPt_Name","DescriptionTra":"Cherry_ADAPt_Summary","AugmentTooltipTra":"Cherry_ADAPt_Tooltip","RootSpell":"Maps/ModeSpecificData/Augments/ARAM_ADAPt/Augment_ARAM_ADAPt","mAugmentTags":2,"mBuildTags":2082,"AugmentLargeIconPath":"assets/ux/cherry/augments/icons/adapt_large.tex","AugmentSmallIconPath":"assets/ux/cherry/augments/icons/adapt_small.tex","AugmentDisplayTags":[2],"AugmentPlatformId":1205,"__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ARAM_ADAPt/Augment_ARAM_ADAPt":{"ObjectName":"Augment_ARAM_ADAPt","objectPath":"Maps/ModeSpecificData/Augments/ARAM_ADAPt/Augment_ARAM_ADAPt","mScriptName":"Augment_ARAM_ADAPt","mSpell":{"DataValues":[{"name":"ConversionRate","values":[1.666659951210022,1.666659951210022,1.666659951210022,1.666659951210022,1.666659951210022,1.666659951210022,1.666659951210022],"__type":"SpellDataValue"},{"name":"InverseRate","values":[0.6000000238418579,0.6000000238418579,0.6000000238418579,0.6000000238418579,0.6000000238418579,0.6000000238418579,0.6000000238418579],"__type":"SpellDataValue"},{"name":"APAmp","values":[0.15000000596046448,0.15000000596046448,0.15000000596046448,0.15000000596046448,0.15000000596046448,0.15000000596046448,0.15000000596046448],"__type":"SpellDataValue"}],"mSpellCalculations":{"APAmpCalcTooltip":{"mFormulaParts":[{"mDataValue":"APAmp","__type":"StatByNamedDataValueCalculationPart"}],"__type":"GameCalculation"}},"mImgIconName":["ASSETS/Spells/Icons2D/Terrify.dds"],"__type":"SpellDataResource"},"__type":"SpellObject"},"Maps/ModeSpecificData/Augments/ARAM_Purist_Caster":{"AugmentNameId":"ARAM_Purist_Caster","NameTra":"Kiwi_Purist_Caster_Name","DescriptionTra":"Kiwi_Purist_Caster_Summary","AugmentTooltipTra":"Kiwi_Purist_Caster_Tooltip","RootSpell":"Maps/ModeSpecificData/Augments/ARAM_Purist_Caster/Augment_ARAM_Purist_Caster","AugmentLargeIconPath":"assets/ux/kiwi/augments/icons/puristcaster_large.tex","AugmentSmallIconPath":"assets/ux/kiwi/augments/icons/puristcaster_small.tex","AugmentDisplayTags":[2],"AugmentPlatformId":2018,"__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ARAM_Purist_Caster/Augment_ARAM_Purist_Caster":{"ObjectName":"Augment_ARAM_Purist_Caster","objectPath":"Maps/ModeSpecificData/Augments/ARAM_Purist_Caster/Augment_ARAM_Purist_Caster","mScriptName":"Augment_ARAM_Purist_Caster","mSpell":{"DataValues":[{"name":"Haste_Per_AS","values":[0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421],"__type":"SpellDataValue"},{"name":"MaxLevel","values":[1.0,1.0,1.0,1.0,1.0,1.0,1.0],"__type":"SpellDataValue"}],"mSpellCalculations":{"Calc_CDR":{"mSimpleTooltipCalculationDisplay":5,"mExpandedTooltipCalculationDisplay":5,"mFormulaParts":[{"mNumber":0.10000000149011612,"__type":"NumberCalculationPart"}],"mDisplayAsPercent":true,"__type":"GameCalculation"}},"mAnimationName":"","mImgIconName":["ASSETS/Spells/Icons2D/Icon_SummonerSpell_Augment_BannerOfCommand.dds"],"spellCastTime":0.0,"spellTotalTime":0.0,"cooldownTime":[0.0,0.0,0.0,0.0,0.0,0.0,0.0],"Cooldown":{"values":[0.0,0.0,0.0,0.0,0.0,0.0,0.0],"{0a3e0478}":0.0,"__type":"{0a0eddc9}"},"mSpellPassives":[{"mBuff":"Maps/ModeSpecificData/Augments/ARAM_Purist_Caster/Augment_ARAM_Purist_Caster","mRemoveWhenOnCooldown":false,"__type":"SpellPassiveData"}],"castRange":[0.0,0.0,0.0,0.0,0.0,0.0,0.0],"castRangeValues":{"values":[0.0,0.0,0.0,0.0,0.0,0.0,0.0],"{0a3e0478}":0.0,"__type":"{0a0eddc9}"},"castConeAngle":0.0,"castConeDistance":0.0,"missileSpeed":0.0,"mResourceResolvers":["Maps/ModeSpecificData/Augments/ARAM_Dropkick/Resources"],"mClientData":{"mTooltipData":{"mObjectName":"Augment_ARAM_Purist_Caster","mFormat":"{d7c27163}","mLocKeys":{"keyName":"Kiwi_Purist_Caster_Name","keySummary":"Kiwi_Purist_Caster_Tooltip"},"__type":"TooltipInstanceSpell"},"__type":"SpellDataResourceClient"},"__type":"SpellDataResource"},"__type":"SpellObject"},"Maps/ModeSpecificData/Augments/ARAM_Marksmage":{"AugmentNameId":"ARAM_Marksmage","NameTra":"Kiwi_ARAM_Marksmage_Name","DescriptionTra":"Cherry_Marksmage_Summary","AugmentTooltipTra":"Kiwi_MarksMage_Tooltip","RootSpell":"Maps/ModeSpecificData/Augments/ARAM_Marksmage/Augment_ARAM_Marksmage","mAugmentTags":2,"mBuildTags":32,"AugmentLargeIconPath":"assets/ux/cherry/augments/icons/marksmage_large.tex","AugmentSmallIconPath":"assets/ux/cherry/augments/icons/marksmage_small.tex","AugmentDisplayTags":[1],"rarity":1,"AugmentPlatformId":1129,"ResourceResolver":"Maps/ModeSpecificData/Augments/ARAM_Marksmage/Resources","__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ARAM_Marksmage/Augment_ARAM_Marksmage":{"ObjectName":"Augment_ARAM_Marksmage","objectPath":"Maps/ModeSpecificData/Augments/ARAM_Marksmage/Augment_ARAM_Marksmage","mScriptName":"Augment_ARAM_Marksmage","mSpell":{"DataValues":[{"name":"APRatio","values":[0.75,0.75,0.75,0.75,0.75,0.75,0.75],"__type":"SpellDataValue"}],"mSpellCalculations":{"APDamage":{"mFormulaParts":[{"mDataValue":"APRatio","__type":"StatByNamedDataValueCalculationPart"}],"__type":"GameCalculation"}},"mImgIconName":["ASSETS/Spells/Icons2D/Terrify.dds"],"mClientData":{"mTooltipData":{"mObjectName":"Augment_ARAM_Marksmage","mFormat":"{d7c27163}","mLocKeys":{"keyName":"Cherry_Name_Marksmage","keySummary":"Cherry_Marksmage_ToolTip"},"__type":"TooltipInstanceSpell"},"__type":"SpellDataResourceClient"},"__type":"SpellDataResource"},"__type":"SpellObject"},"Maps/ModeSpecificData/Augments/ShrinkEngine":{"AugmentNameId":"ShrinkEngine","NameTra":"Kiwi_ShrinkEngine_Name","DescriptionTra":"Kiwi_ShrinkEngine_Summary","AugmentTooltipTra":"Kiwi_ShrinkEngine_Tooltip","RootSpell":"Maps/ModeSpecificData/Augments/ShrinkEngine/Augment_ShrinkEngine","AdditionalSpells":["Maps/ModeSpecificData/Augments/ShrinkEngine/Augment_ShrinkEngine_Counter"],"TooltipData":{"{c4182067}":"Kiwi_ShrinkEngine_Tooltip","__type":"{5b441d9b}"},"AugmentLevelData":{"__type":"{21dad86e}"},"AugmentLargeIconPath":"assets/ux/kiwi/augments/icons/shrinkengine_large.tex","AugmentSmallIconPath":"assets/ux/kiwi/augments/icons/shrinkengine_small.tex","AugmentDisplayTags":[5,4],"rarity":1,"AugmentPlatformId":1373,"__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ShrinkEngine/Augment_ShrinkEngine":{"ObjectName":"Augment_ShrinkEngine","objectPath":"Maps/ModeSpecificData/Augments/ShrinkEngine/Augment_ShrinkEngine","mScriptName":"Augment_ShrinkEngine","mSpell":{"DataValues":[{"name":"SizeReductionPerStack","values":[0.03999999910593033,0.03999999910593033,0.03999999910593033,0.03999999910593033,0.03999999910593033,0.03999999910593033,0.03999999910593033],"__type":"SpellDataValue"},{"name":"MoveSpeedAmpPerStack","values":[0.009999999776482582,0.009999999776482582,0.009999999776482582,0.009999999776482582,0.009999999776482582,0.009999999776482582,0.009999999776482582],"__type":"SpellDataValue"},{"name":"MinSize","values":[20.0,20.0,20.0,20.0,20.0,20.0,20.0],"__type":"SpellDataValue"},{"name":"PercentOfStacksLost","values":[0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421,0.6499999761581421],"__type":"SpellDataValue"},{"name":"HastePerStack","values":[8.0,8.0,8.0,8.0,8.0,8.0,8.0],"__type":"SpellDataValue"},{"name":"MaxLevel","values":[2.0,2.0,2.0,2.0,2.0,2.0,2.0],"__type":"SpellDataValue"}],"DataValuesModeOverride":{"cherry":{"SpellDataValues":[{"name":"HastePerStack","values":[8.0,8.0,10.0,10.0,10.0,10.0,10.0],"__type":"SpellDataValue"},{"name":"MoveSpeedAmpPerStack","values":[0.009999999776482582,0.009999999776482582,0.014999999664723873,0.014999999664723873,0.014999999664723873,0.014999999664723873,0.014999999664723873],"__type":"SpellDataValue"},{"name":"PercentOfStacksLost","values":[0.25,0.25,0.0,0.0,0.0,0.0,0.0],"__type":"SpellDataValue"}],"__type":"SpellDataValueVector"}},"mImgIconName":["ASSETS/Spells/Icons2D/Terrify.dds"],"mClientData":{"mTooltipData":{"mObjectName":"Augment_ShrinkEngine","mFormat":"{d7c27163}","mLists":{"LevelUp":{"levelCount":2,"Elements":[{"type":"HastePerStack","multiplier":100.0,"nameOverride":"Spell_ListType_AbilityHaste","Style":1,"__type":"TooltipInstanceListElement"},{"type":"MoveSpeedAmpPerStack","multiplier":100.0,"nameOverride":"Spell_ListType_MovementSpeed","Style":1,"__type":"TooltipInstanceListElement"},{"type":"PercentOfStacksLost","nameOverride":"Spell_ListType_StacksLost","__type":"TooltipInstanceListElement"}],"__type":"TooltipInstanceList"}},"__type":"TooltipInstanceSpell"},"__type":"SpellDataResourceClient"},"__type":"SpellDataResource"},"__type":"SpellObject"},"Maps/ModeSpecificData/Augments/ARAM_Eureka":{"AugmentNameId":"ARAM_Eureka","NameTra":"Kiwi_ARAM_Eureka_Name","DescriptionTra":"Cherry_Eureka_Summary","AugmentTooltipTra":"Cherry_Eureka_Tooltip","RootSpell":"Maps/ModeSpecificData/Augments/ARAM_Eureka/Augment_ARAM_Eureka","mAugmentTags":2,"mBuildTags":32,"AugmentLargeIconPath":"assets/ux/cherry/augments/icons/eureka_large.tex","AugmentSmallIconPath":"assets/ux/cherry/augments/icons/eureka_small.tex","AugmentDisplayTags":[4],"rarity":2,"AugmentPlatformId":1030,"__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ARAM_Eureka/Augment_ARAM_Eureka":{"ObjectName":"Augment_ARAM_Eureka","objectPath":"Maps/ModeSpecificData/Augments/ARAM_Eureka/Augment_ARAM_Eureka","mScriptName":"Augment_ARAM_Eureka","mSpell":{"DataValues":[{"name":"APToHasteConversion","values":[0.30000001192092896,0.30000001192092896,0.30000001192092896,0.30000001192092896,0.30000001192092896,0.30000001192092896,0.30000001192092896],"__type":"SpellDataValue"}],"mSpellCalculations":{"APToHasteConversionCalc":{"mFormulaParts":[{"mDataValue":"APToHasteConversion","__type":"StatByNamedDataValueCalculationPart"}],"__type":"GameCalculation"}},"mImgIconName":["ASSETS/Spells/Icons2D/Terrify.dds"],"mClientData":{"mTooltipData":{"mObjectName":"Augment_ARAM_Eureka","mFormat":"{d7c27163}","mLocKeys":{"keyName":"Cherry_Eureka_Name","keyTooltip":"Cherry_Eureka_Tooltip"},"__type":"TooltipInstanceSpell"},"__type":"SpellDataResourceClient"},"__type":"SpellDataResource"},"__type":"SpellObject"},"Maps/ModeSpecificData/Augments/ARAM_WithHaste":{"AugmentNameId":"ARAM_WithHaste","NameTra":"Kiwi_ARAM_WithHaste_Name","DescriptionTra":"Cherry_WithHaste_Summary","AugmentTooltipTra":"Cherry_WithHaste_Tooltip","RootSpell":"Maps/ModeSpecificData/Augments/ARAM_WithHaste/Augment_ARAM_WithHaste","mBuildTags":2048,"AugmentLargeIconPath":"assets/ux/cherry/augments/icons/withhaste_large.tex","AugmentSmallIconPath":"assets/ux/cherry/augments/icons/withhaste_small.tex","AugmentDisplayTags":[4],"rarity":1,"AugmentPlatformId":1098,"__type":"AugmentData"},"Maps/ModeSpecificData/Augments/ARAM_WithHaste/Augment_ARAM_WithHaste":{"ObjectName":"Augment_ARAM_WithHaste","objectPath":"Maps/ModeSpecificData/Augments/ARAM_WithHaste/Augment_ARAM_WithHaste","mScriptName":"Augment_ARAM_WithHaste","mSpell":{"DataValues":[{"name":"AbilityHasteToMSConversion","values":[0.699999988079071,0.699999988079071,0.699999988079071,0.699999988079071,0.699999988079071,0.699999988079071,0.699999988079071],"__type":"SpellDataValue"}],"mSpellCalculations":{"AbilityHasteToMSConversionCalc":{"mFormulaParts":[{"mStat":11,"mDataValue":"AbilityHasteToMSConversion","__type":"StatByNamedDataValueCalculationPart"}],"__type":"GameCalculation"}},"mImgIconName":["ASSETS/Spells/Icons2D/Terrify.dds"],"__type":"SpellDataResource"},"__type":"SpellObject"},"Bounded source pool":{"AugmentList":["Maps/ModeSpecificData/Augments/ARAM_Recursion","Maps/ModeSpecificData/Augments/ARAM_ADAPt","Maps/ModeSpecificData/Augments/ARAM_Purist_Caster","Maps/ModeSpecificData/Augments/ARAM_Marksmage","Maps/ModeSpecificData/Augments/ShrinkEngine","Maps/ModeSpecificData/Augments/ARAM_Eureka","Maps/ModeSpecificData/Augments/ARAM_WithHaste"]}}
"""#
    static let strings = #"""
{"entries":{"kiwi_aram_recursion_name":"Recursion","cherry_recursion_summary":"Gain @AbilityHaste@ Ability Haste.","kiwi_aram_adapt_name":"ADAPt","cherry_adapt_summary":"Convert <scaleAD>Bonus Attack Damage</scaleAD> to <scaleAP>Ability Power</scaleAP>. Gain <scaleAP>@APAmp*100@% Ability Power</scaleAP>.","cherry_adapt_tooltip":"Convert <scaleAD>Bonus Attack Damage</scaleAD> to <scaleAP>Ability Power</scaleAP>, and gain <scaleAP>@APAmpCalcTooltip@ Ability Power</scaleAP>.<br><br>Current Conversion: @f1@<br><br><rules>Converts at a rate of <scaleAP>@ConversionRate@ Ability Power</scaleAP> per point of <scaleAD>Attack Damage</scaleAD>.</rules>","kiwi_purist_caster_name":"Purist - Caster","kiwi_purist_caster_summary":"Gain percent cooldown reduction and convert all of your <attackSpeed>Attack Speed</attackSpeed> into Ability Haste.","kiwi_purist_caster_tooltip":"Gain @Calc_CDR@ Cooldown Reduction and convert all of your <attackSpeed>Attack Speed</attackSpeed> into Ability Haste (current: @f1.1@ Ability Haste).<br><br><rules>Conversion Rate: @Haste_Per_AS@ Ability Haste per <attackSpeed>1% Attack Speed</attackSpeed></rules>","kiwi_aram_marksmage_name":"Marksmage","cherry_marksmage_summary":"Your Attacks deal additional <physicalDamage>physical damage</physicalDamage> equal to <scaleAP>@APRatio*100@% Ability Power</scaleAP>.","kiwi_marksmage_tooltip":"Your Attacks deal an additional <physicalDamage>@APDamage@ physical damage</physicalDamage>.<br><br>Damage Dealt Total: @f2@","kiwi_shrinkengine_name":"Shrink Engine","kiwi_shrinkengine_summary":"Takedowns makes you smaller and grant Ability Haste and <speed>Movement Speed</speed>.<br><br>Lose @PercentOfStacksLost*100@% stacks on death.","kiwi_shrinkengine_tooltip":"Takedowns grant a stack that makes you @SizeReductionPerStack*100@% smaller, grants <speed>@HastePerStack@ Ability Haste</speed>, and <speed>@MoveSpeedAmpPerStack*100@% Movement Speed</speed>.<br><br>Lose @PercentOfStacksLost*100@% stacks on death.<br>------------------------------------------------------------<br>You currently have <font color=\"#80eeff\">@f3@</font> stacks, granting you:<br>+ <font color=\"#f2deff\">@f1@</font> Ability Haste<br>+ <font color=\"#f2deff\">@f2@%</font> Movement Speed","kiwi_aram_eureka_name":"Eureka","cherry_eureka_summary":"Gain <scaleAbilityHaste>Ability Haste</scaleAbilityHaste> equal to <scaleAP>@APToHasteConversion*100@% Ability Power</scaleAP>.","cherry_eureka_tooltip":"Gain <scaleAbilityHaste>@APToHasteConversionCalc@ Ability Haste</scaleAbilityHaste>.","kiwi_aram_withhaste_name":"With Haste","cherry_withhaste_summary":"Gain <speed>Move Speed</speed> equal to @AbilityHasteToMSConversion*100@% of your Ability Haste.","cherry_withhaste_tooltip":"Gain <speed>@AbilityHasteToMSConversionCalc@ Move Speed</speed>."}}
"""#
}

struct MayhemDerivedStatTests {
    private func catalog() throws -> MayhemCatalog {
        let nashor = MayhemItem(id: 3115, name: "Nashor's Tooth", effect: "80 Ability Power. 50% Attack Speed. 15 Ability Haste. Attacks deal bonus magic damage On-Hit.",
            tags: [.abilityPower, .attackSpeed, .haste, .onHit], evidence: .source, totalCost: 3000,
            stats: ["FlatMagicDamageMod": 80, "PercentAttackSpeedMod": 0.5, "AbilityHaste": 15], isMayhemShopVerified: true)
        let horizon = MayhemItem(id: 4628, name: "Horizon Focus", effect: "75 Ability Power. 25 Ability Haste. Ranged abilities reveal enemies.",
            tags: [.abilityPower, .haste], evidence: .source, totalCost: 2700,
            stats: ["FlatMagicDamageMod": 75, "AbilityHaste": 25], isMayhemShopVerified: true)
        return MayhemCatalog(items: [3115: nashor, 4628: horizon],
            augments: try MayhemCatalogDecoder.kiwiAugments(gameData: Data(DerivedRuleFixtures.game.utf8), strings: Data(DerivedRuleFixtures.strings.utf8)),
            champions: ["lux": MayhemChampion(key: "lux", name: "Lux", effect: "Spell damage", tags: [.mage], evidence: .source)], patch: "16.22.1")
    }
    private func state(_ ids: [Int] = []) -> MayhemContext {
        MayhemContext(championKey: "lux", championName: "Lux", gold: 2000, level: 11,
            heldAugmentIDs: ids, heldSelectionConfirmed: true, patch: "16.22.1")
    }

    @Test func sourceRulesDistinguishConsumingASFromRetainedHasteAndAP() throws {
        let data = try catalog()
        let purist = try #require(data.augments[2018]?.statRules)
        #expect(purist.contains { $0.kind == .consumeSource && $0.source == .attackSpeedPercent && abs($0.rate - 0.65) < 0.00001 })
        #expect(purist.contains { $0.kind == .flatGrant && $0.destination == .cooldownReductionPercent && abs($0.rate - 10) < 0.00001 })
        let haste = try #require(data.augments[1098]?.statRules?.first)
        #expect(haste.kind == .grantFromSource && haste.source == .abilityHaste && haste.destination == .movementSpeedFlat)
        #expect(abs(haste.rate - 0.7) < 0.00001)
        #expect(data.augments[1030]?.statRules?.first?.kind == .grantFromSource)
    }

    @Test func itemASUsesPercentagePointsAndDoesNotKeepConsumedAS() throws {
        let data = try catalog(), item = try #require(data.items[3115])
        let plain = MayhemStatProjection.item(item, context: state(), catalog: data)
        let consumed = MayhemStatProjection.item(item, context: state([2018, 1098]), catalog: data)
        #expect(plain.attackSpeedPercent == 50)
        #expect(consumed.attackSpeedPercent == 0)
        #expect(abs(consumed.abilityHaste - 47.5) < 0.001)
        #expect(abs(consumed.movementSpeedFlat - 33.25) < 0.001)
        #expect(consumed.cooldownReductionPercent == 0) // fixed grant is not repeated per item
        #expect(item.tags.contains(.onHit)) // consuming AS does not erase the proc
        var owned = state([2018, 1098]); owned.ownedItemIDs = [3115]
        #expect(abs(MayhemStatProjection.owned(context: owned, catalog: data).cooldownReductionPercent - 10) < 0.001)
    }

    @Test func additiveGrantRetainsSourceAndRespectsADAPtProjection() throws {
        let data = try catalog(), item = try #require(data.items[3115])
        let additive = MayhemStatProjection.item(item, context: state([1030, 1098]), catalog: data)
        #expect(additive.abilityPower == 80)
        #expect(additive.attackSpeedPercent == 50)
        #expect(abs(additive.abilityHaste - 39) < 0.001)
        #expect(abs(additive.movementSpeedFlat - 27.3) < 0.001)
        let mixed = MayhemItem(id: 3087, name: "Statikk Shiv", stats: ["FlatPhysicalDamageMod": 45, "FlatMagicDamageMod": 45])
        let combined = MayhemStatProjection.item(mixed, context: state([1205, 1030]), catalog: data)
        #expect(combined.bonusAD == 0)
        #expect(abs(combined.abilityPower - 138) < 0.003)
        #expect(abs(combined.abilityHaste - 41.4) < 0.003)
    }

    @Test func unconfirmedOrMerelyOfferedRulesDoNotChangeItems() throws {
        let data = try catalog(), item = try #require(data.items[3115])
        let baseline = MayhemStatProjection.item(item, context: state(), catalog: data)
        var pending = state([2018]); pending.heldSelectionConfirmed = false
        #expect(MayhemStatProjection.item(item, context: pending, catalog: data) == baseline)
        pending = state(); pending.offeredAugmentIDs = [2018, 1098, 1030]
        #expect(MayhemStatProjection.item(item, context: pending, catalog: data) == baseline)
        let single = MayhemStatProjection.item(item, context: state([2018]), catalog: data)
        #expect(MayhemStatProjection.item(item, context: state([2018, 2018]), catalog: data) == single)
    }

    @Test func onlyObservedStacksCountOnceAndUnknownDoesNotMeanZeroStacks() throws {
        let data = try catalog(), item = try #require(data.items[3115])
        var snapshot = state([1373, 1098])
        #expect(MayhemStatProjection.owned(context: snapshot, catalog: data).unknownStackAugmentIDs == [1373])
        snapshot.observedAugmentStacks = [1373: 3]
        let known = MayhemStatProjection.owned(context: snapshot, catalog: data)
        #expect(known.abilityHaste == 24)
        #expect(abs(known.movementSpeedPercent - 3) < 0.001)
        #expect(abs(known.movementSpeedFlat - 16.8) < 0.001)
        let marginal = MayhemStatProjection.item(item, context: snapshot, catalog: data)
        #expect(marginal.abilityHaste == 15 && marginal.movementSpeedPercent == 0)
        snapshot.observedAugmentStacks = [1373: -1]
        #expect(MayhemStatProjection.owned(context: snapshot, catalog: data).unknownStackAugmentIDs == [1373])
    }

    @Test func unresolvedRateFailsClosedInsteadOfGuessingConversionUnits() throws {
        var game = try #require(JSONSerialization.jsonObject(with: Data(DerivedRuleFixtures.game.utf8)) as? [String: Any])
        let key = "Maps/ModeSpecificData/Augments/ARAM_Purist_Caster/Augment_ARAM_Purist_Caster"
        var root = try #require(game[key] as? [String: Any])
        var spell = try #require(root["mSpell"] as? [String: Any])
        spell["DataValues"] = [["name": "Haste_Per_AS", "values": [0.65, 0.7]]]
        root["mSpell"] = spell; game[key] = root
        let augments = try MayhemCatalogDecoder.kiwiAugments(gameData: JSONSerialization.data(withJSONObject: game), strings: Data(DerivedRuleFixtures.strings.utf8))
        #expect(augments[2018]?.statRules == nil)
    }

    @Test func unsupportedManaConversionNeverScoresAsSimultaneousManaAndAP() throws {
        var data = try catalog()
        data.augments[3059] = MayhemAugment(id: 3059, name: "No Mana, No Problem",
            effect: "Mana from your items is converted into Ability Power. [unknown value: Calc_ManaToAP]",
            tags: [.mana, .abilityPower], evidence: .inferred)
        var snapshot = state(); snapshot.offeredAugmentIDs = [3059]
        let result = MayhemCoachEngine.analyze(context: snapshot, catalog: data)
        #expect(result.augmentAdvice.first?.score == 0)
        #expect(result.augmentAdvice.first?.isLocallyAssessed == false)
        snapshot.offeredAugmentIDs = [3059, 1068, 1098]
        let trio = MayhemCoachEngine.analyze(context: snapshot, catalog: data).augmentAdvice
        #expect(trio.count == 3)
        #expect(trio.first(where: { $0.id == 3059 })?.fitLabel == "Needs review")
        #expect(result.augmentAdvice.first?.tradeoffs.contains { $0.contains("simultaneous source/destination") } == true)
        snapshot.offeredAugmentIDs = []; snapshot.heldAugmentIDs = [3059]
        #expect(MayhemCoachEngine.analyze(context: snapshot, catalog: data).warnings.contains { $0.contains("held conversion has an unresolved") })
    }

    @Test func recursionIsGlobalHasteOnceAndFeedsWithHasteWithoutConsumingIt() throws {
        let data = try catalog(), item = try #require(data.items[3115])
        let snapshot = state([1068, 1098])
        let owned = MayhemStatProjection.owned(context: snapshot, catalog: data)
        #expect(owned.abilityHaste == 60)
        #expect(abs(owned.movementSpeedFlat - 42) < 0.001)
        let marginal = MayhemStatProjection.item(item, context: snapshot, catalog: data)
        #expect(marginal.abilityHaste == 15) // never adds the60 again per purchase
        #expect(abs(marginal.movementSpeedFlat - 10.5) < 0.001)
    }

    @Test func marksmageIsConditionalPhysicalAttackDamageNotADOrConversion() throws {
        var data = try catalog()
        #expect(data.augments[1129]?.attackAPRatio == 0.75)
        let item = try #require(data.items[3115])
        let stats = MayhemStatProjection.item(item, context: state([1129]), catalog: data)
        #expect(stats.abilityPower == 80 && stats.bonusAD == 0)
        #expect(stats.attackPhysicalDamageFromAP == 60)
        #expect(stats.attackSpeedPercent == 50)
        data.champions["kayle"] = MayhemChampion(key: "kayle", name: "Kayle", tags: [.marksman, .mage], evidence: .source)
        var kayle = state([1129]); kayle.championKey = "kayle"; kayle.championName = "Kayle"
        let result = MayhemCoachEngine.analyze(context: kayle, catalog: data)
        #expect(result.itemRoutes.flatMap(\.reasons).contains { $0.contains("conditional proc, not AD or DPS") })
        var offered = kayle; offered.heldAugmentIDs = []; offered.offeredAugmentIDs = [1129]
        #expect(MayhemCoachEngine.analyze(context: offered, catalog: data).augmentAdvice.first?.reasons.contains { $0.contains("AP is retained") } == true)
    }

    @Test func verifiedASRuleCanJustifyAnUnconventionalItemButGuideStillAnchorsBuild() throws {
        let data = try catalog()
        let plain = MayhemCoachEngine.analyze(context: state(), catalog: data)
        let converted = MayhemCoachEngine.analyze(context: state([2018]), catalog: data)
        #expect(plain.itemRoutes.first?.itemIDs.first == 4628)
        #expect(converted.itemRoutes.first?.itemIDs.first == 3115)
        let guided = MayhemCoachEngine.analyze(context: state([2018]), catalog: data, routeCandidates: [[4628, 3115]])
        #expect(guided.itemRoutes.first?.itemIDs.first == 4628)
        var offered = state(); offered.offeredAugmentIDs = [2018, 1098]
        let compared = MayhemCoachEngine.analyze(context: offered, catalog: data)
        #expect(compared.itemRoutes.map(\.itemIDs) == plain.itemRoutes.map(\.itemIDs))
        #expect(compared.augmentAdvice.first { $0.id == 2018 }?.reasons.contains { $0.contains("not counted twice") } == true)
    }
}
