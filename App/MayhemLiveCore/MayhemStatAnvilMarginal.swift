import Foundation

extension MayhemStatAnvil {
    /// KIWI uses 5 attacks/s. An unclassified snapshot retains the conservative
    /// 2.5 ceiling. Symphony's higher limit requires six Lethal Tempo stacks.
    static func attackSpeedCap(context: MayhemContext, catalog: MayhemCatalog) -> Double {
        let cards = MayhemAugmentSemantics.heldEffects(context, catalog)
        if cards.contains(.symphonyOfWar), (context.observedAugmentStacks?[MayhemAugmentID.symphonyOfWar] ?? 0) >= 6 { return 10 }
        if context.isMayhem == true || context.keystone == "Lethal Tempo" ||
            MayhemAugmentSemantics.raisesAttackSpeedCap(cards) {
            return 5
        }
        return 2.5
    }

    /// Additional attacks/s for +100% bonus AS, before conversions. A champion's
    /// scaling ratio can differ from the base rate and from the current AS.
    static func attackSpeedRatio(context: MayhemContext, catalog: MayhemCatalog) -> Double {
        let champion = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]
        let ratio = [champion?.attackSpeedRatio, champion?.baseAttackSpeed].compactMap { $0 }
            .first { $0.isFinite && $0 > 0 && $0 <= 5 } ?? 0.625
        let dualWield = MayhemAugmentSemantics.heldEffects(context, catalog).contains(.dualWield)
        return ratio * (dualWield ? MayhemAugmentSemantics.Marginal.dualWieldSpeed : 1)
    }

    /// Average individual damage ratios. Evaluating one average target instead
    /// biases the result when a team mixes low and high resistances.
    static func penetrationGain(targets: [Double], currentFraction: Double, currentFlat: Double,
                                addedFraction: Double = 0, addedFlat: Double = 0) -> Double? {
        guard !targets.isEmpty, targets.allSatisfy({ $0.isFinite }),
              [currentFraction, currentFlat, addedFraction, addedFlat].allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let remaining = max(0, 1 - currentFraction)
        let after = remaining * max(0, 1 - addedFraction)
        let sum = targets.reduce(0.0) { total, resist in
            let beforeResist = max(0, resist * remaining - currentFlat)
            let afterResist = max(0, resist * after - currentFlat - addedFlat)
            return total + ((100 + beforeResist) / (100 + afterResist) - 1)
        }
        return sum / Double(targets.count)
    }
}

extension MayhemStatAnvil.Model {
    /// Utility weights govern the ranking only. The display always uses the
    /// underlying change to the relevant attack, spell, or defensive component.
    struct Impact {
        enum Metric: String {
            case damage = "DPS", durability = "EHP", casts = "casts", armor = "vs AR", mr = "vs MR"
            case attackSpeedCap = "AS CAPPED", critCap = "CRIT CAPPED"
        }
        let fraction: Double
        let metric: Metric
        let weight: Double
        let reason: String
        init(_ fraction: Double, _ metric: Metric, _ reason: String, weight: Double = 1) {
            self.fraction = fraction
            self.metric = metric
            self.reason = reason
            self.weight = weight
        }

        var capped: Bool { metric == .attackSpeedCap || metric == .critCap }
        // Ten percent in the primary damage or survival channel is worth 60
        // points on the existing utility scale, before kit relevance.
        var points: Double { fraction * 600 * weight }

        var label: String {
            if capped { return metric.rawValue }
            let gain = String(format: "+%.1f%%", locale: Locale(identifier: "en_US_POSIX"), fraction * 100)
            return gain + " " + metric.rawValue
        }

        static func combinedLabel(_ parts: [Self], kind: MayhemShardKind, converted: Bool) -> String? {
            let gains = parts.filter { !$0.capped }
            guard let first = gains.first, gains.allSatisfy({ $0.metric == first.metric }),
                  kind != .might || converted else { return nil }
            return Self(gains.reduce(0) { $0 + $1.fraction }, first.metric, first.reason).label
        }
    }

