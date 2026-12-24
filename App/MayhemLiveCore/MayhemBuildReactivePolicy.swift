import Foundation

/// Apply guide evidence and live counters in purchase order, using only the current analysis.
extension MayhemBuildPlanner {
    /// The values that change after a simulated purchase. Build once per slot, not per candidate.
    struct PurchaseStep {
        let first: Bool
        let inventory: [Int]
        let projected: Synergies
        let built: [Candidate]
        let finishedNonBootBuilt: Int
        let nonBootMR: Int
        let nonBootArmor: Int
        let needsMR: Bool
        let coreCount: Int
        let pureDefenses: Int
        let coverage: [MechanicTag: Int]
        let existingAP: Double
        let before: (chance: Double, damage: Double)

        init(owned: [Candidate], path: [Candidate], inventory: [Int], projected: Synergies,
             profile: Profile, marginals: PurchaseMarginals) {
            first = path.isEmpty
            self.inventory = inventory
            self.projected = projected
            built = owned + path
            finishedNonBootBuilt = built.filter { !$0.boots }.count
            nonBootMR = built.filter { !$0.boots && stat($0.item, "FlatSpellBlockMod") >= 30 }.count
            nonBootArmor = built.filter { !$0.boots && stat($0.item, "FlatArmorMod") >= 30 }.count
            needsMR = profile.tank && finishedNonBootBuilt >= 2 && nonBootMR == 0
            coreCount = built.filter(\.core).count
            pureDefenses = built.filter(\.pureDefense).count
            coverage = built.reduce(into: [MechanicTag: Int]()) { counts, item in
                for tag in item.tags where !item.boots || (tag != .armor && tag != .magicResist) {
                    counts[tag, default: 0] += 1
                }
            }
            existingAP = built.reduce(0.0) { $0 + stats($1.item, conversion: profile.conversion).abilityPower }
            before = marginals.critStats(inventory)
        }
    }

    /// Resolve a shared penetration slot only after investment and eligibility filters.
    struct CounterChoice {
        let convertedCapstone: Bool
        let counterHealing: Bool
        let preferWounds: Bool
        let penTarget: Int
        let penNext: Bool
        let nextGuide: Int?
        let critPenBonus: Double
        let woundsTarget: Int?
        let protection: MayhemStackProtection.Readiness?
    }

    struct ReactivePolicy {
        let context: MayhemContext
        let threat: Pressure
        let team: TeamDamage
        let synergy: Synergies
        let marginals: PurchaseMarginals
        let build: MayhemBuildEvidence
        let wounds: WoundsFinish?
        let dedicatedMR: Bool
        let opening: [Int]
        let profile: Profile
        let guide: [Int]
        let intent: Intent
        let frontlineAttackMatchup: Bool
        let carryCounters: [Int: Double]
        let empiricalItemPickRates: [Int: Double]
        let componentCredit: [Int: Int]
        let hasPopularBoot: Bool
        let primaryTank: Bool
        let committedDamageBuild: Bool

        var minimumCore: Int { intent == .counter && !profile.marksmanClass ? 1 : 2 }
        var targetDamageCores: Int { profile.tank && !empiricalItemPickRates.isEmpty ? 2 : 3 }

        func response(to slot: PurchaseStep, path: [Candidate], possible: inout [Candidate],
                      wantsCritPen: Bool, finish: Int?, protection: MayhemStackProtection.Readiness?) -> CounterChoice {
            // Once the opening core is slot.built, the confirmed conversion's capstone takes the next guide slot.
            let convertedCapstone = profile.hasApToAdConversion && slot.finishedNonBootBuilt >= 1 &&
                slot.projected.curatedHeldItems[MayhemItemID.rabadonsDeathcap]?.contains(where: { $0.rank == 0 }) == true &&
                possible.contains(where: { $0.item.id == MayhemItemID.rabadonsDeathcap })
            let earlyWounds = slot.finishedNonBootBuilt == 1 && threat.hasPriorityHealer && threat.alliedWounds == 0 &&
                profile.favorsAD && (wantsCritPen || threat.armorAugments > 0 || team.armorTargets >= 2)
            let counterHealing = (slot.finishedNonBootBuilt >= 2 || earlyWounds) && threat.needsWounds && slot.coverage[.antiHeal] == nil
            // With a first legendary locked, resolve the pen prerequisite
            // before advancing an ordinary crit guide to its next purchase.
            // Compare the two Last Whisper finishes as substitutes. LDR's
            // larger penetration and health bonus used to outscore Wounds
            // even when one ally had to cover several sustained healers.
            let preferWounds = threat.prefersWoundsPen && profile.favorsAD &&
                !path.contains { $0.tags.contains(.antiHeal) && $0.item.id != MayhemItemID.thornmail } &&
                possible.contains { $0.item.id == MayhemItemID.mortalReminder }
            // Preserve the guide position and curation credit of the legal
            // substitute before removing the competing penetration item.
            let ordinaryNext = guide.first { id in possible.contains { $0.item.id == id } }
            let critPenBonus = counterHealing && profile.favorsAD ? possible.first { $0.item.id == MayhemItemID.lordDominiksRegards }?.curatedBonus ?? 0 : 0
            if preferWounds { possible.removeAll { $0.item.id == MayhemItemID.lordDominiksRegards } }
            let penTarget = counterHealing || preferWounds ? MayhemItemID.mortalReminder : MayhemItemID.lordDominiksRegards
            let penNext = wantsCritPen && slot.finishedNonBootBuilt >= 1 && possible.contains { $0.item.id == penTarget }
            let nextGuide: Int? = penNext ? penTarget : (convertedCapstone ? MayhemItemID.rabadonsDeathcap : ordinaryNext)
            return CounterChoice(convertedCapstone: convertedCapstone, counterHealing: counterHealing,
                                 preferWounds: preferWounds, penTarget: penTarget, penNext: penNext,
                                 nextGuide: nextGuide, critPenBonus: critPenBonus,
                                 woundsTarget: finish, protection: protection)
        }

