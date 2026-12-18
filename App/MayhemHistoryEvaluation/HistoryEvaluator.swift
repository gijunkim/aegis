import Foundation
import MayhemLiveCore

/// Offline only: reads caller-selected files and runs the same pure planner as
/// the app. No game connection, account, network, model call or inferred replay.
public enum MayhemHistoryEvaluator {
    public static func run(datasetURL: URL, sourcesURL: URL, jsonURL: URL, markdownURL: URL) throws {
        let input = try HistoryCatalogLoader.bounded(datasetURL, maximum: 20_000_000)
        let dataset = try JSONDecoder().decode(HistoryDataset.self, from: input)
        let sourceData = try HistoryCatalogLoader.bounded(sourcesURL, maximum: 2_000_000)
        let sources = try JSONDecoder().decode(HistorySources.self, from: sourceData)
        guard sources.catalogs.count <= 20, sources.guides.count <= 500 else { throw HistoryEvaluationError.invalid("Too many sources") }
        var evidence = [HistoryFileEvidence(path: sourcesURL.path, sha256: HistoryCatalogLoader.sha256(sourceData), bytes: sourceData.count, sourceURL: nil)]
        var catalogs: [String: HistoryLoadedCatalog] = [:]
        for spec in sources.catalogs {
            let family = HistoryCatalogLoader.family(spec.patch)
            guard catalogs[family] == nil else { throw HistoryEvaluationError.invalid("Duplicate catalog family \(family)") }
            catalogs[family] = try HistoryCatalogLoader.load(spec, base: sourcesURL.deletingLastPathComponent(), evidence: &evidence)
        }
        let guides = try sources.guides.map { try HistoryCatalogLoader.guide($0, base: sourcesURL.deletingLastPathComponent(), evidence: &evidence) }
        let report = try evaluate(dataset: dataset, catalogs: catalogs, guides: guides,
            controlledPatch: sources.controlledCatalogPatch, datasetHash: HistoryCatalogLoader.sha256(input), evidence: evidence)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        for url in [jsonURL, markdownURL] { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try encoder.encode(report).write(to: jsonURL, options: .atomic)
        try markdown(report).write(to: markdownURL, atomically: true, encoding: .utf8)
    }

    static func evaluate(dataset: HistoryDataset, catalogs: [String: HistoryLoadedCatalog], guides: [HistoryLoadedGuide],
                         controlledPatch: String?, datasetHash: String = "test", evidence: [HistoryFileEvidence] = [], now: Date = Date()) throws -> HistoryEvaluationReport {
        guard dataset.schemaVersion == 1, dataset.matches.count <= 1_000,
              Set(dataset.matches.map(\.id)).count == dataset.matches.count else { throw HistoryEvaluationError.invalid("Unsupported schema, duplicate match IDs, or too many matches") }
        var summary = HistoryEvaluationSummary(); summary.inputMatches = dataset.matches.count
        var results: [HistoryMatchEvaluation] = []
        for match in dataset.matches {
            let family = match.patch.map(HistoryCatalogLoader.family)
            let aligned = family.flatMap { catalogs[$0] }
            let loaded = aligned ?? controlledPatch.flatMap { catalogs[HistoryCatalogLoader.family($0)] }
            let validMode = ["kiwi", "aram mayhem", "aram_mayhem", "mayhem"].contains(match.mode.lowercased())
            guard validMode, let loaded,
                  (2...10).contains(match.participants.count), Set(match.participants.map(\.ref)).count == match.participants.count,
                  Set(match.participants.map(\.team)).count == 2,
                  Dictionary(grouping: match.participants, by: \.team).values.allSatisfy({ $0.count <= 5 }),
                  let player = match.participants.first(where: { $0.ref == match.playerRef }),
                  let ownKey = championKey(player, loaded), let champion = loaded.catalog.champions[ownKey],
                  match.participants.allSatisfy({ championKey($0, loaded) != nil }) else {
                summary.skippedMatches += 1
                results.append(.init(matchID: match.id, champion: nil, historicalPatch: match.patch, catalogPatch: loaded?.catalog.patch,
                    patchStatus: "unavailable", chronology: match.chronology.kind,
                    skipReason: validMode ? "Missing coherent catalog or complete uniquely identified champion roster." : "Record is not explicitly ARAM Mayhem/KIWI.",
                    limitations: match.chronology.limitations, actualFinalItems: [], actualFinalAugments: [], cases: [])); continue
            }
            let catalog = loaded.catalog, isAligned = aligned != nil
            summary.evaluatedMatches += 1
            if isAligned { summary.patchMatchedMatches += 1 } else { summary.assumedCurrentPatchMatches += 1 }
            var limitations = match.chronology.limitations
            if !isAligned { limitations.append("Historical patch unknown or unavailable. Only a controlled current-rules scenario is run; this is not a historical replay.") }
            let actualItems = player.finalItems.filter { $0 > 0 }, actualAugments = player.finalAugments.filter { $0 > 0 }
            summary.finalEquipmentIDsTotal += actualItems.count; summary.finalEquipmentIDsKnown += actualItems.filter { catalog.items[$0] != nil }.count
            summary.finalAugmentIDsTotal += actualAugments.count; summary.finalAugmentIDsKnown += actualAugments.filter { catalog.augments[$0] != nil }.count
            let finalSet = Set(actualItems.filter { catalog.items[$0]?.isFinished == true && catalog.items[$0]?.occupiesBuildSlot == true })
            let guide = guides.first { MayhemCatalogDecoder.normalizeChampionKey($0.spec.championKey) == ownKey && HistoryCatalogLoader.family($0.spec.patch) == HistoryCatalogLoader.family(catalog.patch ?? "") }
            var cases: [HistoryDecisionCase] = []
            if isAligned && match.chronology.kind == "observed_snapshots" && !match.observations.isEmpty {
                guard match.observations.count <= 500 else { throw HistoryEvaluationError.invalid("Too many observations for \(match.id)") }
                for observation in match.observations.sorted(by: { $0.timeSeconds < $1.timeSeconds }) {
                    let context = try observedContext(match, player: player, ownKey: ownKey, champion: champion, loaded: loaded, observation: observation, now: now)
                    cases.append(decision(context: context, kind: "historical_snapshot", notes: [observation.provenance, "Only explicitly observed state is supplied. Final inventory, augments, kills and outcome are excluded."],
                        knownInventories: observation.participants.filter { observed in match.participants.contains { $0.ref == observed.ref && $0.team != player.team } && observed.itemsKnown }.count,
                        knownLevels: observation.participants.filter { observed in match.participants.contains { $0.ref == observed.ref && $0.team != player.team } && observed.level != nil }.count,
                        guide: guide, startedAt: match.startedAt, catalog: catalog, finalSet: finalSet, nextPurchase: observation.nextPurchase, now: now, summary: &summary))
                    summary.historicalSnapshots += 1
                }
            } else {
                let context = compositionContext(match, player: player, ownKey: ownKey, champion: champion, loaded: loaded, now: now)
                cases.append(decision(context: context, kind: "controlled_opening", notes: ["Counterfactual level 3 / zero gold / empty inventory / no held augments for every participant. Actual champion composition only.", "Final items, augment choices, kills, level and outcome are excluded. Zero gold is a ranking control, not a claim about ARAM starting gold."],
                    knownInventories: 0, knownLevels: 0, guide: guide, startedAt: match.startedAt, catalog: catalog, finalSet: finalSet, nextPurchase: nil, now: now, summary: &summary))
                summary.controlledOpenings += 1
                limitations.append("No eligible contemporaneous snapshots: opening routes are controlled alternatives, not recovered decisions or purchase-order predictions.")
            }
            if isAligned, let level = player.finalLevel, (1...30).contains(level) {
                var context = compositionContext(match, player: player, ownKey: ownKey, champion: champion, loaded: loaded, now: now)
                context.level = level; context.ownedItemIDs = actualItems; context.heldAugmentIDs = actualAugments
                context.heldSelectionConfirmed = !actualAugments.isEmpty; context.gameTime = max(0, match.durationSeconds ?? 0)
                context.heldAugmentCoverage = actualAugments.isEmpty ? .unknown : .partial
                context.allies = match.participants.filter { $0.team == player.team && $0.ref != player.ref }.map { finalPlayer($0, loaded) }
                context.enemies = match.participants.filter { $0.team != player.team }.map { finalPlayer($0, loaded) }
                cases.append(decision(context: context, kind: "final_state_description", notes: ["Uses recorded final inventories and augment IDs to describe any remaining legal purchases. It cannot evaluate earlier decisions or show that a change would improve the result.", "Current gold is unavailable and set to zero; no spending or timing inference is made."],
                    knownInventories: context.enemies.count, knownLevels: match.participants.filter { $0.team != player.team && $0.finalLevel != nil }.count,
                    guide: guide, startedAt: match.startedAt, catalog: catalog, finalSet: finalSet, nextPurchase: nil, now: now, summary: &summary))
                summary.finalDescriptions += 1
                if !actualAugments.isEmpty {
                    context.ownedItemIDs = []
                    cases.append(decision(context: context, kind: "controlled_final_augments", notes: ["Hypothetical rebuild with empty own inventory, actual final held augments, recorded final level and opponents' final inventories. It is not an opening recommendation or a recoverable historical decision.", "A zero budget is a ranking control. No claim that six purchases were affordable, that items should be sold, or that this rebuild would win. Actual own final equipment is excluded from planner input."],
                        knownInventories: context.enemies.count, knownLevels: match.participants.filter { $0.team != player.team && $0.finalLevel != nil }.count,
                        guide: guide, startedAt: match.startedAt, catalog: catalog, finalSet: finalSet, nextPurchase: nil, now: now, summary: &summary))
                    summary.controlledFinalAugmentRebuilds += 1
                    if let guide, !guide.routes.isEmpty, !guidePredatesMatch(guide, startedAt: match.startedAt) {
                        cases.append(decision(context: context, kind: "retrospective_guided_rebuild", notes: ["Same controlled final-augment rebuild, now adding the later-captured matching-patch guide and its actual sample counts as planner inputs.", "This explicitly uses retrospective aggregate information. It is not a historical prediction, independent guide validation, known affordable purchase route or evidence of a better match outcome."],
                            knownInventories: context.enemies.count, knownLevels: match.participants.filter { $0.team != player.team && $0.finalLevel != nil }.count,
                            guide: guide, startedAt: match.startedAt, catalog: catalog, finalSet: finalSet, nextPurchase: nil, now: now, summary: &summary))
                    }
                }
            }
            results.append(.init(matchID: match.id, champion: champion.name, historicalPatch: match.patch, catalogPatch: catalog.patch,
                patchStatus: isAligned ? "patch_family_matched" : "assumed_current_rules", chronology: match.chronology.kind, skipReason: nil,
                limitations: limitations, actualFinalItems: actualItems.map { namedItem($0, catalog) },
                actualFinalAugments: actualAugments.map { .init(id: $0, name: catalog.augments[$0]?.name ?? "Unknown augment \($0)", known: catalog.augments[$0] != nil) }, cases: cases))
        }
        return .init(schemaVersion: 1, generatedAt: ISO8601DateFormatter().string(from: now), source: dataset.source,
            datasetSHA256: datasetHash, sourceFiles: evidence, summary: summary, limitations: [
                "This evaluates the local deterministic planner. Optional ChatGPT inference, live OCR and in-game integration are not exercised.",
                "No combat simulator, counterfactual match outcome, win probability, causal build quality or ban-safety claim is made.",
                "The implementation was revised after inspecting these cases. This is a discovery/regression dataset, not a held-out evaluation of recommendation quality.",
                "Route legality is checked by the production validator, not by a separate authoritative game client. Unknown unlocks remain excluded.",
                "Final inventory sets do not reveal purchase order, gold, alternatives offered, rerolls, stacks, unchosen augments or what was known earlier.",
                "ID coverage means a source record was found, not that every trigger, transformation, stack, cooldown, coefficient or combat interaction is modeled. Missing conditional state is not inferred from final results.",
                "For historical snapshots and the unguided controls, frozen guides captured after a match (or with uncertain timing) are comparison-only and excluded from planner inputs.",
                "The separately labeled retrospective guided rebuild intentionally adds the later guide and actual route sample counts to the final-augment control. It is excluded from historical decisions and independent guide-agreement metrics. No win-rate fields enter planner inputs.",
                "Patch alignment uses versioned sources and the catalog’s embedded version. Asset files lack independent patch identifiers. Their source URLs and hashes are retained.",
                "Patch-family archives do not establish which within-patch hotfix was active in a particular match. Missing game start times prevent a finer temporal check.",
                "Exact build-set overlap and guide agreement measure similarity only. Low overlap is a review cue; agreement does not establish a better build."
            ], matches: results)
    }

    static func championKey(_ participant: HistoryParticipant, _ loaded: HistoryLoadedCatalog) -> String? {
        let explicit = participant.championKey.map(MayhemCatalogDecoder.normalizeChampionKey)
        let numeric = participant.championID.flatMap { loaded.numericChampions[$0] }
        if let explicit, let numeric, explicit != numeric { return nil }
        guard let key = explicit ?? numeric, loaded.catalog.champions[key] != nil else { return nil }
        return key
    }
    static func compositionContext(_ match: HistoryMatch, player: HistoryParticipant, ownKey: String, champion: MayhemChampion, loaded: HistoryLoadedCatalog, now: Date) -> MayhemContext {
        func roster(_ entry: HistoryParticipant) -> MayhemPlayer { let key = championKey(entry, loaded)!; return .init(championKey: key, name: loaded.catalog.champions[key]!.name, level: 3) }
        var context = MayhemContext(championKey: ownKey, championName: champion.name, level: 3,
            allies: match.participants.filter { $0.team == player.team && $0.ref != player.ref }.map(roster),
            enemies: match.participants.filter { $0.team != player.team }.map(roster), heldSelectionConfirmed: true, patch: loaded.catalog.patch, capturedAt: now)
        context.heldAugmentCoverage = .complete // The controlled opening explicitly starts with no augments.
        return context
    }
    static func observedContext(_ match: HistoryMatch, player: HistoryParticipant, ownKey: String, champion: MayhemChampion, loaded: HistoryLoadedCatalog, observation: HistoryObservation, now: Date) throws -> MayhemContext {
        guard observation.timeSeconds.isFinite, observation.timeSeconds >= 0, observation.timeSeconds <= 86_400,
              (1...30).contains(observation.player.level), observation.player.gold.isFinite, (0...100_000).contains(observation.player.gold),
              observation.player.items.count <= 7, observation.player.heldAugments.count <= 12,
              Set(observation.participants.map(\.ref)).count == observation.participants.count,
              observation.participants.allSatisfy({ entry in entry.items.count <= 7 && entry.items.allSatisfy { $0 >= 0 }
                  && (entry.level.map { (1...30).contains($0) } ?? true)
                  && (entry.kills.map { (0...10_000).contains($0) } ?? true) }),
              observation.participants.allSatisfy({ entry in match.participants.contains { $0.ref == entry.ref } }) else { throw HistoryEvaluationError.invalid("Invalid observed state for \(match.id)") }
        var context = compositionContext(match, player: player, ownKey: ownKey, champion: champion, loaded: loaded, now: now)
        context.level = observation.player.level; context.gold = observation.player.gold; context.gameTime = observation.timeSeconds
        context.ownedItemIDs = observation.player.items.filter { $0 > 0 }
        context.heldSelectionConfirmed = observation.player.heldAugmentsKnown
        context.heldAugmentCoverage = observation.player.heldAugmentsKnown ? .complete : .unknown
        context.heldAugmentIDs = observation.player.heldAugmentsKnown ? observation.player.heldAugments.filter { $0 > 0 } : []
        func roster(_ participant: HistoryParticipant) -> MayhemPlayer {
            let entry = observation.participants.first { $0.ref == participant.ref }, key = championKey(participant, loaded)!
            return .init(championKey: key, name: loaded.catalog.champions[key]!.name,
                level: entry?.level ?? 1, items: entry?.itemsKnown == true ? entry!.items.filter { $0 > 0 } : [], kills: entry?.kills)
        }
        context.allies = match.participants.filter { $0.team == player.team && $0.ref != player.ref }.map(roster)
        context.enemies = match.participants.filter { $0.team != player.team }.map(roster)
        return context
    }
    private static func finalPlayer(_ participant: HistoryParticipant, _ loaded: HistoryLoadedCatalog) -> MayhemPlayer {
        let key = championKey(participant, loaded)!
        return .init(championKey: key, name: loaded.catalog.champions[key]!.name, level: participant.finalLevel ?? 1,
                     items: participant.finalItems.filter { $0 > 0 }, kills: participant.finalKills)
    }
    static func namedItem(_ id: Int, _ catalog: MayhemCatalog) -> HistoryNamedID { .init(id: id, name: catalog.items[id]?.name ?? "Unknown item \(id)", known: catalog.items[id] != nil) }
    private static func date(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: value) { return date }
        parser.formatOptions.insert(.withFractionalSeconds); return parser.date(from: value)
    }
    private static func guidePredatesMatch(_ guide: HistoryLoadedGuide, startedAt: String?) -> Bool {
        date(guide.spec.capturedAt).flatMap { captured in startedAt.flatMap(date).map { captured <= $0 } } ?? false
    }
    private static func decision(context: MayhemContext, kind: String, notes: [String], knownInventories: Int, knownLevels: Int,
                                 guide: HistoryLoadedGuide?, startedAt: String?, catalog: MayhemCatalog, finalSet: Set<Int>, nextPurchase: HistoryNextPurchase?, now: Date, summary: inout HistoryEvaluationSummary) -> HistoryDecisionCase {
        let before = guide.map { guidePredatesMatch($0, startedAt: startedAt) } ?? false
        let retrospective = kind == "retrospective_guided_rebuild"
        let usedGuide = before || retrospective
        let candidates = usedGuide ? guide?.routes ?? [] : []
        let sampleCounts = usedGuide ? guide?.routeSampleCounts ?? [:] : [:]
        let analysis = MayhemCoachEngine.analyze(context: context, catalog: catalog, routeCandidates: candidates, routeSampleCounts: sampleCounts, now: now)
        let routes: [HistoryEvaluatedRoute] = analysis.itemRoutes.map { route in
            let legal = MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs, context: context, catalog: catalog, now: now)
            if retrospective {
                summary.retrospectiveRoutesChecked += 1; if legal { summary.retrospectiveRoutesPassingLegality += 1 }
            } else { summary.routesChecked += 1; if legal { summary.routesPassingLegality += 1 } }
            return .init(concept: route.buildConcept ?? route.title, items: route.itemIDs.map { namedItem($0, catalog) }, legal: legal,
                explanation: route.reasons.joined(separator: " "), tradeoffs: route.tradeoffs,
                actualFinalSetIntersection: route.itemIDs.filter(finalSet.contains), finalSetOverlapDenominator: finalSet.count)
        }
        let reference: HistoryReferenceComparison? = guide.map { guide in
            let first = guide.routes.first ?? [], remaining = first.filter { !context.ownedItemIDs.contains($0) }
            return .init(patch: guide.spec.patch, sourceURL: guide.spec.sourceURL, capturedAt: guide.spec.capturedAt, usedAsPlannerInput: usedGuide,
                reason: retrospective ? "Retrospective guide-enabled rebuild: later/unknown-timing guide and actual sample counts are explicitly supplied. Agreement with this input is not independent or historical evidence." : (before ? "Frozen reference predates the match; included as an ordered input prior, so agreement is not independent." : "Reference postdates the match or timing is unknown; comparison only, excluded from all planner inputs."),
                firstRoute: first.map { namedItem($0, catalog) }, firstRouteLegalFromSnapshot: !remaining.isEmpty && MayhemCoachEngine.validateRoute(itemIDs: remaining, context: context, catalog: catalog, now: now),
                topChoiceMatches: routes.first?.items.first.map { $0.id == remaining.first }, topRouteSetIntersection: routes.first?.items.map(\.id).filter(Set(first).contains) ?? [],
                inputRouteSampleCounts: candidates.compactMap { ids in sampleCounts[ids].map { .init(itemIDs: ids, samples: $0) } })
        }
        let observed = nextPurchase.flatMap { $0.timeSeconds > context.gameTime && $0.timeSeconds.isFinite && $0.itemID > 0 ? $0 : nil }
        let matches = observed.flatMap { purchase in routes.first?.items.first.map { $0.id == purchase.itemID } }
        if retrospective {
            summary.retrospectiveGuidedRebuilds += 1
            if !routes.isEmpty { summary.retrospectiveGuidedRebuildsWithRoutes += 1 }
            if reference?.topChoiceMatches == true { summary.retrospectiveGuideFirstItemAgreements += 1 }
        } else if kind != "final_state_description" {
            summary.decisionCases += 1; if !routes.isEmpty { summary.decisionCasesWithRoutes += 1 }
            if observed != nil { summary.nextPurchasesObserved += 1; if matches == true { summary.nextPurchasesMatchingTopChoice += 1 } }
            if let reference, reference.topChoiceMatches != nil {
                summary.guideReferenceCases += 1
                if !reference.usedAsPlannerInput { summary.independentGuideReferenceCases += 1 }
                if reference.topChoiceMatches == true { summary.guideFirstItemAgreements += 1 }
            }
        }
        var flags: [String] = []
        if routes.contains(where: { !$0.legal }) { flags.append("Planner emitted a route rejected by its validator.") }
        if routes.isEmpty && kind != "final_state_description" { flags.append("No route despite a decision case; inspect missing mechanics or eligibility.") }
        if let top = routes.first, top.actualFinalSetIntersection.isEmpty && !finalSet.isEmpty && kind != "final_state_description" { flags.append("Top path shares no completed item with the recorded final set. Review build identity; divergence alone is not proof of an error.") }
        if let top = routes.first?.items.first, reference?.topChoiceMatches == false { flags.append("First suggestion \(top.name) differs from the frozen guide. Inspect the contextual reason, especially without an input guide.") }
        return .init(kind: kind, timeSeconds: context.gameTime, inputNotes: notes, inputOwnedItems: context.ownedItemIDs, inputHeldAugments: context.heldAugmentIDs,
            knownOpponentInventories: knownInventories, knownOpponentLevels: knownLevels, engineConfidence: analysis.confidence, warnings: analysis.warnings,
            routes: routes, reference: reference, observedNextPurchase: observed, nextPurchaseMatches: matches, reviewFlags: flags)
    }
}
