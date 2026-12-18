import Foundation
import Testing
@testable import MayhemLiveCore

struct MayhemLiveCoreTests {
    private func catalog() throws -> MayhemCatalog {
        MayhemCatalog(items: try MayhemCatalogDecoder.applyingKiwiShop(
            items: MayhemCatalogDecoder.items(from: Data(LiveFixtures.itemJSON.utf8)),
            mapData: Data(LiveFixtures.mapJSON.utf8), itemData: Data(LiveFixtures.itemDataJSON.utf8)),
            augments: try MayhemCatalogDecoder.kiwiAugments(gameData: Data(LiveFixtures.kiwiJSON.utf8), strings: Data(LiveFixtures.stringsJSON.utf8)),
            champions: try MayhemCatalogDecoder.champions(from: Data(LiveFixtures.championJSON.utf8)),
            patch: "16.22.1", source: "Public-source test fixture")
    }
    private func context() -> MayhemContext {
        MayhemContext(championKey: "lux", championName: "Lux", gold: 900, level: 10,
            gameTime: 600, heldSelectionConfirmed: true, patch: "16.22.1")
    }

    @Test func dataDragonRecordsKeepNumericIDsStatsAndRealRecipeDuplicates() throws {
        let catalog = try catalog()
        #expect(catalog.items[3089]?.name == "Rabadon's Deathcap")
        #expect(catalog.items[3089]?.componentIDs == [1058, 1058])
        #expect(catalog.items[3089]?.tags.contains(.abilityPower) == true)
        #expect(catalog.items[3089]?.evidence == .source)
        #expect(catalog.champions["lux"]?.tags == [.mage, .support])
        #expect(catalog.champions["lux"]?.tags.contains(.magicDamage) == false)
        #expect(catalog.items[3047]?.isFinished == true)
        #expect(catalog.items[3111]?.allExclusiveGroups.contains("Items/ItemGroups/Boots") == true)
        #expect(catalog.items[1033]?.isFinished == false)
    }

    @Test func kiwiPoolResolvesConstantsFiltersDisabledAndLabelsUnknownFormulas() throws {
        let augments = try catalog().augments
        #expect(augments.count == 3)
        #expect(augments[2109] == nil)
        #expect(augments[1305]?.name == "Leg Day")
        #expect(augments[1305]?.effect.contains("50 Movement Speed") == true)
        #expect(augments[1305]?.effect.contains("50% Slow Resist") == true)
        #expect(augments[1205]?.effect.contains("[unknown value: APAmpCalcTooltip]") == true)
        #expect(augments[1205]?.effect.contains("1.6667 Ability Power") == true)
        #expect(augments[1205]?.tags.contains(.convertsADToAP) == true)
        #expect(augments[1133]?.effect.contains("3 missiles") == true)
        #expect(augments[1133]?.effect.contains("[unknown live counter: f2]") == true)
    }