        func score(_ item: Candidate, slot: PurchaseStep, response: CounterChoice, after: [Int]?,
                   stackingBonus: Double, urgent: Bool, supported: Bool) -> Double {
            let counterWeight = profile.tank ? 1.2 : (intent == .counter ? 1.25 : 0.55)
            let armorCounter = item.item.id == MayhemItemID.platedSteelcaps && frontlineAttackMatchup
            // Strong attack pressure outweighs ordinary boot preferences on a frontline build.
            let counter = item.counter * counterWeight
            var value = item.offense + (armorCounter ? max(24, counter) : counter) + marginals.speedGain(item.item, inventory: slot.inventory)
            if let after {
                let remaining = Array(after.dropLast())
                value -= marginals.capPenalty(item.item, inventory: slot.inventory, remaining: remaining)
                if marginals.favorsAttackCrit(profile) {
                    value += marginals.criticalFit(item.item, before: slot.before, remaining: remaining)
                }
            }
            let id = item.item.id
            let destiny = slot.finishedNonBootBuilt == 0 && !item.boots && synergy.firstLegendary.contains(id)
            applyOpeningAndCounters(&value, item, slot: slot, response: response, destiny: destiny, urgent: urgent)
            applyPurchaseEvidence(&value, item, slot: slot, armorCounter: armorCounter)
            value += stackingBonus
            applyDefense(&value, item, slot: slot, response: response,
                         urgent: urgent, supported: supported)
            applyLateScaling(&value, item, slot: slot, response: response, destiny: destiny)
            return value
        }

        // Each phase updates the same accumulator in the original order, including fractional bonuses.
        private func applyOpeningAndCounters(_ value: inout Double, _ item: Candidate, slot: PurchaseStep,
                                             response: CounterChoice, destiny: Bool, urgent: Bool) {
            let id = item.item.id
            if destiny {
                value += id == synergy.firstLegendary.first ? 42 : 16
            }
            if synergy.multiHydra && MayhemItemTaxonomy.ultraHydraQuest.contains(id) {
                value += 36
            }
            if response.penNext, id == response.penTarget { value += 12 }
            if id == MayhemItemID.serpentsFang, !threat.alliedShieldCut, threat.shieldThreat >= 1 {
                // A specialist counter is rarely worth breaking the opener.
                if slot.finishedNonBootBuilt == 0 && !destiny { value -= 26 }
                else if slot.finishedNonBootBuilt >= 1 && threat.shieldThreat >= 1.5 { value += 12 }
            }
            let teamBonus = team.bonus(id, for: profile)
            if teamBonus > 0 {
                value += slot.finishedNonBootBuilt == 0 ? min(6, teamBonus) : teamBonus
            }
            if MayhemItemTaxonomy.hubrisForms.contains(id) && context.gameTime >= 720 { value -= 45 }
            if profile.armoredImpact {
                switch id {
                case MayhemItemTaxonomy.armorCore:
                    value += slot.nonBootArmor == 0 ? 38 : 22
                    if id == MayhemItemID.thornmail && slot.nonBootArmor == 0 { value += 5 }
                case MayhemItemID.jakSho:
                    value += slot.nonBootArmor > 0 || threat.heavyMagic ? 42 : 12
                case MayhemItemTaxonomy.stackingCore:
                    if !synergy.held.contains(where: { $0.linkedItemIDs?.contains(id) == true }) { value -= 32 }
                default: break
                }
            }
            if profile.butterflies {
                // Moonstone can still open an established team-healing
                // route. Then build effective healing and shield power.
                if id == MayhemItemID.echoesOfHelia { value += slot.finishedNonBootBuilt == 0 ? 5 : 38 }
                if id == MayhemItemID.dawncore && slot.finishedNonBootBuilt >= 1 { value += 16 }
            }
            // Mortal Reminder can fill a recommended crit-penetration slot against sustain.
            let penSubstitute = id == MayhemItemID.mortalReminder && profile.favorsAD && (response.counterHealing || response.preferWounds)
            if penSubstitute {
                value += max(0, response.critPenBonus - item.curatedBonus)
                if response.preferWounds && (threat.frontlineEnemyArmor >= 120 || threat.spikes.armor > 0) {
                    value += 18
                }
                // Avoid spending both remaining slots on pen and wounds when
                // a single crit purchase covers the priority healer.
                if threat.hasPriorityHealer && threat.alliedWounds == 0 { value += 6 }
            }
            // A different role's popularity should not displace a
            // damage build with pure tank gear without a threat.
            if [.apBurn, .apBurst, .lethality, .crit].contains(build.declared), item.pureDefense,
               !urgent, !item.boots { value -= 18 }
            if opening.isEmpty || slot.finishedNonBootBuilt < 3 {
                // An established crit core can take the capstone instead
                // of restarting a more popular path from its first item.
                let capstone = build.readyForEdge && id == MayhemItemID.infinityEdge && !response.penNext
                if capstone || guide.contains(id) || (penSubstitute && guide.contains(MayhemItemID.lordDominiksRegards)) { value += 10 }
                if capstone || id == response.nextGuide || (penSubstitute && response.nextGuide == MayhemItemID.lordDominiksRegards) { value += 12 }
            }
        }

