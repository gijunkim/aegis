import Foundation

/// Pure contextual comparisons. The caller supplies current game state and
/// versioned game catalogs. Names never stand in for missing mechanic data.
public enum MayhemCoachEngine {
    /// An equipped build still has a direction after its final purchase.
    public static func equippedBuildSummary(context: MayhemContext, catalog: MayhemCatalog,
                                            curatedSynergyItems: [Int: [Int]] = [:]) -> (concept: String, reason: String)? {
        let ids = buildSlotItemIDs(owned: context.ownedItemIDs, catalog: catalog)
        guard ids.count == 6, ids.allSatisfy({ catalog.items[$0] != nil }) else { return nil }
        let profile = MayhemBuildPlanner.profile(context: context, catalog: catalog, guide: ids)
        let gear = ids.compactMap { catalog.items[$0] }
        let reason: String
        if let conversion = profile.conversion {
            reason = conversion.direction == .bonusADToAP ? "Your bonus AD contributes to AP." : "Your AP contributes to bonus AD."
        } else if let key = gear.first(where: { MayhemDamageProcOffers.hasDamageProc($0) }),
                  let card = context.heldSelectionConfirmed ? context.heldAugmentIDs.compactMap({ catalog.augments[$0] }).first(where: { MayhemDamageProcOffers.itemProcRule($0) != nil }) : nil {
            reason = "\(card.name) works with \(key.name)'s item damage."
        } else {
            func total(_ key: String) -> Double { gear.reduce(0) { $0 + MayhemBuildPlanner.stat($1, key) } }
            let crit = total("FlatCritChanceMod"), ap = total("FlatMagicDamageMod"), ad = total("FlatPhysicalDamageMod")
            if profile.attacks, crit > 0 { reason = "\(Int(min(1, crit) * 100))% crit chance from your items." }
            else if profile.ap > profile.ad, ap > 0 { reason = "\(Int(ap)) listed AP from your items." }
            else if ad > 0 { reason = "\(Int(ad)) listed attack damage from your items." }
            else { reason = "All six finished items are equipped." }
        }
        return (MayhemBuildPlanner.buildConcept(profile: profile, equipment: gear, context: context, catalog: catalog,
                                                curatedSynergyItems: curatedSynergyItems), reason)
    }
    public static func preferredLocalAugmentID(offeredIDs: [Int], advice: [MayhemAugmentAdvice]) -> Int? {
        let offered = Set(offeredIDs)
        let choices = advice.filter { offered.contains($0.id) }
        guard (3...4).contains(offeredIDs.count), offered.count == offeredIDs.count, choices.count == offeredIDs.count,
              Set(choices.map(\.id)) == offered,
              choices.allSatisfy({ $0.isLocallyAssessed }), let highest = choices.map(\.score).max(), highest > 0 else { return nil }
        let best = choices.filter { $0.score == highest }
        return best.count == 1 && best[0].triggerBlocked != true ? best[0].id : nil
    }

    public static func analyze(context: MayhemContext, catalog: MayhemCatalog,
                               routeCandidates: [[Int]] = [], routeSampleCounts: [[Int]: Int] = [:],
                               empiricalItemPickRates: [Int: Double] = [:],
                               curatedSynergyItems: [Int: [Int]] = [:],
                               chooseOneAugmentIDs: Set<Int> = [],
                               preferredFirstItemID: Int? = nil,
                               reusedRoutes: [MayhemItemRoute]? = nil,
                               now: Date = Date()) -> MayhemAnalysis {
        analyzeOfferSets(context: context, catalog: catalog, offerSets: [context.offeredAugmentIDs], routeCandidates: routeCandidates,
                         routeSampleCounts: routeSampleCounts, empiricalItemPickRates: empiricalItemPickRates, curatedSynergyItems: curatedSynergyItems,
                         chooseOneAugmentIDs: chooseOneAugmentIDs, preferredFirstItemID: preferredFirstItemID,
                         reusedRoutes: reusedRoutes, now: now)[0]
    }

