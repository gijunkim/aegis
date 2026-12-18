import Foundation
import Testing
import MayhemLiveCore
@testable import Aegis

@MainActor struct InstalledTierSnapshotTests {
    private func snapshotFile(_ folder: URL, patch: String = "16.23", end: String = "2026-11-24") throws {
        let report = folder.appendingPathComponent("aram-match-stats")
        try FileManager.default.createDirectory(at: report, withIntermediateDirectories: true)
        let json: [String: Any] = [
            "source": "aggregate-v1", "queueID": 2400, "catalogPatch": patch, "window": "recent7",
            "startDay": "2026-11-18", "endDay": end, "publishedAt": "2026-11-24T12:55:31.623Z",
            "entries": ["1238": ["name": "Transmute: Prismatic", "grade": "A", "sampleCount": 371739, "rank": 42]]
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: report.appendingPathComponent("overall-tiers.json"), options: .atomic)
    }

    @Test func overallGradeMatchesLiveIdentityAndRetainsPublishedPeriod() throws {
        let base = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        try snapshotFile(base)
        let reports = ARAMTierReports(fileURL: base.appendingPathComponent("pasted.json"))
        let champ = MayhemChampion(key: "ashe", name: "Ashe")
        var catalog = MayhemCatalog(augments: [1238: .init(id: 1238, name: "Transmute: Prismatic")],
                                    champions: ["ashe": champ], patch: "16.23.1")
        let evidence = try #require(reports.row(for: 1238, championKey: "ashe", catalog: catalog))
        #expect(evidence.sourceSnapshot && evidence.grade == "A" && evidence.championKey == nil)
        #expect(evidence.windowStart == "2026-11-18" && evidence.windowEnd == "2026-11-24")
        #expect(evidence.asOf == "2026-11-24T12:55:31.623Z" && evidence.sampleCount == 371739)
        #expect(reports.row(for: 238, championKey: "ashe", catalog: catalog) == nil)
        catalog.augments[1238]?.name = "Renamed"
        #expect(reports.row(for: 1238, championKey: nil, catalog: catalog) == nil)
        catalog.augments[1238]?.name = "Transmute: Prismatic"
        try reports.importTable(text: "Transmute: Prismatic\tS", patch: "26.23", championKey: "ashe", catalog: catalog)
        #expect(reports.row(for: 1238, championKey: "ashe", catalog: catalog)?.grade == "S")
        #expect(reports.row(for: 1238, championKey: nil, catalog: catalog)?.grade == "A")
        catalog.patch = "16.24.1"
        #expect(reports.row(for: 1238, championKey: "ashe", catalog: catalog) == nil)
    }

    @Test func refreshDropsUnavailableAndMalformedReports() throws {
        let base = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let reports = ARAMTierReports(fileURL: base.appendingPathComponent("pasted.json"))
        let catalog = MayhemCatalog(augments: [1238: .init(id: 1238, name: "Transmute: Prismatic")], patch: "16.23.1")
        #expect(reports.publisherSummary(catalog: catalog) == nil)
        try snapshotFile(base)
        reports.refreshPublisherReport()
        #expect(reports.publisherSummary(catalog: catalog)?.contains("1 overall grade") == true)
        try snapshotFile(base, end: "2026-11-27")
        reports.refreshPublisherReport()
        #expect(reports.publisherSummary(catalog: catalog) == nil)
    }
}