        private func applyPurchaseEvidence(_ value: inout Double, _ item: Candidate,
                                           slot: PurchaseStep, armorCounter: Bool) {
            let pickRate = item.item.empiricalPickRate(in: empiricalItemPickRates)
            if item.boots {
                let projection = synergy.projectedItems[item.item.id]
                let hasteConversion = projection?.consumesAttackSpeed == true && (projection?.abilityHaste ?? 0) >= 15
                if pickRate >= 3 { value += min(14, log2(1 + pickRate) * 2.4) }
                if hasPopularBoot && pickRate < 2 && !armorCounter && !hasteConversion { value -= 6 }
            } else if pickRate > 0 {
                value += min(15, log2(1 + pickRate) * 2.4)
                // After a frontline core, value the health and resists on commonly
                // slot.built items even when the enemy slot.inventory is still unknown.
                if slot.finishedNonBootBuilt >= 2, pickRate >= 15, primaryTank || profile.tank {
                    value += min(10, stat(item.item, "FlatHPPoolMod") / 40)
                    value += min(6, (stat(item.item, "FlatArmorMod") + stat(item.item, "FlatSpellBlockMod")) / 10)
                }
            }
            let ownedComponentGold = componentCredit[item.item.id, default: 0]
            if slot.first && !item.boots {
                if item.core && Double(item.item.totalCost) <= context.gold { value += 0.5 }
                if ownedComponentGold > 0 && (item.offense > 0 || item.counter > 0 || guide.contains(item.item.id)) {
                    if empiricalItemPickRates.isEmpty {
                        value += min(14, 2.5 + Double(ownedComponentGold) / 110)
                    } else if guide.contains(item.item.id) || pickRate >= 8 {
                        value += min(ownedComponentGold >= 1100 ? 10 : 6, Double(ownedComponentGold) / 200)
                    }
                }
            }
        }