    /// Counterfactual offers share the same pre-pick equipment and route. Keep the
    /// full single-offer code path for each hand, including duplicate detection.
    public static func analyzeOfferSets(context base: MayhemContext, catalog: MayhemCatalog, offerSets: [[Int]],
                                        routeCandidates: [[Int]] = [], routeSampleCounts: [[Int]: Int] = [:],
                                        empiricalItemPickRates: [Int: Double] = [:],
                                        curatedSynergyItems: [Int: [Int]] = [:],
                                        chooseOneAugmentIDs: Set<Int> = [],
                                        preferredFirstItemID: Int? = nil,
                                        reusedRoutes: [MayhemItemRoute]? = nil,
                                        now: Date = Date()) -> [MayhemAnalysis] {
        guard !offerSets.isEmpty else { return [] }
        var context = base
        context.offeredAugmentIDs = []
        let invalid = MayhemAnalysis(summary: "Waiting for valid local game state.", warnings: ["Incomplete or invalid state; no recommendation was produced."], augmentAdvice: [], itemRoutes: [], confidence: "Unavailable")
        guard valid(context) else { return Array(repeating: invalid, count: offerSets.count) }
        let age = now.timeIntervalSince(context.capturedAt)
        guard age >= -5, age <= 8 else {
            return Array(repeating: MayhemAnalysis(summary: "Waiting for a fresh game snapshot.", warnings: ["The last snapshot is stale; recommendations are paused."], augmentAdvice: [], itemRoutes: [], confidence: "Unavailable"), count: offerSets.count)
        }
        var warnings: [String] = []
        warnings.append("Item routes use the verified KIWI shop pool. Consumables and purchases requiring unverified unlocks are excluded.")
        if let live = context.patch, let source = catalog.patch, patchFamily(live) != patchFamily(source) {
            return Array(repeating: MayhemAnalysis(summary: "Game data patch mismatch.", warnings: ["Live patch \(live) differs from catalog \(source); recommendations are paused until data matches."], augmentAdvice: [], itemRoutes: [], confidence: "Unavailable"), count: offerSets.count)
        }
        if context.patch == nil || catalog.patch == nil { warnings.append("Patch alignment is unverified; mechanic values may differ from this match.") }
        if !context.heldSelectionConfirmed { warnings.append("Unrecognized or unconfirmed held augments are excluded from synergy reasoning until observed.") }
        let eligible = eligibleItems(context: context, catalog: catalog)
        let guides = purchaseGuides(routeCandidates, sampleCounts: routeSampleCounts, context: context, catalog: catalog,
                                   allowed: Set(eligible.map(\.id)))
        let conversion = MayhemStatConversion.active(in: context, catalog: catalog)
        let derivedOwned = MayhemStatProjection.owned(context: context, catalog: catalog)
        var own = convertingAttackSpeed(converted(ownAffinity(context, catalog: catalog), by: conversion), consumes: derivedOwned.consumesAttackSpeed)
        warnings += derivedOwned.notes
        let destinationSupported: Bool
        if let conversion {
            let profiles = ([[]] + guides.routes).map {
                MayhemBuildPlanner.profile(context: context, catalog: catalog, guide: $0, applyConversion: false)
            }
            destinationSupported = profiles.contains { conversion.direction == .bonusADToAP ? $0.ap > 0.25 : $0.ad > 0.25 }
            if !destinationSupported {
                let destination: MechanicTag = conversion.direction == .bonusADToAP ? .abilityPower : .attackDamage
                own.known.remove(destination); own.inferred.remove(destination)
            }
        } else { destinationSupported = true }
        if own.known.isEmpty && own.inferred.isEmpty { warnings.append("Player kit and item mechanics are incomplete; no champion-specific kit is invented.") }
        let matchup = MayhemBuildPlanner.pressure(context, catalog)
        if context.enemies.isEmpty { warnings.append("Enemy composition is missing; counterbuilding is unavailable.") }
        else { warnings.append("Damage tendencies come from visible item stats and champion classes, not measured combat damage. Check the actual threat.") }
        let unknownHeld = context.heldSelectionConfirmed ? context.heldAugmentIDs.filter { catalog.augments[$0] == nil } : []
        if !unknownHeld.isEmpty { warnings.append("Some held augment mechanics are unavailable and excluded from synergy reasoning.") }
        if context.heldSelectionConfirmed && context.heldAugmentIDs.contains(where: {
            guard let augment = catalog.augments[$0] else { return false }
            return augment.effect.lowercased().contains("convert") && augment.statConversion == nil && (augment.statRules ?? []).isEmpty
        }) {
            warnings.append("A held conversion has an unresolved rate, units or interaction; its numeric transformation is excluded from item projections.")
        }
        var held = convertingAttackSpeed(heldAffinity(context, catalog: catalog), consumes: derivedOwned.consumesAttackSpeed)
        if let conversion, !destinationSupported {
            let destination: MechanicTag = conversion.direction == .bonusADToAP ? .abilityPower : .attackDamage
            held.known.remove(destination); held.inferred.remove(destination)
            warnings.append("The conversion's destination lacks a supported main build direction; generic stat-fit bonuses are suppressed. Isolated spell ratios do not establish a new carry build.")
        }
        if context.heldSelectionConfirmed, conversion == nil,
           !held.all.intersection([.convertsADToAP, .convertsAPToAD]).isEmpty {
            warnings.append("Held conversion rules are incomplete or conflicting; no conversion chain or numeric rate is invented.")
        }
        let routes: [MayhemItemRoute]
        if let reusedRoutes {
            routes = reusedRoutes
        } else {
            routes = MayhemBuildPlanner.routes(context: context, catalog: catalog, threat: matchup, items: eligible, guides: guides.routes,
                routeSampleCounts: guides.sampleCounts, empiricalItemPickRates: empiricalItemPickRates, curatedSynergyItems: curatedSynergyItems,
                chooseOneAugmentIDs: chooseOneAugmentIDs, preferredFirstItemID: preferredFirstItemID)
        }
        if routes.isEmpty { warnings.append("No eligible item route is available from the current catalog.") }

        let owned = Set(context.ownedItemIDs + context.ownedItemIDs.compactMap { catalog.items[$0]?.purchaseFormID })
        let declared = context.buildIntent.effective(in: context, catalog: catalog)
        let live = context.gameTime > 0 || !owned.isEmpty || !context.enemies.isEmpty || context.heldSelectionConfirmed
        return offerSets.map { offers in
            guard offers.count <= 4 else { return invalid }
            var context = base
            context.offeredAugmentIDs = offers
            var advice: [MayhemAugmentAdvice] = []
            let counts = Dictionary(grouping: context.offeredAugmentIDs, by: { $0 }).mapValues(\.count)
            for id in Set(context.offeredAugmentIDs).sorted() {
                let alreadyHeld = context.heldSelectionConfirmed && context.heldAugmentIDs.contains(id)
                let canChoose = !alreadyHeld && counts[id] == 1
                guard let augment = catalog.augments[id] else {
                    advice.append(MayhemAugmentAdvice(id: id, name: "Augment \(id)", fitLabel: "Mechanics unavailable",
                        reasons: ["The offered ID was detected, but its current effect is not in the catalog."],
                        tradeoffs: ["Read the in-game description; no recommendation is inferred from the name or a win rate."],
                        eligible: canChoose, confidence: "Low", score: -1, mechanicsAssessed: false))
                    continue
                }
                let rawFacts = mechanics(tags: augment.tags, evidence: augment.evidence, effect: augment.effect)
                let boundEffect = augment.requiresAbilityBinding == true
                let isConversion = !boundEffect && (augment.statConversion != nil || !rawFacts.all.intersection([.convertsADToAP, .convertsAPToAD]).isEmpty)
                let isDerivedRule = !boundEffect && (!(augment.statRules ?? []).isEmpty || augment.attackAPRatio != nil)
                let equipmentFit = MayhemEquipmentOffers.assess(augment, context: context, catalog: catalog)
                let unresolvedStatConversion = !boundEffect && !isDerivedRule && !isConversion && equipmentFit == nil && augment.effect.lowercased().contains("convert")
                let contextualFit: MayhemOfferAssessment?
                if let blocked = MayhemContextualOffers.conversionBlock(augment, active: conversion) {
                    contextualFit = blocked
                } else if isConversion || isDerivedRule || unresolvedStatConversion {
                    contextualFit = nil
                } else {
                    let plan = routes.first?.itemIDs ?? []
                    contextualFit = equipmentFit ?? MayhemOfferPrerequisites.assess(augment, context: context, catalog: catalog, plan: plan)
                        ?? MayhemUltimateDefense.assess(augment: augment, context: context, catalog: catalog)
                        ?? MayhemDamageProcOffers.assess(augment, context: context, catalog: catalog)
                        ?? MayhemContextualOffers.assess(augment: augment, context: context, catalog: catalog, plannedItemIDs: plan)
                }
                let specialized = isConversion || isDerivedRule || unresolvedStatConversion || contextualFit != nil
                let facts = specialized ? rawFacts : convertingAttackSpeed(converted(rawFacts, by: conversion), consumes: derivedOwned.consumesAttackSpeed)
                let conversionUnmodeled = unresolvedStatConversion || (isConversion && augment.statConversion == nil)
                let locallyAssessed = !conversionUnmodeled && (contextualFit?.assessed
                    ?? (!facts.all.isEmpty || augment.statConversion != nil || isDerivedRule || augment.linkedItemIDs?.isEmpty == false))
                var reasons: [String] = []; var tradeoffs: [String] = []; var score = 0
                if !augment.effect.isEmpty { reasons.append("Effect: \(augment.effect)") }
                if !canChoose {
                    reasons.append(alreadyHeld ? "Already confirmed as held; verify the detected offer." : "Duplicate detected offer; waiting for a stable reading.")
                }
                let knownFit = facts.known.intersection(own.known)
                let inferredFit = facts.all.intersection(own.all).subtracting(knownFit)
                if !specialized, !knownFit.isEmpty { score += knownFit.count * 4; reasons.append("Matches your visible item/mechanic profile: \(labels(knownFit)).") }
                if !specialized, !inferredFit.isEmpty { score += inferredFit.count; reasons.append("Possible fit from class or effect-text signals: \(labels(inferredFit)); this is an inference.") }
                let heldFit = facts.all.intersection(held.all)
                var heldFitScore = 0
                if !specialized, !heldFit.isEmpty {
                    let direct = facts.known.intersection(held.known)
                    heldFitScore = direct.count * 4 + heldFit.subtracting(direct).count * 2
                    score += heldFitScore
                    reasons.append("Shares mechanics with your confirmed held augments: \(labels(heldFit)).")
                    tradeoffs.append("Shared mechanics suggest synergy; they do not prove that the effects stack or multiply.")
                }
                if let blocked = contextualFit, blocked.triggerBlocked == true {
                    score = blocked.score
                    reasons += blocked.reasons
                    tradeoffs += blocked.tradeoffs
                } else if isConversion, canChoose {
                    let counterfactual = MayhemBuildPlanner.conversionAdvice(augment: augment, context: context,
                        catalog: catalog, guides: guides.routes, items: eligible)
                    score += counterfactual.score; reasons += counterfactual.reasons; tradeoffs += counterfactual.tradeoffs
                } else if isDerivedRule, canChoose {
                    let prospective = MayhemBuildPlanner.derivedRuleAdvice(augment: augment, context: context,
                        catalog: catalog, guide: guides.routes.first ?? [], items: eligible)
                    score += prospective.score; reasons += prospective.reasons; tradeoffs += prospective.tradeoffs
                } else if unresolvedStatConversion {
                    tradeoffs.append("This conversion's rate, units or interaction are unresolved; neither a numeric projection nor simultaneous source/destination fit is invented.")
                } else if let contextualFit {
                    score += contextualFit.score; reasons += contextualFit.reasons; tradeoffs += contextualFit.tradeoffs
                } else if !isConversion, conversion != nil, rawFacts.all != facts.all {
                    reasons.append("Stat-grant fit is evaluated after your confirmed conversion; source and destination stats are not counted twice.")
                }
                var itemFit = 0
                if contextualFit == nil, canChoose, let ids = augment.linkedItemIDs, !ids.isEmpty {
                    if !owned.isDisjoint(with: ids) {
                        itemFit = 5
                        reasons.append("You already own equipment named by this augment.")
                    } else if let planned = routes.first?.itemIDs.first(where: ids.contains), let item = catalog.items[planned] {
                        score += 2
                        reasons.append("Your planned \(item.name) would enable this effect.")
                    } else {
                        tradeoffs.append("Its item-specific effect requires a different purchase or an upgrade you do not yet own.")
                    }
                }
                if canChoose, contextualFit?.triggerBlocked != true,
                   let curated = curatedSynergyItems[id], !curated.isEmpty {
                    let ownedMatches = curated.filter(owned.contains)
                    if !ownedMatches.isEmpty {
                        itemFit = max(itemFit, min(6, Set(ownedMatches).count * 3))
                        let names = ownedMatches.prefix(2).compactMap { catalog.items[$0]?.name }.joined(separator: " and ")
                        if !names.isEmpty {
                            reasons.append("Pairs directly with your owned \(names).")
                        }
                    }
                }
                score += itemFit
                let beforeComposition = score
                let enemyTanks = context.enemies.filter { enemy in
                    let classes = catalog.champions[enemy.championKey]?.tags ?? []
                    return classes.contains(.tank)
                }.count
                if contextualFit == nil, enemyTanks >= 2,
                   !facts.all.intersection([.armorPenetration, .magicPenetration]).isEmpty {
                    score += 2
                    reasons.append("Enemy team has \(enemyTanks) tanks — shred/penetration value is elevated.")
                }
                if contextualFit == nil, facts.all.contains(.antiHeal), matchup.healingThreat > 0 {
                    score += facts.known.contains(.antiHeal) ? 4 : 2
                    reasons.append("Enemy kits or items suggest combat healing that anti-heal can reduce.")
                }
                if contextualFit == nil, locallyAssessed, let counter = matchup.spikes.counter(augment) {
                    // Reuse the strongest counter signal, including when the
                    // enemy's role and inventory support the very same read.
                    score = max(score, beforeComposition + counter.points)
                    reasons.append(counter.reason)
                }
                if contextualFit == nil, !context.allies.isEmpty, lacksFrontline(context, catalog: catalog), !facts.all.intersection([.health, .armor, .magicResist, .frontline]).isEmpty {
                    score += 1; reasons.append("No ally is classified Tank in the source roster; durability could help fill that role (class-based inference).")
                }
                if !locallyAssessed && contextualFit == nil { tradeoffs.append("Effect mechanics are missing or unrecognized; compare the in-game description manually.") }
                if !facts.inferred.isEmpty { tradeoffs.append("Text-derived tags can miss triggers, conversions, restrictions and exceptions.") }
                if facts.all.contains(.convertsADToAP) { tradeoffs.append("This converts bonus attack damage into ability power; it does not simply grant both stats. Reassess your build's scaling.") }
                if facts.all.contains(.convertsAPToAD) { tradeoffs.append("This converts ability power into attack damage; it does not simply grant both stats. Reassess your build's scaling.") }
                if augment.effect.contains("[unknown") { tradeoffs.append("Some source formulas or live values are unresolved and explicitly marked unknown.") }
                let compositionFit = score - beforeComposition
                var intentFit: Int?
                if declared != .auto, canChoose, contextualFit?.triggerBlocked != true {
                    let adjustment = MayhemAugmentSemantics.adjustment(for: augment, intent: declared, live: live)
                    intentFit = adjustment
                    if adjustment > 0 { reasons.append("ON PLAN · \(declared.title)") }
                    score += adjustment
                }
                if score == 0 { tradeoffs.append("No supported contextual signal favors this option; a neutral comparison is not a claim that it is weak.") }
                advice.append(MayhemAugmentAdvice(id: id, name: augment.name,
                    fitLabel: !canChoose ? "Verify offer" : (contextualFit?.label ?? (!locallyAssessed ? "Needs review" : (score >= 6 ? "Contextual fit" : (score > 0 ? "Possible fit" : "No clear preference")))),
                    reasons: reasons, tradeoffs: tradeoffs, eligible: canChoose,
                    confidence: facts.inferred.isEmpty && !facts.known.isEmpty ? "Moderate" : "Low", score: canChoose ? score : -1,
                    mechanicsAssessed: locallyAssessed, triggerBlocked: contextualFit?.triggerBlocked,
                    ownedItemFitScore: itemFit > 0 ? itemFit : nil,
                    heldFitScore: heldFitScore > 0 ? heldFitScore : nil,
                    compositionFitScore: compositionFit > 0 ? compositionFit : nil, intentFitScore: intentFit))
            }
            advice.sort { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
            return MayhemAnalysis(summary: "\(context.championName) · \(Int(context.gold)) gold · \(context.heldSelectionConfirmed ? context.heldAugmentIDs.count : 0) confirmed held augment(s)",
                warnings: warnings, augmentAdvice: advice, itemRoutes: routes,
                confidence: warnings.isEmpty ? "Moderate" : "Limited")
        }
    }

    /// Resolve a guide's equipped item to the verified purchase or the form
    /// already in inventory. Keep source order and do not double-count cohorts
    /// when two guide rows describe the same purchases.
    public static func purchaseGuides(_ routes: [[Int]], sampleCounts: [[Int]: Int], context: MayhemContext,
                                      catalog: MayhemCatalog) -> (routes: [[Int]], sampleCounts: [[Int]: Int]) {
        purchaseGuides(routes, sampleCounts: sampleCounts, context: context, catalog: catalog,
                       allowed: Set(allowedItemIDs(context: context, catalog: catalog)))
    }

    private static func purchaseGuides(_ routes: [[Int]], sampleCounts: [[Int]: Int], context: MayhemContext,
                                       catalog: MayhemCatalog, allowed: Set<Int>) -> (routes: [[Int]], sampleCounts: [[Int]: Int]) {
        let owned = Set(context.ownedItemIDs)
        var evolvedByPurchase: [Int: Int] = [:]
        for id in context.ownedItemIDs {
            if let purchase = catalog.items[id]?.purchaseFormID { evolvedByPurchase[purchase] = id }
        }
        var normalized: [[Int]] = [], counts: [[Int]: Int] = [:]
        for route in routes.prefix(50) {
            var mapped: [Int] = []
            for id in route.prefix(6) {
                let purchase = catalog.items[id]?.purchaseFormID
                let resolved = evolvedByPurchase[purchase ?? id] ?? purchase ?? id
                if purchase != nil && !owned.contains(resolved) && !allowed.contains(resolved) { continue }
                if !mapped.contains(resolved) { mapped.append(resolved) }
            }
            guard !mapped.isEmpty else { continue }
            if !normalized.contains(mapped) { normalized.append(mapped) }
            if let count = sampleCounts[route] { counts[mapped] = max(counts[mapped] ?? 0, count) }
        }
        return (normalized, counts)
    }


    private static func exclusiveGroups(for itemID: Int, catalog: MayhemCatalog) -> Set<String> {
        let item = catalog.items[itemID]
        var groups = item?.allExclusiveGroups ?? []
        if let purchase = item?.purchaseFormID {
            groups.formUnion(catalog.items[purchase]?.allExclusiveGroups ?? [])
        }
        if MayhemItemTaxonomy.tearGroup.ids.contains(itemID) || item?.purchaseFormID.map(MayhemItemTaxonomy.tearGroup.ids.contains) == true {
            groups.insert("Items/ItemGroups/TearItems")
        }
        // A sparse inventory row may omit the shop groups. Team shred and
        // personal penetration can coexist across players, not on one holder.
        if groups.isEmpty {
            let purchase = item?.purchaseFormID ?? itemID
            if MayhemItemTaxonomy.lastWhisperGroup.contains(purchase) {
                groups.insert("Items/ItemGroups/LastWhisper")
            }
            if MayhemItemTaxonomy.voidPenGroup.contains(purchase) {
                groups.insert("Items/ItemGroups/VoidPen")
            }
        }
        return groups
    }

    /// Ultra Hydra allows owning Ravenous, Titanic, and Profane Hydra (plus free
    /// Tiamat components) simultaneously until all three fuse into Ultra Hydra.
    public static func allowsMultiHydra(context: MayhemContext, catalog: MayhemCatalog) -> Bool {
        guard context.heldSelectionConfirmed,
              !context.ownedItemIDs.contains(MayhemItemID.ultraHydra) else { return false }
        return MayhemAugmentSemantics.contains(MayhemAugmentID.ultraHydra, in: context.heldAugmentIDs, catalog: catalog)
    }

    private static func conflicts(_ itemID: Int, with otherID: Int, catalog: MayhemCatalog,
                                  allowMultiHydra: Bool) -> Bool {
        var groups = exclusiveGroups(for: itemID, catalog: catalog)
        guard !groups.isEmpty else { return false }
        var other = exclusiveGroups(for: otherID, catalog: catalog)
        if allowMultiHydra,
           MayhemItemTaxonomy.ultraHydraCleave.contains(itemID),
           MayhemItemTaxonomy.ultraHydraCleave.contains(otherID) {
            groups.remove("Items/ItemGroups/CleaveItems")
            other.remove("Items/ItemGroups/CleaveItems")
        }
        return !groups.isDisjoint(with: other)
    }

    /// Uses the expansive current map catalog, independent of any statistical
    /// three-item route. Ordered guide routes provide coherent build baselines.
    public static func eligibleItems(context: MayhemContext, catalog: MayhemCatalog) -> [MayhemItem] {
        eligibleItems(context: context, catalog: catalog, candidates: catalog.items.values)
    }

    private static func eligibleItems(context: MayhemContext, catalog: MayhemCatalog,
                                      candidates: some Sequence<MayhemItem>) -> [MayhemItem] {
        guard valid(context) else { return [] }
        let multiHydra = allowsMultiHydra(context: context, catalog: catalog)
        let owned = Set(context.ownedItemIDs + context.ownedItemIDs.compactMap { catalog.items[$0]?.purchaseFormID })
        let ownedGroups = context.ownedItemIDs.reduce(into: Set<String>()) {
            $0.formUnion(exclusiveGroups(for: $1, catalog: catalog))
        }
        let champion = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let kit = catalog.champions[champion]
        return candidates.filter { item in
            guard item.id > 0, item.purchasable, item.isMayhemShopVerified, item.isFinished, item.occupiesBuildSlot,
                  (1...100_000).contains(item.totalCost), item.maps.contains(12), !owned.contains(item.id),
                  MayhemPurchasePolicy.permitsForm(item, champion: kit, level: context.level),
                  context.level >= item.minimumLevel,
                  item.requiredChampion.map({ MayhemCatalogDecoder.normalizeChampionKey($0) == champion }) ?? true,
                  !item.effect.isEmpty, (!item.tags.isEmpty && item.evidence != .unknown) ||
                    !MayhemCatalogDecoder.inferredTags(from: item.effect).isEmpty else { return false }
            // Only an overlapping group needs the more expensive component
            // walk. A consumed Tear or boot no longer blocks its own upgrade.
            if ownedGroups.isEmpty { return true }
            let groups = exclusiveGroups(for: item.id, catalog: catalog)
            if groups.isDisjoint(with: ownedGroups) { return true }
            let remaining = remainingInventory(afterBuilding: item, owned: context.ownedItemIDs, catalog: catalog)
            return remaining.allSatisfy { !conflicts(item.id, with: $0, catalog: catalog, allowMultiHydra: multiHydra) }
        }.sorted { $0.id < $1.id }
    }

    public static func allowedItemIDs(context: MayhemContext, catalog: MayhemCatalog) -> [Int] {
        eligibleItems(context: context, catalog: catalog).map(\.id)
    }

    public static func validateRoute(itemIDs: [Int], context: MayhemContext, catalog: MayhemCatalog, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(context.capturedAt)
        guard age >= -5, age <= 8, (1...6).contains(itemIDs.count), Set(itemIDs).count == itemIDs.count else { return false }
        if let live = context.patch, let source = catalog.patch, patchFamily(live) != patchFamily(source) { return false }
        // AI-proposed purchases also pass through here before reaching the overlay.
        guard MayhemPurchasePolicy(context: context, catalog: catalog).permits(itemIDs, context: context, catalog: catalog) else { return false }
        if itemIDs.contains(MayhemItemID.heartsteel), MayhemBuildPlanner.profile(context: context, catalog: catalog, guide: itemIDs).isEnchanter {
            guard context.heldSelectionConfirmed, context.heldAugmentIDs.contains(where: {
                catalog.augments[$0]?.linkedItemIDs?.contains(MayhemItemID.heartsteel) == true
            }) else { return false }
        }
        let requested = itemIDs.compactMap { catalog.items[$0] }
        return compatibleRoute(itemIDs: itemIDs, context: context, catalog: catalog,
            allowed: Set(eligibleItems(context: context, catalog: catalog, candidates: requested).map(\.id)))
    }

    static func compatibleRoute(itemIDs: [Int], context: MayhemContext, catalog: MayhemCatalog, allowed: Set<Int>) -> Bool {
        guard itemIDs.allSatisfy(allowed.contains), Set(itemIDs).count == itemIDs.count else { return false }
        let multiHydra = allowsMultiHydra(context: context, catalog: catalog)
        var inventory = context.ownedItemIDs
        for id in itemIDs {
            guard let item = catalog.items[id],
                  let next = inventoryAfterPurchase(item, inventory: inventory, catalog: catalog,
                                                    allowMultiHydra: multiHydra) else { return false }
            inventory = next
        }
        return true
    }

    /// Check one step from an already valid prefix, after consuming recipe components.
    public static func inventoryAfterPurchase(_ item: MayhemItem, inventory: [Int], catalog: MayhemCatalog,
                                              allowMultiHydra: Bool = false) -> [Int]? {
        let remaining = remainingInventory(afterBuilding: item, owned: inventory, catalog: catalog)
        if remaining.contains(where: { conflicts(item.id, with: $0, catalog: catalog, allowMultiHydra: allowMultiHydra) }) {
            return nil
        }
        let next = remaining + [item.id]
        return next.filter { catalog.items[$0]?.occupiesInventorySlot != false }.count <= 6 ? next : nil
    }

    /// Finished equipment already owned is locked into the plan. Consumables
    /// and trinkets are omitted; unknown inventory records reserve a slot.
    public static func buildSlotItemIDs(owned: [Int], catalog: MayhemCatalog) -> [Int] {
        owned.filter { id in
            guard id != MayhemItemID.shatteredArmguard else { return false }
            guard let item = catalog.items[id] else { return true }
            return item.isFinished && item.occupiesBuildSlot
        }
    }

    /// Keep the AI's ordered future purchases, then plan from the inventory those
    /// purchases leave behind. The combined route must still be legal from now.
    public static func completingRoute(_ prefix: [Int], context: MayhemContext, catalog: MayhemCatalog,
                                       routeCandidates: [[Int]], routeSampleCounts: [[Int]: Int],
                                       empiricalItemPickRates: [Int: Double] = [:],
                                       curatedSynergyItems: [Int: [Int]] = [:], chooseOneAugmentIDs: Set<Int> = []) -> [Int]? {
        let now = Date()
        guard validateRoute(itemIDs: prefix, context: context, catalog: catalog, now: now) else { return nil }
        var projected = context
        for id in prefix {
            guard let item = catalog.items[id] else { return nil }
            let price = completionCost(item: item, owned: projected.ownedItemIDs, catalog: catalog) ?? item.totalCost
            projected.gold = max(0, projected.gold - Double(price))
            projected.ownedItemIDs = remainingInventory(afterBuilding: item, owned: projected.ownedItemIDs, catalog: catalog) + [id]
        }
        guard prefix.count < 6, buildSlotItemIDs(owned: projected.ownedItemIDs, catalog: catalog).count < 6 else { return prefix }
        projected.liveStats = MayhemBuildPlanner.projectedStats(context, inventory: projected.ownedItemIDs, catalog: catalog)
        projected.offeredAugmentIDs = []
        let suffix = analyze(context: projected, catalog: catalog, routeCandidates: routeCandidates,
                             routeSampleCounts: routeSampleCounts, empiricalItemPickRates: empiricalItemPickRates,
                             curatedSynergyItems: curatedSynergyItems, chooseOneAugmentIDs: chooseOneAugmentIDs,
                             now: now).itemRoutes.first?.itemIDs ?? []
        let allowed = Set(allowedItemIDs(context: context, catalog: catalog))
        var route = prefix
        for id in suffix.prefix(6 - prefix.count) {
            let extended = route + [id]
            guard compatibleRoute(itemIDs: extended, context: context, catalog: catalog, allowed: allowed) else { break }
            route = extended
        }
        return route
    }

    /// A six-slot final view, in owned-then-purchase order. Never invent sales.
    public static func projectedBuild(itemIDs: [Int], context: MayhemContext, catalog: MayhemCatalog) -> [Int] {
        guard itemIDs.isEmpty || validateRoute(itemIDs: itemIDs, context: context, catalog: catalog) else {
            return buildSlotItemIDs(owned: context.ownedItemIDs, catalog: catalog)
        }
        var inventory = context.ownedItemIDs
        for id in itemIDs {
            guard let item = catalog.items[id] else { continue }
            inventory = remainingInventory(afterBuilding: item, owned: inventory, catalog: catalog) + [id]
        }
        let final = buildSlotItemIDs(owned: inventory, catalog: catalog)
        return (context.ownedItemIDs + itemIDs).filter { final.contains($0) }.reduce(into: []) { ids, id in
            if !ids.contains(id) { ids.append(id) }
        }
    }

    private struct Affinity {
        var known: Set<MechanicTag> = []
        var inferred: Set<MechanicTag> = []
        var all: Set<MechanicTag> { known.union(inferred) }
    }
    private static func mechanics(tags: [MechanicTag], evidence: MechanicEvidence, effect: String) -> Affinity {
        guard !effect.isEmpty else { return Affinity() }
        let direct = evidence == .source || evidence == .curated ? Set(tags) : []
        let suppliedInference = evidence == .inferred ? Set(tags) : []
        let text = Set(MayhemCatalogDecoder.inferredTags(from: effect))
        return Affinity(known: direct, inferred: text.union(suppliedInference).subtracting(direct))
    }
    private static func ownAffinity(_ context: MayhemContext, catalog: MayhemCatalog) -> Affinity {
        var result = Affinity()
        for id in context.ownedItemIDs {
            guard let item = catalog.items[id] else { continue }
            let facts = mechanics(tags: item.tags, evidence: item.evidence, effect: item.effect)
            result.known.formUnion(facts.known); result.inferred.formUnion(facts.inferred)
        }
        if let champion = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)] {
            let facts = mechanics(tags: champion.tags, evidence: champion.evidence, effect: champion.effect)
            result.known.formUnion(facts.known)
            result.inferred.formUnion(facts.inferred)
            let classes = Set(champion.tags)
            if classes.contains(.mage) { result.inferred.formUnion([.abilityPower, .spell, .haste]) }
            if classes.contains(.marksman) { result.inferred.formUnion([.attack, .attackDamage, .attackSpeed]) }
            if classes.contains(.tank) { result.inferred.formUnion([.health, .armor, .magicResist, .frontline]) }
            if classes.contains(.support) { result.inferred.insert(.haste) }
        }
        return result
    }
    private static func heldAffinity(_ context: MayhemContext, catalog: MayhemCatalog) -> Affinity {
        guard context.heldSelectionConfirmed else { return Affinity() }
        var result = Affinity()
        for id in context.heldAugmentIDs {
            guard let augment = catalog.augments[id] else { continue }
            let facts = mechanics(tags: augment.tags, evidence: augment.evidence, effect: augment.effect)
            result.known.formUnion(facts.known); result.inferred.formUnion(facts.inferred)
        }
        return converted(result, by: MayhemStatConversion.active(in: context, catalog: catalog))
    }
    private static func converted(_ value: Affinity, by conversion: MayhemStatConversion?) -> Affinity {
        guard let conversion else { return value }
        let source: MechanicTag = conversion.direction == .bonusADToAP ? .attackDamage : .abilityPower
        let target: MechanicTag = conversion.direction == .bonusADToAP ? .abilityPower : .attackDamage
        var result = value
        if result.known.remove(source) != nil { result.known.insert(target) }
        if result.inferred.remove(source) != nil { result.inferred.insert(target) }
        // On-hit/attack delivery and physical/magic damage tags are unchanged.
        return result
    }
    private static func convertingAttackSpeed(_ value: Affinity, consumes: Bool) -> Affinity {
        guard consumes else { return value }
        var result = value
        if result.known.remove(.attackSpeed) != nil { result.known.insert(.haste) }
        if result.inferred.remove(.attackSpeed) != nil { result.inferred.insert(.haste) }
        return result
    }
    private static func lacksFrontline(_ context: MayhemContext, catalog: MayhemCatalog) -> Bool {
        !context.allies.contains { player in
            catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(player.championKey)]?.tags.contains(.tank) == true
        }
    }
    public static func completionCost(item: MayhemItem, owned: [Int], catalog: MayhemCatalog) -> Int? {
        guard item.totalCost > 0 else { return nil }
        let credit = applyRecipe(item, owned: owned, catalog: catalog).credit
        return max(0, item.totalCost - credit)
    }

    public static func purchaseAdvice(item: MayhemItem, context: MayhemContext, catalog: MayhemCatalog) -> String {
        guard context.gold.isFinite, context.gold >= 0,
              let remaining = completionCost(item: item, owned: context.ownedItemIDs, catalog: catalog)
        else { return "Price or gold is unavailable." }
        let value = item.totalCost - remaining, gold = Int(min(context.gold, 1_000_000))
        if remaining <= gold { return "Can complete \(item.name) for about \(remaining) gold (catalog recipe; \(value) component credit)." }
        let components = item.componentIDs.compactMap { catalog.items[$0] }.filter { component in
            component.purchasable && component.totalCost > 0 && component.totalCost <= gold &&
                componentIndex(component.id, for: item.id, in: context.ownedItemIDs) == nil
        }
            .sorted { $0.totalCost == $1.totalCost ? $0.id < $1.id : $0.totalCost > $1.totalCost }
        if let component = components.first { return "Need \(remaining) gold to complete; short \(remaining - gold). \(component.name) is a listed component costing \(component.totalCost). Verify the shop price." }
        return "Need about \(remaining) gold to complete; short \(remaining - gold). No listed unowned direct component is affordable."
    }

    /// Components disappear when upgraded. They must not make their upgrade
    /// look incompatible merely because both carry a Tear/Boots/etc. group.
    static func remainingInventory(afterBuilding item: MayhemItem, owned: [Int], catalog: MayhemCatalog) -> [Int] {
        applyRecipe(item, owned: owned, catalog: catalog).remaining
    }

    private static func componentIndex(_ id: Int, for target: Int, in inventory: [Int]) -> Int? {
        // Shattering Seeker’s spends its active, but preserves its full recipe value.
        inventory.firstIndex(of: id) ?? (target == MayhemItemID.zhonyasHourglass && id == MayhemItemID.seekersArmguard ? inventory.firstIndex(of: MayhemItemID.shatteredArmguard) : nil)
    }

    public static func applyRecipe(_ item: MayhemItem, owned: [Int], catalog: MayhemCatalog) -> (remaining: [Int], credit: Int) {
        guard !owned.isEmpty else { return ([], 0) }
        var remaining = owned
        var credit = 0
        func consume(_ id: Int, visited: Set<Int>) {
            guard !remaining.isEmpty, !visited.contains(id) else { return }
            if let index = componentIndex(id, for: item.id, in: remaining) {
                remaining.remove(at: index)
                credit += catalog.items[id]?.totalCost ?? 0
                return
            }
            for child in catalog.items[id]?.componentIDs ?? [] { consume(child, visited: visited.union([id])) }
        }
        for id in item.componentIDs { consume(id, visited: [item.id]) }
        return (remaining, credit)
    }

    private static func valid(_ context: MayhemContext) -> Bool {
        !context.championKey.isEmpty && context.championKey.count <= 100 && !context.championName.isEmpty
            && context.gold.isFinite && (0...1_000_000).contains(context.gold) && (1...100).contains(context.level)
            && context.gameTime.isFinite && (0...100_000).contains(context.gameTime)
            && context.allies.count <= 4 && context.enemies.count <= 5 && context.ownedItemIDs.count <= 20
            && context.heldAugmentIDs.count <= 12 && context.offeredAugmentIDs.count <= 4
    }
    private static func patchFamily(_ value: String) -> String { value.split(separator: ".").prefix(2).joined(separator: ".") }
    private static func labels(_ tags: Set<MechanicTag>) -> String {
        tags.map { $0.rawValue.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).lowercased() }.sorted().joined(separator: ", ")
    }
}
