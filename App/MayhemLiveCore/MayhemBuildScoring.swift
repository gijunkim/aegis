import Foundation

/// Evaluate an item against the champion, confirmed augments and observed enemy threats.
extension MayhemBuildPlanner {
    // Classify each confirmed effect once per analysis, outside candidate
    // scoring across multiple guides and every remaining item slot.
    struct ItemTrigger {
        let card: MayhemAugment
        var itemHaste = false
        var attack = false
        var spell = false

        init(_ card: MayhemAugment) {
            self.card = card
            guard (card.statRules ?? []).isEmpty, card.attackAPRatio == nil else { return }
            let effect = card.effect.lowercased()
            itemHaste = effect.contains("item haste")
            attack = (effect.contains("on-hit") || effect.contains("on hit") ||
                effect.contains("your attacks") || effect.contains("basic attacks")) &&
                !effect.contains("on critical strikes")
            spell = effect.contains("dealing ability damage") || effect.contains("ability damage fires")
        }
    }

    struct Synergies {
        var triggers: [ItemTrigger] = []
        var held: [MayhemAugment] = []
        var procRules: [(MayhemAugment, MayhemDamageProcOffers.ItemProcRule)] = []
        var manaConversion: MayhemAugment?
        var criticalChance = 0.0
        var rewardsCriticalAttacks = false
        var ownedIDs = Set<Int>()
        var allyRosterKnown = false
        var alliedFrontline = false
        var alliedAttackers = 0
        var alliedItems: Set<Int> = []
        var projectedItems: [Int: MayhemProjectedStats] = [:]
        var firstLegendary: [Int] = []
        var multiHydra = false
        var curatedHeldItems: [Int: [(augmentID: Int, augmentName: String, rank: Int)]] = [:]
        var chooseOneGroups: [(augmentID: Int, itemIDs: Set<Int>)] = []
        var redundantAlternatives: Set<Int> = []

        func projected(inventory: [Int], catalog: MayhemCatalog) -> Self {
            guard !chooseOneGroups.isEmpty else { return self }
            let projectedIDs = Set(inventory).union(inventory.compactMap { catalog.items[$0]?.purchaseFormID })
            var result = self
            for group in chooseOneGroups where !group.itemIDs.isDisjoint(with: projectedIDs) {
                result.redundantAlternatives.formUnion(group.itemIDs)
                for id in group.itemIDs {
                    result.curatedHeldItems[id]?.removeAll { $0.augmentID == group.augmentID }
                }
            }
            return result
        }
    }
    struct Candidate {
        let item: MayhemItem
        let tags: Set<MechanicTag>
        let offense: Double
        let curatedBonus: Double
        let core: Bool
        let boots: Bool
        let pureDefense: Bool
        let counter: Double
        let reasons: [String]
        let tradeoffs: [String]
        let hudReason: String?
    }

