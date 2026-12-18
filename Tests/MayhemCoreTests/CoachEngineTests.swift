import Foundation
import Testing
@testable import MayhemCore

struct CoachEngineTests {
    @Test func testOpposingDamageChangesDefensiveRoute() {
        var scenario = Scenario.demo
        scenario.selfTags = []
        scenario.heldAugments = []
        scenario.enemies = [Combatant(champion: "A", damage: .magic), Combatant(champion: "B", damage: .magic)]
        let magic = CoachEngine.analyze(scenario)
        #expect(magic.routes.first?.items.first?.id == "demo-item-mr")
        scenario.enemies = [Combatant(champion: "A", damage: .physical), Combatant(champion: "B", damage: .physical)]
        let physical = CoachEngine.analyze(scenario)
        #expect(physical.routes.first?.items.first?.id == "demo-item-armor")
        #expect(magic.routes.first?.id != physical.routes.first?.id)
    }

    @Test func testBuiltInThreatVariantsChangeFirstItem() {
        #expect(CoachEngine.analyze(.demoMagicThreat).routes.first?.items.first?.id == "demo-item-mr")
        #expect(CoachEngine.analyze(.demoPhysicalThreat).routes.first?.items.first?.id == "demo-item-armor")
    }

    @Test func testHeldSynergyChangesAugmentOrderingWithoutInferringChampionKit() {
        var scenario = Scenario.demo
        scenario.selfTags = []
        scenario.heldAugments = [Augment(id: "held", name: "Held", effect: "Supplied spell effect", tags: ["spell"])]
        #expect(CoachEngine.analyze(scenario).augments.first?.id == "demo-offer-spell")
        scenario.heldAugments[0].tags = ["attack", "on-hit"]
        scenario.heldAugments[0].effect = "Supplied attack and on-hit effect"
        #expect(CoachEngine.analyze(scenario).augments.first?.id == "demo-offer-attack")
    }

    @Test func testSelectionIsExplicitAndAnalysisNeverMutatesState() throws {
        var scenario = Scenario.demo
        let before = scenario
        _ = CoachEngine.analyze(scenario)
        #expect(scenario == before)
        try scenario.chooseAugment(id: "demo-offer-attack")
        #expect(scenario.heldAugments.last?.id == "demo-offer-attack")
        #expect(scenario.offeredAugments.isEmpty)
        #expect(throws: ScenarioError.self) { try scenario.chooseAugment(id: "demo-offer-attack") }
    }

    @Test func testDuplicateAndHeldOffersCannotBeChosen() throws {
        var scenario = Scenario.demo
        scenario.offeredAugments = [scenario.offeredAugments[0], scenario.offeredAugments[0], scenario.heldAugments[0]]
        let analysis = CoachEngine.analyze(scenario)
        #expect(analysis.augments.count == 2)
        #expect(analysis.augments.allSatisfy { !$0.eligible })
        #expect(throws: ScenarioError.self) { try scenario.chooseAugment(id: "demo-offer-spell") }
        #expect(throws: ScenarioError.self) { try scenario.chooseAugment(id: "demo-held-spell") }
    }

    @Test func testUnknownAndStaleFactsStayLowConfidence() {
        var scenario = Scenario.demo
        scenario.freshness = .stale
        scenario.offeredAugments = [Augment(id: "mystery", name: "Mystery", effect: "Unmodeled effect", tags: ["unmodeled-mechanic"])]
        scenario.enemies[0].damage = .unknown
        let analysis = CoachEngine.analyze(scenario)
        #expect(analysis.confidence == .low)
        #expect(analysis.augments.first?.score == 0)
        #expect(analysis.warnings.contains { $0.contains("stale") })
        #expect(analysis.warnings.contains { $0.contains("unmodeled-mechanic") })
        #expect(analysis.warnings.contains { $0.contains("damage types are unknown") })
    }

    @Test func testMissingEffectsAreNotInferredFromNamesOrTags() {
        var scenario = Scenario.demo
        scenario.offeredAugments = [Augment(id: "missing", name: "Spell", effect: "", tags: ["spell", "haste"])]
        scenario.items[0].effect = ""
        let analysis = CoachEngine.analyze(scenario)
        #expect(analysis.augments.first?.score == 0)
        #expect(!(analysis.routes.flatMap(\.items).contains { $0.id == "demo-item-spell" }))
        #expect(analysis.confidence == .low)
    }

    @Test func testOwnedAndExclusiveItemsAreExcludedFromPaths() {
        var scenario = Scenario.demo
        scenario.ownedItemIDs = ["demo-item-mr", "demo-item-spell"]
        let routes = CoachEngine.analyze(scenario).routes
        #expect(!(routes.flatMap(\.items).contains { ["demo-item-mr", "demo-item-armor", "demo-item-spell"].contains($0.id) }))
        for route in CoachEngine.analyze(Scenario.demo).routes {
            #expect(route.items.count == 2)
            #expect(Set(route.items.map(\.id)).count == 2)
            let groups = route.items.compactMap(\.exclusiveGroup)
            #expect(groups.count == Set(groups).count)
        }
        scenario.ownedItemIDs = ["demo-item-mr", "demo-item-armor"]
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
    }

    @Test func testGoldAdviceNamesOnlyAffordableListedComponents() throws {
        var scenario = Scenario.demo
        scenario.items = Array(scenario.items.prefix(2))
        scenario.gold = 400
        let analysis = CoachEngine.analyze(scenario)
        let route = try #require(analysis.routes.first)
        #expect(route.items.first?.id == "demo-item-spell")
        #expect(route.nextPurchase.contains("short 2000"))
        #expect(route.nextPurchase.contains("costs 350 and is affordable"))
        #expect(route.nextPurchase.contains("leaving 50 gold"))
        scenario.gold = 100
        #expect(CoachEngine.analyze(scenario).routes[0].nextPurchase.contains("No listed unowned component is affordable"))
    }

    @Test func testOwnedComponentCreditIsExplicitAndNotDoubleCounted() {
        var scenario = Scenario.demo
        scenario.items = Array(scenario.items.prefix(2))
        scenario.ownedItemIDs = ["demo-component-wand"]
        scenario.gold = 2_050
        let advice = CoachEngine.analyze(scenario).routes[0].nextPurchase
        #expect(advice.contains("for 2050 gold after 350 gold"))
        #expect(advice.contains("0 gold remains"))
        scenario.ownedItemIDs.append("demo-component-wand")
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
    }

    @Test func testEnemyHealingAndVisibleResistanceTagsAffectReasons() {
        var scenario = Scenario.demo
        scenario.enemies[0].visibleItemTags = ["healing", "magic-resist"]
        scenario.items.append(Item(id: "penetration", name: "Example penetration", cost: 2_000,
                                   effect: "Supplied magic penetration", tags: ["magic-penetration"]))
        let reasons = CoachEngine.analyze(scenario).routes.flatMap(\.reasons).joined(separator: " ")
        #expect(reasons.contains("healing/sustain"))
    }

    @Test func testInsufficientCatalogDoesNotInventASecondItem() {
        var scenario = Scenario.demo
        scenario.items = [scenario.items[0]]
        #expect(CoachEngine.analyze(scenario).routes.isEmpty)
    }
}
