import Foundation

extension MayhemBuildPlanner {
    // A single fight-defining healer can warrant a mage's damage slot. A
    // conditional kit or a lifesteal item needs corroboration from other players.
    private enum Sustain { case priority, repeatable, conditional, equipment }

    private static func combatSustain(_ key: String, player: MayhemPlayer, catalog: MayhemCatalog,
                                      reaction: MayhemEnemyAugmentReaction? = nil) -> Sustain? {
        if (reaction ?? MayhemEnemyAugmentReaction(player, catalog: catalog)).signals.contains(.sustain) { return .priority }
        if ["Conqueror", "Fleet Footwork", "Grasp of the Undying"].contains(player.keystone ?? "") ||
            player.summonerSpells.contains("Heal") {
            // Existing kit or item evidence takes priority over single-use healing.
            if let native = nativeSustain(key, player: player, catalog: catalog) { return native }
            return .conditional
        }
        return nativeSustain(key, player: player, catalog: catalog)
    }

    private static func nativeSustain(_ key: String, player: MayhemPlayer, catalog: MayhemCatalog) -> Sustain? {
        switch MayhemChampionTraits[key].sustain {
        case .priority:
            return .priority
        case .repeatable:
            return .repeatable
        case .bruiserForm:
            // Form is unavailable. A bruiser core supports the possibility
            // of Rhaast, whereas a lethality build alone is insufficient.
            if player.items.contains(where: { MayhemItemTaxonomy.sustainBuild.contains($0) }) { return .conditional }
        case .conditional:
            // Contact, scaling or ultimate-dependent healing is a secondary
            // signal once sustained fights become plausible. Last hits and
            // incidental regeneration or post-death recovery need separate
            // equipment evidence before spending a Wounds slot.
            if MayhemChampionTraits[key].has(.incidentalRecovery) { break }
            if player.level >= 6 || player.items.contains(where: { id in
                guard let item = catalog.items[id] else { return false }
                return item.isFinished && stat(item, "FlatHPPoolMod") >= 300
            }) { return .conditional }
        case .none:
            // No native heal. Equipment and observed effects still count.
            break
        }
        return hasCombatHealingItem(player, catalog: catalog) ? .equipment : nil
    }

    static func hasCombatHealingItem(_ player: MayhemPlayer, catalog: MayhemCatalog) -> Bool {
        player.items.contains { id in
            guard let item = catalog.items[id], item.isFinished, item.occupiesBuildSlot, !item.isBoot,
                  (item.purchaseFormID ?? id) != MayhemItemID.mawOfMalmortius else { return false }
            let steal = stat(item, "PercentLifeStealMod")
            return item.tags.contains(.healing) || steal >= 0.08 || (steal == 0 && item.tags.contains(.lifesteal)) ||
                item.effect.localizedCaseInsensitiveContains("omnivamp") ||
                MayhemItemTaxonomy.combatHealing.contains(item.id)
        }
    }

    public static func hasCombatSustain(_ player: MayhemPlayer, catalog: MayhemCatalog) -> Bool {
        combatSustain(MayhemCatalogDecoder.normalizeChampionKey(player.championKey), player: player, catalog: catalog) != nil
    }