    static func synergies(_ context: MayhemContext, _ catalog: MayhemCatalog,
                                  curatedSynergyItems: [Int: [Int]] = [:],
                                  chooseOneAugmentIDs: Set<Int> = []) -> Synergies {
        var result = Synergies()
        result.ownedIDs = Set(context.ownedItemIDs)
        result.multiHydra = MayhemCoachEngine.allowsMultiHydra(context: context, catalog: catalog)
        if context.heldSelectionConfirmed {
            result.held = context.heldAugmentIDs.compactMap { catalog.augments[$0] }.filter {
                !$0.effect.isEmpty && $0.evidence != .unknown && $0.statConversion == nil &&
                Set($0.tags).isDisjoint(with: [.convertsADToAP, .convertsAPToAD])
            }
            for id in context.heldAugmentIDs {
                guard let augment = catalog.augments[id], let itemIDs = curatedSynergyItems[id], !itemIDs.isEmpty else { continue }
                if MayhemAugmentSemantics.verified(id: id, name: augment.name) == .weaponOfDestiny {
                    if !context.ownedItemIDs.contains(where: { id in
                        guard let item = catalog.items[id] else { return false }
                        return item.isFinishedCore
                    }) {
                        let role = profile(context: context, catalog: catalog, guide: [])
                        result.firstLegendary = role.weaponOfDestinyChoices.filter(itemIDs.contains)
                    }
                    continue
                }
                if augment.attackAPRatio != nil,
                   MayhemStatConversion.active(in: context, catalog: catalog)?.direction == .apToBonusAD { continue }
                if MayhemAugmentSemantics.conversionIDs.contains(id), MayhemStatConversion.active(in: context, catalog: catalog) == nil { continue }
                if chooseOneAugmentIDs.contains(id) {
                    result.chooseOneGroups.append((id, Set(itemIDs)))
                }
                for (index, itemID) in itemIDs.enumerated() {
                    result.curatedHeldItems[itemID, default: []].append((id, augment.name, index))
                }
            }
        }
        result.triggers = result.held.map(ItemTrigger.init)
        result.criticalChance = result.held.reduce(0) { $0 + MayhemCriticalStrike.grantedChance($1) }
        result.procRules = result.held.compactMap { card in
            MayhemDamageProcOffers.itemProcRule(card).map { (card, $0) }
        }
        result.manaConversion = activeManaCard(context: context, held: result.held)
        result.rewardsCriticalAttacks = result.held.contains(where: MayhemAugmentSemantics.rewardsCriticalAttacks)
        let attackScalingHeld = context.heldSelectionConfirmed && context.heldAugmentIDs.contains { catalog.augments[$0]?.attackAPRatio != nil }
        if attackScalingHeld || !MayhemStatProjection.activeRules(context: context, catalog: catalog).isEmpty {
            for item in catalog.items.values { result.projectedItems[item.id] = MayhemStatProjection.item(item, context: context, catalog: catalog) }
        }
        result.allyRosterKnown = !context.allies.isEmpty
        for ally in context.allies {
            let classes = Set(catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(ally.championKey)]?.tags ?? [])
            result.alliedFrontline = result.alliedFrontline || classes.contains(.tank)
            if classes.contains(.marksman) { result.alliedAttackers += 1 }
            result.alliedItems.formUnion(ally.items)
        }
        return result
    }
    static func candidate(_ item: MayhemItem, profile: Profile, pressure: Pressure, synergy: Synergies,
                                  empiricalItemPickRates: [Int: Double] = [:]) -> Candidate {
        let mechanics = tags(item)
        var effective = stats(item, conversion: profile.conversion)
        var hudReason: String?
        if let mana = synergy.manaConversion, item.evidence == .source, profile.conversion == nil {
            let extraAP = stat(item, "FlatMPPoolMod") / 10
            effective.abilityPower = (effective.abilityPower + extraAP) * 1.15
            if extraAP > 0, profile.ap > 0 {
                hudReason = "\(mana.name) turns this item's mana into \(display(extraAP)) AP."
            }
        }
        let projected = synergy.projectedItems[item.id]
        let boots = item.isBoot
        let attackSpeed = projected.map { $0.attackSpeedPercent / 100 } ?? stat(item, "PercentAttackSpeedMod")
        var offense = min(30, effective.abilityPower / 10) * profile.ap + min(30, effective.bonusAD / 7) * profile.ad
        var reasons: [String] = [], tradeoffs: [String] = []
        if !synergy.procRules.isEmpty, MayhemDamageProcOffers.hasDamageProc(item) {
            for (card, rule) in synergy.procRules {
                let why = rule == .critical ? "\(card.name) lets this item's damage crit." :
                    "\(card.name) boosts this item's damage by 45%."
                // A proc is a reason to favor a fitting item, not a reason to
                // build a melee attack item on a pure spellcaster.
                let onAttack = mechanics.contains(.onHit) || item.effect.localizedCaseInsensitiveContains("energized attack")
                if !onAttack || profile.attacks {
                    offense += 4
                    hudReason = hudReason ?? why
                    reasons.append(why)
                }
            }
        }
        if profile.spellRotation && !boots {
            let haste = stat(item, "AbilityHaste")
            offense += min(4, haste / 5)
            if mechanics.contains(.armorPenetration) && profile.physicalDamage { offense += 2 }
            if haste > 0 { reasons.append("\(item.name)'s global haste supports the source-observed AD spell rotation; a short maximum-AS window does not imply sustained on-hit stacking.") }
        }
        if let projected {
            let extraHaste = max(0, projected.abilityHaste - stat(item, "AbilityHaste"))
            let extraMovement = max(0, projected.movementSpeedFlat - stat(item, "FlatMovementSpeedMod"))
            offense += min(6, extraHaste * (profile.attacks ? 0.07 : 0.12))
            if boots && projected.consumesAttackSpeed && extraHaste >= 15 {
                offense += (profile.support && !profile.carry) ? min(15, extraHaste * 0.6) : min(12, extraHaste * 0.48)
                hudReason = hudReason ?? "Purist - Caster converts its attack speed into +\(display(extraHaste)) ability haste."
            }
            offense += min(3, extraMovement / 15)
            if profile.attacks && projected.attackPhysicalDamageFromAP > 0 {
                offense += min(8, projected.attackPhysicalDamageFromAP / 15)
                reasons.append("Confirmed Marksmage gives this item's projected AP about \(display(projected.attackPhysicalDamageFromAP)) extra physical damage on an attack; this is a conditional proc, not AD or DPS.")
            }
            if extraHaste > 0 || extraMovement > 0 {
                reasons.append("\(item.name)'s listed stats project to \(display(projected.abilityHaste)) ability haste and +\(display(extraMovement)) derived flat movement speed under confirmed augment rules.")
            }
            if projected.consumesAttackSpeed && stat(item, "PercentAttackSpeedMod") > 0 {
                tradeoffs.append("Its listed attack-speed contribution is consumed for haste, so it is not also rewarded as attack speed. On-hit/crit effects remain; base and temporary attack speed are unmodeled.")
            }
            tradeoffs += projected.notes
        }
        if profile.attacks {
            offense += min(7, attackSpeed * 12)
            if mechanics.contains(.onHit) { offense += profile.onHitDelivery ? 5 : 2; reasons.append("\(item.name) keeps an attack/on-hit payoff in this route.") }
            if mechanics.contains(.lifesteal) { offense += 1 }
        } else if attackSpeed > 0 { offense -= 3; tradeoffs.append("\(item.name)'s attack-speed budget needs regular attacks to pay off.") }
        let core = !boots && (effective.abilityPower * profile.ap / 10 + effective.bonusAD * profile.ad / 7 >= 4 ||
            (profile.attacks && attackSpeed > 0 && mechanics.contains(.onHit)) ||
            (profile.attacks && (projected?.attackPhysicalDamageFromAP ?? 0) >= 40))
        let defenseTags: Set<MechanicTag> = [.armor, .magicResist, .health, .healing, .shielding, .regeneration]
        let pureDefense = !boots && !core && !mechanics.intersection(defenseTags).isEmpty
        var counter = 0.0
        if let response = pressure.reaction(item.id, for: profile) {
            counter += response.points
            reasons.append(response.reason)
            hudReason = response.reason
        }
        let armor = stat(item, "FlatArmorMod"), mr = stat(item, "FlatSpellBlockMod")
        let flatPen = stat(item, "FlatMagicPenetration")
        let squishyCarry = profile.squishyCarry
        if boots {
            if flatPen > 0, profile.magicDamage && profile.ap >= 0.5 {
                let meanItemMR = pressure.itemMR.reduce(0, +) / Double(max(1, pressure.itemMR.count))
                let burstFloor = (profile.assassinClass || profile.mageClass) ? 3.5 : 0.0
                offense += (min(11, flatPen * 0.72) + burstFloor) / (1 + meanItemMR / 140)
                reasons.append("\(item.name) adds \(display(flatPen)) flat magic penetration to this magic-damage build.")
            }
            if profile.attacks && attackSpeed > 0 {
                offense += 5.0
                reasons.append("\(item.name)'s attack speed accelerates this attack-focused core.")
            }
            let haste = projected?.abilityHaste ?? stat(item, "AbilityHaste")
            if haste > 0 {
                offense += profile.support && !profile.carry ? min(4.5, haste / 3.0) : min(2.2, haste / 5.5)
                reasons.append("Its \(display(haste)) ability haste shortens spell cooldowns.")
            }
            if stat(item, "FlatMovementSpeedMod") > 45 || item.effect.localizedCaseInsensitiveContains("slow resist") {
                offense += 5.5
                if pressure.persistentSlows > 0 {
                    let slowBonus = min(10.0, 3.5 * Double(pressure.persistentSlows))
                    counter += slowBonus
                    hudReason = hudReason ?? "Slow resist + extra speed beats persistent enemy slows."
                    reasons.append("\(item.name)'s Slow Resist + extra move speed directly counters persistent slows better than Tenacity.")
                } else {
                    reasons.append("\(item.name) supplies scarce bonus Move Speed and Slow Resist for spacing.")
                }
            }
            if item.effect.localizedCaseInsensitiveContains("omnivamp") {
                offense += profile.carry && !profile.mageClass ? 7.5 : 4.5
                hudReason = hudReason ?? "Rare Omnivamp sustain for extended ARAM Mayhem fights."
                reasons.append("\(item.name) supplies scarce Omnivamp sustain that scales into every fight.")
            }
            if item.effect.localizedCaseInsensitiveContains("reduces incoming damage from attacks"), pressure.attacks > 0 {
                let bootDefenseScale: Double = squishyCarry ? (pressure.attacks >= 3.8 ? 0.65 : 0.38) : 1.0
                counter += min(16, 3.5 * pressure.attacks) * bootDefenseScale
                if !pressure.attackBuilds.isEmpty {
                    hudReason = hudReason ?? "Reduces attack damage from \(pressure.attackBuilds.prefix(2).joined(separator: " and "))."
                    reasons.append("Its attack-damage reduction fits the visible attack gear on \(pressure.attackBuilds.joined(separator: ", ")).")
                } else {
                    reasons.append("The marksman role of \(pressure.possibleAttackers.joined(separator: ", ")) suggests possible basic-attack pressure.")
                }
            }
            if mechanics.contains(.tenacity), pressure.reducibleControl > 0 {
                let bootTenacityScale: Double = squishyCarry ? (pressure.reducibleControl >= 3 && pressure.magic >= 3.5 ? 0.70 : 0.42) : 1.0
                hudReason = hudReason ?? (mr > 0 && pressure.magic > 0 ? "Magic resist for their spells, tenacity for their CC." : "Tenacity shortens enemy crowd control.")
                counter += min(12, 3 * Double(pressure.reducibleControl)) * bootTenacityScale
                reasons.append("Its tenacity can shorten control effects identified in \(pressure.reducibleControl) enemy kit(s).")
            }
        }
        let armorScale: Double = {
            guard boots else { return 1.0 }
            let attackGate = pressure.attacks > 0 ? 1.0 : 0.45
            let carryGate = squishyCarry ? (pressure.attacks >= 3.8 ? 0.65 : 0.38) : 1.0
            return attackGate * carryGate
        }()
        if armor > 0, pressure.physical > 0 {
            counter += min(14, pressure.physical * armor / 25) * armorScale
            reasons.append("\(item.name)'s armor addresses the physical-pressure signal from the enemy lineup and visible items.")
        }
        let mrScale: Double = (boots && squishyCarry) ? (pressure.reducibleControl >= 3 && pressure.magic >= 3.5 ? 0.70 : 0.42) : 1.0
        if mr > 0, pressure.magic > 0 {
            counter += min(14, pressure.magic * mr / 25) * mrScale
            reasons.append("\(item.name)'s magic resist addresses the magic-pressure signal from the enemy lineup and visible items.")
        }
        if mechanics.contains(.antiHeal), pressure.healing {
            let reactive = MayhemItemTaxonomy.reactiveWounds.contains(item.id) || item.effect.localizedCaseInsensitiveContains("struck by an attack")
            if !reactive || profile.tank {
                counter += pressure.alliedWounds == 0 ? 6 : 3
                if pressure.needsWounds {
                    hudReason = hudReason ?? (reactive ? "Cuts healing on enemies who attack you." : "Cuts healing against enemy sustain.")
                }
                reasons.append("Its anti-heal trigger may address visible enemy sustain.")
            } else {
                tradeoffs.append("This wound effect requires the enemy to attack you.")
            }
        }
        // Damage types stay distinct from stat conversion. Penetration is a
        // conditional benefit, not an assertion that AP always deals magic damage.
        if mechanics.contains(.armorPenetration), pressure.armor, profile.physicalDamage { counter += 3 }
        if !boots || flatPen == 0, mechanics.contains(.magicPenetration), pressure.magicResist, profile.magicDamage { counter += 3 }
        for (magic, usable) in [(true, profile.usesMagicPenetration && (!profile.tank || profile.ap >= 0.5)),
                                (false, profile.usesPhysicalPenetration && (!profile.tank || profile.ad >= 0.5))] where usable {
            let shred = item.id == (magic ? MayhemItemID.bloodlettersCurse : MayhemItemID.blackCleaver)
            let fraction = Pressure.penetrationFraction(item, magic: magic)
            guard fraction > 0, !pressure.enemyArmorTotals.isEmpty else { continue }
            let advantage = pressure.penetrationAdvantage(fraction: fraction, magic: magic)
            guard advantage > 0 else { continue }
            // Shred ramps up over several hits. Scale its personal benefit separately
            // from the additional value to allied damage dealers.
            counter += min(24, advantage * (shred ? 78 : 115))
            let highest = magic ? pressure.frontlineEnemyMR : pressure.frontlineEnemyArmor
            let label = magic ? "MR" : "armor"
            let action = shred ? "Stack shred" : "Penetrate"
            hudReason = hudReason ?? "\(action) against ~\(Int(highest)) \(label)."
            reasons.append("\(item.name) helps against an estimated \(Int(highest)) frontline \(label).")
        }
        let healthThreshold = stat(item, "TargetBonusHealthThreshold")
        let maximumBonus = stat(item, "MaxBonusDamageVsHealth")
        if core && maximumBonus > 0 && healthThreshold > 0 {
            let targets = pressure.itemHealth.filter { $0 >= healthThreshold }.count
            if targets > 0 {
                // This bonus-health payoff helps deal damage even when an item's
                // crit chance is redundant. No Heartsteel stacks are assumed.
                offense += min(12, maximumBonus * (40 + 10 * Double(min(targets, 2))))
                reasons.append("\(item.name)'s bonus-damage threshold of \(display(healthThreshold)) bonus health is met by estimated bonuses on \(targets) enemy champion(s).")
            }
        }
        if profile.tank {
            offense += min(7, stat(item, "FlatHPPoolMod") / 75)
            if armor + mr > 0 { offense += min(5, (armor + mr) / 20) }
        }
        if profile.isEnchanter && MayhemItemTaxonomy.isEnchanterSupportItem(item) { offense += 14 }
        else if profile.support && !profile.carry && mechanics.contains(.haste) { offense += 5 }
        let text = item.effect.lowercased()
        if profile.marksmanClass && text.contains("nearby enemies") && text.contains("slow") && text.contains("move speed") {
            offense -= 3
            tradeoffs.append("\(item.name)'s nearby-enemy slow needs close positioning; that may conflict with a marksman's range advantage (class-based inference).")
        }
        if text.contains("increases your total") && text.contains("ability power") && profile.ap < 0.5 && !profile.hasApToAdConversion {
            offense -= 8
            tradeoffs.append("This item's separate AP multiplier is not credited to an AD route; its interaction with conversion is not simulated.")
        }
        if !profile.support && text.contains("allies") && (text.contains("heal") || text.contains("shield") || text.contains("nearby allies")) {
            offense -= 8
            tradeoffs.append("Ally/aura utility needs its stated trigger; it does not replace this champion's damage core.")
        }
        // These are narrow trigger relationships, not a count of shared tags.
        // Each bonus names the held effect and remains conditional on its text.
        for trigger in synergy.triggers {
            let augment = trigger.card
            let questPending = synergy.multiHydra && augment.id == MayhemAugmentID.ultraHydra &&
                MayhemItemTaxonomy.ultraHydraQuest.contains(item.id) && !synergy.ownedIDs.contains(item.id)
            if let links = augment.linkedItemIDs, links.contains(item.id),
               synergy.ownedIDs.isDisjoint(with: links) || questPending {
                offense += 14
                hudReason = "Enables your \(augment.name)."
                reasons.append("\(item.name) enables the item-specific effect of your held \(augment.name).")
                if augment.effect.localizedCaseInsensitiveContains("stacks") {
                    tradeoffs.append("The final payoff depends on stack progress, which is unknown.")
                }
            }
            if trigger.itemHaste, !text.contains("energized"),
               text.contains("cooldown") || (item.sourceCooldownSeconds ?? 0) > 0 {
                offense += 4
                reasons.append("\(augment.name)'s item haste can support \(item.name)'s stated cooldown; verify that this effect accepts item haste.")
            }
            if trigger.attack && profile.attacks && (attackSpeed > 0 || mechanics.contains(.onHit)) {
                offense += 3
                reasons.append("\(item.name)'s attack delivery supports \(augment.name)'s stated attack/on-hit interaction.")
            }
            if trigger.spell && mechanics.contains(.haste) && !profile.attacks {
                offense += 3
                reasons.append("\(item.name)'s haste can provide more opportunities for \(augment.name)'s ability-damage trigger.")
            }
        }
        if synergy.redundantAlternatives.contains(item.id) { offense -= 14 }
        var curatedBonus = 0.0
        if let curatedMatches = synergy.curatedHeldItems[item.id], !curatedMatches.isEmpty {
            let hydraQuest = synergy.multiHydra && MayhemItemTaxonomy.ultraHydraQuest.contains(item.id)
            let fitsRole: Bool
            if hydraQuest {
                fitsRole = true
            } else if profile.squishyCarry && pureDefense {
                fitsRole = item.empiricalPickRate(in: empiricalItemPickRates) >= 10
            } else if profile.conversion != nil || profile.isEnchanter {
                fitsRole = true
            } else if profile.tank {
                fitsRole = stat(item, "FlatHPPoolMod") > 0 || armor + mr > 0 || boots
            } else if profile.favorsAP {
                fitsRole = effective.abilityPower > 0 || (profile.attacks && (attackSpeed > 0 || mechanics.contains(.onHit))) || boots || pureDefense
            } else if profile.favorsAD {
                fitsRole = effective.bonusAD > 0 || attackSpeed > 0 || stat(item, "FlatCritChanceMod") > 0 || boots || pureDefense
            } else {
                fitsRole = true
            }
            // Trigger-specific pivots below have their own slot timing. Do
            // not stack a second flat curation bonus on the same interaction.
            let matches = curatedMatches.filter {
                if $0.augmentID == MayhemAugmentID.tankEngine && item.id == MayhemItemID.warmogsArmor { return profile.tank }
                if $0.augmentID == MayhemAugmentID.armoredImpact { return false }
                if $0.augmentID == MayhemAugmentID.apexInventor && text.contains("energized") { return false }
                if $0.augmentID == MayhemAugmentID.marksmage { return profile.marksmage && profile.attacks }
                if $0.augmentID == MayhemAugmentID.adapt && item.id == MayhemItemID.infinityEdge {
                    return profile.attacks || synergy.held.contains {
                        MayhemAugmentSemantics.verified(id: $0.id, name: $0.name) == .jeweledGauntlet
                    }
                }
                return true
            }
            if fitsRole && (hydraQuest || profile.acceptsSynergy(item)), let best = matches.min(by: { $0.rank < $1.rank }) {
                // Both Immolate finishes enable the same upgrade. Leave the
                // choice of resistance to matchup and component evidence.
                let immolate = MayhemItemTaxonomy.immolate.contains(item.id) && synergy.held.contains {
                    $0.id == best.augmentID && Set($0.linkedItemIDs ?? []) == MayhemItemTaxonomy.immolate.ids && !$0.effect.localizedCaseInsensitiveContains("quest")
                }
                curatedBonus = hydraQuest || immolate || best.rank == 0 ? 26.0 : (best.rank < 3 ? 19.0 : 12.0)
                offense += curatedBonus
                hudReason = hudReason ?? "Synergizes with your \(best.augmentName)."
                reasons.append("\(item.name) is a curated synergy item for your held \(best.augmentName).")
            }
        }
        if synergy.allyRosterKnown && profile.carry && core && stat(item, "FlatHPPoolMod") > 0 && !synergy.alliedFrontline {
            offense += 2
            reasons.append("No ally is source-classified Tank; this damage item also supplies health without replacing the core (class-based inference).")
        }
        if profile.support && !profile.carry && synergy.alliedAttackers > 0 && text.contains("allies") && text.contains("attack speed") {
            offense += 4
            reasons.append("The stated ally attack-speed effect has \(synergy.alliedAttackers) source-classified allied marksman recipient(s); its trigger is still required.")
        }
        if synergy.alliedItems.contains(item.id) && text.contains("nearby allies") {
            offense -= 3
            tradeoffs.append("An ally already owns this aura item; check stacking rules before duplicating it.")
        }
        if let conversion = profile.conversion {
            let rawAD = stat(item, "FlatPhysicalDamageMod"), rawAP = stat(item, "FlatMagicDamageMod")
            if rawAD + rawAP > 0 {
                reasons.append("\(item.name): \(display(rawAD)) listed bonus AD / \(display(rawAP)) AP becomes about \(display(effective.bonusAD)) bonus AD / \(display(effective.abilityPower)) AP under the confirmed conversion.")
            }
            tradeoffs.append("Stat conversion changes the item's AD/AP contribution, not its damage type, on-hit effect, trigger or scaling rules.")
            tradeoffs.append("Destination-stat fit uses source classes and ordered guides; champion scaling ratios are not simulated or inferred from the conversion itself.")
            if let scaling = item.passiveScalingStats {
                let lost = conversion.direction == .bonusADToAP ? scaling.contains(.bonusAD) || scaling.contains(.totalAD) : scaling.contains(.abilityPower)
                if lost {
                    offense -= 3
                    if conversion.direction == .bonusADToAP && scaling.contains(.totalAD) {
                        tradeoffs.append("\(item.name)'s source-proven total-AD passive term loses its bonus-AD contribution but retains base-AD scaling; other effects remain useful.")
                    } else {
                        tradeoffs.append("\(item.name) has a source-proven passive term using the consumed \(conversion.direction == .bonusADToAP ? "bonus AD" : "AP") stat; that term loses scaling. Other effects remain useful.")
                    }
                }
                let retained = conversion.direction == .bonusADToAP ? scaling.contains(.abilityPower) : scaling.contains(.bonusAD) || scaling.contains(.totalAD)
                if retained {
                    offense += 1.5
                    reasons.append("\(item.name) has a source-proven passive term using the conversion's destination stat; its exact payoff is not simulated.")
                }
            }
            if conversion.destinationAmp == nil { tradeoffs.append("An unresolved destination-stat multiplier is excluded from the numeric projection.") }
        }
        if reasons.isEmpty && offense > 0 { reasons.append("\(item.name) supplies stats used by this route's source-supported champion/build profile.") }
        return Candidate(item: item, tags: mechanics, offense: offense, curatedBonus: curatedBonus, core: core, boots: boots,
                         pureDefense: pureDefense, counter: counter, reasons: reasons, tradeoffs: tradeoffs, hudReason: hudReason)
    }
}
