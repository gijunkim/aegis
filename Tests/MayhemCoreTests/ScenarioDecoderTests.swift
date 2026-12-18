import Foundation
import Testing
@testable import MayhemCore

struct ScenarioDecoderTests {
    @Test func testDemoRoundTripAndSerializationHaveNoIdentityFields() throws {
        let data = try ScenarioDecoder.encode(.demo)
        #expect(try ScenarioDecoder.decode(data) == .demo)
        let text = String(decoding: data, as: UTF8.self).lowercased()
        for disallowed in ["riotid", "summonername", "puuid", "accountid", "apikey", "token"] {
            #expect(!(text.contains(disallowed)))
        }
        #expect(throws: Never.self) { try JSONEncoder().encode(CoachEngine.analyze(.demo)) }
    }

    @Test func testUnknownIdentityKeysAreRejectedInsteadOfSilentlyDiscarded() throws {
        let data = try ScenarioDecoder.encode(.demo)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["riotId"] = "Someone#123"
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.decode(JSONSerialization.data(withJSONObject: json)) }
        json.removeValue(forKey: "riotId")
        var enemies = try #require(json["enemies"] as? [[String: Any]])
        enemies[0]["summonerName"] = "Someone"
        json["enemies"] = enemies
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.decode(JSONSerialization.data(withJSONObject: json)) }
    }

    @Test func testBoundsAndMalformedFilesAreRejected() throws {
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.decode(Data(repeating: 32, count: ScenarioDecoder.maximumBytes + 1)) }
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.decode(Data("[]".utf8)) }
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.decode(Data("{\"schemaVersion\":1}".utf8)) }
        var scenario = Scenario.demo
        scenario.gold = -1
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
        scenario = .demo; scenario.schemaVersion = 2
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
        scenario = .demo; scenario.enemies = Array(repeating: scenario.enemies[0], count: 6)
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
        scenario = .demo; scenario.items[0].effect = String(repeating: "x", count: 1_501)
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
        scenario = .demo; scenario.champion = "Someone#123"
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
    }

    @Test func testInconsistentOrImpossibleComponentCostsAreRejected() {
        var scenario = Scenario.demo
        scenario.items[0].components[0].cost = scenario.items[0].cost + 1
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
        scenario = .demo
        scenario.items[0].components[0].cost = 351
        #expect(throws: ScenarioError.self) { try ScenarioDecoder.validate(scenario) }
    }

    @Test func testInvalidScenarioDoesNotProduceAdvice() {
        var scenario = Scenario.demo
        scenario.gold = Int.max
        let result = CoachEngine.analyze(scenario)
        #expect(result.confidence == .low)
        #expect(result.routes.isEmpty)
        #expect(result.augments.isEmpty)
    }

    @Test func testAllowedNextItemsAndRouteValidationShareTheBaselinePool() throws {
        var scenario = Scenario.demo
        scenario.ownedItemIDs = ["demo-item-mr"]
        scenario.items.append(Item(id: "unmodeled", name: "Unknown", cost: 100,
                                   effect: "Unmodeled", tags: ["unknown-mechanic"]))
        scenario.items.append(Item(id: "missing-effect", name: "Incomplete", cost: 100,
                                   effect: "", tags: ["spell"]))
        let allowed = Set(scenario.allowedNextItems.map(\.id))
        #expect(!(allowed.contains("demo-item-mr")))
        #expect(!(allowed.contains("demo-item-armor")))
        #expect(!(allowed.contains("unmodeled")))
        #expect(!(allowed.contains("missing-effect")))
        #expect(throws: Never.self) { try scenario.validateRoute(itemIDs: ["demo-item-spell", "demo-item-attack"]) }
        for ids in [[String](), ["absent"], ["unmodeled"], ["missing-effect"], ["demo-item-mr"],
                    ["demo-item-armor"], ["demo-item-spell", "demo-item-spell"],
                    ["demo-item-spell", "demo-item-attack", "demo-item-antiheal"]] {
            #expect(throws: ScenarioError.self, "Unexpectedly accepted \(ids)") { try scenario.validateRoute(itemIDs: ids) }
        }
        for route in CoachEngine.analyze(scenario).routes {
            #expect(throws: Never.self) { try scenario.validateRoute(itemIDs: route.items.map(\.id)) }
        }
        scenario.ownedItemIDs = []
        #expect(throws: ScenarioError.self) { try scenario.validateRoute(itemIDs: ["demo-item-mr", "demo-item-armor"]) }
        scenario.gold = -1
        #expect(scenario.allowedNextItems.isEmpty)
        #expect(throws: ScenarioError.self) { try scenario.validateRoute(itemIDs: ["demo-item-spell"]) }
    }
}
