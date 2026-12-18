import Foundation

public struct AugmentAdvice: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var fitLabel: String
    public var reasons: [String]
    public var eligible: Bool
    /// A local ordering weight, never a win rate, probability, or measured power.
    public var score: Int
    public var routeIDs: [String]
}

public struct BuildRoute: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var items: [Item]
    public var reasons: [String]
    public var nextPurchase: String
    public var score: Int
}

public struct Analysis: Codable, Equatable, Sendable {
    public var summary: String
    public var warnings: [String]
    public var confidence: Confidence
    public var augments: [AugmentAdvice]
    public var routes: [BuildRoute]
}

/// An offline, deterministic comparison of user-provided facts. It does not
/// retrieve game rules, know champion kits, estimate win rates, or call an AI.
public enum CoachEngine {
    public static let supportedTags: Set<String> = [
        "attack", "spell", "on-hit", "crit", "attack-speed", "healing", "shield",
        "frontline", "armor", "magic-resist", "anti-heal", "armor-penetration",
        "magic-penetration", "health", "lifesteal", "sustain", "burst", "poke",
        "cc", "tank", "physical-damage", "magic-damage", "damage", "mobility",
        "haste", "mana"
    ]
    private static let synergyTags: Set<String> = [
        "attack", "spell", "on-hit", "crit", "attack-speed", "healing", "shield",
        "frontline", "health", "lifesteal", "sustain", "burst", "poke", "cc",
        "tank", "physical-damage", "magic-damage", "mobility", "haste", "mana"
    ]

