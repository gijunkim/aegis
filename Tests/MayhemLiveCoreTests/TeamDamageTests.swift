import Foundation
import Testing
@testable import MayhemLiveCore

struct TeamDamageTests {
    @Test func flatArmorPenetrationUsesShopMetadataAndRejectsBooleans() throws {
        let map = Data(#"{"Maps/Shipping/Map12/Modes/KIWI":{"itemLists":["shop"]},"shop":{"__type":"GameModeItemList","mItems":["Items/6676","Items/126697"]}}"#.utf8)
        let definitions = Data(#"{"Items/6676":{"__type":"ItemData","PhysicalLethality":10},"Items/126697":{"__type":"ItemData","PhysicalLethality":true}}"#.utf8)
        let items = try MayhemCatalogDecoder.applyingKiwiShop(items: [
            6676: .init(id: 6676, name: "The Collector"), 126697: .init(id: 126697, name: "Hubris")
        ], mapData: map, itemData: definitions)
        #expect(items[6676]?.stats["Lethality"] == 10)
        #expect(items[126697]?.stats["Lethality"] == nil)
    }

    @Test func independentShredsApplyBeforePercentThenFlatPenetration() {
        typealias Model = MayhemBuildPlanner.TeamDamage
        #expect(Model.resistance(300, itemShred: 0.30, penetration: 0.30) == 147)
        let effective = Model.resistance(300, kitShred: 0.30, itemShred: 0.30,
                                         penetration: 0.35, flatPenetration: 10)
        #expect(abs(effective - 85.55) < 0.001)
        #expect(Model.resistance(80, itemShred: 0.30, penetration: 0.40, flatPenetration: 42) == 0)
    }

    @Test func targetsMustBeDistinctAndAnotherHolderSuppressesTheBonus() {
        let ahri = MayhemChampion(key: "ahri", name: "Ahri", tags: [.mage])
        let tank = MayhemChampion(key: "ornn", name: "Ornn", tags: [.tank])
        let jinx = MayhemChampion(key: "jinx", name: "Jinx", tags: [.marksman])
        let ashe = MayhemChampion(key: "ashe", name: "Ashe", tags: [.marksman])
        let armor = MayhemItem(id: 3075, name: "Thornmail", stats: ["FlatArmorMod": 75])
        let mr = MayhemItem(id: 2504, name: "Kaenic Rookern", stats: ["FlatSpellBlockMod": 80])
        let catalog = MayhemCatalog(items: [3075: armor, 2504: mr], champions: [
            "ahri": ahri, "ornn": tank, "jinx": jinx, "ashe": ashe
        ])
        var state = MayhemContext(championKey: "aatrox", championName: "Aatrox",
            allies: [.init(championKey: "jinx", name: "Jinx"), .init(championKey: "ashe", name: "Ashe")],
            enemies: [.init(championKey: "ornn", name: "Ornn", items: [3075, 2504]),
                      .init(championKey: "ahri", name: "Ahri")])
        func match() -> MayhemBuildPlanner.TeamDamage {
            .init(context: state, catalog: catalog, pressure: MayhemBuildPlanner.pressure(state, catalog))
        }
        #expect(match().armorTargets == 1 && match().cleaver == 0)
        state.enemies[1].items = [3075]
        #expect(match().cleaver > 0 && match().bloodletter == 0)
        state.allies[0].items = [3071]
        #expect(match().cleaver == 0)
        state.allies.removeFirst()
        #expect(match().cleaver == 0)
    }

    @Test func literalTagCacheTracksSameIDAfterEffectChanges() {
        var item = MayhemItem(id: 3071, name: "Black Cleaver", effect: "Deals physical damage.")
        #expect(MayhemBuildPlanner.tags(item).contains(.physicalDamage))
        item.effect = "Deals magic damage."
        #expect(!MayhemBuildPlanner.tags(item).contains(.physicalDamage))
        #expect(MayhemBuildPlanner.tags(item).contains(.magicDamage))
    }
}
