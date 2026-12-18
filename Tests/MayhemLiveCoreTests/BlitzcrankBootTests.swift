import Foundation
import Testing
@testable import MayhemLiveCore

struct BlitzcrankBootTests {
    // Compact patch 16.23.1 boot records. Keep the flat pen in the KIWI
    // definition because Riot's public Sorcerer's Shoes stats only contain MS.
    private func boots() throws -> [Int: MayhemItem] {
        var items: [Int: MayhemItem] = [:]
        let groups = ["Items/ItemGroups/Boots"]
        var definitions: [String: Any] = [groups[0]: ["__type": "ItemGroup", "mMaxGroupOwnable": 1]]
        func add(_ id: Int, _ name: String, _ tags: [MechanicTag], _ stats: [String: Double], _ effect: String, _ extra: [String: Double] = [:]) {
            items[id] = MayhemItem(id: id, name: name, effect: effect, tags: tags, evidence: .source, totalCost: 1200, stats: stats)
            var entry: [String: Any] = ["__type": "ItemData", "mItemGroups": groups, "mItemDataAvailability": ["mInStore": true]]
            for (key, value) in extra { entry[key] = value }
            definitions["Items/\(id)"] = entry
        }
        add(3020, "Sorcerer's Shoes", [.magicPenetration], [:], "12 Magic Penetration", ["mFlatMagicPenetrationMod": 12])
        add(3047, "Plated Steelcaps", [.armor], ["FlatArmorMod": 25], "Reduces incoming damage from Attacks by 10%.")
        add(3111, "Mercury's Treads", [.magicResist, .tenacity], ["FlatSpellBlockMod": 20], "20 Magic Resist, 30% Tenacity")
        add(3158, "Ionian Boots of Lucidity", [.haste], [:], "10 Ability Haste", ["mAbilityHasteMod": 10])
        let map: [String: Any] = ["Maps/Shipping/Map12/Modes/KIWI": ["itemLists": ["boots"]],
                                   "boots": ["__type": "GameModeItemList", "mItems": items.keys.map { "Items/\($0)" }]]
        return try MayhemCatalogDecoder.applyingKiwiShop(items: items, mapData: JSONSerialization.data(withJSONObject: map),
            itemData: JSONSerialization.data(withJSONObject: definitions))
    }

    @Test func apInventoryOverridesTankClassAndBootsRespondToTheVisibleThreat() throws {
        var items = try boots()
        #expect(items[3020]?.stats["FlatMagicPenetration"] == 12)
        for (id, ap) in [(6655, 100.0), (4645, 110.0), (3089, 130.0)] {
            items[id] = MayhemItem(id: id, name: "AP gear", effect: "Ability Power", tags: [.abilityPower],
                stats: ["FlatMagicDamageMod": ap], isMayhemShopVerified: true)
        }
        items[6701] = MayhemItem(id: 6701, name: "Lethality item", stats: ["FlatPhysicalDamageMod": 55])
        items[3085] = MayhemItem(id: 3085, name: "Hurricane", stats: ["PercentAttackSpeedMod": 0.4, "FlatCritChanceMod": 0.25])
        var blitz = MayhemChampion(key: "blitzcrank", name: "Blitzcrank", tags: [.tank, .support])
        blitz.spellScalings = [MayhemSpellScaling(ability: "Q", spellID: "RocketGrab", calculation: "TotalDamage", stat: .abilityPower, coefficient: 1.2)]
        func spell(_ text: String) -> [String: Any] { ["description": "Skill.", "name": "Skill", "tooltip": text] }
        let knockup = spell("Causes the next attack to <status>Knock Up</status> the target.")
        MayhemCatalogDecoder.applyBasicAbilities(from: [spell("Deals <magicDamage>{{ totaldamage }} magic damage</magicDamage>."),
            spell("Gain attack speed."), knockup, spell("Deals <magicDamage>{{ activedamage }} magic damage</magicDamage>.")], to: &blitz)
        #expect(blitz.spellDamageTypes == [.magicDamage])
        #expect(blitz.hasReducibleSpellCC == false)
        var mage = MayhemChampion(key: "mage", name: "Mage", tags: [.mage])
        MayhemCatalogDecoder.applyBasicAbilities(from: [spell("<status>Stuns</status> the target."), knockup, knockup, knockup], to: &mage)
        #expect(mage.hasReducibleSpellCC == true)
        let marksman = MayhemChampion(key: "marksman", name: "Marksman", tags: [.marksman])
        let data = MayhemCatalog(items: items, champions: ["blitzcrank": blitz, "mage": mage, "marksman": marksman])
        var state = MayhemContext(championKey: "blitzcrank", championName: "Blitzcrank", level: 15, ownedItemIDs: [6655, 4645, 3089])
        func bestBoot() -> Int? {
            MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first?.itemIDs.first
        }
        #expect(MayhemBuildPlanner.profile(context: state, catalog: data, guide: []).concept == "AP spell core")
        #expect(bestBoot() == 3020)
        state.enemies = [MayhemPlayer(championKey: "zed", name: "Zed", level: 15, items: [6701])]
        #expect(bestBoot() == 3020)
        state.enemies = (1...4).map { MayhemPlayer(championKey: "marksman", name: "Attacker \($0)", level: 15, items: [6701, 3085]) }
        #expect(bestBoot() == 3047)
        state.enemies = (1...4).map { MayhemPlayer(championKey: "mage", name: "Caster \($0)", level: 15, items: [6655]) }
        #expect(bestBoot() == 3111)
        state.enemies = []; state.ownedItemIDs = []
        #expect(MayhemBuildPlanner.profile(context: state, catalog: data, guide: []).tank)
        // Without AP investment or a guide, haste on Blitz's spells has utility.
        let justBoots = try MayhemCatalog(items: boots(), champions: ["blitzcrank": blitz])
        #expect(MayhemCoachEngine.analyze(context: state, catalog: justBoots).itemRoutes.first?.itemIDs.first == 3158)
    }
}
