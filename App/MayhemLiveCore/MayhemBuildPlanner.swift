import Foundation

/// Qualitative route construction, not a damage simulator. Champion identity is
/// supplied by source classes/mechanics and one ordered guide at a time.
public enum MayhemBuildPlanner {
    enum Intent { case balanced, counter }

    static func routes(context: MayhemContext, catalog: MayhemCatalog, threat: Pressure, items: [MayhemItem],
                       guides: [[Int]], routeSampleCounts: [[Int]: Int] = [:],
                       empiricalItemPickRates: [Int: Double] = [:], curatedSynergyItems: [Int: [Int]] = [:], chooseOneAugmentIDs: Set<Int> = [],
                       preferredFirstItemID: Int? = nil) -> [MayhemItemRoute] {
        let team = TeamDamage(context: context, catalog: catalog, pressure: threat)
        let build = MayhemBuildEvidence(context: context, catalog: catalog)
        let policy = MayhemPurchasePolicy(context: context, catalog: catalog, armorTargets: team.armorTargets,
                                          evidence: build)
        let items = policy.excluded.isEmpty ? items : items.filter { !policy.excluded.contains($0.id) }
        let multiHydra = MayhemCoachEngine.allowsMultiHydra(context: context, catalog: catalog)
        // Even with six occupied slots a recipe may consume an owned
        // component. Skip scoring only when no legal first purchase exists.
        if context.ownedItemIDs.count >= 6,
           !items.contains(where: { MayhemCoachEngine.inventoryAfterPurchase($0, inventory: context.ownedItemIDs, catalog: catalog, allowMultiHydra: multiHydra) != nil }) {
            return []
        }
        let allowed = Set(items.map(\.id))
        let hasPopularBoot = empiricalItemPickRates.contains { id, rate in rate >= 10 && catalog.items[id]?.isBoot == true }
        let classes = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]?.tags ?? []
        let primaryTank = classes.first == .tank
        let synergy = synergies(context, catalog, curatedSynergyItems: curatedSynergyItems, chooseOneAugmentIDs: chooseOneAugmentIDs)
        // Guide comparison and both plan intents often evaluate the very same
        // item/profile. Scope reuse to this call so gear, pressure, and priors
        // cannot leak into the next poll. Projected exclusive choices bypass it.
        var assessments: [Int: [(Profile, Candidate)]] = [:]
        func assessment(_ item: MayhemItem, _ direction: Profile, _ projected: Synergies) -> Candidate {
            if projected.redundantAlternatives.isEmpty,
               let hit = assessments[item.id]?.first(where: { $0.0 == direction }) { return hit.1 }
            let value = candidate(item, profile: direction, pressure: threat, synergy: projected, empiricalItemPickRates: empiricalItemPickRates)
            if projected.redundantAlternatives.isEmpty { assessments[item.id, default: []].append((direction, value)) }
            return value
        }
        let marginals = PurchaseMarginals(context: context, catalog: catalog, synergy: synergy)
        let earlyStackingIDs: Set<Int> = MayhemItemTaxonomy.stackingCore.ids
        let rangedPoke = context.enemies.count >= 4 && context.enemies.allSatisfy { enemy in
            let classes = Set(catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(enemy.championKey)]?.tags ?? [])
            return classes.contains(.marksman) ||
                (classes.contains(.mage) && classes.isDisjoint(with: [.fighter, .tank, .assassin]))
        }
        let investment = Investment(owned: context.ownedItemIDs, items: items, catalog: catalog)
        let commitments = investment.commitments
        let componentCredit = investment.componentCredit
        var guideKeys = Set<[Int]>()
        let ownedIDs = Set(context.ownedItemIDs)
        let equipment = context.ownedItemIDs.compactMap { catalog.items[$0] }
        // Armguard has a single finished upgrade with stasis. A committed
        // sixth slot can justify completing it even on a low-AP fighter.
        // Keep every shop, conflict and recipe check in the normal path.
        let lastArmguard = !ownedIDs.isDisjoint(with: MayhemItemTaxonomy.armguards.ids) && equipment.count == context.ownedItemIDs.count &&
            equipment.filter(\.occupiesBuildSlot).count == 6 &&
            equipment.filter { $0.isFinished && $0.occupiesBuildSlot && !MayhemItemTaxonomy.armguards.contains($0.id) }.count == 5
        let investedAP = equipment.reduce(0.0) { $0 + stat($1, "FlatMagicDamageMod") } >= 60 &&
            !equipment.contains { stat($0, "FlatPhysicalDamageMod") > 0 }
        func completesAPRecipe(_ item: MayhemItem) -> Bool {
            componentCredit[item.id, default: 0] >= 800 && stat(item, "FlatMagicDamageMod") > 0 &&
                stat(item, "FlatPhysicalDamageMod") == 0
        }
        let wantsCritPen = policy.deferEdge && ownedIDs.isDisjoint(with: MayhemItemTaxonomy.critPenOrEdge.ids)
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let mana = catalog.champions[key]?.resourceType?.lowercased()
        let declared = build.declared
        let opening = declared.opening(for: key, mana: mana == nil || mana == "" || mana == "mana")
        let sources = opening.isEmpty ? guides : [opening]
        let validGuides = sources.prefix(50).map {
            $0.prefix(6).filter { ownedIDs.contains($0) || !policy.excluded.contains($0) }
        }.filter { guide in
            // A completed opening still identifies the build the player chose.
            // Keep it in the comparison when every purchase in it is already owned.
            let completed = !guide.isEmpty && guide.allSatisfy { ownedIDs.contains($0) && catalog.items[$0] != nil }
            return (completed || guide.contains(where: allowed.contains)) && guideKeys.insert(Array(guide.prefix(3))).inserted
        }
        // A conversion or existing investment may favor another complete guide
        // concept. Compare their projected core, never pool their constituents.
        var rankedGuides: [(guide: [Int], score: Double, index: Int)] = []
        let mostObserved = validGuides.compactMap { routeSampleCounts[$0] }.max() ?? 0
        for (index, guide) in validGuides.enumerated() {
            let direction = profile(context: context, catalog: catalog, guide: guide)
            var value = 0.0
            var inventory = context.ownedItemIDs
            for id in guide.prefix(3) where !policy.excluded.contains(id) || ownedIDs.contains(id) {
                guard let item = catalog.items[id] else { continue }
                let projected = synergy.projected(inventory: inventory, catalog: catalog)
                let assessed = assessment(item, direction, projected)
                value += assessed.offense + assessed.counter * 0.25
                value += min(6, log2(1 + item.empiricalPickRate(in: empiricalItemPickRates)))
                if ownedIDs.contains(id) { value += item.isFinished && !item.isBoot ? 24 : 12 }
                else {
                    let remaining = MayhemCoachEngine.remainingInventory(afterBuilding: item, owned: inventory, catalog: catalog)
                    value -= marginals.capPenalty(item, inventory: inventory, remaining: remaining)
                    if marginals.favorsAttackCrit(direction) {
                        value += marginals.criticalFit(item, before: marginals.critStats(inventory), remaining: remaining)
                    }
                    inventory = remaining + [id]
                }
            }
            // Keep a source's first coherent route in an otherwise neutral
            // comparison. Converted payoffs and owned commitments may beat it.
            if index == 0 { value += direction.conversion == nil ? 12 : 2 }
            if wantsCritPen && MayhemItemTaxonomy.critPenetration.intersects(guide) { value += 12 }
            // Credit a single near-term recipe at most once, before choosing
            // between AP and AD routes. A shared Wand alone is insufficient.
            if investedAP, direction.conversion == nil, direction.carry, !direction.tank,
               let next = guide.first(where: allowed.contains), let item = catalog.items[next],
               completesAPRecipe(item) {
                value += min(24, Double(componentCredit[next, default: 0]) / 50)
            }
            // A small prior for a proven purchase pattern. Cap the adjustment
            // so a verified conversion or committed inventory can still pivot.
            if let count = routeSampleCounts[guide], count > 0, mostObserved > count {
                let sampleRatio = log2(Double(mostObserved) / Double(count))
                value -= empiricalItemPickRates.isEmpty ? min(12, 2 * sampleRatio) : min(18, 3 * sampleRatio)
            }
            rankedGuides.append((guide, value, index))
        }
        rankedGuides.sort { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        var firstGuide = rankedGuides.first?.guide ?? []
        // With only AD openings available, a popular AP attack recipe can
        // establish a hybrid's direction without borrowing any AD guide slots.
        if declared == .auto, investedAP, classes.contains(.marksman), classes.contains(.mage),
           MayhemStatConversion.active(in: context, catalog: catalog) == nil,
           !firstGuide.compactMap({ catalog.items[$0] }).contains(where: completesAPRecipe),
           let finish = items.filter({ completesAPRecipe($0) && stat($0, "PercentAttackSpeedMod") > 0 &&
               $0.empiricalPickRate(in: empiricalItemPickRates) >= 8
           }).max(by: { componentCredit[$0.id, default: 0] < componentCredit[$1.id, default: 0] }) {
            firstGuide = [finish.id]
        }
        let differentGuide = rankedGuides.dropFirst().first { Array($0.guide.prefix(2)) != Array(firstGuide.prefix(2)) }?.guide
        var plans: [([Int], Intent)] = [(firstGuide, .balanced)]
        if let differentGuide { plans.append((differentGuide, .balanced)) }
        if threat.physical + threat.magic > 0 { plans.append((firstGuide, .counter)) }
        var results: [MayhemItemRoute] = [], used = Set<[Int]>()
        for (sourceGuide, intent) in plans {
            let profile = profile(context: context, catalog: catalog, guide: sourceGuide)
            // Keep the AP purchases in a mixed guide when owned gear supersedes its frontline core.
            let guide = profile.pivotedFromTankGuide ? sourceGuide.filter { catalog.items[$0].map(MayhemItemTaxonomy.defensiveItem) == false } : sourceGuide
            let frontlineAttackMatchup = threat.heavyPhysicalAttacks && (!profile.squishyCarry || classes.contains(.tank) ||
                (classes.contains(.fighter) && profile.favorsAP && !profile.marksmanClass))
            let alreadyCovered = context.ownedItemIDs.contains { id in
                guard let item = catalog.items[id], item.isFinished else { return false }
                return threat.coversCarry(item)
            }
            let critCarry = marginals.favorsAttackCrit(profile) && marginals.critStats(context.ownedItemIDs).chance >= 0.5
            let carryCounters = alreadyCovered ? [:] : threat.carryCounters(for: profile, critCarry: critCarry)
            let reset = MayhemStackProtection(context: context, catalog: catalog, profile: profile,
                                              needsMR: threat.needsDedicatedMR)
            // A speculative tank guide on a damage build must not displace
            // hybrid protection with an early pure-resist purchase.
            let dedicatedMR = profile.tank && threat.needsDedicatedMR &&
                (build.intent == .tank || reset != nil || (ownedIDs.isEmpty && classes.contains(.tank)))
            let wounds = WoundsFinish(build: build, pressure: threat, profile: profile, inventory: context.ownedItemIDs)
            let all = items.filter { item in
                if wounds?.includes(item.id) == true { return true }
                if build.readyForEdge && item.id == MayhemItemID.infinityEdge { return true }
                if item.id == MayhemItemID.warmogsArmor && reset != nil { return true }
                if item.id == MayhemItemID.wintersApproach && reset != nil && ownedIDs.contains(MayhemItemID.tearOfTheGoddess) {
                    return true
                }
                if dedicatedMR && MayhemItemTaxonomy.dedicatedMR.contains(item.id) { return true }
                if declared != .auto {
                    if commitments[item.id]?.invested == true { return true }
                    if opening.contains(item.id) { return true }
                    if [.lethality, .bruiser, .drain, .onHit].contains(declared), !marginals.critAttackInvestment, !build.critPayoff,
                       MayhemItemTaxonomy.critCarryCore.contains(item.id) { return false }
                    if declared == .tank && !item.isBoot && !MayhemItemTaxonomy.defensiveItem(item) { return false }
                    // A rare flex route has few champion-wide observations.
                    // Keep legal answers to verified enemy builds available.
                    if MayhemItemTaxonomy.counterFinishes.contains(item.id) {
                        return profile.acceptsSynergy(item)
                    }
                }
                if lastArmguard, item.id == MayhemItemID.zhonyasHourglass, item.componentIDs.contains(MayhemItemID.seekersArmguard),
                   componentCredit[item.id, default: 0] >= 1_200 { return true }
                if carryCounters[item.id] != nil { return profile.acceptsSynergy(item) }
                if multiHydra && MayhemItemTaxonomy.ultraHydraQuest.contains(item.id) { return true }
                if synergy.held.contains(where: { $0.linkedItemIDs?.contains(item.id) == true }) { return true }
                if item.id == MayhemItemID.zhonyasHourglass, !profile.favorsAP, profile.conversion == nil,
                   !guide.contains(item.id), item.empiricalPickRate(in: empiricalItemPickRates) < 1 { return false }
                if commitments[item.id]?.invested != true, item.id != preferredFirstItemID,
                   !empiricalItemPickRates.isEmpty, profile.conversion == nil,
                   item.empiricalPickRate(in: empiricalItemPickRates) < 1, !item.isBoot, !guide.contains(item.id),
                   !synergy.firstLegendary.contains(item.id),
                   team.bonus(item.id, for: profile) == 0,
                   !(profile.armoredImpact && MayhemItemTaxonomy.armoredImpactCore.contains(item.id)),
                   !(profile.butterflies && MayhemItemTaxonomy.butterflyPayoffs.contains(item.id)),
                   !(profile.marksmage && profile.attacks && item.id == MayhemItemID.nashorsTooth),
                   !threat.needsCounter(item, for: profile, empiricalItemPickRates: empiricalItemPickRates) { return false }
                return profile.acceptsSynergy(item, usesAttackSpeed: synergy.projectedItems[item.id]?.consumesAttackSpeed == true)
            }.map { assessment($0, profile, synergy) }
            let owned = MayhemCoachEngine.buildSlotItemIDs(owned: context.ownedItemIDs, catalog: catalog)
                .compactMap { catalog.items[$0] }.map { assessment($0, profile, synergy) }
            // With no priors, five actual damage purchases support spending the last slot on damage too.
            let committedDamageBuild = empiricalItemPickRates.isEmpty && owned.count == 5 && owned.allSatisfy(\.core)
            let policyForRoute = ReactivePolicy(
                context: context, threat: threat, team: team, synergy: synergy, marginals: marginals,
                build: build, wounds: wounds, dedicatedMR: dedicatedMR, opening: opening, profile: profile, guide: guide, intent: intent,
                frontlineAttackMatchup: frontlineAttackMatchup, carryCounters: carryCounters,
                empiricalItemPickRates: empiricalItemPickRates, componentCredit: componentCredit,
                hasPopularBoot: hasPopularBoot, primaryTank: primaryTank, committedDamageBuild: committedDamageBuild)
            var inventory = context.ownedItemIDs
            var path: [Candidate] = []
            var pathScores: [Double] = []
            var movementReasons: [String] = []
            var responses = [Int: String]()
            while path.count < 6 {
                let projected = synergy.projected(inventory: inventory, catalog: catalog)
                let slot = PurchaseStep(owned: owned, path: path, inventory: inventory, projected: projected,
                                        profile: profile, marginals: marginals)
                let protection = reset?.readiness(gear: inventory.compactMap { catalog.items[$0] })
                // Re-evaluate after every projected purchase. A route should only
                // get the urgency bonus once, including when a hybrid covers it.
                let uncovered = !carryCounters.isEmpty && !slot.built.contains { threat.coversCarry($0.item) }
                // Stacking items have a purchase window. Resolve that window before
                // the carry-core filter so an expired item cannot displace legal gear.
                var stackingPriority: [Int: Double] = [:]
                for id in earlyStackingIDs {
                    let credit = componentCredit[id, default: 0]
                    if path.isEmpty && slot.finishedNonBootBuilt == 0 {
                        let linked = synergy.held.contains { $0.linkedItemIDs?.contains(id) == true }
                        if id == MayhemItemID.heartsteel && profile.isEnchanter && !linked { continue }
                        if profile.armoredImpact && !linked && credit < 800 { continue }
                        if !empiricalItemPickRates.isEmpty, empiricalItemPickRates[id, default: 0] < 5,
                           !guide.contains(id), !linked { continue }
                        let sharedWand = id == MayhemItemID.rodOfAges && ownedIDs.contains(MayhemItemID.blastingWand) && !ownedIDs.contains(MayhemItemID.catalystOfAeons) &&
                            credit <= (catalog.items[MayhemItemID.blastingWand]?.totalCost ?? 0) && guide.contains { other in
                                other != id && !ownedIDs.contains(other) && catalog.items[other]?.componentIDs.contains(MayhemItemID.blastingWand) == true
                            }
                        let supported = guide.contains(id) || (credit >= 800 && !sharedWand) || projected.curatedHeldItems[id]?.isEmpty == false || linked
                        if supported && (id != MayhemItemID.heartsteel || !rangedPoke || credit >= 800) {
                            stackingPriority[id] = id == MayhemItemID.heartsteel ? 20 : 18
                        }
                    } else if !(path.isEmpty && slot.finishedNonBootBuilt == 1 && credit >= 800) {
                        stackingPriority[id] = slot.finishedNonBootBuilt >= 2 || context.gameTime >= 720 ? -38 : -22
                    }
                }
                var afterPurchase = [Int: [Int]]()
                var possible = all.filter { item in
                    let id = item.item.id
                    if id == MayhemItemID.warmogsArmor && reset != nil && protection == nil { return false }
                    guard stackingPriority[id, default: 0] >= 0,
                          policy.permits(id, inventory: inventory, completedCores: slot.finishedNonBootBuilt),
                          !path.contains(where: { $0.item.id == id }),
                          let result = MayhemCoachEngine.inventoryAfterPurchase(item.item, inventory: inventory, catalog: catalog, allowMultiHydra: multiHydra)
                    else { return false }
                    afterPurchase[id] = result
                    return true
                }
                if !projected.redundantAlternatives.isEmpty {
                    for index in possible.indices where projected.redundantAlternatives.contains(possible[index].item.id) {
                        possible[index] = candidate(possible[index].item, profile: profile, pressure: threat, synergy: projected, empiricalItemPickRates: empiricalItemPickRates)
                    }
                }
                guard !possible.isEmpty else { break }
                let activeCore = path.allSatisfy(\.boots) ? preferredFirstItemID : nil
                // A streak can open a defensive slot and add 44–54 points.
                // Defer that bonus while building a non-counter core with owned
                // parts, but never disable urgency on the counter being built.
                // A sustained kill lead still calls for an immediate response.
                let building = activeCore.map { componentCredit[$0, default: 0] > 0 && carryCounters[$0] == nil } == true
                let transient = building && threat.hotEnemy != nil && threat.hotEnemy != threat.killLeader &&
                    possible.contains { $0.item.id == activeCore }
                func urgentCounter(_ item: Candidate) -> Bool {
                    guard uncovered, slot.finishedNonBootBuilt > 0 || profile.tank,
                          carryCounters[item.item.id] != nil else { return false }
                    if transient, let activeCore,
                       componentCredit[activeCore, default: 0] >= componentCredit[item.item.id, default: 0] {
                        return false
                    }
                    return true
                }
                // Reserve the first slot only after legality and role checks.
                // Resolve shared components by investment first, then guide and
                // matchup. A stale, unrelated component must not force a pivot.
                let questRush = path.isEmpty && possible.contains { candidate in
                    stackingPriority[candidate.item.id, default: 0] > 0 && synergy.held.contains {
                        $0.linkedItemIDs?.contains(candidate.item.id) == true && $0.effect.localizedCaseInsensitiveContains("quest")
                    }
                }
                let committed = path.isEmpty && !questRush ? possible.filter { candidate in
                    let item = candidate.item
                    guard let part = commitments[item.id], part.invested,
                          !projected.redundantAlternatives.contains(item.id),
                          !wantsCritPen || slot.finishedNonBootBuilt == 0 || MayhemItemTaxonomy.critPenetration.contains(item.id)
                    else { return false }
                    // The existing early stacking window includes a viability
                    // floor for marginal single-branch detours.
                    if earlyStackingIDs.contains(item.id), slot.finishedNonBootBuilt == 0,
                       stackingPriority[item.id] == nil { return false }
                    return declared != .auto || guide.contains(item.id) || item.empiricalPickRate(in: empiricalItemPickRates) >= 1 ||
                        candidate.core || (candidate.pureDefense && (profile.tank || urgentCounter(candidate))) ||
                        projected.curatedHeldItems[item.id] != nil
                } : []
                // With all slots occupied and no committed core, combine
                // two parts into affordable boots before suggesting an
                // expensive detour that happens to consume one cheap part.
                if committed.isEmpty, !questRush, path.isEmpty, ownedIDs.contains(MayhemItemID.boots),
                   inventory.filter({ catalog.items[$0]?.occupiesInventorySlot != false }).count == 6 {
                    let affordable = possible.filter {
                        Double($0.item.totalCost - componentCredit[$0.item.id, default: 0]) <= context.gold
                    }
                    let upgrades = affordable.filter {
                        $0.boots && (afterPurchase[$0.item.id]?.count ?? inventory.count) < inventory.count
                    }
                    if !upgrades.isEmpty && !affordable.contains(where: { !$0.boots }) { possible = upgrades }
                }
                if !committed.isEmpty {
                    possible = investment.leaders(committed, among: possible, preferredFirstItemID: preferredFirstItemID,
                                                  guide: guide, projected: projected)
                } else if !questRush, let reset {
                    let anchors = reset.anchors(inventory: inventory, hasMR: slot.nonBootMR > 0, legal: possible)
                    if !anchors.isEmpty { possible.removeAll { !anchors.contains($0.item.id) } }
                }
                let finish = wounds?.target(slot, legal: possible)
                let canReset = protection != nil && possible.contains { $0.item.id == MayhemItemID.warmogsArmor }
                func liveAnswer(_ candidate: Candidate) -> Bool {
                    candidate.item.id == finish || (canReset && candidate.item.id == MayhemItemID.warmogsArmor)
                }
                if let finish, wounds?.reserveLastSlot(slot) == true { possible.removeAll { $0.item.id != finish } }
                // Commitments, a confirmed quest and slot pressure go first.
                // Reserve up to three non-boot slots, skipping any illegal step.
                // The remaining slots use live scores without a guide bonus.
                if !opening.isEmpty, slot.finishedNonBootBuilt < 3, committed.isEmpty, !questRush,
                   !(multiHydra && possible.contains { MayhemItemTaxonomy.ultraHydraQuest.contains($0.item.id) }),
                   let ordinary = opening.first(where: { id in possible.contains { $0.item.id == id } }) {
                    // Two actual crit purchases can already establish the
                    // opening even if the second one came from another guide.
                    let ready = build.readyForEdge && !wantsCritPen &&
                        possible.contains { $0.item.id == MayhemItemID.infinityEdge }
                    let target = ready ? MayhemItemID.infinityEdge : ordinary
                    possible.removeAll { $0.item.id != target && !liveAnswer($0) }
                }
                if committed.isEmpty, profile.carry, slot.coreCount < policyForRoute.minimumCore, possible.contains(where: { $0.core }) {
                    possible = possible.filter { $0.core || urgentCounter($0) || liveAnswer($0) }
                }
                func supportedDefense(_ item: Candidate) -> Bool {
                    slot.finishedNonBootBuilt >= 2 && item.item.empiricalPickRate(in: empiricalItemPickRates) >= 15
                }
                if committed.isEmpty, profile.carry, slot.pureDefenses >= 1, possible.contains(where: { !$0.pureDefense }) {
                    possible.removeAll { $0.pureDefense && !supportedDefense($0) && !urgentCounter($0) && !liveAnswer($0) }
                }
                let response = policyForRoute.response(to: slot, path: path, possible: &possible, wantsCritPen: wantsCritPen,
                                                       finish: finish, protection: protection)
                // A counter purchase can wait one slot. A supported stacking rush cannot.
                let rush = possible.filter { stackingPriority[$0.item.id, default: 0] > 0 }
                let choices: [Candidate] = rush.isEmpty || !committed.isEmpty ? possible : rush
                let scored = choices.map { item in
                    (item, policyForRoute.score(item, slot: slot, response: response, after: afterPurchase[item.item.id],
                                                stackingBonus: stackingPriority[item.item.id, default: 0],
                                                urgent: urgentCounter(item), supported: supportedDefense(item)))
                }
                let best = investment.select(scored, activeCore: activeCore)
                guard let (next, nextScore) = best, let nextInventory = afterPurchase[next.item.id] else { break }
                if let augment = marginals.relativeSpeedAugment, marginals.speedGain(next.item, inventory: inventory) > 0 {
                    movementReasons.append("\(next.item.name) adds movement speed toward \(augment.name)'s bonus damage when you're faster than your target.")
                }
                if next.item.id == MayhemItemID.warmogsArmor, let protection {
                    responses[next.item.id] = protection.cue
                } else if next.item.id == finish {
                    responses[next.item.id] = WoundsFinish.cue(next.item.id)
                } else if urgentCounter(next), let reason = threat.carryReason {
                    responses[next.item.id] = reason
                }
                inventory = nextInventory
                path.append(next); pathScores.append(nextScore)
            }
            let ids = path.map { $0.item.id }
            guard let first = path.first, used.insert(ids).inserted else { continue }
            let equipment = (owned + path).map(\.item).filter { inventory.contains($0.id) }
            let direction = buildConcept(profile: profile, equipment: equipment, context: context, catalog: catalog,
                                         curatedSynergyItems: curatedSynergyItems)
            let concept = direction + (intent == .counter ? " + earlier defense" : "")
            let lead: String
            if let response = responses[first.item.id] {
                lead = response
            } else if let conversion = profile.conversion,
               stat(first.item, "FlatPhysicalDamageMod") + stat(first.item, "FlatMagicDamageMod") > 0 {
                let source = conversion.direction == .bonusADToAP ? "bonus AD" : "AP"
                let target = conversion.direction == .bonusADToAP ? "AP" : "bonus AD"
                let contribution = stats(first.item, conversion: conversion)
                let quantity = conversion.direction == .bonusADToAP ? contribution.abilityPower : contribution.bonusAD
                let sourceQuantity = stat(first.item, conversion.direction == .bonusADToAP ? "FlatPhysicalDamageMod" : "FlatMagicDamageMod")
                let consumesAS = synergy.projectedItems[first.item.id]?.consumesAttackSpeed == true
                let delivery = first.tags.contains(.onHit) ? ", retaining its on-hit effect" : (stat(first.item, "PercentAttackSpeedMod") > 0 && !consumesAS ? ", retaining attack speed" : "")
                lead = sourceQuantity > 0 ? "\(first.item.name) converts its \(source) into \(target) (about \(display(quantity)) total item \(target))\(delivery)." :
                    "\(first.item.name) supplies about \(display(quantity)) \(target) in the confirmed conversion projection\(delivery)."
            } else if let heldReason = first.reasons.first(where: { text in synergy.held.contains { text.contains($0.name) } }) {
                lead = heldReason
            } else if marginals.favorsAttackCrit(profile) && stat(first.item, "FlatCritDamageMod") > 0 {
                let remaining = MayhemCoachEngine.remainingInventory(afterBuilding: first.item, owned: context.ownedItemIDs, catalog: catalog)
                let chance = marginals.critStats(remaining).chance + stat(first.item, "FlatCritChanceMod")
                let source = marginals.observedCrit == nil ? "listed crit chance from equipment and confirmed augments" : "projected crit chance"
                lead = "\(first.item.name) adds crit damage at \(display(min(1, chance) * 100))% \(source) after purchase."
            } else if let matchup = first.reasons.first(where: { $0.contains("bonus-damage threshold") }) {
                lead = matchup
            } else if first.core && (stat(first.item, "FlatArmorMod") > 0 || stat(first.item, "FlatSpellBlockMod") > 0),
                      let protection = first.reasons.first(where: { $0.contains("-pressure signal") }) {
                lead = protection
            } else if profile.carry && first.core {
                lead = "\(profile.concept): \(first.item.name) establishes the damage core\(first.tags.contains(.onHit) ? " with attack/on-hit payoff" : "") before situational defenses."
            } else { lead = first.reasons.first ?? "\(profile.concept): start \(first.item.name) for its stated utility and durability." }
            var reasons = [lead]
            reasons += movementReasons
            if !first.boots && componentCredit[first.item.id, default: 0] > 0 {
                reasons.append("Owned components cover \(componentCredit[first.item.id, default: 0])g of \(first.item.name).")
            }
            if declared != .auto { reasons.append("Your \(declared.title) plan guides the first three core items.") }
            else if !guide.isEmpty { reasons.append("Uses one ordered champion-guide route as a baseline; alternative guide builds stay separate.") }
            reasons += path.flatMap(\.reasons)
            var tradeoffs = path.flatMap(\.tradeoffs)
            tradeoffs.append("This is a qualitative route proposal, not a damage simulation; triggers and actual combat pressure can change the choice.")
            if profile.carry && (owned + path).filter(\.core).count < 2 { tradeoffs.append("The available eligible catalog could not complete a two-item damage core.") }
            if !context.enemies.isEmpty { tradeoffs.append("Visible builds/classes estimate pressure; armor and magic resist do not answer every damage type.") }
            func reason(for candidate: Candidate) -> String {
                let id = candidate.item.id
                if let response = responses[id], id == MayhemItemID.warmogsArmor || MayhemItemTaxonomy.proactiveWounds.contains(id) {
                    return response
                }
                if id == first.item.id, let part = commitments[id], part.invested {
                    return "Finish the recipe with \(part.gold)g already invested."
                }
                if id == MayhemItemID.mortalReminder && threat.needsWounds { return "Cut healing while penetrating armor." }
                if let response = responses[id] { return response }
                if !candidate.boots, synergy.firstLegendary.contains(id) {
                    return "Your first legendary gains stats on takedowns."
                }
                if team.bonus(id, for: profile) > 0 { return TeamDamage.cue(id) }
                if profile.armoredImpact {
                    if MayhemItemTaxonomy.critPenetration.contains(id) { return "Penetration boosts Armored Impact's physical hit." }
                    if MayhemItemTaxonomy.armoredImpactCore.contains(id) { return "Stack armor. Weave an attack after each spell." }
                }
                if profile.butterflies && MayhemItemTaxonomy.butterflyCore.contains(id) {
                    return "Heal or shield allies to charge Butterflies, then tag a champion."
                }
                return candidate.hudReason ?? purchaseReason(candidate, profile: profile, threat: threat, context: context, guide: guide)
            }
            let nextCore = first.boots ? path.first(where: { !$0.boots }) : nil
            results.append(MayhemItemRoute(id: "route-" + ids.map(String.init).joined(separator: "-"), itemIDs: ids,
                title: path.map { $0.item.name }.joined(separator: " → "), reasons: reasons,
                tradeoffs: Array(Set(tradeoffs)).sorted(),
                nextPurchase: MayhemCoachEngine.purchaseAdvice(item: first.item, context: context, catalog: catalog),
                score: Int(pathScores.reduce(0, +).rounded()), buildConcept: concept,
                hudReason: reason(for: first), nextCoreReason: nextCore.map(reason(for:))))
        }
        return results
    }

    private static func purchaseReason(_ next: Candidate, profile: Profile, threat: Pressure, context: MayhemContext, guide: [Int]) -> String {
        let item = next.item
        if let conversion = profile.conversion {
            let toAP = conversion.direction == .bonusADToAP
            let source = stat(item, toAP ? "FlatPhysicalDamageMod" : "FlatMagicDamageMod")
            if source > 0 { return "Converts this item's \(display(source)) \(toAP ? "AD into AP" : "AP into AD")." }
        }
        if item.componentIDs.contains(where: context.ownedItemIDs.contains) { return "Finishes a component you already own." }
        if stat(item, "FlatSpellBlockMod") > 0 && threat.magic > 0 { return "Adds magic resist against their spell damage." }
        if stat(item, "FlatArmorMod") > 0 && threat.physical > 0 { return "Adds armor against their physical damage." }
        if stat(item, "FlatMagicPenetration") > 0 && profile.magicDamage { return "Magic penetration helps your damage get through MR." }
        if next.tags.contains(.onHit) && profile.attacks { return "Adds damage on repeated attacks." }
        if stat(item, "FlatCritDamageMod") > 0 && profile.attacks { return "Makes your critical attacks hit harder." }
        if item.effect.localizedCaseInsensitiveContains("increases your total") && item.effect.localizedCaseInsensitiveContains("ability power") && profile.ap > 0 {
            return "Multiplies the AP in your build."
        }
        if profile.intent != .auto && guide.contains(item.id) { return "Fits your \(profile.intent.title) plan." }
        if guide.contains(item.id) { return "Follows \(context.championName)'s item guide for this core." }
        if next.core && profile.ap > profile.ad { return "Adds AP for your spell damage." }
        if next.core && profile.ad > 0 { return "Adds damage to your offensive core." }
        return next.reasons.first ?? "Fits the remaining equipment slots."
    }
}