    func marginal(_ kind: MayhemShardKind, roll: Double?, percent: Bool, prior: Double) -> Impact? {
        guard let stats = liveStats else { return nil }
        func amount(_ baseline: Double) -> Double { roll ?? baseline * prior }
        switch kind {
        case .attackDamage, .abilityPower:
            let ap = kind == .abilityPower
            return offense(stats, amount: amount(ap ? 30 : 18), ap: ap)
        case .haste:
            return haste(stats, gain: amount(16))
        case .attackSpeed:
            let speed = amount(24)
            if held.contains(.puristCaster) || hastePerSpeed != nil {
                guard !held.contains(.bigShot), let rate = hastePerSpeed else { return nil }
                return haste(stats, gain: speed * rate, converted: true)
            }
            guard let current = stats.attackSpeed, current.isFinite, current > 0 else { return nil }
            let converted = held.contains(.bigShot) ? MayhemAugmentSemantics.Marginal.bigShotConvertedSpeed : 0
            // Only the unconverted quarter is lost at the attack cap. Reserve
            // the old rounding buffer for a snapshot with an unknown mode.
            let room = max(0, cap - current)
            if converted == 0 && (room == 0 || (cap == 2.5 && current >= cap - 0.02)) {
                return Impact(0, .attackSpeedCap, "Attack speed capped")
            }
            let delta = speed / 100 * speedRatio * (1 - converted)
            let attacks = min(room, delta) / current
            let primaryAttacks = profile.attacks && (!profile.favorsAP || profile.onHitDelivery ||
                items.contains(MayhemItemID.nashorsTooth) || items.contains(MayhemItemID.guinsoosRageblade))
            let weight = primaryAttacks || marksmageRatio != nil ? 1.0 : (profile.attacks ? 0.35 : 0.16)
            if converted > 0 {
                guard let extraCrit = critDamageGain(stats, addedDamage: speed * converted * 0.0067) else { return nil }
                return Impact((1 + attacks) * (1 + extraCrit) - 1, .damage, "Big Shot → crit damage", weight: weight)
            }
            return Impact(attacks, .damage, delta > cap - current ? "Partial AS overcap" : "Faster attacks", weight: weight)
        case .crit, .critDamage:
            let chance = kind == .crit
            if chance && measuredCrit == 1 { return Impact(0, .critCap, "Over-caps crit — skip") }
            let delta = amount(25) / 100
            guard let gain = critDamageGain(stats, addedChance: chance ? delta : 0, addedDamage: chance ? 0 : delta) else { return nil }
            let relevant = (profile.attacks && !profile.favorsAP) || held.contains(.jeweledGauntlet) || held.contains(.bigShot)
            let reason = chance ? (crit + delta > 1 ? "Partial crit overcap" : "Raise crit chance")
                                : (crit == 0 ? "Needs more crit" : "Amplify crits")
            return Impact(gain, .damage, reason, weight: relevant ? 1 : 0.16)
        case .armor, .magicResist:
            let magic = kind == .magicResist
            guard let resist = magic ? stats.magicResist : stats.armor, resist.isFinite else { return nil }
            let share = magic ? pressure.magicShare : pressure.physicalShare
            let reason = magic ? (share >= 0.7 ? "AP heavy · stack MR" : "Reduce magic damage")
                               : (share >= 0.7 ? "AD heavy · armor" : "Reduce physical damage")
            let attackPressure = Double(pressure.attackAugments + pressure.critAugments)
            let weight = magic ? 1 : 1 + min(0.2, attackPressure * 0.08)
            let gain = amount(18)
            let increase = mixedResists(armor: magic ? 0 : gain, mr: magic ? gain : 0) ??
                (damageFactor(resist) / damageFactor(resist + gain) - 1) * share
            return Impact(increase, .durability, reason, weight: weight)
        case .health, .healthAndSize:
            guard let maximum = stats.maxHealth, maximum.isFinite, maximum > 0 else { return nil }
            // Existing items, growth, and past stacks already contribute to maximum.
            let delta = kind == .healthAndSize || percent ? maximum * amount(15) / 100 : amount(240) * healthMultiplier
            return Impact(delta / maximum, .durability, "Survive burst")
        case .lethality, .armorPen, .magicPen:
            let magic = kind == .magicPen
            let targets = magic ? pressure.enemyMRTotals : pressure.enemyArmorTotals
            let flat = magic ? pressure.flatMagicPen : pressure.flatArmorPen
            let fraction = magic ? pressure.magicPen : pressure.armorPen
            guard let gain = MayhemStatAnvil.penetrationGain(targets: targets, currentFraction: fraction, currentFlat: flat,
                addedFraction: percent ? amount(17.5) / 100 : 0, addedFlat: percent ? 0 : amount(12)) else { return nil }
            let relevant = magic ? (profile.magicDamage || profile.favorsAP)
                                 : ((!profile.favorsAP && (profile.physicalDamage || profile.favorsAD || profile.marksmanClass)) ||
                                    (profile.marksmage && profile.attacks))
            return Impact(gain, magic ? .mr : .armor, magic ? "Pierce magic resist" : "Pierce armor",
                          weight: relevant ? 1 : 0.15)
        default: return nil
        }
    }