    @Test func emptySharedAugmentDescriptionsNeverBecomeNameBasedMechanics() throws {
        let data = Data(#"[{"id":1205,"nameTRA":"ADAPt","summaryDescription":""}]"#.utf8)
        let result = try MayhemCatalogDecoder.augments(from: data)
        #expect(result[1205]?.effect == "")
        #expect(result[1205]?.tags.isEmpty == true)
        #expect(result[1205]?.evidence == .unknown)
    }

    @Test func enemyVisibleBuildChangesFirstDefensiveItem() throws {
        var catalog = try catalog()
        // Isolate the defensive slot. Carries with a free damage-core slot
        // should not have to rush a tank item to pass this counterbuild test.
        catalog.items = catalog.items.filter { [3110, 3065, 1036, 1058].contains($0.key) }
        var state = context()
        state.enemies = [MayhemPlayer(championKey: "ashe", name: "Ashe", items: [1036]),
                         MayhemPlayer(championKey: "ashe", name: "Ashe", items: [1036])]
        let physical = MayhemCoachEngine.analyze(context: state, catalog: catalog)
        #expect(physical.itemRoutes.first?.itemIDs.first == 3110)
        state.enemies = [MayhemPlayer(championKey: "lux", name: "Lux", items: [1058]),
                         MayhemPlayer(championKey: "lux", name: "Lux", items: [1058])]
        let magic = MayhemCoachEngine.analyze(context: state, catalog: catalog)
        #expect(magic.itemRoutes.first?.itemIDs.first == 3065)
        #expect(physical.itemRoutes.first?.id != magic.itemRoutes.first?.id)
        #expect(magic.warnings.contains { $0.contains("not measured combat damage") })
    }

    @Test func tooltipScalingTermsDistinguishBonusADFromBaseADAndFlatItemStats() throws {
        var definitions = try #require(JSONSerialization.jsonObject(with: Data(LiveFixtures.itemDataJSON.utf8)) as? [String: Any])
        // Representative stat terms from Maw's shield and Lich Bane's Spellblade.
        var record = try #require(definitions["Items/3156"] as? [String: Any])
        record["mDataValues"] = [["mName": "ShieldADScaling", "mValue": 1.0]]
        record["mItemCalculations"] = ["Shield": ["mFormulaParts": [
            ["__type": "StatByNamedDataValueCalculationPart", "mStat": 2, "mStatFormula": 2, "mDataValue": "ShieldADScaling"],
            ["__type": "StatByNamedDataValueCalculationPart", "mDataValue": "Unresolved"]]]]
        definitions["Items/3156"] = record
        var other = try #require(definitions["Items/3115"] as? [String: Any])
        other["mItemCalculations"] = ["Spellblade": ["mFormulaParts": [
            ["__type": "StatByCoefficientCalculationPart", "mStat": 2, "mStatFormula": 1, "mCoefficient": 0.75],
            ["__type": "StatByCoefficientCalculationPart", "mCoefficient": 0.1]]]]
        definitions["Items/3115"] = other
        let items = try MayhemCatalogDecoder.applyingKiwiShop(items: MayhemCatalogDecoder.items(from: Data(LiveFixtures.itemJSON.utf8)),
            mapData: Data(LiveFixtures.mapJSON.utf8), itemData: JSONSerialization.data(withJSONObject: definitions))
        #expect(items[3156]?.passiveScalingStats == [.bonusAD])
        #expect(items[3115]?.passiveScalingStats == [.abilityPower, .baseAD])
    }

    @Test func heldAugmentsAffectAdviceOnlyAfterExplicitConfirmation() throws {
        let catalog = try catalog()
        var state = context()
        state.heldAugmentIDs = [1205]
        state.offeredAugmentIDs = [1205, 1305, 1133]
        state.heldSelectionConfirmed = false
        let unconfirmed = MayhemCoachEngine.analyze(context: state, catalog: catalog)
        #expect(unconfirmed.augmentAdvice.first(where: { $0.id == 1205 })?.eligible == true)
        #expect(unconfirmed.warnings.contains { $0.contains("unconfirmed") })
        #expect(!unconfirmed.itemRoutes.flatMap(\.reasons).contains { $0.contains("confirmed held augments") })
        state.heldSelectionConfirmed = true
        let confirmed = MayhemCoachEngine.analyze(context: state, catalog: catalog)
        #expect(confirmed.augmentAdvice.first(where: { $0.id == 1205 })?.eligible == false)
        #expect(confirmed.augmentAdvice.first(where: { $0.id == 1205 })?.tradeoffs.contains { $0.contains("does not simply grant both") } == true)
        #expect(state.heldAugmentIDs == [1205])
    }

    @Test func staleInvalidAndPatchMismatchStateFailsClosed() throws {
        let catalog = try catalog()
        var state = context()
        state.capturedAt = Date(timeIntervalSinceNow: -20)
        #expect(MayhemCoachEngine.analyze(context: state, catalog: catalog).itemRoutes.isEmpty)
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3089], context: state, catalog: catalog))
        state = context(); state.patch = "16.21.1"
        #expect(MayhemCoachEngine.analyze(context: state, catalog: catalog).itemRoutes.isEmpty)
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3089], context: state, catalog: catalog))
        state = context(); state.gold = .nan
        #expect(MayhemCoachEngine.allowedItemIDs(context: state, catalog: catalog).isEmpty)
        #expect(MayhemCoachEngine.analyze(context: state, catalog: catalog).augmentAdvice.isEmpty)
    }

    @Test func unknownPatchIsDisclosedAndUnknownOffersStayUnknown() throws {
        let catalog = try catalog()
        var state = context(); state.patch = nil; state.offeredAugmentIDs = [999999]
        let result = MayhemCoachEngine.analyze(context: state, catalog: catalog)
        #expect(result.warnings.contains { $0.contains("Patch alignment is unverified") })
        #expect(result.augmentAdvice.first?.fitLabel == "Mechanics unavailable")
        #expect(result.augmentAdvice.first?.score == -1)
    }

    @Test func duplicateOffersAreNotSelectable() throws {
        var state = context(); state.offeredAugmentIDs = [1305, 1305]
        let result = MayhemCoachEngine.analyze(context: state, catalog: try catalog())
        #expect(result.augmentAdvice.count == 1)
        #expect(result.augmentAdvice.first?.eligible == false)
    }

    @Test func ownedAndExclusiveBootsAndUnavailableItemsAreRejected() throws {
        var catalog = try catalog(); var state = context()
        state.ownedItemIDs = [3047]
        #expect(!MayhemCoachEngine.allowedItemIDs(context: state, catalog: catalog).contains(3047))
        #expect(!MayhemCoachEngine.allowedItemIDs(context: state, catalog: catalog).contains(3111))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3089, 3089], context: state, catalog: catalog))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [1033], context: state, catalog: catalog))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [999999], context: state, catalog: catalog))
        state.ownedItemIDs = []
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3047, 3111], context: state, catalog: catalog))
        catalog.items[3089]?.maps = [11]
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3089], context: state, catalog: catalog))
        catalog.items[3065]?.purchasable = false
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3065], context: state, catalog: catalog))
    }

    @Test func duplicateRecipeComponentsConsumeEachOwnedCopyOnlyOnce() throws {
        let catalog = try catalog(); let deathcap = try #require(catalog.items[3089])
        var state = context(); state.gold = 0; state.ownedItemIDs = [1058]
        #expect(MayhemCoachEngine.purchaseAdvice(item: deathcap, context: state, catalog: catalog).contains("2300 gold"))
        state.ownedItemIDs = [1058, 1058]
        #expect(MayhemCoachEngine.purchaseAdvice(item: deathcap, context: state, catalog: catalog).contains("1100 gold"))
        state.gold = 1100
        #expect(MayhemCoachEngine.purchaseAdvice(item: deathcap, context: state, catalog: catalog).contains("Can complete"))
    }

    @Test func recipeCreditWalksSubcomponentsAndNeverInventsAffordablePurchase() throws {
        let catalog = try catalog(); let thornmail = try #require(catalog.items[3075])
        var state = context(); state.gold = 1; state.ownedItemIDs = [1029]
        let result = MayhemCoachEngine.purchaseAdvice(item: thornmail, context: state, catalog: catalog)
        #expect(result.contains("\(thornmail.totalCost - 300) gold"))
        #expect(result.contains("No listed unowned direct component is affordable"))
    }

    @Test func enemyAttackSpeedReductionIsNotAnAttackSpeedGrant() throws {
        let catalog = try catalog()
        let frozen = try #require(catalog.items[3110])
        #expect(!MayhemCatalogDecoder.inferredTags(from: frozen.effect).contains(.attackSpeed))
    }

    @Test func catalogAndAnalysisContainNoPlayerIdentityOrWinRateFields() throws {
        let catalog = try catalog(); let state = context()
        let contextJSON = String(decoding: try JSONEncoder().encode(state), as: UTF8.self).lowercased()
        let analysisJSON = String(decoding: try JSONEncoder().encode(MayhemCoachEngine.analyze(context: state, catalog: catalog)), as: UTF8.self).lowercased()
        for field in ["riotid", "summonername", "puuid", "winrate", "pickrate"] {
            #expect(!contextJSON.contains("\"\(field)\""))
            #expect(!analysisJSON.contains("\"\(field)\""))
        }
    }

    @Test func kiwiShopExcludesConsumedConditionalAndDifferentModeItemsWithoutNameFilters() throws {
        var items = try MayhemCatalogDecoder.items(from: Data(LiveFixtures.itemJSON.utf8))
        // Renaming the problematic records cannot change their eligibility.
        for id in [6032, 994403, 773114] { items[id]?.name = "Rabadon's Deathcap" }
        items = try MayhemCatalogDecoder.applyingKiwiShop(items: items,
            mapData: Data(LiveFixtures.mapJSON.utf8), itemData: Data(LiveFixtures.itemDataJSON.utf8))
        var data = try catalog(); data.items = items
        let allowed = Set(MayhemCoachEngine.allowedItemIDs(context: context(), catalog: data))
        for id in [6032, 994403, 773114] {
            #expect(!allowed.contains(id))
            #expect(data.items[id] != nil) // Retained for observed inventory facts.
            #expect(data.items[id]?.purchasable == false)
        }
        #expect(allowed.contains(2524)) // Genuine current KIWI shop equipment.
        #expect(allowed.contains(3115))
        let unverified = MayhemCatalog(items: try MayhemCatalogDecoder.items(from: Data(LiveFixtures.itemJSON.utf8)))
        #expect(MayhemCoachEngine.allowedItemIDs(context: context(), catalog: unverified).isEmpty)
    }

    @Test func allSourceExclusivityGroupsAreEnforcedButConsumedComponentsCanUpgrade() throws {
        let data = try catalog(); var state = context()
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3156, 3053], context: state, catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3036, 6694], context: state, catalog: data))
        state.ownedItemIDs = [1001]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3111], context: state, catalog: data))
        state.ownedItemIDs = [3070]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3003], context: state, catalog: data))
        state.ownedItemIDs = [3156]
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3053], context: state, catalog: data))
        state.ownedItemIDs = [3035]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3036], context: state, catalog: data))
    }

    @Test func currentGuideRoutesBeatBroadClassMatchesWithoutErasingCounterbuilding() throws {
        let data = try catalog(); var state = context()
        state.enemies = []
        let guided = MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: [[3115, 3124, 3089]])
        #expect(guided.itemRoutes.first?.itemIDs.prefix(3).allSatisfy { [3115, 3124, 3089].contains($0) } == true)
        state.enemies = Array(repeating: MayhemPlayer(championKey: "lux", name: "Lux", items: [1058]), count: 5)
        let underMagic = MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: [[3115, 3124, 3089]])
        func earliestMR(in analysis: MayhemAnalysis) -> Int? {
            analysis.itemRoutes.compactMap { route in
                route.itemIDs.firstIndex { data.items[$0]?.stats["FlatSpellBlockMod", default: 0] ?? 0 > 0 }
            }.min()
        }
        let defensiveSlot = try #require(earliestMR(in: underMagic))
        #expect(defensiveSlot < (earliestMR(in: guided) ?? 6))
        #expect(underMagic.itemRoutes.first?.itemIDs.first == guided.itemRoutes.first?.itemIDs.first)
    }
}
