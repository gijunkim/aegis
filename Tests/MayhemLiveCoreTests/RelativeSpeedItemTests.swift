import Testing
@testable import MayhemLiveCore

struct RelativeSpeedItemTests {
    private let tooltip = "Gain 1% bonus damage per 10 Movement Speed more you have than the target."

    @Test func verifiedRelativeSpeedPayoffChangesCloseItemChoices() throws {
        let spellItem = MayhemItem(id: 80, name: "AP", effect: "Ability Power", tags: [.abilityPower],
            evidence: .source, totalCost: 3000, stats: ["FlatMagicDamageMod": 155], isMayhemShopVerified: true)
        let boots = MayhemItem(id: 81, name: "Boots", effect: "45 Move Speed", tags: [.movementSpeed],
            evidence: .source, totalCost: 1000, exclusiveGroup: "Boots", stats: ["FlatMovementSpeedMod": 45], isMayhemShopVerified: true)
        let fastAP = MayhemItem(id: 82, name: "Mobile AP", effect: "Ability Power and 7% Move Speed", tags: [.abilityPower, .movementSpeed],
            evidence: .source, totalCost: 3100, stats: ["FlatMagicDamageMod": 140, "PercentMovementSpeedMod": 0.07], isMayhemShopVerified: true)
        let coreIDs = Array(1...5)
        let core = coreIDs.map { MayhemItem(id: $0, name: "Owned AP", effect: "Ability Power", tags: [.abilityPower],
                                            stats: ["FlatMagicDamageMod": 50]) }
        let champion = MayhemChampion(key: "mage", name: "Mage", tags: [.mage])
        func route(against other: MayhemItem, effect: String, confirmed: Bool, component: MayhemItem? = nil) throws -> MayhemItemRoute {
            var items = Dictionary(uniqueKeysWithValues: (core + [spellItem, other]).map { ($0.id, $0) })
            if let component { items[component.id] = component }
            let augment = MayhemAugment(id: 1026, name: "Don't Blink", effect: effect, tags: [.movementSpeed], evidence: .source)
            let data = MayhemCatalog(items: items, augments: [1026: augment], champions: ["mage": champion])
            let state = MayhemContext(championKey: "mage", championName: "Mage", level: 16,
                ownedItemIDs: coreIDs, heldAugmentIDs: [1026], heldSelectionConfirmed: confirmed)
            return try #require(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first)
        }
        for alternative in [boots, fastAP] {
            #expect(try route(against: alternative, effect: tooltip, confirmed: false).itemIDs == [spellItem.id])
            let withAugment = try route(against: alternative, effect: tooltip, confirmed: true)
            #expect(withAugment.itemIDs == [alternative.id])
            #expect(withAugment.reasons.contains { $0.contains("when you're faster than your target") })
            #expect(try route(against: alternative, effect: "Gain Move Speed after dealing damage.", confirmed: true).itemIDs == [spellItem.id])
        }
        var upgrade = fastAP
        upgrade.componentIDs = [5]
        var sameSpeedComponent = core[4]
        sameSpeedComponent.stats["PercentMovementSpeedMod"] = 0.07
        let plan = try route(against: upgrade, effect: tooltip, confirmed: true, component: sameSpeedComponent)
        #expect(plan.itemIDs.first == spellItem.id)
        #expect(!plan.reasons.contains { $0.contains("when you're faster than your target") })
    }
}
