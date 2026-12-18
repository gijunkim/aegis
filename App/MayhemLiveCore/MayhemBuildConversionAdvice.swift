import Foundation

/// Score offers that change stat conversion or equipment-derived stats.
extension MayhemBuildPlanner {
    static func conversionAdvice(augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog,
                                 guides: [[Int]], items: [MayhemItem]) -> (score: Int, reasons: [String], tradeoffs: [String]) {
        guard let conversion = augment.statConversion else {
            return (0, [], ["The conversion's numeric rule is unresolved; source and destination stats are not treated as simultaneous gains."])
        }
        var prospective = context
        prospective.heldAugmentIDs = context.heldSelectionConfirmed ? context.heldAugmentIDs : []
        prospective.heldAugmentIDs.append(augment.id); prospective.heldSelectionConfirmed = true
        guard MayhemStatConversion.active(in: prospective, catalog: catalog) != nil else {
            return (0, [], ["Multiple or unsupported conversions are present; their order and interaction are unknown, so no combined projection is made."])
        }
        let available = Set(items.map(\.id)).union(context.ownedItemIDs)
        let supportedGuides = guides.prefix(50).filter { $0.contains(where: available.contains) }
        var guide = supportedGuides.first ?? []
        var native = profile(context: context, catalog: catalog, guide: guide, applyConversion: false)
        for alternative in supportedGuides.dropFirst() {
            let direction = profile(context: context, catalog: catalog, guide: alternative, applyConversion: false)
            let fit = conversion.direction == .bonusADToAP ? direction.ap : direction.ad
            let currentFit = conversion.direction == .bonusADToAP ? native.ap : native.ad
            if fit > currentFit { native = direction; guide = alternative }
        }
        let targetFit = conversion.direction == .bonusADToAP ? native.ap : native.ad
        let owned = context.ownedItemIDs.compactMap { catalog.items[$0] }
        let rawAD = owned.reduce(0.0) { $0 + stat($1, "FlatPhysicalDamageMod") }
        let rawAP = owned.reduce(0.0) { $0 + stat($1, "FlatMagicDamageMod") }
        let projected = conversion.project(bonusAD: rawAD, abilityPower: rawAP)
        var reasons = ["If chosen, listed owned-item stats project from \(display(rawAD)) bonus AD / \(display(rawAP)) AP to about \(display(projected.bonusAD)) bonus AD / \(display(projected.abilityPower)) AP."]
        var tradeoffs = ["This converts the source stat; it does not simply grant both stats. Base attack damage, damage types and separate item passives are not converted by this calculation."]
        var score = Int((targetFit * 10).rounded())
        let targetStat: MayhemScalingStat = conversion.direction == .bonusADToAP ? .abilityPower : .bonusAD
        let terms = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]?.spellScalings ?? []
        let targetAbilities = Set(terms.filter { $0.stat == targetStat || (targetStat == .bonusAD && $0.stat == .totalAD) }.map(\.ability))
        if !targetAbilities.isEmpty {
            reasons.append("Direct source calculations include destination-stat terms in \(targetAbilities.sorted().joined(separator: ", ")); this does not establish their frequency or overall kit contribution.")
        }
        let losesScaling = owned.filter { item in
            let terms = item.passiveScalingStats ?? []
            return conversion.direction == .bonusADToAP ? terms.contains(.bonusAD) || terms.contains(.totalAD) : terms.contains(.abilityPower)
        }
        if !losesScaling.isEmpty {
            score -= min(6, losesScaling.count * 2)
            tradeoffs.append("Owned \(losesScaling.map(\.name).joined(separator: ", ")) has source-proven passive scaling in the consumed stat; that term loses scaling even though other effects remain.")
            if conversion.direction == .bonusADToAP && losesScaling.contains(where: { $0.passiveScalingStats?.contains(.totalAD) == true }) {
                tradeoffs.append("Total-AD passive terms lose only their bonus-AD contribution; their base-AD contribution remains.")
            }
        }
        if let amp = conversion.destinationAmp, amp > 0 {
            reasons.append("The source-proven destination bonus is \(display(amp * 100))%; it also benefits existing and future destination-stat purchases.")
            if targetFit > 0.5 { score += 3 }
        }
        let nextProfile = profile(context: prospective, catalog: catalog, guide: guide)
        let allowed = Set(items.map(\.id))
        let threat = pressure(context, catalog), synergy = synergies(prospective, catalog)
        let policy = MayhemPurchasePolicy(context: prospective, catalog: catalog)
        let completed = owned.filter(\.isFinishedCore).count
        var pool: [Candidate] = []
        for item in items where policy.permits(item.id, inventory: prospective.ownedItemIDs, completedCores: completed) &&
            nextProfile.acceptsSynergy(item, usesAttackSpeed: synergy.projectedItems[item.id]?.consumesAttackSpeed == true) &&
            MayhemCoachEngine.compatibleRoute(itemIDs: [item.id], context: prospective, catalog: catalog, allowed: allowed) {
            let assessment = candidate(item, profile: nextProfile, pressure: threat, synergy: synergy)
            if assessment.core { pool.append(assessment) }
        }
        pool.sort { $0.offense == $1.offense ? $0.item.id < $1.item.id : $0.offense > $1.offense }
        if !pool.isEmpty {
            reasons.append("A feasible \(nextProfile.concept.lowercased()) direction can use \(pool.prefix(2).map { $0.item.name }.joined(separator: " or ")); source-stat purchases are assessed after conversion.")
            if targetFit > 0.5 { score += 2 }
        }
        if targetFit <= 0.5 {
            score -= 5
            tradeoffs.append("The conversion moves away from the current champion-guide stat direction; a new source-supported scaling or on-hit plan is needed.")
        } else {
            reasons.append("The destination stat fits a source-supported champion/ordered-guide direction; attack and on-hit delivery remain separate considerations.")
            if let first = supportedGuides.first, first != guide { reasons.append("This fit uses an alternate complete guide concept, not the default build with its stat label changed.") }
        }
        if native.attacks { tradeoffs.append("Keep attack speed and useful on-hit effects; an item family's label alone does not determine its value after conversion.") }
        return (score, reasons, tradeoffs)
    }

    static func derivedRuleAdvice(augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog,
                                  guide: [Int], items: [MayhemItem]) -> (score: Int, reasons: [String], tradeoffs: [String]) {
        var prospective = context
        prospective.heldAugmentIDs = context.heldSelectionConfirmed ? context.heldAugmentIDs : []
        prospective.heldAugmentIDs.append(augment.id); prospective.heldSelectionConfirmed = true
        let before = MayhemStatProjection.owned(context: context, catalog: catalog)
        let after = MayhemStatProjection.owned(context: prospective, catalog: catalog)
        let direction = profile(context: context, catalog: catalog, guide: guide)
        let rules = augment.statRules ?? []
        var reasons: [String] = [], tradeoffs = after.notes
        var score = 0
        if augment.attackAPRatio != nil {
            reasons.append("If chosen, listed owned AP contributes about \(display(after.attackPhysicalDamageFromAP)) extra physical damage on an attack. AP is retained; no AD, attack frequency or crit/on-hit duplication is invented.")
            if direction.attacks { score += 3 + min(5, Int(after.attackPhysicalDamageFromAP / 20)) }
            else { tradeoffs.append("This payoff requires attacks; a spell-focused build must actually weave attacks to use it.") }
        }
        if rules.contains(where: { $0.kind == .flatGrant && $0.destination == .abilityHaste }) {
            reasons.append("If chosen, the fixed global grant adds \(display(max(0, after.abilityHaste - before.abilityHaste))) ability haste once; dependent movement-speed grants retain that haste.")
            score += direction.attacks ? 2 : 4
        }
        if rules.contains(where: { $0.kind == .consumeSource }) {
            reasons.append("If chosen, listed owned equipment projects from \(display(before.attackSpeedPercent))% bonus attack speed / \(display(before.abilityHaste)) haste to \(display(after.attackSpeedPercent))% / \(display(after.abilityHaste)) haste. The consumed AS is not counted twice.")
            if direction.attacks { score -= 4; tradeoffs.append("This route relies on attacks/on-hit: consuming equipment AS may reduce delivery frequency. It does not remove on-hit or crit effects, and base/temporary AS is unknown.") }
            if direction.ap >= 0.5 && !direction.attacks { score += 6 }
            else if !direction.attacks && direction.ad > 0 { score += 2 }
            if after.cooldownReductionPercent > before.cooldownReductionPercent {
                reasons.append("A separate \(display(after.cooldownReductionPercent - before.cooldownReductionPercent))% cooldown-reduction grant is retained as CDR, not mislabeled as ability haste.")
            }
        }
        if rules.contains(where: { $0.kind == .grantFromSource }) {
            reasons.append("If chosen, known owned contributions gain \(display(max(0, after.abilityHaste - before.abilityHaste))) ability haste and \(display(max(0, after.movementSpeedFlat - before.movementSpeedFlat))) flat movement speed; the source AP/haste is retained.")
            let gain = max(0, after.abilityHaste - before.abilityHaste) / 15 + max(0, after.movementSpeedFlat - before.movementSpeedFlat) / 12
            score += min(6, Int(gain.rounded()))
            if rules.contains(where: { $0.source == .abilityPower }) && direction.ap >= 0.5 { score += 3 }
        }
        if rules.contains(where: { $0.kind == .perObservedStack }) {
            tradeoffs.append("Takedown stacks are conditional. No future stacks or current unobserved stacks are invented; death loss and rounding require the displayed count.")
        }
        let allowed = Set(items.map(\.id))
        var alternatives: [(item: MayhemItem, gain: Double)] = []
        for item in items where MayhemCoachEngine.compatibleRoute(itemIDs: [item.id], context: context, catalog: catalog, allowed: allowed) {
            let previous = MayhemStatProjection.item(item, context: context, catalog: catalog)
            let next = MayhemStatProjection.item(item, context: prospective, catalog: catalog)
            let gain = max(0, next.abilityHaste - previous.abilityHaste) / 10 + max(0, next.movementSpeedFlat - previous.movementSpeedFlat) / 15 + max(0, next.attackPhysicalDamageFromAP - previous.attackPhysicalDamageFromAP) / 20
            if gain > 0 { alternatives.append((item, gain)) }
        }
        alternatives.sort { $0.gain == $1.gain ? $0.item.id < $1.item.id : $0.gain > $1.gain }
        if let first = alternatives.first {
            reasons.append("The rule gives \(first.item.name) a source-supported stat interaction, but its damage stats, price and triggers must still fit the champion's coherent build.")
            if !direction.attacks || !rules.contains(where: { $0.kind == .consumeSource }) { score += 1 }
        }
        return (score, reasons, Array(Set(tradeoffs)).sorted())
    }
}