        private func applyDefense(_ value: inout Double, _ item: Candidate, slot: PurchaseStep,
                                  response: CounterChoice, urgent: Bool, supported: Bool) {
            let id = item.item.id
            if profile.carry, item.core, slot.coreCount < targetDamageCores || committedDamageBuild { value += 8 }
            if id == MayhemItemID.zhonyasHourglass, profile.hasApToAdConversion, profile.fighterClass, !profile.marksmanClass,
               slot.finishedNonBootBuilt > 0, slot.nonBootArmor == 0, threat.heavyPhysical || threat.heavyPhysicalAttacks {
                // Converted AD and stasis cover a melee engage into physical damage.
                value += response.convertedCapstone ? 20 : 40
            }
            // When stasis takes a damage slot, preserve late percent
            // penetration against a resistant frontline.
            if threat.carryChannel != nil, profile.usesMagicPenetration, profile.favorsAP,
               slot.finishedNonBootBuilt >= 3, slot.inventory.contains(MayhemItemID.zhonyasHourglass), threat.frontlineEnemyMR >= 80,
               stat(item.item, "MagicPenetrationFraction") > 0 {
                value += 12
            }
            if urgent {
                value += carryCounters[id, default: 0]
            } else if item.pureDefense, profile.carry,
                      !(id == MayhemItemID.warmogsArmor && response.protection == .active) {
                if slot.coreCount < minimumCore { value -= 30 }
                else if !supported { value -= 3 }
                if intent == .counter && item.counter > 0 && slot.pureDefenses == 0 && slot.coreCount >= minimumCore {
                    value += min(8, item.counter * 0.5)
                }
            }
            if item.boots {
                value -= slot.finishedNonBootBuilt < 2 ? 10 : 0
                if slot.finishedNonBootBuilt >= 2 && !slot.built.contains(where: \.boots) {
                    value += slot.finishedNonBootBuilt >= 3 ? 22 : 14
                }
            }
            for tag in [MechanicTag.antiHeal, .armor, .magicResist] where item.tags.contains(tag) {
                value -= Double(slot.coverage[tag, default: 0]) * (tag == .antiHeal ? 14 : 3)
            }
            // Protect a committed carry against a one-sided enemy build.
            // Require an offensive hybrid item so this never forces a pure tank purchase.
            if profile.carry, !profile.tank, slot.coreCount >= 2, item.core {
                if threat.heavyMagic, slot.nonBootMR == 0, stat(item.item, "FlatSpellBlockMod") >= 30 { value += 18 }
                if threat.heavyPhysical, slot.nonBootArmor == 0, stat(item.item, "FlatArmorMod") >= 30 { value += 18 }
            }
            if slot.needsMR && !item.boots {
                let mr = stat(item.item, "FlatSpellBlockMod")
                if mr >= 40, threat.magic >= 2.5 || (threat.magic >= 2 && threat.magic >= threat.physical * 1.15) {
                    value += threat.magic >= threat.physical * 1.25 ? 15 : 12
                }
                if slot.nonBootArmor >= 2, threat.magic > 0, threat.magic >= threat.physical, mr == 0,
                   stat(item.item, "FlatArmorMod") > 0, slot.projected.curatedHeldItems[id] != nil {
                    value -= 10
                }
            }
            if dedicatedMR, MayhemItemTaxonomy.dedicatedMR.contains(id),
               !MayhemItemTaxonomy.dedicatedMR.intersects(slot.inventory) {
                // One mixed-resist anchor does not yet answer four magic builds.
                value += slot.nonBootArmor > 0 ? 22 : 12
            }
        }

        private func applyLateScaling(_ value: inout Double, _ item: Candidate, slot: PurchaseStep,
                                      response: CounterChoice, destiny: Bool) {
            let id = item.item.id
            if id == MayhemItemID.warmogsArmor, let protection = response.protection {
                // Preserve whole-guide comparisons, then top up only the
                // part of the reset benefit not already in the guide score.
                value += max(0, protection.bonus - item.curatedBonus)
            }
            if let finish = response.woundsTarget, let wounds {
                if id == finish { value += wounds.bonus(slot) }
            } else if response.counterHealing {
                if threat.prefersWoundsPen {
                    if build.intent == .tank && id == MayhemItemID.thornmail { value += 12 }
                    if [.apBurn, .apBurst].contains(build.intent) && id == MayhemItemID.morellonomicon { value += 12 }
                }
                if MayhemItemTaxonomy.adWounds.contains(id) && profile.favorsAD { value += threat.alliedWounds == 0 ? 12 : 6 }
                // A mage usually gives up a damage slot outright. Require more
                // evidence than for a crit-penetration substitution.
                if id == MayhemItemID.morellonomicon {
                    if threat.needsMagicOnHitWounds && profile.ap >= 0.5 {
                        value += 18
                    } else if profile.favorsAP, !profile.tank, profile.mageClass || profile.support, threat.heavySustain {
                        value += threat.alliedWounds == 0 ? 10 : 5
                    }
                }
            }
            if build.needsCritFoundation, slot.built.count >= 4,
               MayhemItemTaxonomy.onHitFinishes.contains(id) { value += 8 }
            if slot.finishedNonBootBuilt == 0, guide.first != id, !destiny,
               MayhemItemTaxonomy.scalingCapstones.contains(id) || (id == MayhemItemID.rabadonsDeathcap && slot.existingAP < 60),
               !synergy.held.contains(where: { $0.linkedItemIDs?.contains(id) == true }) {
                value -= 34
            }
            // AP multipliers gain value once the build has an AP foundation.
            let text = item.item.effect.lowercased()
            if text.contains("increases your total") && text.contains("ability power") {
                if profile.hasApToAdConversion {
                    if slot.finishedNonBootBuilt >= 1 { value += 6 }
                } else {
                    value += slot.existingAP >= 60 && profile.ap > 0.5 ? 6 : -10
                }
            }
        }
    }
}
