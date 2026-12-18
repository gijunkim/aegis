import Foundation
import Testing
@testable import MayhemLiveCore

struct BuildEvidenceTests {
    private let state = MayhemContext(championKey: "lux", championName: "Lux", gold: 2200,
        level: 11, heldSelectionConfirmed: true)

    private func item(_ id: Int, ap: Double, name: String? = nil) -> MayhemItem {
        MayhemItem(id: id, name: name ?? "Item \(id)", effect: "Grants ability power.",
            tags: [.abilityPower], evidence: .source, totalCost: 2800,
            stats: ["FlatMagicDamageMod": ap], isMayhemShopVerified: true)
    }

    @Test func samePatchObservationCountsTemperRareBuilds() {
        let common = [310, 311, 312], rare = [410, 411, 412]
        let items = common.map { item($0, ap: 60) } + rare.map { item($0, ap: 111) }
        let data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }),
            champions: ["lux": MayhemChampion(key: "lux", name: "Lux", tags: [.mage])])
        let neutral = MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: [common, rare])
        #expect(neutral.itemRoutes.first?.itemIDs.first == rare[0])
        let weighted = MayhemCoachEngine.analyze(context: state, catalog: data,
            routeCandidates: [common, rare], routeSampleCounts: [common: 800, rare: 4])
        #expect(weighted.itemRoutes.first?.itemIDs.first == common[0])
    }

    // Relevant fields from the 16.23.1 item records and KIWI shop. The unrelated
    // special-recipe item deliberately links to a non-Tear base.
    private func tearCatalog(manamuneInShop: Bool = true) throws -> MayhemCatalog {
        let items = Data(#"""
        {"data":{
          "3070":{"name":"Tear of the Goddess","gold":{"total":400,"purchasable":true},"into":["3004"],"maps":{"12":true},"tags":["Mana"]},
          "3004":{"name":"Manamune","gold":{"total":2900,"purchasable":true},"from":["3070","3133","1036"],"depth":3,"maps":{"12":true},"tags":["Damage","Mana"],"stats":{"FlatPhysicalDamageMod":35},"description":"Transforms into Muramana at 360 max Mana."},
          "3042":{"name":"Muramana","gold":{"total":2900,"purchasable":false},"inStore":false,"specialRecipe":3004,"maps":{"12":true},"tags":["Damage","Mana"],"stats":{"FlatPhysicalDamageMod":35},"description":"Deals bonus physical damage."},
          "3078":{"name":"Trinity Force","gold":{"total":3333,"purchasable":true},"maps":{"12":true},"tags":["Damage","OnHit"],"stats":{"FlatPhysicalDamageMod":35},"description":"Empowers your next attack."},
          "3161":{"name":"Spear of Shojin","gold":{"total":3100,"purchasable":true},"maps":{"12":true},"tags":["Damage"],"stats":{"FlatPhysicalDamageMod":35},"description":"Increases ability damage."},
          "9992":{"name":"Unrelated reward","gold":{"total":3333,"purchasable":false},"inStore":false,"specialRecipe":3078,"maps":{"12":true},"tags":["Damage"],"description":"A conditional reward."}
        }}
        """#.utf8)
        let ids = [3070,3042,3078,3161,9992] + (manamuneInShop ? [3004] : [])
        let map = try JSONSerialization.data(withJSONObject: [
            "Maps/Shipping/Map12/Modes/KIWI": ["itemLists": ["kiwi"]],
            "kiwi": ["__type": "GameModeItemList", "mItems": ids.map { "Items/\($0)" }]
        ])
        let definitions = Data(#"""
        {
          "Items/ItemGroups/TearItems":{"__type":"ItemGroup","mItemGroupID":"TearItems","mMaxGroupOwnable":1},
          "Items/3070":{"__type":"ItemData","mItemDataAvailability":{"mInStore":true},"mItemGroups":["Items/ItemGroups/TearItems"]},
          "Items/3004":{"__type":"ItemData","mItemDataAvailability":{"mInStore":true},"mItemGroups":["Items/ItemGroups/TearItems"],"recipeItemLinks":["Items/3070","Items/3133","Items/1036"]},
          "Items/3042":{"__type":"ItemData","mItemDataAvailability":{"mForceLoad":true},"specialRecipe":3004},
          "Items/3078":{"__type":"ItemData","mItemDataAvailability":{"mInStore":true}},
          "Items/3161":{"__type":"ItemData","mItemDataAvailability":{"mInStore":true}},
          "Items/9992":{"__type":"ItemData","mItemDataAvailability":{"mForceLoad":true},"specialRecipe":3078}
        }
        """#.utf8)
        let catalog = try MayhemCatalogDecoder.applyingKiwiShop(items: MayhemCatalogDecoder.items(from: items),
            mapData: map, itemData: definitions)
        return MayhemCatalog(items: catalog, champions: [
            "ezreal": .init(key: "ezreal", name: "Ezreal", tags: [.marksman]),
            "jayce": .init(key: "jayce", name: "Jayce", tags: [.fighter])
        ], patch: "16.23.1")
    }

    @Test(arguments: ["Ezreal", "Jayce"])
    func muramanaGuideLeadsToManamunePurchase(champion: String) throws {
        let catalog = try tearCatalog()
        let state = MayhemContext(championKey: champion.lowercased(), championName: champion, level: 11,
            ownedItemIDs: [3070])
        let guide = [3042, 3078, 3161]
        let analysis = MayhemCoachEngine.analyze(context: state, catalog: catalog,
            routeCandidates: [guide], routeSampleCounts: [guide: 51])
        let route = try #require(analysis.itemRoutes.first?.itemIDs)
        #expect(route == [3004, 3078, 3161])
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: route, context: state, catalog: catalog) == route)
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3042], context: state, catalog: catalog))
    }

    @Test func transformedGuidePreservesRowOrderAndSampleEvidence() throws {
        let catalog = try tearCatalog()
        let raw = [3042, 3078, 3161], shop = [3004, 3078, 3161], other = [3161, 3078]
        let guides = MayhemCoachEngine.purchaseGuides([raw, other, shop],
            sampleCounts: [raw: 51, other: 11, shop: 4], context: state, catalog: catalog)
        #expect(guides.routes == [shop, other])
        #expect(guides.sampleCounts == [shop: 51, other: 11])
    }

    @Test(arguments: [3004, 3042])
    func ownedManaItemSatisfiesBothGuideForms(owned: Int) throws {
        let catalog = try tearCatalog()
        var sample = state
        sample.ownedItemIDs = [owned]
        let rows = [[3042, 3078, 3161], [3004, 3078, 3161]]
        let guides = MayhemCoachEngine.purchaseGuides(rows, sampleCounts: [:], context: sample, catalog: catalog)
        #expect(guides.routes == [[owned, 3078, 3161]])
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3004], context: sample, catalog: catalog))
        let analysis = MayhemCoachEngine.analyze(context: sample, catalog: catalog, routeCandidates: rows)
        let route = try #require(analysis.itemRoutes.first?.itemIDs)
        #expect(route == [3078, 3161])
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: route, context: sample, catalog: catalog) == [owned, 3078, 3161])
    }

    @Test func unavailableBaseAndUnrelatedSpecialRecipeStayIneligible() throws {
        let catalog = try tearCatalog(manamuneInShop: false)
        #expect(catalog.items[3042]?.purchaseFormID == nil)
        #expect(catalog.items[9992]?.purchaseFormID == nil)
        let guide = [3042, 9992, 3161]
        let guides = MayhemCoachEngine.purchaseGuides([guide], sampleCounts: [guide: 51], context: state, catalog: catalog)
        #expect(guides.routes.allSatisfy { !$0.contains(3004) && !$0.contains(3078) })
        let allowed = Set(MayhemCoachEngine.allowedItemIDs(context: state, catalog: catalog))
        #expect(allowed.isDisjoint(with: [3004, 3042, 9992]))
    }

    @Test func percentPenetrationRespondsToMeasuredResistancesAndActualDamageType() {
        var penetration = item(701, ap: 85)
        penetration.stats["MagicPenetrationFraction"] = 0.4
        var armor = item(703, ap: 0)
        armor.stats["FlatSpellBlockMod"] = 105
        armor.isMayhemShopVerified = false
        var data = MayhemCatalog(items: [700: item(700, ap: 100), 701: penetration, 703: armor],
            champions: ["lux": MayhemChampion(key: "lux", name: "Fixture mage",
                effect: "Spells deal magic damage.", tags: [.mage])])
        var sample = state
        #expect(MayhemCoachEngine.analyze(context: sample, catalog: data).itemRoutes.first?.itemIDs.first == 700)
        sample.enemies = [MayhemPlayer(championKey: "fixture", name: "Fixture", items: [703, 703])]
        #expect(MayhemCoachEngine.analyze(context: sample, catalog: data).itemRoutes.first?.itemIDs.first == 701)
        data.champions["lux"]?.effect = "Spells deal physical damage."
        #expect(MayhemCoachEngine.analyze(context: sample, catalog: data).itemRoutes.first?.itemIDs.first == 700)
    }

    @Test func verifiedUpgradeUsesItsSpecificItemOnlyAfterSelection() throws {
        let kiwi = #"{"pool":{"AugmentList":["Upgrade"]},"Upgrade":{"__type":"AugmentData","AugmentPlatformId":3150,"AugmentNameId":"Upgrade_Stormsurge","NameTra":"augName","AugmentTooltipTra":"augDescription"}}"#
        func decode(_ description: String) throws -> [Int: MayhemAugment] {
            let values = try JSONSerialization.data(withJSONObject: ["entries":
                ["augname": "Upgrade Stormsurge", "augdescription": description]])
            return try MayhemCatalogDecoder.kiwiAugments(gameData: Data(kiwi.utf8), strings: values)
        }
        let augments = try decode("Stormsurge's Squall detonates in an area.")
        #expect(augments[3150]?.linkedItemIDs == [4646])
        #expect(try decode("Effect not available")[3150]?.linkedItemIDs == nil)
        let evidence = MayhemCatalog(items: [4000: item(4000, ap: 80), 4646: item(4646, ap: 80, name: "Stormsurge")],
            augments: augments, champions: ["lux": MayhemChampion(key: "lux", name: "Lux", tags: [.mage])])
        var sample = state
        sample.offeredAugmentIDs = [3150]
        #expect(MayhemCoachEngine.analyze(context: sample, catalog: evidence).itemRoutes.first?.itemIDs.first == 4000)
        sample.offeredAugmentIDs = []; sample.heldAugmentIDs = [3150]
        #expect(MayhemCoachEngine.analyze(context: sample, catalog: evidence).itemRoutes.first?.itemIDs.first == 4646)
    }
}
