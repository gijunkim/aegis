import Foundation
import Testing
@testable import MayhemLiveCore

struct FullBuildTests {
    private func catalog() -> MayhemCatalog {
        var items = Dictionary(uniqueKeysWithValues: (1...9).map { id in
            (id, MayhemItem(id: id, name: "Equipment \(id)", effect: "Gain ability power.",
                tags: [.abilityPower], evidence: .source, totalCost: 2500,
                isMayhemShopVerified: true))
        })
        items[20] = MayhemItem(id: 20, name: "Potion", effect: "Heal", tags: [.healing],
            totalCost: 50, purchasable: false, occupiesBuildSlot: false)
        return MayhemCatalog(items: items, champions: ["lux": MayhemChampion(key: "lux", name: "Lux",
            effect: "Ability power scaling", tags: [.abilityPower], evidence: .source)])
    }
    private func context(_ owned: [Int] = []) -> MayhemContext {
        MayhemContext(championKey: "lux", championName: "Lux", level: 12, ownedItemIDs: owned)
    }
    @Test func completedGuideCoreDoesNotRestartACompetingOpening() throws {
        let data = catalog(), state = context([1, 2, 3])
        let guides = [[1, 2, 3], [1, 2, 7]]
        let counts = [guides[0]: 80, guides[1]: 10]
        let local = try #require(MayhemCoachEngine.analyze(context: state, catalog: data,
            routeCandidates: guides, routeSampleCounts: counts).itemRoutes.first)
        #expect(local.itemIDs == [4, 5, 6])
        let withAI = MayhemCoachEngine.completingRoute([3], context: context([1, 2]), catalog: data,
            routeCandidates: guides, routeSampleCounts: counts)
        #expect(withAI == [3, 4, 5, 6])
    }

    @Test func localContinuationHonorsHeldSynergiesAndStopsAfterOneAlternative() throws {
        var data = catalog()
        data.augments[77] = .init(id: 77, name: "Amplifier", effect: "Amplifies spells.", evidence: .source)
        var state = context([1, 2])
        state.heldSelectionConfirmed = true
        state.heldAugmentIDs = [77]
        let result = try #require(MayhemCoachEngine.completingRoute([3], context: state, catalog: data,
            routeCandidates: [], routeSampleCounts: [:], curatedSynergyItems: [77: [9, 8]], chooseOneAugmentIDs: [77]))
        #expect(result == [3, 9, 4, 5])
        #expect(MayhemCoachEngine.validateRoute(itemIDs: result, context: state, catalog: data))
    }

    @Test func unverifiedTagsAloneCannotMakeAnItemEligible() {
        var data = catalog()
        data.items[1]?.evidence = .unknown
        data.items[1]?.effect = "A unique effect."
        data.items[2]?.evidence = .inferred
        data.items[2]?.effect = "A unique effect."
        data.items[3]?.evidence = .unknown
        data.items[4]?.effect = ""
        let ids = MayhemCoachEngine.allowedItemIDs(context: context(), catalog: data)
        #expect(ids == [2, 3, 5, 6, 7, 8, 9])
    }
    @Test func fillsRemainingSixSlotsWithoutRecommendingOwnedItems() {
        let data = catalog(), state = context([1, 2, 20])
        let route = MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first!
        #expect(route.itemIDs.count == 3) // Potion still occupies an actual slot.
        #expect(Set(route.itemIDs).isDisjoint(with: [1, 2, 20]))
        #expect(MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs, context: state, catalog: data))
        let final = MayhemCoachEngine.projectedBuild(itemIDs: route.itemIDs, context: state, catalog: data)
        #expect(final.count == 5)
        #expect(Array(final.prefix(2)) == [1, 2])
        let withoutPotion = MayhemCoachEngine.analyze(context: context([1, 2]), catalog: data).itemRoutes.first!
        #expect(withoutPotion.itemIDs.count == 4)
    }
    @Test func shatteredArmguardCompletesZhonyasFromFullInventory() throws {
        var data = catalog()
        let records = #"{"data":{"2420":{"name":"Seeker's Armguard","gold":{"total":1600},"into":["3157"]},"2421":{"name":"Shattered Armguard","gold":{"total":0}}}}"#
        let components = try MayhemCatalogDecoder.items(from: Data(records.utf8))
        let shattered = try #require(components[2421])
        #expect(!shattered.isFinished && shattered.occupiesInventorySlot)
        data.items.merge(components) { _, new in new }
        let hourglass = MayhemItem(id: 3157, name: "Zhonya's Hourglass", effect: "Gain ability power and armor.",
            tags: [.abilityPower, .armor], evidence: .source, totalCost: 3250, componentIDs: [2420],
            stats: ["FlatMagicDamageMod": 105], isMayhemShopVerified: true)
        data.items[3157] = hourglass
        data.items[2421]?.isFinished = true // Previously decoded catalog without an into edge.
        data.champions["ahri"] = .init(key: "ahri", name: "Ahri", tags: [.mage, .assassin])
        let five = [3089, 3020, 4646, 4645, 6655], owned = [2421] + five
        for id in five { data.items[id] = MayhemItem(id: id, name: "Owned \(id)") }
        let state = MayhemContext(championKey: "ahri", championName: "Ahri", gold: 2545, level: 18, gameTime: 1045, ownedItemIDs: owned)
        #expect(MayhemCoachEngine.buildSlotItemIDs(owned: owned, catalog: data) == five)
        #expect(MayhemCoachEngine.completionCost(item: hourglass, owned: owned, catalog: data) == 1650)
        #expect(MayhemCoachEngine.remainingInventory(afterBuilding: hourglass, owned: owned, catalog: data) == five)
        #expect(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first?.itemIDs == [3157])
    }

    @Test func dedicatedSlotsInThePatchCatalogDoNotUseUpEquipmentSlots() throws {
        let records = #"{"data":{"220013":{"name":"Poro-Snax","consumed":true,"tags":[]},"2003":{"name":"Health Potion","consumed":true,"tags":["Consumable"]}}}"#
        let map = #"{"Maps/Shipping/Map12/Modes/KIWI":{"itemLists":["list"]},"list":{"__type":"GameModeItemList","mItems":["Items/220013","Items/2003"]}}"#
        let definitions = #"""
        {"Items/220013":{"__type":"ItemData","mItemGroups":["Items/ItemGroups/Trinket"]},
         "Items/2003":{"__type":"ItemData","mItemGroups":["Items/ItemGroups/Potion"]},
         "Items/ItemGroups/Trinket":{"__type":"ItemGroup","mInventorySlotMin":6,"mInventorySlotMax":6},
         "Items/ItemGroups/Potion":{"__type":"ItemGroup","mMaxGroupOwnable":1}}
        """#
        var data = catalog()
        let special = try MayhemCatalogDecoder.applyingKiwiShop(items: MayhemCatalogDecoder.items(from: Data(records.utf8)),
            mapData: Data(map.utf8), itemData: Data(definitions.utf8))
        data.items.merge(special) { _, new in new }
        #expect(special[220013]?.occupiesInventorySlot == false)
        #expect(special[2003]?.occupiesInventorySlot == true)
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [4, 5, 6], context: context([1, 2, 3, 220013]), catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [4, 5, 6], context: context([1, 2, 3, 2003]), catalog: data))
    }

    @Test func fullInventoryRequiresNoInventedSaleOrSeventhItem() {
        let data = catalog(), state = context([1, 2, 3, 4, 5, 6])
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [7], context: state, catalog: data))
        #expect(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.isEmpty)
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: [], context: state, catalog: data) == [1, 2, 3, 4, 5, 6])
    }
    @Test func entireRouteEnforcesExclusivityAndSixItemLimit() {
        var data = catalog()
        data.items[5]?.exclusiveGroups = ["Boots"]
        data.items[6]?.exclusiveGroups = ["Boots"]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [1, 2, 3, 4, 5, 7], context: context(), catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [1, 2, 3, 4, 5, 6], context: context(), catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [1, 2, 3, 4, 5, 7, 8], context: context(), catalog: data))
    }
    @Test func upgradingFinishedEquipmentConsumesItBeforeCountingSlots() {
        var data = catalog()
        data.items[7]?.componentIDs = [1]
        let state = context([1, 2, 3, 4, 5, 6])
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [7], context: state, catalog: data))
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: [7], context: state, catalog: data) == [2, 3, 4, 5, 6, 7])
    }
    @Test func unknownInventoryReservesSlotsInsteadOfInventingSpace() {
        let data = catalog(), state = context([90, 91, 92, 93, 94])
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [1], context: state, catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [1, 2], context: state, catalog: data))
    }
    @Test func completingAIPlanStopsWhenTheRemainingSlotsAreActuallyOccupied() {
        let data = catalog(), state = context([1, 2, 3, 20, 91])
        #expect(MayhemCoachEngine.completingRoute([4], context: state, catalog: data,
            routeCandidates: [], routeSampleCounts: [:]) == [4])
        #expect(MayhemCoachEngine.completingRoute([4, 5], context: state, catalog: data,
            routeCandidates: [], routeSampleCounts: [:]) == nil)
    }
    @Test func unfinishedComponentBlocksUnrelatedSeventhSlotButCanBeConsumed() {
        var data = catalog()
        data.items[9]?.isFinished = false
        let state = context([1, 2, 3, 4, 5, 9])
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [6], context: state, catalog: data))
        data.items[7]?.componentIDs = [9]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [7], context: state, catalog: data))
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: [7], context: state, catalog: data) == [1, 2, 3, 4, 5, 7])
    }
}