    private func damageFactor(_ resist: Double) -> Double {
        resist >= 0 ? 100 / (100 + resist) : 2 - 100 / (100 - resist)
    }

    /// With real opponent item evidence, model one incoming damage mix and
    /// mitigate both channels together. Class-only reads retain the weighted
    /// mean of the two single-channel EHP estimates.
    func mixedResists(armor: Double, mr: Double) -> Double? {
        guard pressure.physicalBuilds + pressure.magicBuilds > 0,
              let ar = liveStats?.armor, let magic = liveStats?.magicResist,
              ar.isFinite, magic.isFinite else { return nil }
        func combined(_ a: Double, _ m: Double) -> Double {
            pressure.physicalShare * damageFactor(a) + pressure.magicShare * damageFactor(m)
        }
        return combined(ar, magic) / combined(ar + armor, magic + mr) - 1
    }

    /// Non-critting on-attack or spell-AP damage dilutes both AD and crit gains
    /// by the same factor. Keep this separate from Dual Wield's repeated on-hit.
    private func crittableShare(_ stats: MayhemLivePlayerStats, multiplier: Double) -> Double {
        guard let ad = stats.attackDamage, ad.isFinite, ad > 0,
              let ap = stats.abilityPower, ap.isFinite, ap > 0 else { return 1 }
        if let ratio = marksmageRatio, profile.attacks {
            return ad * multiplier / (ad * multiplier + ap * ratio)
        }
        // On AP-primary builds (e.g. AP Twisted Fate, Kayle, Azir, Gwen, mages),
        // physical auto-attacks are only a small channel beside AP scaling.
        if profile.favorsAP && !profile.hasApToAdConversion {
            return ad * multiplier / (ad * multiplier + (100 + ap) * 0.6)
        }
        return 1
    }

    private func critDamageGain(_ stats: MayhemLivePlayerStats, addedChance: Double = 0, addedDamage: Double = 0) -> Double? {
        guard let chance = measuredCrit, let multiplier = stats.critDamage, multiplier.isFinite, multiplier >= 1 else { return nil }
        let before = 1 + chance * (multiplier - 1)
        let after = 1 + min(1, chance + addedChance) * (multiplier + addedDamage - 1)
        let share = held.contains(.jeweledGauntlet) && profile.favorsAP ? 1 : crittableShare(stats, multiplier: before)
        return (after / before - 1) * share
    }

