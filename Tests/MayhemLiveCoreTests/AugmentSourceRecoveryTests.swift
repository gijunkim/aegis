import Foundation
import Testing
@testable import MayhemLiveCore

struct AugmentSourceRecoveryTests {
    private func decode(_ tooltip: String, summary: String = "", constants: [[String: Any]] = [],
                        calculations: [String: Any] = [:], client: [String: Any] = [:],
                        strings: [String: String] = [:], ability: Bool = false) throws -> MayhemAugment {
        let game: [String: Any] = ["pool": ["AugmentList": ["augment"]],
            "augment": ["__type": "AugmentData", "Enabled": true, "AugmentPlatformId": 1,
                        "NameTra": "name", "DescriptionTra": "summary", "AugmentTooltipTra": "tooltip",
                        "RootSpell": "spell", "IsAbilityAugment": ability],
            "spell": ["mSpell": ["DataValues": constants, "mSpellCalculations": calculations, "mClientData": client]]]
        var entries = strings; entries["name"] = "Fixture"; entries["tooltip"] = tooltip; entries["summary"] = summary
        return try #require(MayhemCatalogDecoder.kiwiAugments(gameData: JSONSerialization.data(withJSONObject: game),
            strings: JSONSerialization.data(withJSONObject: ["entries": entries]))[1])
    }
    private func constant(_ name: String, _ value: Double) -> [String: Any] {
        ["name": name, "values": Array(repeating: value, count: 7)]
    }
    private func number(_ n: Double) -> [String: Any] { ["__type": "NumberCalculationPart", "mNumber": n] }
    private func calculation(_ parts: [[String: Any]], percent: Bool = false) -> [String: Any] {
        ["__type": "GameCalculation", "mFormulaParts": parts, "mDisplayAsPercent": percent]
    }
    private func fixtureCatalog() throws -> [Int: MayhemAugment] {
        try MayhemCatalogDecoder.kiwiAugments(gameData: Data(AugmentRecoverySourceFixtures.game.utf8),
                                             strings: Data(AugmentRecoverySourceFixtures.strings.utf8))
    }

    @Test func allOriginal95DecodeThroughProductionPath() throws {
        let result = try fixtureCatalog()
        #expect(result.count == 95)
        #expect(result.values.allSatisfy { !$0.name.isEmpty && !$0.effect.isEmpty })
        #expect(result.values.allSatisfy { !$0.effect.contains("{{") && !$0.effect.contains("%i:") })
        #expect(result[1214]?.effect.contains("spin Abilities") == true)
        #expect(result[1214]?.effect.contains("30%") == true)
        #expect(result[3063]?.effect.contains("100 Health") == true)
        #expect(result[3063]?.effect.contains("5 Lethality") == true)
        #expect(result[2140]?.effect.contains("Life Steal to 20%") == true)
        #expect(result[2127]?.effect.contains("45%") == true)
        #expect(result[1103]?.boundAbilitySlot == "Q")
        #expect(result[1150]?.boundAbilitySlot == "W")
        #expect(result[1151]?.boundAbilitySlot == "E")
        #expect(result[1103]?.effect == "Your Q ability gains 100 Ability Haste.")
        #expect(result[3060]?.boundAbilitySlot == nil)
        #expect(result[3060]?.requiresAbilityBinding == true)
        #expect(result[3060]?.effect.contains("[unknown selected ability]") == true)
        #expect(result[2102]?.effect.contains("[unknown runtime tooltip phase]") == true)
        #expect(result[1028]?.effect.contains("1.5%") == true)
        #expect(result[1028]?.effect.contains("[unknown value: MaxShredTooltipOnly]") == true)
        #expect(result[1071]?.effect == "Gain 100 (ranged) or 150 (melee) Attack Range.")
        #expect(result[1115]?.effect == "Gain 150 (ranged) or 250 (melee) Attack Range.")
        #expect(result[1170]?.effect == "Gain 50 (ranged) or 75 (melee) Attack Range.")
        #expect(result[1056]?.sourceSummary?.contains("half of your Mana") == true)
    }

    @Test func rangedRangeRequiresBothNamedConstantsAndAgreementWithTheFormula() throws {
        let formula: [String: Any] = ["__type": "{e9a3c91d}", "mFormulaParts": [number(75)], "mRangedMultiplier": number(0.667)]
        let tooltip = "Gain @RangeIncrease@ Attack Range."
        let inconsistent = try decode(tooltip, constants: [constant("MeleeRangeIncrease", 75), constant("RangedRangeIncrease", 65)],
                                      calculations: ["RangeIncrease": formula])
        let missing = try decode(tooltip, constants: [constant("MeleeRangeIncrease", 75)], calculations: ["RangeIncrease": formula])
        #expect(inconsistent.effect.contains("[unknown value: RangeIncrease]"))
        #expect(missing.effect.contains("[unknown value: RangeIncrease]"))
    }

    @Test func realUltimateDefenseCalculationRecoversAmountAndKeepsSeparateClauses() throws {
        // Exact bounded 16.22 record1413 excerpt, outside the original95 cohort.
        let tooltip = "After using your <keywordMajor>Ultimate</keywordMajor>, gain @DamageMitigation@ damage reduction for @TauntChannelTime@ seconds, after which you <status>Taunt</status> enemies inside for @TauntDuration@ seconds. <br><br>Gain @UltimateHaste@ Ultimate Ability Haste."
        let result = try decode(tooltip,
            constants: [constant("TauntChannelTime", 2), constant("TauntDuration", 2), constant("UltimateHaste", 30)],
            calculations: ["DamageMitigation": calculation([number(0.5)], percent: true)])
        #expect(result.effect.contains("50% damage reduction for 2 seconds"))
        #expect(result.effect.contains("Taunt enemies inside for 2 seconds"))
        #expect(result.effect.contains("30 Ultimate Ability Haste"))
    }
    @Test func exactNestedReferencesResolveWithoutNameRules() throws {
        let result = try decode("{{a}}", constants: [constant("Amount", 30)],
                                strings: ["a": "{{b}}", "b": "Gain %i:scaleAH%@Amount@ item haste."])
        #expect(result.effect == "Gain 30 item haste.")
        let renamed = try decode("{{a}}", strings: ["a": "No special behavior."])
        #expect(renamed.effect == "No special behavior.")
    }
    @Test func referenceCyclesAndRuntimeVariantsStayUnknown() throws {
        let cycle = try decode("{{a}}", strings: ["a": "{{b}}", "b": "{{a}}"])
        #expect(cycle.effect.contains("[unknown text reference:"))
        let dynamic = try decode("{{quest@f4@}}", summary: "Deal damage to progress the quest.",
                                 strings: ["quest": "Wrong runtime phase must not appear."])
        #expect(dynamic.effect.contains("Deal damage to progress the quest."))
        #expect(dynamic.effect.contains("[unknown runtime tooltip phase]"))
        #expect(!dynamic.effect.contains("Wrong runtime phase"))
        let missing = try decode("{{missing}}")
        #expect(missing.effect.contains("[unknown text reference: missing]"))
    }
    @Test func staticCalculationSumsProductsAndPercentFormatting() throws {
        let product: [String: Any] = ["__type": "ProductOfSubPartsCalculationPart", "mPart1": number(0.1),
                                     "mPart2": ["__type": "NamedDataValueCalculationPart", "mDataValue": "Factor"]]
        let result = try decode("Gain @Reduction@ reduction; @Reduction@% explicit; @Reduction*100@% scaled.",
                                constants: [constant("Factor", 2)],
                                calculations: ["Reduction": calculation([number(0.3), number(0.2)], percent: true)])
        #expect(result.effect == "Gain 50% reduction; 50% explicit; 50% scaled.")
        #expect(try decode("@Amount@", constants: [constant("Factor", 2)], calculations: ["Amount": calculation([product])]).effect == "0.2")
        let mixed = try decode("@Amount@", constants: [constant("Factor", 2)], calculations: ["Amount": calculation([number(0.3), product])])
        #expect(mixed.effect.contains("[unknown value:"))
        var multiplied = calculation([number(4)]); multiplied["mMultiplier"] = number(3)
        #expect(try decode("@Amount@", calculations: ["Amount": multiplied]).effect == "12")
    }
    @Test func exactHashedCalculationLookupAndAmbiguityFailClosed() throws {
        let value = calculation([number(100)])
        #expect(try decode("@Calc_HPtoLethality@", calculations: ["{6f2c817a}": value]).effect == "100")
        let ambiguous = try decode("@Calc_HPtoLethality@", calculations: ["{6f2c817a}": value, "Calc_HPtoLethality": value])
        #expect(ambiguous.effect.contains("[unknown value:"))
        let collision = try decode("@Amount@", constants: [constant("Amount", 5)], calculations: ["Amount": value])
        #expect(collision.effect.contains("[unknown value:"))
    }
    @Test func DynamicAndMalformedNumbersNeverBecomeStaticFacts() throws {
        let varying: [String: Any] = ["name": "Varying", "values": [1, 2, 3]]
        let boolean: [String: Any] = ["name": "Boolean", "values": [true, true]]
        let stat: [String: Any] = ["__type": "StatByCoefficientCalculationPart", "mStat": 0, "mCoefficient": 0.5]
        var ranged = calculation([number(150)]); ranged["mRangedMultiplier"] = number(0.5)
        let opaque: [String: Any] = ["__type": "{opaque}", "mFormulaParts": [number(30)]]
        let invalidNumber: [String: Any] = ["__type": "NumberCalculationPart", "mNumber": true]
        let result = try decode("@Varying@ @Boolean@ @Duplicate@ @Stat@ @Range@ @Opaque@ @Bad@ @Amount*2@",
            constants: [varying, boolean, constant("Duplicate", 1), constant("duplicate", 1), constant("Amount", 5)],
            calculations: ["Stat": calculation([stat]), "Range": ranged, "Opaque": opaque, "Bad": calculation([invalidNumber])])
        #expect(result.effect.components(separatedBy: "[unknown value:").count - 1 == 8)
    }
    @Test func counterUnknownIsNotZeroAndSummaryRemainsSeparate() throws {
        let result = try decode("Gain @RuntimeAmount@ Health. Total: @f1.1@.", summary: "Gain Health equal to half your Mana.")
        #expect(result.effect == "Gain [unknown value: RuntimeAmount] Health. Total: [unknown live counter: f1.1].")
        #expect(result.sourceSummary == "Gain Health equal to half your Mana.")
        #expect(!result.effect.contains("half your Mana"))
    }
    @Test func abilityBindingRequiresMatchingOwnConstantAndRootReferencedSlot() throws {
        let client: [String: Any] = ["mTooltipData": ["mLocKeys": ["keySummary": "client"]]]
        let tooltip = "Your {{SpellName}} gains @QAbilityHaste@ Ability Haste."
        let source = ["client": "Your @spell1KeyBind@ gains @QAbilityHaste@ Ability Haste."]
        let result = try decode(tooltip, constants: [constant("QAbilityHaste", 100)], client: client, strings: source, ability: true)
        #expect(result.boundAbilitySlot == "Q" && result.requiresAbilityBinding == true)
        #expect(result.effect.contains("Q ability gains 100"))
        let missing = try decode(tooltip, constants: [constant("QAbilityHaste", 100)], ability: true)
        #expect(missing.boundAbilitySlot == nil && missing.effect.contains("[unknown selected ability]"))
        let wrongSlot = try decode(tooltip, constants: [constant("QAbilityHaste", 100)], client: client,
                                   strings: ["client": "Your @spell2KeyBind@ gains @QAbilityHaste@ Ability Haste."], ability: true)
        #expect(wrongSlot.boundAbilitySlot == nil)
        let ambiguous = try decode(tooltip, constants: [constant("QAbilityHaste", 100)], client: client,
                                    strings: ["client": "Your @spell1KeyBind@ and @spell2KeyBind@ gain @QAbilityHaste@ Ability Haste."], ability: true)
        #expect(ambiguous.boundAbilitySlot == nil)
        let unmarked = try decode(tooltip, constants: [constant("QAbilityHaste", 100)], client: client, strings: source)
        #expect(unmarked.boundAbilitySlot == nil)
    }
}