    public struct Pressure: Equatable, Sendable {
        var physical = 0.0
        var magic = 0.0
        var attacks = 0.0
        var attackBuilds: [String] = []
        var possibleAttackers: [String] = []
        var openingPhysicalRoles = 0
        var heavyPhysicalAttacks: Bool {
            (attacks >= 3 && physical > 0 && physical >= magic * 1.8) ||
                (openingPhysicalRoles >= 4 && possibleAttackers.count + attackBuilds.count >= 3 && magic < 2)
        }
        var reducibleControl = 0
        var persistentSlows = 0
        var physicalBuilds = 0
        var magicBuilds = 0
        var magicThreats = 0
        public var needsDedicatedMR: Bool { magicThreats >= 4 }
        var heavyMagic: Bool { magicBuilds >= 3 && magic >= 3 * physical }
        var heavyPhysical: Bool { physicalBuilds >= 3 && physical >= 3 * magic }
        var kitHealers: [String] = []
        var conditionalHealers: [String] = []
        var itemHealers: [String] = []
        public var healingThreat: Int { kitHealers.count + conditionalHealers.count + itemHealers.count }
        var hasPriorityHealer = false
        public internal(set) var alliedWounds = 0
        var reactiveAllies = 0
        var ownProactiveWounds = false
        var healing: Bool { healingThreat > 0 && alliedWounds < 2 }
        var needsWounds: Bool { healing && (!kitHealers.isEmpty || healingThreat >= 2) }
        public var heavySustain: Bool { hasPriorityHealer || healingThreat >= (kitHealers.isEmpty ? 3 : 2) }
        public var prefersWoundsPen: Bool {
            needsWounds && heavySustain && !ownProactiveWounds &&
                (alliedWounds == 0 || kitHealers.count >= 2)
        }
        var needsMagicOnHitWounds = false
        var armor = false
        var magicResist = false
        var itemMR: [Double] = []
        var itemArmor: [Double] = []
        var itemHealth: [Double] = []
        var healthStackers: Int { itemHealth.filter { $0 >= 700 }.count }
        var killLeader: String?
        var hotEnemy: String?
        enum CarryChannel { case attacks, critical, physical, magic }
        var carryChannel: CarryChannel?
        var carryReason: String? {
            guard let carryChannel, let name = hotEnemy ?? killLeader else { return nil }
            return carryChannel == .magic ? "Magic resist against \(name)'s burst." :
                "Armor against \(name)'s physical damage."
        }

        func coversCarry(_ item: MayhemItem) -> Bool {
            // Boots alone do not answer a fed carry. Count one substantial
            // matching defense, including hybrid offensive purchases.
            guard let carryChannel, !item.isBoot else { return false }
            return stat(item, carryChannel == .magic ? "FlatSpellBlockMod" : "FlatArmorMod") >= 30
        }

