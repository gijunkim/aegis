import Foundation
import Testing
@testable import MayhemHistoryEvaluation
import MayhemLiveCore

struct HistoryEvaluationTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func item(_ id: Int, _ tag: MechanicTag) -> MayhemItem {
        .init(id: id, name: "Item \(id)", effect: "Grants \(tag.rawValue)", tags: [tag], evidence: .source,
              totalCost: 3_000, stats: tag == .abilityPower ? ["FlatMagicDamageMod": 80] : ["FlatPhysicalDamageMod": 50], isMayhemShopVerified: true)
    }
    var loaded: HistoryLoadedCatalog {
        .init(catalog: .init(items: [100: item(100, .abilityPower), 200: item(200, .attackDamage), 300: item(300, .armor)],
            augments: [1: .init(id: 1, name: "Conversion", effect: "Convert", statConversion: .init(direction: .bonusADToAP, rate: 1.6, destinationAmp: 0.15))],
            champions: ["mage": .init(key: "mage", name: "Mage", tags: [.mage], evidence: .source),
                        "marksman": .init(key: "marksman", name: "Marksman", tags: [.marksman], evidence: .source)], patch: "16.22.1"), numericChampions: [1: "mage", 2: "marksman"])
    }
    func match(finalItems: [Int] = [100], held: [Int] = [1], patch: String? = "16.22.834.8910", observations: [HistoryObservation] = [], mode: String = "KIWI") -> HistoryMatch {
        .init(id: "local-match-1", patch: patch, mode: mode, startedAt: "2026-11-08T12:00:00Z", durationSeconds: 1_000, playerRef: "p1",
              participants: [.init(ref: "p1", championKey: "mage", championID: 1, team: "100", finalItems: finalItems, finalAugments: held, finalLevel: 18, finalKills: 30),
                             .init(ref: "p2", championKey: "marksman", championID: 2, team: "200", finalItems: finalItems, finalAugments: held, finalLevel: 18, finalKills: 99)],
              observations: observations, chronology: .init(kind: observations.isEmpty ? "final_only" : "observed_snapshots", limitations: []), sourceURL: nil)
    }
    func evaluate(_ match: HistoryMatch, guides: [HistoryLoadedGuide] = []) throws -> HistoryEvaluationReport {
        try MayhemHistoryEvaluator.evaluate(dataset: .init(schemaVersion: 1, retrievedAt: "2026-11-17T00:00:00Z", source: .init(url: "local:fixture", label: "Test"), matches: [match]),
            catalogs: ["16.22": loaded], guides: guides, controlledPatch: "16.22.1", now: now)
    }
    @Test func finalResultsNeverLeakIntoControlledOpening() throws {
        let a = try evaluate(match()), b = try evaluate(match(finalItems: [200,300], held: []))
        let first = a.matches[0].cases[0], second = b.matches[0].cases[0]
        #expect(first.kind == "controlled_opening")
        #expect(first.inputOwnedItems.isEmpty && first.inputHeldAugments.isEmpty)
        #expect(first.knownOpponentInventories == 0 && first.knownOpponentLevels == 0)
        #expect(first.routes.map { $0.items.map(\.id) } == second.routes.map { $0.items.map(\.id) })
        #expect(a.summary.historicalSnapshots == 0 && a.summary.nextPurchasesObserved == 0)
        #expect(a.matches[0].cases[1].kind == "final_state_description")
    }
    @Test func futureGuideIsComparisonOnly() throws {
        let spec = HistoryGuideSpec(championKey: "mage", patch: "16.22", sourceURL: "https://example.test/guide", capturedAt: "2026-11-09T00:00:00Z", htmlPath: "unused")
        let baseline = try evaluate(match()), guided = try evaluate(match(), guides: [.init(spec: spec, routes: [[200]])])
        let result = guided.matches[0].cases[0]
        #expect(result.reference?.usedAsPlannerInput == false)
        #expect(result.routes.map { $0.items.map(\.id) } == baseline.matches[0].cases[0].routes.map { $0.items.map(\.id) })
    }
    @Test func retrospectiveGuidedRunIsSeparateAndCarriesActualSamples() throws {
        let spec = HistoryGuideSpec(championKey: "mage", patch: "16.22", sourceURL: "https://example.test/guide", capturedAt: "2026-11-09T00:00:00Z", htmlPath: "unused")
        let report = try evaluate(match(), guides: [.init(spec: spec, routes: [[200]], routeSampleCounts: [[200]: 7_321])])
        let row = try #require(report.matches[0].cases.first { $0.kind == "retrospective_guided_rebuild" })
        #expect(row.reference?.usedAsPlannerInput == true)
        #expect(row.reference?.inputRouteSampleCounts.first?.samples == 7_321)
        #expect(row.inputHeldAugments == [1] && row.inputOwnedItems.isEmpty)
        #expect(report.summary.retrospectiveGuidedRebuilds == 1)
        #expect(report.summary.controlledFinalAugmentRebuilds == 1 && report.summary.decisionCases == 2)
        #expect(report.summary.independentGuideReferenceCases == 2)
        #expect(report.summary.historicalSnapshots == 0)
        #expect(report.matches[0].cases[0].reference?.inputRouteSampleCounts.isEmpty == true)
    }
    @Test func mismatchedPatchCannotPretendToReplayOrDescribeHistoricalBuild() throws {
        let result = try evaluate(match(patch: "16.19.1"))
        #expect(result.matches[0].patchStatus == "assumed_current_rules")
        #expect(result.matches[0].cases.map(\.kind) == ["controlled_opening"])
        #expect(result.summary.patchMatchedMatches == 0)
    }
    @Test func unknownFinalAugmentsStayUnknownAndAreCounted() throws {
        let report = try evaluate(match(held: [999]))
        #expect(report.summary.finalAugmentIDsKnown == 0 && report.summary.finalAugmentIDsTotal == 1)
        #expect(report.matches[0].actualFinalAugments[0].known == false)
    }
    @Test func observedUnknownStateExcludesFinalInventoryAndUnconfirmedHeld() throws {
        let observation = HistoryObservation(timeSeconds: 100, player: .init(level: 5, gold: 100, items: [], heldAugments: [1], heldAugmentsKnown: false),
            participants: [.init(ref: "p2", level: nil, items: [300], itemsKnown: false, kills: nil)], provenance: "Observed fixture", nextPurchase: .init(timeSeconds: 110, itemID: 200, provenance: "Explicit purchase event"))
        let m = match(observations: [observation])
        let context = try MayhemHistoryEvaluator.observedContext(m, player: m.participants[0], ownKey: "mage", champion: loaded.catalog.champions["mage"]!, loaded: loaded, observation: observation, now: now)
        #expect(context.enemies[0].items.isEmpty && context.enemies[0].kills == nil && context.enemies[0].level == 1)
        #expect(context.heldAugmentIDs.isEmpty && !context.heldSelectionConfirmed)
        let result = try evaluate(m)
        #expect(result.summary.historicalSnapshots == 1 && result.summary.nextPurchasesObserved == 1)
    }
    @Test func unsupportedModeIsExcluded() throws {
        #expect(try evaluate(match(mode: "ARAM")).summary.skippedMatches == 1)
    }
    @Test func conflictingChampionIdentifiersAreRejected() {
        let participant = HistoryParticipant(ref: "x", championKey: "mage", championID: 2, team: "100", finalItems: [], finalAugments: [], finalLevel: nil, finalKills: nil)
        #expect(MayhemHistoryEvaluator.championKey(participant, loaded) == nil)
    }
    @Test func hypotheticalFinalAugmentsRemainSeparateFromOpeningAndActualInventory() throws {
        let report = try evaluate(match(finalItems: [100, 300], held: [1]))
        let cases = report.matches[0].cases
        #expect(cases[0].inputHeldAugments.isEmpty)
        #expect(cases[1].inputOwnedItems == [100, 300])
        #expect(cases[2].kind == "controlled_final_augments")
        #expect(cases[2].inputOwnedItems.isEmpty && cases[2].inputHeldAugments == [1])
        #expect(report.summary.controlledFinalAugmentRebuilds == 1)
    }
    @Test func malformedObservedOpponentIsRejected() throws {
        let observation = HistoryObservation(timeSeconds: 100, player: .init(level: 5, gold: 100, items: [], heldAugments: [], heldAugmentsKnown: true),
            participants: [.init(ref: "p2", level: 999, items: [], itemsKnown: true, kills: -5)], provenance: "Invalid fixture", nextPurchase: nil)
        #expect(throws: HistoryEvaluationError.self) { try evaluate(match(observations: [observation])) }
    }
    @Test func mixedCatalogFamiliesFailBeforeReadingFiles() throws {
        let spec = HistoryCatalogSpec(patch: "16.22.1", assetPatch: "16.21", itemData: "absent", championData: "absent", kiwiData: "absent",
            stringData: "absent", mapData: "absent", shopData: "absent", championDetails: nil, championBins: nil, sourceURLs: nil)
        var evidence: [HistoryFileEvidence] = []
        #expect(throws: HistoryEvaluationError.self) { try HistoryCatalogLoader.load(spec, base: URL(fileURLWithPath: "/unused"), evidence: &evidence) }
        #expect(evidence.isEmpty)
    }
    @Test func observedDecisionsAreNotDescribedAsCompositionOnly() throws {
        let observation = HistoryObservation(timeSeconds: 100, player: .init(level: 5, gold: 100, items: [], heldAugments: [], heldAugmentsKnown: true),
            participants: [], provenance: "Observed fixture", nextPurchase: nil)
        let report = try evaluate(match(observations: [observation]))
        let text = MayhemHistoryEvaluator.markdown(report)
        #expect(text.contains("## Contemporaneous observed decisions"))
        #expect(report.summary.controlledOpenings == 0)
    }
}
