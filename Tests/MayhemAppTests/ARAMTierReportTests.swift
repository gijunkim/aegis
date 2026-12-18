import Foundation
import Testing
import MayhemLiveCore
@testable import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

@MainActor struct ARAMTierReportTests {
    private let catalog = MayhemCatalog(augments: [
        1028: MayhemAugment(id: 1028, name: "Erosion"),
        3059: MayhemAugment(id: 3059, name: "No Mana, No Problem"),
        1092: MayhemAugment(id: 1092, name: "Vulnerability")
    ], champions: [
        "senna": MayhemChampion(key: "senna", name: "Senna"),
        "blitzcrank": MayhemChampion(key: "blitzcrank", name: "Blitzcrank")
    ], patch: "16.23.1")
    private let aliases = ARAMTierAliases(augments: [1028:"부식", 1092:"취약", 3059:"마나 없음, 상관없음"],
                                          champions: ["senna":"세나","blitzcrank":"블리츠크랭크"])
    private func location() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("mayhem-report-tests-\(UUID())/tiers.json")
    }

    @Test func userReportKeepsGradeScopeCountsAndPatchProvenanceAcrossLaunches() throws {
        let file = location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let reports = ARAMTierReports(fileURL: file)
        try reports.importTable(text: "티어\t증강명\t판수\t패치\t챔피언\nC\t부식\t1,234판\t26.23\t전체", patch:"16.23",championKey:nil,catalog:catalog,aliases:aliases)
        try reports.importTable(text: "취약\tS\n부식\tA", patch:"26.23",championKey:"senna",catalog:catalog,aliases:aliases)
        let read = ARAMTierReports(fileURL:file)
        let local = try #require(read.row(for:1028,championKey:"senna",catalog:catalog))
        #expect(local.grade == "A" && local.patch == "16.23" && local.championKey == "senna" && !local.patchInTable && !local.scopeInTable)
        let general = try #require(read.row(for:1028,championKey:"blitzcrank",catalog:catalog))
        #expect(general.grade == "C" && general.sampleCount == 1234 && general.championKey == nil && general.patchInTable && general.scopeInTable)
        #expect(read.row(for:1092,championKey:"blitzcrank",catalog:catalog) == nil)
        var next = catalog; next.patch = "16.24.1"
        #expect(read.row(for:1028,championKey:"senna",catalog:next) == nil)
        var renamed = catalog; renamed.augments[1028]?.name = "A different card"
        #expect(read.row(for:1028,championKey:"senna",catalog:renamed) == nil)
    }

    @Test func invalidRowsLeaveLastGoodReportIntact() throws {
        let file = location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let reports = ARAMTierReports(fileURL:file)
        try reports.importTable(text:"증강\t티어\t챔피언\n취약\tA\t세나",patch:"16.23",championKey:"senna",catalog:catalog,aliases:aliases)
        for table in ["Riot augment ID\tTier\n28\tS", "id\tTier\n28\tS",
                      "Augment\tTier\tPatch\nErosion\tA\t16.22", "Augment\tTier\tChampion\nErosion\tS\tBlitzcrank",
                      "Erosion\tS\nErosion\tD", "Vulnerability\tB\nUnmapped\tA", "Tier\tChampion\nS\tSenna",
                      "Augment\tTier\tGames\nErosion\tS\t-2", "Augment\tTier\nErosion\tSilver"] {
            #expect(throws: ARAMTierReports.ReportError.self) {
                try reports.importTable(text:table,patch:"16.23",championKey:"senna",catalog:catalog,aliases:aliases)
            }
        }
        #expect(reports.revision == 1 && reports.row(for:1092,championKey:"senna",catalog:catalog)?.grade == "A")
    }

    @Test func restoredReportScopeAndPatchAgreeBetweenHUDAndChatGPTPacket() throws {
        let file = location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let importer = ARAMTierReports(fileURL: file)
        try importer.importTable(text: "Augment\tTier\tPatch\tChampion\nErosion\tC\t16.23\tAll", patch: "16.23", championKey: nil, catalog: catalog)
        try importer.importTable(text: "Erosion\tA\nVulnerability\tS", patch: "16.23", championKey: "senna", catalog: catalog)

        let data = MayhemDataStore()
        data.catalog = catalog
        data.loaded = true
        let store = MayhemLiveStore(data: data, tierReports: ARAMTierReports(fileURL: file))
        store.isPreview = true
        var sample = MayhemContext(championKey: "senna", championName: "Senna",
                                   heldAugmentIDs: [1092], offeredAugmentIDs: [1028], heldSelectionConfirmed: true)
        func wireTiers() throws -> [Int: MayhemCardTierComparison] {
            struct Payload: Decodable {
                struct Scenario: Decodable { let augmentTiers: [MayhemCardTierComparison] }
                let scenario: Scenario
            }
            let analysis = MayhemCoachEngine.analyze(context: sample, catalog: data.catalog)
            let input = try store.reviewInput(for: sample, analysis: analysis)
            let payload = try ReviewRequestFixture.decode(Payload.self, input: input, model: "test")
            return Dictionary(uniqueKeysWithValues: payload.scenario.augmentTiers.map { ($0.augmentID, $0) })
        }
        store.context = sample
        let senna = try wireTiers()
        #expect(store.aramMayhemRating(for: 1028)?.value == "A")
        #expect(senna[1028]?.aramMayhem?.grade == "A" && senna[1028]?.aramMayhem?.scope == .champion)
        #expect(senna[1028]?.aramMayhem?.patchInTable == false && senna[1028]?.aramMayhem?.scopeInTable == false)
        #expect(senna[1092]?.aramMayhem?.grade == "S")

        sample.championKey = "blitzcrank"
        sample.championName = "Blitzcrank"
        sample.heldSelectionConfirmed = false
        store.context = sample
        let blitz = try wireTiers()
        #expect(store.aramMayhemRating(for: 1028)?.value == "C")
        #expect(blitz[1028]?.aramMayhem?.grade == "C" && blitz[1028]?.aramMayhem?.scope == .overall)
        #expect(blitz[1028]?.aramMayhem?.patchInTable == true && blitz[1028]?.aramMayhem?.scopeInTable == true)
        #expect(blitz[1092] == nil)

        data.catalog.patch = "16.24.1"
        #expect(store.aramMayhemRating(for: 1028) == nil)
        let nextPatch = try wireTiers()
        #expect(nextPatch[1028] != nil && nextPatch[1028]?.aramMayhem == nil)
    }

    @Test func copiedCellsPreserveCommasAndRejectAmbiguousName() throws {
        let file = location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let reports = ARAMTierReports(fileURL:file)
        try reports.importTable(text:"No Mana, No Problem\nS\nVulnerability\nB",patch:"16.23",championKey:nil,catalog:catalog)
        #expect(reports.row(for:3059,championKey:nil,catalog:catalog)?.grade == "S")
        let ambiguous = ARAMTierAliases(augments:[3059:"부식",1028:"부식"])
        #expect(throws: ARAMTierReports.ReportError.self) { try reports.importTable(text:"부식\tA",patch:"16.23",championKey:nil,catalog:catalog,aliases:ambiguous) }
        try reports.importTable(text:"Riot augment ID\tAugment\tTier\n1028\tErosion\tC",patch:"16.23",championKey:nil,catalog:catalog)
        #expect(reports.row(for:3059,championKey:nil,catalog:catalog) == nil)
        try reports.remove(patch:"16.23.1",championKey:nil)
        #expect(reports.row(for:1028,championKey:nil,catalog:catalog) == nil)
    }
}