        // Comparable to a guide slot plus a popular purchase. These weights
        // never stack for a champion who is both hot and the kill leader.
        func carryCounters(for profile: Profile, critCarry: Bool) -> [Int: Double] {
            guard let carryChannel, !profile.isEnchanter else { return [:] }
            let frontline = profile.tank || (profile.fighterClass && !profile.marksmanClass && !critCarry)
            switch carryChannel {
            case .magic:
                if profile.tank { return [MayhemItemID.forceOfNature: 44] }
                if profile.favorsAD {
                    return profile.attacks ? [MayhemItemID.witsEnd: 44, MayhemItemID.mawOfMalmortius: 38] : [MayhemItemID.mawOfMalmortius: 44]
                }
                if profile.favorsAP && !profile.tank { return [MayhemItemID.bansheesVeil: 42] }
                return frontline ? [MayhemItemID.forceOfNature: 40] : [:]
            case .attacks, .critical, .physical:
                if profile.hasApToAdConversion || (profile.favorsAP && !profile.tank) {
                    return [MayhemItemID.zhonyasHourglass: 44]
                }
                guard frontline else { return [:] }
                if carryChannel == .critical {
                    return profile.tank && profile.usesMana
                        ? [MayhemItemID.randuinsOmen: 54, MayhemItemID.frozenHeart: 38]
                        : [MayhemItemID.randuinsOmen: 54]
                }
                if carryChannel == .attacks {
                    if profile.tank {
                        return profile.usesMana
                            ? [MayhemItemID.frozenHeart: 54, MayhemItemID.randuinsOmen: 34]
                            : [MayhemItemID.randuinsOmen: 54]
                    }
                    return [MayhemItemID.deathsDance: 44, MayhemItemID.randuinsOmen: 38]
                }
                return profile.tank ? [MayhemItemID.randuinsOmen: 40] : [MayhemItemID.deathsDance: 40]
            }
        }
        var enemyArmorTotals: [Double] = []
        var enemyMRTotals: [Double] = []
        private func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(1, values.count)) }
        public var averageEnemyArmor: Double { mean(enemyArmorTotals) }
        public var averageEnemyMR: Double { mean(enemyMRTotals) }
        // Use the most resistant target as the frontline bound for each damage type.
        public var frontlineEnemyArmor: Double { enemyArmorTotals.max() ?? 0 }
        public var frontlineEnemyMR: Double { enemyMRTotals.max() ?? 0 }
        var physicalShare: Double { physical + magic > 0 ? physical / (physical + magic) : 0.5 }
        var magicShare: Double { 1 - physicalShare }
        var enemySnowballCount = 0
        var enemyExhaustCount = 0
        var enemyBarrierHealCount = 0
        var allyExhaustCount = 0
        public internal(set) var augmentWarnings: [String] = []
        public internal(set) var spikes = MayhemEnemySpikes()
        var armorAugments = 0
        var magicResistAugments = 0
        var healthAugments = 0
        var attackAugments = 0
        var critAugments = 0
        var diveAugments = 0
        var shieldThreat = 0.0
        public var hasShieldPressure: Bool { shieldThreat >= 1 }
        var heartsteel = false
        var alliedShieldCut = false
        var diveThreat: Bool { diveAugments > 0 || enemySnowballCount >= 3 }
        public var summonerSignals: [String] {
            var signals: [String] = []
            if enemySnowballCount >= 3 { signals.append("\(enemySnowballCount) Marks") }
            if enemyExhaustCount >= 2 { signals.append("\(enemyExhaustCount) Exhaust") }
            if enemyBarrierHealCount >= 2 { signals.append("\(enemyBarrierHealCount) Barrier/Heal") }
            return signals
        }

        /// The comparison is against one flat-penetration slot. Percent sources
        /// combine multiplicatively and flat penetration cannot go below zero.
        var armorPen = 0.0, magicPen = 0.0, flatArmorPen = 0.0, flatMagicPen = 0.0
        func penetrationAdvantage(fraction: Double, magic: Bool) -> Double {
            let current = magic ? magicPen : armorPen
            let flat = magic ? flatMagicPen : flatArmorPen
            let alternative = magic ? 15.0 : 18.0
            func advantage(_ resist: Double) -> Double {
                let residual = resist * (1 - current)
                let viaFlat = max(0, residual - flat - alternative)
                let viaPercent = max(0, residual * (1 - fraction) - flat)
                return (viaFlat - viaPercent) / (100 + viaPercent)
            }
            let targets = magic ? enemyMRTotals : enemyArmorTotals
            guard let frontline = targets.max() else { return 0 }
            return (mean(targets.map(advantage)) + advantage(frontline)) / 2
        }

        func reaction(_ id: Int, for profile: Profile) -> (points: Double, reason: String)? {
            let ad = profile.ad >= 0.5 && !profile.favorsAP && !profile.isEnchanter
            let ap = profile.ap >= 0.5 && !profile.favorsAD && !profile.isEnchanter
            let front = profile.tank || (ad && !profile.squishyCarry)
            switch id {
            case MayhemItemID.serpentsFang where (ad || profile.conversion?.direction == .bonusADToAP && ap) && shieldThreat >= 1 && !alliedShieldCut:
                return (min(42, 30 + 5 * shieldThreat), "Cut enemy shields with Serpent's Fang.")
            case MayhemItemID.blackCleaver where ad && armorAugments > 0:
                return (profile.marksmanClass ? 12 : 28, "Shred armor for physical follow-up.")
            case MayhemItemTaxonomy.critPenetration:
                guard ad && armorAugments > 0 else { return nil }
                return (profile.marksmanClass ? 24 : 15, "Penetrate the armored frontline.")
            case MayhemItemID.bladeOfTheRuinedKing where (profile.attacks || profile.fighterClass) && ad &&
                (healthAugments > 0 || spikes.health >= 2 || heartsteel) && !heavyMagic:
                return (healthAugments > 0 || spikes.health >= 2 ? 22 : 6, "Current-health hits punish extra health.")
            case MayhemItemID.liandrysTorment where ap && spikes.health > 0:
                return (22, "Burn through extra health.")
            case MayhemItemTaxonomy.directMagicPen:
                guard ap && spikes.mr > 0 && !needsMagicOnHitWounds else { return nil }
                return (16, "Penetrate their magic resist.")
            case MayhemItemID.bloodlettersCurse where ap && spikes.health + spikes.mr > 0:
                return (13, "Stack MR shred for allied magic damage.")
            case MayhemItemID.frozenHeart where front && (attackAugments > 0 || spikes.attacks >= 2):
                return (23, "Slow nearby attackers.")
            case MayhemItemID.randuinsOmen where front && (attackAugments + critAugments > 0 || spikes.crits > 0):
                return (spikes.crits > 0 ? 28 : 13, "Armor against attack and crit pressure.")
            case MayhemItemID.thornmail where front && attackAugments > 0:
                return (healing ? 20 : 9, "Punish repeated attacks.")
            case MayhemItemID.platedSteelcaps where attackAugments > 0 || spikes.attacks >= 2:
                return (profile.squishyCarry ? 5 : 12, "Reduce incoming basic attack damage.")
            case MayhemItemID.zhonyasHourglass where ap && (diveThreat || critAugments > 0 || spikes.burst > 0):
                return (20, "Use stasis against their burst.")
            case MayhemItemID.bansheesVeil where ap && diveThreat && magic > 0:
                return (16, "Block the opening spell.")
            case MayhemItemID.deathsDance where ad && (diveThreat || critAugments > 0 || spikes.physicalBurst >= 2) && physical > 0:
                return (16, "Survive the first burst.")
            case MayhemItemID.steraksGage where front && ad && diveThreat:
                return (15, "Shield the first dive.")
            case MayhemItemID.kaenicRookern where front && spikes.magicBurst > 0:
                return (18, "Absorb their magic burst.")
            case MayhemItemID.mawOfMalmortius where ad && magic > 0:
                // A secondary burst build must not displace the answer to a fed physical carry.
                guard diveThreat || (spikes.magicBurst > 0 && magic > physical &&
                                      (carryChannel == nil || carryChannel == .magic)) else { return nil }
                return (18, "Shield against magic burst.")
            default: return nil
            }
        }

        // At most two live signals. Leave ordinary mixed teams quiet.
        public var callouts: [String] {
            var labels: [String] = []
            var warnings = augmentWarnings
            if let hotEnemy {
                let focus = warnings.firstIndex { $0.hasPrefix(hotEnemy + " · ") }
                let detail = focus.map { warnings.remove(at: $0) } ?? hotEnemy
                labels.append("Hot \(detail)")
            }
            labels += warnings
            labels += summonerSignals
            if heavySustain && !ownProactiveWounds && alliedWounds == 0 {
                labels.append("Cut healing")
            }
            if let killLeader, killLeader != hotEnemy { labels.append("Fed \(killLeader)") }
            if heavyMagic { labels.append("AP heavy") }
            if heavyPhysical { labels.append("AD heavy") }
            if healthStackers >= 3 { labels.append("\(healthStackers) HP stackers") }
            if reducibleControl >= 3 { labels.append("\(reducibleControl) CC kits") }
            if attackBuilds.count >= 3 && !heavyPhysical { labels.append("Auto heavy") }
            return Array(labels.prefix(2))
        }

        public var telemetry: [String: any Sendable] {
            [
                "enemySnowballs": enemySnowballCount, "enemyExhausts": enemyExhaustCount,
                "allyExhausts": allyExhaustCount, "enemyBarrierHeal": enemyBarrierHealCount,
                "averageEnemyArmor": averageEnemyArmor, "averageEnemyMR": averageEnemyMR,
                "frontlineEnemyArmor": frontlineEnemyArmor, "frontlineEnemyMR": frontlineEnemyMR,
                "physical": physical, "magic": magic, "attacks": attacks, "physicalBuilds": physicalBuilds,
                "magicBuilds": magicBuilds, "attackBuilds": attackBuilds.count, "heavyMagic": heavyMagic,
                "heavyPhysical": heavyPhysical, "heavyPhysicalAttacks": heavyPhysicalAttacks,
                "armor": armor, "magicResist": magicResist, "healthStackers": healthStackers,
                "reducibleControl": reducibleControl, "persistentSlows": persistentSlows,
                "healingThreat": healingThreat, "kitHealers": kitHealers, "conditionalHealers": conditionalHealers,
                "itemHealers": itemHealers, "hasPriorityHealer": hasPriorityHealer, "heavySustain": heavySustain,
                "healing": healing, "needsWounds": needsWounds,
                "alliedWounds": alliedWounds, "reactiveAllies": reactiveAllies, "ownProactiveWounds": ownProactiveWounds,
                "needsMagicOnHitWounds": needsMagicOnHitWounds, "callouts": callouts
            ]
        }

        static func penetrationFraction(_ item: MayhemItem, magic: Bool) -> Double {
            if item.id == (magic ? MayhemItemID.bloodlettersCurse : MayhemItemID.blackCleaver) { return 0.30 }
            return min(1, stat(item, magic ? "MagicPenetrationFraction" : "ArmorPenetrationFraction"))
        }

        func needsCounter(_ item: MayhemItem, for profile: Profile, empiricalItemPickRates: [Int: Double]) -> Bool {
            let id = item.id
            if reaction(id, for: profile) != nil { return true }
            if profile.usesPhysicalPenetration && profile.ad >= 0.5 && MayhemItemTaxonomy.percentArmorPen.contains(id),
               penetrationAdvantage(fraction: Self.penetrationFraction(item, magic: false), magic: false) > 0.08 { return true }
            if profile.usesMagicPenetration && profile.ap >= 0.5 && MayhemItemTaxonomy.percentMagicPen.contains(id),
               penetrationAdvantage(fraction: Self.penetrationFraction(item, magic: true), magic: true) > 0.08 { return true }
            if id == MayhemItemID.mortalReminder && prefersWoundsPen && profile.favorsAD { return true }
            let antiHeal = MayhemItemTaxonomy.finishedWounds.ids
            if antiHeal.contains(id), empiricalItemPickRates[id, default: 0] < 1,
               antiHeal.contains(where: { empiricalItemPickRates[$0, default: 0] >= 1 }) { return false }
            switch id {
            case MayhemItemID.morellonomicon: return healing && profile.ap >= 0.5 &&
                ((!profile.tank && (profile.mageClass || profile.support)) || needsMagicOnHitWounds)
            case MayhemItemTaxonomy.adWounds: return healing && profile.ad >= 0.5
            case MayhemItemID.thornmail: return healing && profile.tank
            case MayhemItemID.witsEnd: return heavyMagic && profile.attacks && profile.marksmanClass
            case MayhemItemID.deathsDance: return heavyPhysical && profile.favorsAD && profile.carry
            case MayhemItemID.zhonyasHourglass: return physical > 0 && profile.ap >= 0.5 && !profile.tank
            case MayhemItemID.bansheesVeil: return magic > 0 && profile.ap >= 0.5 && !profile.tank
            case MayhemItemTaxonomy.physicalCarryMR: return magic > 0 && profile.ad >= 0.5 && !profile.tank
            case MayhemItemTaxonomy.magicResistCore: return magic > 0 && profile.tank
            case MayhemItemTaxonomy.attackDefense: return physical > 0 && profile.tank
            default: return false
            }
        }
    }

    public static func pressure(_ context: MayhemContext, _ catalog: MayhemCatalog) -> Pressure {
        var result = Pressure()
        let stats = context.liveStats
        result.armorPen = stats?.armorPenetrationPercent ?? 0
        result.magicPen = stats?.magicPenetrationPercent ?? 0
        result.flatArmorPen = (stats?.armorPenetrationFlat ?? 0) + (stats?.physicalLethality ?? 0)
        result.flatMagicPen = (stats?.magicPenetrationFlat ?? 0) + (stats?.magicLethality ?? 0)
        result.allyExhaustCount = context.allies.filter { $0.summonerSpells.contains("Exhaust") }.count +
            (context.summonerSpells?.contains("Exhaust") == true ? 1 : 0)
        result.alliedShieldCut = context.allies.contains { MayhemItemTaxonomy.shieldCut.intersects($0.items) } ||
            MayhemItemTaxonomy.shieldCut.intersects(context.ownedItemIDs)
        var warnings: [(Int, String)] = []
        // Reactive thorns require the target to attack their wearer. Count
        // proactive appliers separately, including their wound components.
        result.alliedWounds = context.allies.filter { MayhemItemTaxonomy.proactiveWounds.intersects($0.items) }.count
        result.reactiveAllies = context.allies.filter { MayhemItemTaxonomy.reactiveWounds.intersects($0.items) }.count
        result.ownProactiveWounds = MayhemItemTaxonomy.proactiveWounds.intersects(context.ownedItemIDs)
        // Only name a standout when the full scoreboard is known. Display
        // catalog names exclusively and bound the label to the available space.
        let leaderboard = context.enemies.compactMap { enemy in enemy.kills.map { (enemy.championKey, $0) } }
            .sorted { $0.1 > $1.1 }
        if leaderboard.count == 5, leaderboard[0].1 >= 8, leaderboard[0].1 - leaderboard[1].1 >= 4,
           let name = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(leaderboard[0].0)]?.name,
           !name.isEmpty, name.count <= 10 {
            result.killLeader = name
        }
        for enemy in context.enemies {
            let normalizedKey = MayhemCatalogDecoder.normalizeChampionKey(enemy.championKey)
            let items = enemy.items.compactMap { catalog.items[$0] }
            let reaction = MayhemEnemyAugmentReaction(enemy, catalog: catalog)
            if enemy.summonerSpells.contains("Mark") { result.enemySnowballCount += 1 }
            if enemy.summonerSpells.contains("Exhaust") { result.enemyExhaustCount += 1 }
            result.enemyBarrierHealCount += enemy.summonerSpells.filter { $0 == "Barrier" || $0 == "Heal" }.count
            // Count distinct carriers. A repeatable ally shield plus a
            // second independent shield can justify a specialist purchase.
            let protectsTeam = MayhemChampionTraits[normalizedKey].has(.allyShields)
            let shieldItem = enemy.items.contains { MayhemItemTaxonomy.shieldSources.contains($0) }
            let hasShield = protectsTeam || shieldItem || enemy.keystone == "Guardian" || enemy.summonerSpells.contains("Barrier")
            // Locket protects a group. A personal Lifeline or Barrier counts half as much.
            let groupShield = reaction.signals.contains(.shield) || enemy.items.contains(MayhemItemID.locketOfTheIronSolari)
            result.shieldThreat += groupShield ? 1 : (hasShield ? 0.5 : 0)
            if reaction.signals.contains(.attacks) { result.attackAugments += 1 }
            if reaction.signals.contains(.armor) { result.armorAugments += 1 }
            if reaction.signals.contains(.magicResist) { result.magicResistAugments += 1 }
            if reaction.signals.contains(.health) { result.healthAugments += 1 }
            if reaction.signals.contains(.critical) { result.critAugments += 1 }
            if reaction.signals.contains(.dive) { result.diveAugments += 1 }
            let itemHP = items.reduce(0.0) { $0 + stat($1, "FlatHPPoolMod") }
            result.itemMR.append(items.reduce(0.0) { $0 + stat($1, "FlatSpellBlockMod") })
            result.itemArmor.append(items.reduce(0.0) { $0 + stat($1, "FlatArmorMod") })
            let ad = items.reduce(0.0) { $0 + stat($1, "FlatPhysicalDamageMod") }
            let ap = items.reduce(0.0) { $0 + stat($1, "FlatMagicDamageMod") }
            let mechanics = items.reduce(into: Set<MechanicTag>()) { $0.formUnion(tags($1)) }
            let weight = enemy.level >= context.level + 2 || (enemy.kills ?? 0) >= 5 ? 1.5 : 1.0
            let champion = catalog.champions[normalizedKey]
            let hot = context.momentum?.hotEnemyChampionKey == enemy.championKey
            if hot { result.hotEnemy = champion?.name }
            if let alert = reaction.alert, let name = champion?.name {
                warnings.append((alert.priority, "\(name) · \(alert.name)"))
            }
            let totals = MayhemDefenseStats.estimate(champion).totals(level: enemy.level,
                itemArmor: result.itemArmor.last ?? 0, itemMR: result.itemMR.last ?? 0,
                itemHP: itemHP, augments: reaction.ids)
            result.enemyArmorTotals.append(totals.armor)
            result.enemyMRTotals.append(totals.mr)
            result.itemHealth.append(totals.bonusHP)
            if champion?.hasReducibleSpellCC == true { result.reducibleControl += 1 }
            if MayhemChampionTraits[normalizedKey].has(.persistentSlow) || enemy.items.contains(MayhemItemID.rylaisCrystalScepter) || enemy.items.contains(MayhemItemID.seryldasGrudge) {
                result.persistentSlows += 1
            }
            // A lone crit/lethality item also fits spell builds. Look for attack
            // speed, a crit build, or crit backed by a matching marksman profile.
            let marksman = champion?.tags.contains(.marksman) == true
            // Before purchases, three likely attackers plus a fourth physical role
            // can justify defensive boots even though each class signal is weak.
            if enemy.level == 1, ap == 0, let classes = champion?.tags,
               marksman || (classes.contains(.fighter) && !classes.contains(.mage)) {
                result.openingPhysicalRoles += 1
            }
            let crit = items.reduce(0.0) { $0 + stat($1, "FlatCritChanceMod") }
            let attackSpeed = items.reduce(0.0) { $0 + stat($1, "PercentAttackSpeedMod") }
            // Count each opponent once on each axis, even when their gear
            // and several confirmed augments all point in the same direction.
            let signals = reaction.signals
            if MayhemItemTaxonomy.healthStacker.intersects(enemy.items) { result.heartsteel = true }
            if signals.contains(.health) || itemHP >= 700 || MayhemItemTaxonomy.healthStacker.intersects(enemy.items) { result.spikes.health += 1 }
            if signals.contains(.armor) || (result.itemArmor.last ?? 0) >= 65 { result.spikes.armor += 1 }
            if signals.contains(.magicResist) || (result.itemMR.last ?? 0) >= 55 { result.spikes.mr += 1 }
            if signals.contains(.critical) || crit >= 0.4 { result.spikes.crits += 1 }
            if signals.contains(.attacks) || attackSpeed >= 0.4 || crit >= 0.4 { result.spikes.attacks += 1 }
            if signals.contains(.shield) || shieldItem { result.spikes.shields += 1 }
            if signals.contains(.dive) { result.spikes.engage += 1 }
            let burst = signals.contains(.burst)
            let caster = ap > ad || (ad == 0 && champion?.tags.contains(.mage) == true)
            if caster && (burst || ap >= 180 || (ap >= 90 && enemy.items.contains(where: { MayhemItemTaxonomy.apBurstThreat.contains($0) }))) {
                result.spikes.magicBurst += 1
            } else if !caster && (burst || (ad >= 100 && enemy.items.contains(where: { MayhemItemTaxonomy.adBurstThreat.contains($0) }))) {
                result.spikes.physicalBurst += 1
            }
            let attackRune = ["Lethal Tempo", "Hail of Blades", "Press the Attack"].contains(enemy.keystone ?? "")
            // Use the standout's own build, independent of team-wide damage.
            // Prefer recent momentum when the kill leader is someone else.
            if let champion, hot || (result.hotEnemy == nil && result.killLeader == champion.name) {
                if ap > ad || (ad == 0 && champion.tags.contains(.mage) && !marksman) {
                    result.carryChannel = .magic
                } else if ad > 0 || marksman || champion.tags.contains(.fighter) || champion.tags.contains(.assassin) {
                    if MayhemChampionTraits[normalizedKey].has(.innateCrit) || crit >= 0.4 || reaction.signals.contains(.critical) {
                        result.carryChannel = .critical
                    } else if marksman || attackRune || attackSpeed >= 0.15 || reaction.signals.contains(.attacks) {
                        result.carryChannel = .attacks
                    } else { result.carryChannel = .physical }
                }
            }
            if reaction.signals.contains(.attacks) {
                result.physical += 0.65 * weight
            }
            if attackRune || reaction.signals.contains(.attacks) || attackSpeed >= 0.15 || crit >= 0.4 || (crit >= 0.15 && marksman && ad > ap) {
                result.attacks += (reaction.signals.contains(.attacks) ? 1.5 : 1) * weight
                result.attackBuilds.append(champion?.name ?? normalizedKey.capitalized)
            } else if marksman && ap == 0 {
                result.attacks += 0.4 * weight
                result.possibleAttackers.append(champion?.name ?? normalizedKey.capitalized)
            }
            if ad > 0 { result.physical += 2 * weight }
            if ap > 0 { result.magic += 2 * weight }
            if ad == 0, ap == 0, let champion {
                if champion.tags.contains(.marksman) { result.physical += 0.5 * weight }
                if champion.tags.contains(.mage) { result.magic += 0.5 * weight }
                if !champion.tags.contains(.marksman) && !champion.tags.contains(.mage) &&
                    !Set(champion.tags).intersection([.fighter, .assassin]).isEmpty { result.physical += 0.25 * weight }
            }
            if ad >= 65, ad > ap * 1.5 { result.physicalBuilds += 1 }
            if ap >= 100, ap > ad * 1.5 { result.magicBuilds += 1 }
            if (ap >= 100 && ap > ad * 1.5) || (ap == 0 && ad == 0 &&
                (champion?.tags.contains(.mage) == true || MayhemChampionTraits[normalizedKey].has(.magicDamage))) {
                result.magicThreats += 1
            }
            let sustain = combatSustain(normalizedKey, player: enemy, catalog: catalog, reaction: reaction)
            if signals.contains(.sustain) || sustain == .equipment { result.spikes.sustain += 1 }
            switch sustain {
            case .priority:
                result.hasPriorityHealer = true
                fallthrough
            case .repeatable: result.kitHealers.append(normalizedKey)
            case .conditional: result.conditionalHealers.append(normalizedKey)
            case .equipment: result.itemHealers.append(normalizedKey)
            case nil: break
            }
            result.armor = result.armor || mechanics.contains(.armor) || reaction.signals.contains(.armor)
            result.magicResist = result.magicResist || mechanics.contains(.magicResist) || reaction.signals.contains(.magicResist)
        }
        result.augmentWarnings = warnings.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }.prefix(2).map(\.1)
        // A hybrid frontliner can apply proactive wounds after committing
        // to two actual magic on-hit items. Generic AP or a template is insufficient.
        if result.kitHealers.count >= 2, result.alliedWounds == 0 {
            result.needsMagicOnHitWounds = Set(context.ownedItemIDs).filter { id in
                guard let item = catalog.items[id], item.isFinished, stat(item, "FlatMagicDamageMod") > 0 else { return false }
                let mechanics = tags(item)
                return mechanics.contains(.onHit) && mechanics.contains(.magicDamage)
            }.count >= 2
        }
        return result
    }

    /// During shopping only, spend a spare slot on immediate coverage when
    /// the core is out of reach. Never require selling a component or delaying
    /// an affordable completion. Check the actual recipe after the detour.
    static func woundComponent(_ c: MayhemContext, catalog: MayhemCatalog, core: MayhemItem,
                                       gold: Int, equipped: [MayhemItem]) -> (item: MayhemItem, cost: Int)? {
        guard c.allies.count == 4, c.enemies.count == 5, equipped.contains(where: { !$0.isBoot }),
              equipped.count < 5 || (equipped.count == 5 && MayhemItemTaxonomy.proactiveWounds.contains(core.id)),
              c.ownedItemIDs.allSatisfy({ catalog.items[$0] != nil }) else { return nil }
        let p = MayhemBuildPlanner.pressure(c, catalog)
        guard p.alliedWounds == 0, !p.ownProactiveWounds, p.heavySustain, !p.kitHealers.isEmpty else { return nil }
        let profile = MayhemBuildPlanner.profile(context: c, catalog: catalog, guide: [core.id])
        guard !profile.tank, !profile.isEnchanter, profile.conversion == nil else { return nil }
        let id: Int
        let build = MayhemBuildEvidence(context: c, catalog: catalog)
        if MayhemItemTaxonomy.adWounds.contains(core.id) {
            id = MayhemItemID.executionersCalling
        } else if core.id == MayhemItemID.morellonomicon {
            id = MayhemItemID.oblivionOrb
        } else if build.committedOnHit {
            id = build.abilityPower >= 80 ? MayhemItemID.oblivionOrb : MayhemItemID.executionersCalling
        } else if profile.favorsAP && profile.usesMagicPenetration { id = MayhemItemID.oblivionOrb }
        else if profile.favorsAD && (profile.attacks || profile.physicalDamage) { id = MayhemItemID.executionersCalling }
        else { return nil }
        let multiHydra = MayhemCoachEngine.allowsMultiHydra(context: c, catalog: catalog)
        guard let item = catalog.items[id], item.purchasable, item.isMayhemShopVerified,
              item.maps.contains(12), item.minimumLevel <= c.level, item.requiredChampion == nil,
              item.requiredAttackForm == nil, !item.isFinished,
              item.effect.localizedCaseInsensitiveContains("Wounds"),
              let cost = MayhemCoachEngine.completionCost(item: item, owned: c.ownedItemIDs, catalog: catalog),
              cost > 0, cost <= gold,
              let after = MayhemCoachEngine.inventoryAfterPurchase(item, inventory: c.ownedItemIDs, catalog: catalog,
                                                                   allowMultiHydra: multiHydra),
              let completed = MayhemCoachEngine.inventoryAfterPurchase(core, inventory: after, catalog: catalog,
                                                                       allowMultiHydra: multiHydra),
              !completed.contains(id) || completed.filter({ catalog.items[$0]?.occupiesInventorySlot != false }).count < 6
        else { return nil }
        return (item, cost)
    }
}