    public static func analyze(_ scenario: Scenario) -> Analysis {
        do { try ScenarioDecoder.validate(scenario) }
        catch {
            return Analysis(summary: "Scenario needs correction before comparison.",
                            warnings: [error.localizedDescription], confidence: .low, augments: [], routes: [])
        }
        var warnings = ["Offline scenario exercise. Ordering weights are explanatory heuristics, not win rates or verified optimal builds."]
        switch scenario.freshness {
        case .illustrative:
            warnings.append("Illustrative fixture: item names, costs and effects are examples, not patch-current League facts.")
        case .stale:
            warnings.append("Source marked stale. Refresh the saved facts before relying on this comparison.")
        case .unknown:
            warnings.append("Source freshness is unknown. No live patch verification is performed.")
        case .current:
            warnings.append("Source marked current by the scenario author; this app has not independently verified it.")
        }
        var everyTags = scenario.selfTags
        for player in scenario.allies + scenario.enemies {
            everyTags.append(contentsOf: player.tags)
            everyTags.append(contentsOf: player.visibleItemTags)
        }
        for augment in scenario.heldAugments + scenario.offeredAugments { everyTags.append(contentsOf: augment.tags) }
        for item in scenario.items { everyTags.append(contentsOf: item.tags) }
        let unknown = Set(everyTags.map { $0.lowercased() }).subtracting(supportedTags).sorted()
        if !unknown.isEmpty { warnings.append("Unrecognized mechanics/tags were ignored: \(unknown.joined(separator: ", ")).") }
        if scenario.enemies.isEmpty { warnings.append("No enemy composition was supplied; counterbuilding cannot be assessed.") }
        if scenario.enemies.contains(where: { $0.damage == .unknown }) {
            warnings.append("Some enemy damage types are unknown; no damage type is inferred from champion names.")
        }
        if scenario.selfTags.isEmpty { warnings.append("No player kit tags were supplied; champion-specific fit is unknown.") }
        let noEffects = (scenario.heldAugments + scenario.offeredAugments).filter { $0.effect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.name)
            + scenario.items.filter { $0.effect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.name)
        if !noEffects.isEmpty { warnings.append("Missing effect descriptions: \(Array(Set(noEffects)).sorted().joined(separator: ", ")). Their mechanics are not inferred.") }
        let unmodeled = (scenario.heldAugments + scenario.offeredAugments).filter { known($0.tags).isEmpty }.map(\.name)
            + scenario.items.filter { known($0.tags).isEmpty }.map(\.name)
        if !unmodeled.isEmpty { warnings.append("No supported mechanic tags for: \(Array(Set(unmodeled)).sorted().joined(separator: ", ")). Effect text is displayed but not interpreted as additional rules.") }
        let knownItemIDs = Set(scenario.items.map(\.id) + scenario.items.flatMap { $0.components.map(\.id) })
        let unknownOwned = Set(scenario.ownedItemIDs).subtracting(knownItemIDs).sorted()
        if !unknownOwned.isEmpty { warnings.append("Unknown owned IDs have no cost credit or inferred effects: \(unknownOwned.joined(separator: ", ")).") }

        let routes = buildRoutes(scenario)
        if routes.isEmpty { warnings.append("No legal two-item route can be formed from the supplied catalog and owned-item restrictions.") }
        let heldIDs = Set(scenario.heldAugments.map(\.id))
        let offerCounts = Dictionary(grouping: scenario.offeredAugments, by: \.id).mapValues(\.count)
        let selfTags = known(scenario.selfTags)
        let heldTags = known(scenario.heldAugments.filter { !$0.effect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.flatMap(\.tags))
        var seen = Set<String>()
        var augmentAdvice: [AugmentAdvice] = []
        for augment in scenario.offeredAugments {
            // A repeated ID is one ambiguous option, never two selectable rows.
            guard seen.insert(augment.id).inserted else { continue }
            var reasons: [String] = []
            let eligible = !heldIDs.contains(augment.id) && offerCounts[augment.id] == 1 && scenario.heldAugments.count < 8
            if heldIDs.contains(augment.id) { reasons.append("Already recorded as held; this offer cannot be chosen again in the exercise.") }
            if offerCounts[augment.id, default: 0] > 1 { reasons.append("Duplicate offer ID; correct the scenario before selecting it.") }
            if scenario.heldAugments.count >= 8 { reasons.append("The exercise's held-augment limit has been reached.") }
            let hasEffect = !augment.effect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let tags = hasEffect ? known(augment.tags) : []
            let kitFit = tags.intersection(selfTags).intersection(synergyTags).sorted()
            let heldFit = tags.intersection(heldTags).intersection(synergyTags).sorted()
            var score = 0
            if hasEffect { reasons.append("Provided effect: \(augment.effect)") }
            if !kitFit.isEmpty {
                score += kitFit.count * 3
                reasons.append("Matches the supplied champion kit tags: \(kitFit.joined(separator: ", ")).")
            }
            if !heldFit.isEmpty {
                score += heldFit.count * 4
                reasons.append("Shares tags with explicitly held augments: \(heldFit.joined(separator: ", ")). This is a synergy hypothesis, not a tested interaction.")
            }
            if tags.contains("frontline") && !scenario.allies.isEmpty && !scenario.allies.contains(where: { known($0.tags).contains("frontline") }) {
                score += 2
                reasons.append("None of the supplied allies is tagged frontline; this could fill that stated team need.")
            }
            if tags.contains("anti-heal") && scenario.enemies.contains(where: { known($0.tags + $0.visibleItemTags).intersection(["healing", "lifesteal", "sustain"]).isEmpty == false }) {
                score += 3; reasons.append("The saved enemy composition includes healing or sustain tags.")
            }
            let unknownTags = Set(augment.tags.map { $0.lowercased() }).subtracting(supportedTags)
            if !unknownTags.isEmpty { reasons.append("Unknown tags are excluded from fit: \(unknownTags.sorted().joined(separator: ", ")).") }
            if !hasEffect || tags.isEmpty { reasons.append("Mechanic information is incomplete; no fit is inferred from the name.") }
            if score == 0 && hasEffect && !tags.isEmpty { reasons.append("No supported tag match establishes a preference for this scenario.") }
            let matchingRoutes = routes.filter { route in
                route.items.contains { !known($0.tags).intersection(tags).intersection(synergyTags).isEmpty }
            }.map(\.id)
            if !matchingRoutes.isEmpty { reasons.append("Shares supplied tags with \(matchingRoutes.count) displayed route(s); compare those effects before choosing.") }
            augmentAdvice.append(AugmentAdvice(id: augment.id, name: augment.name,
                fitLabel: !eligible ? "Unavailable" : (score >= 7 ? "Strong tag fit" : (score > 0 ? "Possible tag fit" : "Unclear fit")),
                reasons: reasons, eligible: eligible, score: eligible ? score : -1, routeIDs: matchingRoutes))
        }
        augmentAdvice.sort { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
        if augmentAdvice.contains(where: { !$0.eligible }) { warnings.append("Some offers are ineligible because they are duplicate, already held, or exceed the exercise limit.") }
        let uncertain = scenario.freshness != .current || !unknown.isEmpty || !noEffects.isEmpty || !unmodeled.isEmpty || !unknownOwned.isEmpty
            || scenario.enemies.isEmpty || scenario.selfTags.isEmpty || scenario.enemies.contains(where: { $0.damage == .unknown })
        return Analysis(summary: "\(scenario.champion) · \(scenario.heldAugments.count) explicitly held augment(s) · \(scenario.gold) saved gold. Compare alternatives using the supplied \(scenario.patch) facts.",
                        warnings: warnings, confidence: uncertain ? .low : .medium, augments: augmentAdvice, routes: routes)
    }

    private static func known(_ tags: [String]) -> Set<String> { Set(tags.map { $0.lowercased() }).intersection(supportedTags) }

    private struct RankedItem {
        var item: Item
        var score: Int
        var reasons: [String]
    }

    private static func buildRoutes(_ scenario: Scenario) -> [BuildRoute] {
        let selfTags = known(scenario.selfTags)
        let heldTags = known(scenario.heldAugments.filter { !$0.effect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.flatMap(\.tags))
        let enemyTags = known(scenario.enemies.flatMap { $0.tags + $0.visibleItemTags })
        let physical = scenario.enemies.reduce(0) { $0 + ($1.damage == .physical ? 2 : ($1.damage == .mixed ? 1 : 0)) }
        let magic = scenario.enemies.reduce(0) { $0 + ($1.damage == .magic ? 2 : ($1.damage == .mixed ? 1 : 0)) }
        var ranked: [RankedItem] = []
        for item in scenario.allowedNextItems {
            let tags = known(item.tags)
            var reasons = ["\(item.name): \(item.effect)"]
            var score = 0
            let kit = tags.intersection(selfTags).intersection(synergyTags).sorted()
            let held = tags.intersection(heldTags).intersection(synergyTags).sorted()
            if !kit.isEmpty { score += kit.count * 2; reasons.append("Matches supplied kit tags: \(kit.joined(separator: ", ")).") }
            if !held.isEmpty { score += held.count * 3; reasons.append("Matches held-augment tags: \(held.joined(separator: ", ")).") }
            if tags.contains("armor"), physical > 0 {
                score += physical * 2
                reasons.append("Armor addresses the physical damage listed in the enemy scenario\(physical > magic ? ", which outweighs its listed magic damage" : "").")
            }
            if tags.contains("magic-resist"), magic > 0 {
                score += magic * 2
                reasons.append("Magic resist addresses the magic damage listed in the enemy scenario\(magic > physical ? ", which outweighs its listed physical damage" : "").")
            }
            if tags.contains("anti-heal"), !enemyTags.intersection(["healing", "sustain", "lifesteal"]).isEmpty {
                score += 6; reasons.append("Enemy tags include healing/sustain, making the provided anti-heal effect relevant.")
            }
            if tags.contains("armor-penetration"), enemyTags.contains("armor"), !selfTags.intersection(["attack", "physical-damage"]).isEmpty {
                score += 5; reasons.append("Enemy items are tagged armor and the supplied player kit supports physical attacks.")
            }
            if tags.contains("magic-penetration"), enemyTags.contains("magic-resist"), selfTags.contains("magic-damage") {
                score += 5; reasons.append("Enemy items are tagged magic-resist and the supplied player kit deals magic damage.")
            }
            if tags.contains("frontline"), !scenario.allies.isEmpty,
               !scenario.allies.contains(where: { known($0.tags).contains("frontline") }) {
                score += 2; reasons.append("The supplied ally tags do not include a frontline.")
            }
            if score == 0 { reasons.append("No supported context tag gives this item a preference; its provided effect is shown for comparison.") }
            ranked.append(RankedItem(item: item, score: score, reasons: reasons))
        }
        ranked.sort { $0.score == $1.score ? $0.item.id < $1.item.id : $0.score > $1.score }
        var routes: [BuildRoute] = []
        var seenPairs = Set<String>()
        for first in ranked {
            guard let second = ranked.first(where: {
                $0.item.id != first.item.id &&
                (first.item.exclusiveGroup == nil || first.item.exclusiveGroup != $0.item.exclusiveGroup)
            }) else { continue }
            let pair = [first.item.id, second.item.id].sorted().joined(separator: "+")
            guard seenPairs.insert(pair).inserted else { continue }
            routes.append(BuildRoute(id: "route-\(first.item.id)-\(second.item.id)",
                title: "\(first.item.name) → \(second.item.name)", items: [first.item, second.item],
                reasons: first.reasons + second.reasons + ["This ordering is an offline tag comparison; the two-item route does not assume future gold or future augment rolls."],
                nextPurchase: purchaseAdvice(first.item, scenario: scenario), score: first.score + second.score))
            if routes.count == 3 { break }
        }
        return routes
    }

    private static func purchaseAdvice(_ item: Item, scenario: Scenario) -> String {
        let owned = Set(scenario.ownedItemIDs)
        let credited = item.components.filter { owned.contains($0.id) }.reduce(0) { $0 + $1.cost }
        let remaining = item.cost - credited
        let creditNote = credited > 0 ? " after \(credited) gold of listed owned components" : ""
        if scenario.gold >= remaining {
            return "Can complete \(item.name) for \(remaining) gold\(creditNote); \(scenario.gold - remaining) gold remains. Costs are from this scenario."
        }
        let affordable = item.components.filter { !owned.contains($0.id) && $0.cost <= scenario.gold }
            .sorted { $0.cost == $1.cost ? $0.id < $1.id : $0.cost > $1.cost }
        if let component = affordable.first {
            return "\(item.name) needs \(remaining) gold\(creditNote); short \(remaining - scenario.gold). A listed component, \(component.name), costs \(component.cost) and is affordable, leaving \(scenario.gold - component.cost) gold."
        }
        return "Save for \(item.name): \(remaining) gold needed\(creditNote), \(remaining - scenario.gold) more than the saved balance. No listed unowned component is affordable."
    }
}