    func haste(_ stats: MayhemLivePlayerStats, gain: Double, converted: Bool = false) -> Impact? {
        guard let current = stats.abilityHaste, current.isFinite else { return nil }
        let denominator = 100 + max(0, current)
        // An extra cast within five seconds requires a known, learned spell.
        // Archmage refunds another spell at random. Neither changes the haste curve.
        let crosses = rotationCooldowns.contains { ability in
            let rate = denominator + ability.bonus
            return floor(5 * (rate + gain) / (100 * ability.base)) > floor(5 * rate / (100 * ability.base))
        }
        let archmage = held.contains(.archmage)
        // A 30% base cooldown refund can fully reset the other spell in
        // BOTH directions only if each reduced cooldown fits its partner's
        // refund. This is an opportunity, conditional on an isolated pair.
        let loop = archmage && rotationCooldowns.indices.contains { i in
            rotationCooldowns.indices.contains { j in
                guard j > i else { return false }
                let a = rotationCooldowns[i], b = rotationCooldowns[j]
                let threshold = max(100 * a.base / (0.30 * b.base) - a.bonus,
                                    100 * b.base / (0.30 * a.base) - b.bonus)
                return denominator < threshold && denominator + gain >= threshold
            }
        }
        var weight = profile.mageClass || profile.support || profile.spellRotation || converted ? 1.0 : 0.65
        if archmage { weight *= loop ? 1.50 : rotationCooldowns.count >= 2 ? 1.20 : 1.05 }
        if crosses { weight *= 1.15 }
        let reason = loop ? "Archmage pair threshold" : converted ? "Purist → haste" :
            crosses ? "Extra cast in 5s" : archmage ? "Archmage refunds" : "Faster rotations"
        return Impact(gain / denominator, .casts, reason, weight: weight)
    }

    private func offense(_ stats: MayhemLivePlayerStats, amount: Double, ap: Bool) -> Impact? {
        let adapt = held.contains(.adapt), escape = held.contains(.escapade)
        guard !(adapt && escape), conversion != nil || !(adapt || escape) else { return nil }
        let source = (bonusAD: ap ? 0.0 : amount, abilityPower: ap ? amount : 0.0)
        let delta = conversion?.project(bonusAD: source.bonusAD, abilityPower: source.abilityPower) ?? source
        let amplifier = held.contains(.goliath) ? MayhemAugmentSemantics.Marginal.goliathOffense : 1
        if delta.abilityPower > 0 {
            guard let current = stats.abilityPower, current.isFinite, current >= 0 else { return nil }
            let gain = delta.abilityPower * amplifier * (MayhemItemTaxonomy.apAmplifier.intersects(items) ? 1.30 : 1)
            if let ratio = marksmageRatio, let ad = stats.attackDamage, ad.isFinite, ad > 0, profile.attacks {
                // Marksmage's added hit is not itself multiplied by basic-attack crit.
                let attack = ad * (1 + crit * max(0, (stats.critDamage ?? 1) - 1)) + current * ratio
                return Impact(gain * ratio / attack, .damage, "Marksmage on attacks")
            }
            // A representative spell has 100 base damage and a 1.0 AP ratio.
            // A pure AP ratio would give the first shard infinite value at zero AP.
            let weight = profile.isEnchanter || marksmageRatio != nil ? 1 : max(0.1, profile.ap)
            return Impact(gain / (100 + current), .damage, ap ? "Spell scaling" : "Converts via ADAPt", weight: weight)
        }
        guard let current = stats.attackDamage, current.isFinite, current > 0 else { return nil }
        let gain = delta.bonusAD * amplifier * bigShotMultiplier
        let multiplier = 1 + crit * max(0, (stats.critDamage ?? 1) - 1)
        let weight: Double
        let reason: String
        if profile.favorsAP && !profile.hasApToAdConversion {
            weight = min(0.20, max(0.10, profile.ad))
            reason = "Low AD scaling"
        } else {
            weight = max(profile.ad, profile.attacks ? 0.85 : profile.physicalDamage ? 0.45 : 0.10)
            reason = ap ? "Converts via escAPADe" : "Attack damage"
        }
        return Impact(gain / current * crittableShare(stats, multiplier: multiplier), .damage, reason, weight: weight)
    }
}
