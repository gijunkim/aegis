import Foundation

extension MayhemHistoryEvaluator {
    static func markdown(_ report: HistoryEvaluationReport) -> String {
        let s = report.summary
        var lines = ["# Offline match evaluation", "", "Generated: \(report.generatedAt). Source: [\(report.source.label)](\(report.source.url)).", "",
            "This runs the app's local planner against recorded champion compositions and, separately, the recorded final state. Similarity to a player's build or a guide is not a measure of winning or decision quality.", "",
            "| Measure | Result |", "|---|---:|",
            "| Input / evaluated / skipped matches | \(s.inputMatches) / \(s.evaluatedMatches) / \(s.skippedMatches) |",
            "| Historical patch family matched / current-rules controls | \(s.patchMatchedMatches) / \(s.assumedCurrentPatchMatches) |",
            "| Contemporaneous decision snapshots | \(s.historicalSnapshots) |",
            "| Controlled composition openings | \(s.controlledOpenings) |",
            "| Hypothetical rebuilds with recorded final augments | \(s.controlledFinalAugmentRebuilds) |",
            "| Final-state descriptions | \(s.finalDescriptions) |",
            "| Decision cases producing at least one route | \(s.decisionCasesWithRoutes) / \(s.decisionCases) |",
            "| Routes accepted by production legality validator | \(s.routesPassingLegality) / \(s.routesChecked) |",
            "| Independently observed next purchases / matching first suggestion | \(s.nextPurchasesObserved) / \(s.nextPurchasesMatchingTopChoice) |",
            "| First-item guide agreement / comparable decision cases | \(s.guideFirstItemAgreements) / \(s.guideReferenceCases) |",
            "| Guide references excluded from planner inputs | \(s.independentGuideReferenceCases) / \(s.guideReferenceCases) |",
            "| Recorded final item IDs mapped to source records | \(s.finalEquipmentIDsKnown) / \(s.finalEquipmentIDsTotal) |",
            "| Recorded final augment IDs mapped to named source records | \(s.finalAugmentIDsKnown) / \(s.finalAugmentIDsTotal) |", "",
            "## Composition-only comparisons", "",
            "For records without a timeline, the planner receives the actual champion composition but controlled level 3, zero gold, empty inventories and no held augments. Final build information appears only in the comparison column. This is not a reconstructed opening or a recommendation of zero starting gold.", "",
            "| Match / champion / patch | First planned path | Actual final inventory | Exact overlap / known completed items |", "|---|---|---|---:|"]
        for match in report.matches {
            let first = match.cases.first { $0.kind == "controlled_opening" }
            guard first != nil || match.skipReason != nil else { continue }
            let route = first?.routes.first
            let items = route?.items.map(\.name).joined(separator: " → ") ?? (match.skipReason ?? "No route")
            lines.append("| \(escape(match.matchID)) · \(escape(match.champion ?? "Unknown")) · \(match.catalogPatch ?? "unavailable")\(match.patchStatus == "assumed_current_rules" ? " (control)" : "") | \(escape(items)) | \(escape(match.actualFinalItems.map(\.name).joined(separator: ", "))) | \(route?.actualFinalSetIntersection.count ?? 0) / \(route?.finalSetOverlapDenominator ?? 0) |")
        }
        if s.historicalSnapshots > 0 {
            lines += ["", "## Contemporaneous observed decisions", "", "Only explicitly observed inventory, held augments, levels, gold and kills enter these cases. Missing opponent level is represented by a neutral placeholder of 1 and reported as unknown; final state is excluded.", "",
                "| Match / champion | Time | First path | Independently observed next purchase |", "|---|---:|---|---|"]
            for match in report.matches {
                for row in match.cases where row.kind == "historical_snapshot" {
                    lines.append("| \(escape(match.matchID)) · \(escape(match.champion ?? "Unknown")) | \(Int(row.timeSeconds))s | \(escape(row.routes.first?.items.map(\.name).joined(separator: " → ") ?? "No route")) | \(row.observedNextPurchase.map { String($0.itemID) } ?? "unavailable") |")
                }
            }
        }
        lines += ["", "## Hypothetical rebuilds using final augments", "", "These cases use the recorded final augments, final level and opponents' final items, but remove the player's actual equipment. They reveal the model's build direction under those stated conditions; they do not establish an affordable alternative, an earlier decision or a better match result.", "",
                  "| Champion | Recorded augments | Planned path from empty inventory | Exact overlap with final equipment |", "|---|---|---|---:|"]
        for match in report.matches {
            guard let row = match.cases.first(where: { $0.kind == "controlled_final_augments" }), let route = row.routes.first else { continue }
            lines.append("| \(escape(match.champion ?? "Unknown")) | \(escape(match.actualFinalAugments.map(\.name).joined(separator: ", "))) | \(escape(route.items.map(\.name).joined(separator: " → "))) | \(route.actualFinalSetIntersection.count) / \(route.finalSetOverlapDenominator) |")
        }
        lines += ["", "## Separate retrospective guided rebuilds", "",
            "These runs use the same final-augment conditions as above, then deliberately add the later-captured matching-patch guide and its recorded route sample counts. They test the guide-enabled app behavior with real held augments. They are excluded from historical decision counts and independent guide-agreement measurements.", "",
            "Available matching guide cases: \(s.retrospectiveGuidedRebuilds). Cases producing routes: \(s.retrospectiveGuidedRebuildsWithRoutes). Production-validator legality: \(s.retrospectiveRoutesPassingLegality)/\(s.retrospectiveRoutesChecked). First-item agreement with the supplied guide: \(s.retrospectiveGuideFirstItemAgreements)/\(s.retrospectiveGuidedRebuilds) (not independent).", "",
            "| Champion | Without later guide | With later guide | Exact final-set overlap with guide |", "|---|---|---|---:|"]
        for match in report.matches {
            let unguided = match.cases.first { $0.kind == "controlled_final_augments" }?.routes.first
            let guided = match.cases.first { $0.kind == "retrospective_guided_rebuild" }?.routes.first
            guard unguided != nil else { continue }
            lines.append("| \(escape(match.champion ?? "Unknown")) | \(escape(unguided?.items.map(\.name).joined(separator: " → ") ?? "No route")) | \(escape(guided?.items.map(\.name).joined(separator: " → ") ?? "No coherent frozen guide available")) | \(guided.map { "\($0.actualFinalSetIntersection.count) / \($0.finalSetOverlapDenominator)" } ?? "unavailable") |")
        }
        lines += ["", "## Cases requiring inspection", "", "The following cues identify disagreements and missing coverage; they are not automated verdicts that the historical player or planner was wrong.", ""]
        var displayed = 0
        for match in report.matches {
            for result in match.cases where result.kind != "final_state_description" && (!result.reviewFlags.isEmpty || displayed < 3) {
                guard displayed < 12 else { continue }; displayed += 1
                lines += ["### \(match.champion ?? "Unknown") · \(match.matchID) · \(result.kind)", "",
                    "Source patch: \(match.historicalPatch ?? "unknown"); catalog: \(match.catalogPatch ?? "unknown") (\(match.patchStatus)).",
                    "", "Plan: " + (result.routes.first?.items.map(\.name).joined(separator: " → ") ?? "No route") + ".", "",
                    "Recorded final augments: " + (match.actualFinalAugments.isEmpty ? "unavailable/empty" : match.actualFinalAugments.map(\.name).joined(separator: ", ")) + ".", ""]
                if let reason = result.routes.first?.explanation { lines += ["Planner reason: \(reason)", ""] }
                if let reference = result.reference {
                    lines += ["Frozen guide: \(reference.firstRoute.map(\.name).joined(separator: " → ")). First-item agreement: \(reference.topChoiceMatches.map { $0 ? "yes" : "no" } ?? "not comparable"). \(reference.reason)", ""]
                } else { lines += ["No same-patch frozen champion guide is available for an independent reference comparison.", ""] }
                for flag in result.reviewFlags { lines.append("- " + flag) }; lines.append("")
            }
        }
        lines += ["## Limits and reproducibility", ""]
        lines += report.limitations.map { "- " + $0 }
        lines += ["", "Dataset SHA-256: `\(report.datasetSHA256)`. Full per-route explanations, exact IDs, input exclusions, guide capture times and source file hashes are in the accompanying JSON.", ""]
        return lines.joined(separator: "\n")
    }
    private static func escape(_ text: String) -> String { text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }
}
