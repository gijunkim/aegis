import Foundation
import Testing
import MayhemLiveCore
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemLocalMatchStatsTests {
    static func fixture(at directory: URL) throws -> MayhemLocalMatchStats {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
             "startDay":"2026-11-18","endDay":"2026-11-24",
             "augmentMap":{"45":{"gameID":1045,"name":"Infernal Conduit"},"68":{"gameID":1068,"name":"Recursion"},
                           "48":{"gameID":1048,"name":"Jeweled Gauntlet"},"23":{"gameID":23,"name":"Augment 23"}}}
            """,
            "champion_augment_recent7.json": """
            {"monkeyking":{"45":{"games":80,"winRate":59,"pickRate":12.7},"68":{"games":50,"winRate":41.5,"pickRate":10}},
             "ashe":{"45":{"games":10,"winRate":67,"pickRate":7}},
             "kayle":{"23":{"games":456,"winRate":54.2,"pickRate":15.1}}}
            """,
            "augment_pairs_recent7.json": """
            {"68|45":{"games":40,"winRate":44.1,"pickRate":3.4},"45|48":{"games":58,"winRate":54,"pickRate":5.2}}
            """,
            "augment_item_recent7.json": """
            {"23":{"23":{"games":65,"winRate":48,"pickRate":5}},"45":{"1001":{"games":250,"winRate":90,"pickRate":12},"3000":{"games":150,"winRate":49,"pickRate":11},
            "3001":{"games":100,"winRate":48,"pickRate":10},"3002":{"games":1,"winRate":100,"pickRate":0.1},
            "3003":{"games":0,"winRate":51,"pickRate":3},"3004":{"games":20,"winRate":100.1,"pickRate":1},
            "3005":{"games":32,"winRate":53,"pickRate":3},"99999":{"games":500,"winRate":60,"pickRate":25}}}
            """
        ]
        for (name, text) in files { try Data(text.utf8).write(to: directory.appendingPathComponent(name)) }
        return try MayhemLocalMatchStats.load(from: directory)
    }

    private var catalog: MayhemCatalog {
        let ids = [1001, 3000, 3001, 3002, 3003, 3004, 3005, 99999]
        return MayhemCatalog(items: Dictionary(uniqueKeysWithValues: ids.map { ($0, MayhemItem(id: $0, name: "Item \($0)")) }),
            augments: [1045: MayhemAugment(id: 1045, name: "Infernal Conduit"),
                       1068: MayhemAugment(id: 1068, name: "Recursion"),
                       1048: MayhemAugment(id: 1048, name: "Jeweled Gauntlet")],
            champions: ["wukong": MayhemChampion(key: "wukong", name: "Wukong")], patch: "16.23.1")
    }

    @Test func currentWindowMapsOnlyConfirmedCompatibleRowsAndLegalEquipment() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let reader = try Self.fixture(at: dir)
        var state = MayhemContext(championKey: "wukong", championName: "Wukong", ownedItemIDs: [1001], heldAugmentIDs: [1068],
                                  offeredAugmentIDs: [1045,1048], heldSelectionConfirmed: true)
        let candidates = [3000, 3001, 3002, 3003, 3004, 3005]
        let evidence = try #require(reader.evidence(for: state, catalog: catalog, candidateItemIDs: candidates, proposedItemIDs: [3000, 3001, 99999]))
        #expect(evidence.championKey == "wukong" && evidence.window == "recent7")
        #expect(evidence.startDay == "2026-11-18" && evidence.endDay == "2026-11-24")
        #expect(evidence.championAugments.map(\.augmentID) == [1045,1068])
        #expect(evidence.championAugments[0].games == 80 && evidence.championAugments[0].winRatePercent == 59)
        #expect(evidence.augmentPairs.map(\.partnerID) == [1068])
        #expect(evidence.augmentItems.map(\.itemID) == [1001,3000,3001,3005,3002])
        #expect(evidence.augmentItems.map(\.selection) == [.owned,.proposedRoute,.proposedRoute,.frequentlyObservedEligible,.frequentlyObservedEligible])
        state.heldSelectionConfirmed = false
        let before = try #require(reader.evidence(for: state, catalog: catalog, candidateItemIDs: []))
        #expect(before.augmentPairs.isEmpty && before.championAugments.map(\.augmentID) == [1045])
        var changed = catalog
        changed.augments[1045]?.name = "Changed identity"
        #expect(reader.evidence(for: state, catalog: changed, candidateItemIDs: []) == nil)
        changed = catalog
        changed.patch = "16.24.1"
        #expect(reader.evidence(for: state, catalog: changed, candidateItemIDs: []) == nil)
        state.patch = "16.22.1"
        #expect(reader.evidence(for: state, catalog: catalog, candidateItemIDs: []) == nil)
    }

    @Test func rejectsWindowAndCatalogAliasesThatCouldMisattributeResults() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try Self.fixture(at: dir)
        let manifest = dir.appendingPathComponent("manifest.json")
        let text = try String(contentsOf: manifest, encoding: .utf8)
        for (original, wrong) in [("2026-11-18", "2026-10-28"), ("recent7","patch"), ("1068","1045"), ("2400","450")] {
            try Data(text.replacingOccurrences(of: original, with: wrong).utf8).write(to: manifest)
            #expect(throws: (any Error).self) { try MayhemLocalMatchStats.load(from: dir) }
        }
    }
}
