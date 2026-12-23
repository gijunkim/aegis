import Foundation

public struct MayhemShardAdvice: Equatable, Sendable {
    public let shard: MayhemShard
    /// Marginal utility points on a common scale. Not a win probability.
    public let score: Int
    public let best: Bool
    public let reason: String
    public let comparison: String?
    /// Modeled change for this roll alone. Independent of the utility score.
    public let impactLabel: String?

    public var isEstimate: Bool {
        shard.kind == .twoRandom || shard.kind == .fortune || shard.kind == .shardholder ||
            shard.kind.parts.contains(where: { shard.rolls[$0] == nil })
    }
}

extension MayhemStatAnvil {
    /// Retain lane order. The player can still see partial scores while Vision
    /// resolves a third card, but the star requires all three options.
    public static func rank(_ shards: [MayhemShard], context: MayhemContext, catalog: MayhemCatalog,
                            liveCritChance: Double? = nil, liveStats: MayhemLivePlayerStats? = nil) -> [MayhemShardAdvice] {
        guard !shards.isEmpty else { return [] }
        var current = context
        if let liveStats { current.liveStats = liveStats }
        let model = Model(current, catalog, liveCritChance)
        let needsOdds = shards.contains { $0.kind == .twoRandom || $0.kind == .fortune || $0.kind == .shardholder }
        let pool = needsOdds ? ordinaryPool.map { model.utility(MayhemShard(kind: $0)).points } : []
        let draws = drawEstimates(pool)
        let values: [RankedRoll] = shards.map { shard in
            switch shard.kind {
            case .twoRandom:
                return (draws.pair, "Equal-odds EV estimate", nil)
            case .fortune:
                // Only spend the immediate visible payout. Future payments,
                // additional rounds and unobserved gold are never credited.
                guard let payout = shard.rolls[.fortune] else { return (0, "Check gold payout", nil) }
                return (draws.bestOfThree * payout / 750, "Gold → anvil EV", nil)
            case .shardholder:
                // Existing shard inventory is unobservable. Compare a single
                // additional average draw and make that horizon explicit.
                guard let percent = shard.rolls[.shardholder] else { return (0, "Check shard stacks", nil) }
                return (draws.pair / 2 * percent / 100, "Est. per future roll", nil)
            default: return model.utility(shard)
            }
        }
        let scores = values.map { Int(max(0, min(999, $0.points.rounded()))) }
        let winner = values.indices.max { values[$0].points < values[$1].points }
        let random = shards.firstIndex { $0.kind == .twoRandom }
        let fortune = shards.firstIndex { $0.kind == .fortune && $0.rolls[.fortune] != nil }
        return shards.indices.map { index in
            let best = shards.count == 3 && winner == index && scores[index] > 0
            var comparison: String?
            if best, let other = [random, fortune].compactMap({ $0 }).first(where: { $0 != index && scores[index] > scores[$0] }) {
                let label = other == random ? "2 Random" : "Fortune"
                comparison = "+\(scores[index] - scores[other]) vs \(label)"
            }
            return MayhemShardAdvice(shard: shards[index], score: scores[index], best: best,
                                     reason: values[index].reason, comparison: comparison,
                                     impactLabel: values[index].label)
        }
    }

    // Unknown draw rates. Use a uniform ordinary pool, excluding special
    // payouts and prismatic-only effects. Two random draws have additive
    // expected value 2 E[X]. For a new 750g anvil we can choose the best of
    // three distinct offers. Sorted value i wins C(i, 2) of C(n, 3) triples.
    static let ordinaryPool: [MayhemShardKind] = [
        .attackDamage, .abilityPower, .attackSpeed, .haste, .armor, .magicResist, .health, .crit,
        .lethality, .magicPen, .moveSpeed, .omnivamp, .healShield, .tenacity, .unbreakable, .swiftness, .might
    ]

    static func drawEstimates(_ pool: [Double]) -> (pair: Double, bestOfThree: Double) {
        guard pool.count >= 3 else { return (0, 0) }
        let n = Double(pool.count)
        let weighted = pool.sorted().enumerated().reduce(0.0) { sum, entry in
            let i = Double(entry.offset)
            return sum + entry.element * i * (i - 1) / 2
        }
        return (2 * pool.reduce(0, +) / n, weighted / (n * (n - 1) * (n - 2) / 6))
    }

    typealias RankedRoll = (points: Double, reason: String, label: String?)
    private typealias Utility = (points: Double, reason: String)
    struct Model {
        let profile: MayhemBuildPlanner.Profile
        let pressure: MayhemBuildPlanner.Pressure
        let held: Set<MayhemAugmentEffect>
        let items: Set<Int>
        let crit: Double
        let health: Double
        let conversion: MayhemStatConversion?
        let hastePerSpeed: Double?
        let benefitsFromMana: Bool

        let liveStats: MayhemLivePlayerStats?
        let measuredCrit: Double?
        let cap: Double
        let speedRatio: Double
        let marksmageRatio: Double?
        let bigShotMultiplier: Double
        let healthMultiplier: Double
        let rotationCooldowns: [(base: Double, bonus: Double)]

        init(_ context: MayhemContext, _ catalog: MayhemCatalog, _ liveCritChance: Double?) {
            liveStats = context.liveStats
            cap = attackSpeedCap(context: context, catalog: catalog)
            speedRatio = attackSpeedRatio(context: context, catalog: catalog)
            pressure = MayhemBuildPlanner.pressure(context, catalog)
            let gear = context.ownedItemIDs.compactMap { catalog.items[$0] }
            items = Set(context.ownedItemIDs.map { catalog.items[$0]?.purchaseFormID ?? $0 })
            let cards = context.heldSelectionConfirmed ? Set(context.heldAugmentIDs).compactMap { catalog.augments[$0] } : []
            held = MayhemAugmentSemantics.heldEffects(context, catalog)
            let equipment = gear.reduce(0.0) { $0 + MayhemBuildPlanner.stat($1, "FlatCritChanceMod") }
            let grants = cards.reduce(0.0) { sum, card in
                var plain = card
                plain.effect = card.effect.replacingOccurrences(of: "%i:scaleCrit%", with: "")
                return sum + MayhemCriticalStrike.grantedChance(plain)
            }
            // The live fraction already includes equipment, augments and prior anvils.
            measuredCrit = (liveStats?.critChance ?? liveCritChance).flatMap { $0.isFinite && $0 >= 0 ? min(1, $0) : nil }
            crit = measuredCrit ?? min(1, equipment + grants)
            marksmageRatio = cards.compactMap(\.attackAPRatio).first { $0.isFinite && $0 > 0 && $0 <= 10 }
                ?? (held.contains(.marksmage) ? MayhemAugmentSemantics.Marginal.marksmageAP : nil)
            bigShotMultiplier = MayhemAugmentSemantics.Marginal.bigShotMultiplier(held, patch: context.patch ?? catalog.patch)
            healthMultiplier = MayhemAugmentSemantics.Marginal.healthMultiplier(held, stacks: context.observedAugmentStacks)
            health = gear.reduce(0.0) { $0 + MayhemBuildPlanner.stat($1, "FlatHPPoolMod") }
            let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
            rotationCooldowns = (catalog.champions[key]?.basicAbilities ?? [:]).compactMap { slot, spell in
                guard ["Q", "W", "E"].contains(slot), let rank = context.spellRanks?[slot], rank > 0,
                      let cooldowns = spell.baseCooldownSecondsByRank, rank <= cooldowns.count,
                      cooldowns[rank - 1].isFinite, cooldowns[rank - 1] > 0 else { return nil }
                let bound = cards.filter { $0.boundAbilitySlot == slot }
                if bound.contains(where: { MayhemAugmentSemantics.resolve(name: $0.name, matching: .exact) == .oneHitWonder }) { return nil }
                let bonus = bound.reduce(0.0) { sum, card in
                    let prefix = "Your \(slot) ability gains ", suffix = " ability haste."
                    guard card.effect.hasPrefix(prefix), card.effect.hasSuffix(suffix),
                          let value = Double(card.effect.dropFirst(prefix.count).dropLast(suffix.count)),
                          (0...1000).contains(value) else { return sum }
                    return sum + value
                }
                return (cooldowns[rank - 1], bonus)
            }
            benefitsFromMana = catalog.champions[key]?.resourceType?.lowercased() == "mana" &&
                held.contains(.mindToMatter) && !held.contains(.noManaNoProblem)
            hastePerSpeed = MayhemStatProjection.activeRules(context: context, catalog: catalog)
                .first { $0.rule.kind == .consumeSource && $0.rule.source == .attackSpeedPercent }?.rule.rate
                ?? (held.contains(.puristCaster) ? MayhemAugmentSemantics.Marginal.puristHaste : nil)
            var direction = MayhemBuildPlanner.profile(context: context, catalog: catalog, guide: [])
            conversion = direction.conversion ?? MayhemAugmentSemantics.Marginal.fallbackConversion(held)
            if conversion != nil || held.contains(.adapt) || held.contains(.escapade) {
                // Gear bought as conversion fuel can point in the opposite
                // direction to the native kit. Preserve the kit's scaling.
                var native = context
                native.ownedItemIDs = []
                let kit = MayhemBuildPlanner.profile(context: native, catalog: catalog, guide: [], applyConversion: false)
                direction.ad = max(direction.ad, kit.ad)
                direction.ap = max(direction.ap, kit.ap)
            }
            profile = direction
        }

        // Directional priors in displayed units. A measured magnitude replaces
        // the rarity prior so higher rolls never collect two premiums.
        func utility(_ shard: MayhemShard) -> RankedRoll {
            var multiplier: Double
            switch shard.tier {
            case .gold: multiplier = 1.30
            case .prismatic: multiplier = 1.65
            default: multiplier = 1
            }
            if shard.kind.parts.count == 2 { multiplier *= 0.64 }
            if shard.kind == .swiftness, let speed = shard.rolls[.attackSpeed], let ah = shard.rolls[.haste],
               let stats = liveStats, let rate = hastePerSpeed, !held.contains(.bigShot),
               let joint = haste(stats, gain: speed * rate + ah, converted: true) {
                return (joint.points * profile.intent.weight(for: .haste), joint.reason, joint.label)
            }
            if shard.kind == .unbreakable, let armor = shard.rolls[.armor], let mr = shard.rolls[.magicResist],
               let gain = mixedResists(armor: armor, mr: mr) {
                let joint = Impact(gain, .durability, "Survive mixed damage")
                return (joint.points * profile.intent.weight(for: .armor), joint.reason, joint.label)
            }
            let parts = shard.kind.parts.map { part -> (points: Double, reason: String, impact: Impact?) in
                let roll = shard.rolls[part], percent = shard.percentRolls.contains(part)
                let weight = profile.intent.weight(for: part == .attackSpeed && hastePerSpeed != nil ? .haste : part)
                if let impact = marginal(part, roll: roll, percent: percent, prior: multiplier) {
                    // Estimate points for unread rolls, never print an invented percentage.
                    return (impact.points * weight, impact.reason, roll != nil || impact.capped ? impact : nil)
                }
                let fallback = unit(part, magnitude: roll, percent: percent, prior: multiplier)
                return (fallback.points * weight, fallback.reason, nil)
            }
            guard let first = parts.first else { return (0, "Check roll", nil) }
            guard parts.count > 1 else { return (first.points, first.reason, first.impact?.label) }
            let strongest = parts.max { $0.points < $1.points } ?? first
            let impacts = parts.compactMap(\.impact)
            // Never add separate rates (e.g. casts and basic attacks).
            let sameAttack = marksmageRatio != nil && profile.attacks && liveStats?.attackDamage.map { $0 > 0 } == true
            let label = impacts.count == parts.count ? Impact.combinedLabel(impacts, kind: shard.kind,
                converted: conversion != nil || sameAttack) : nil
            return (parts.reduce(0) { $0 + $1.points }, strongest.reason, label)
        }

        private func unit(_ kind: MayhemShardKind, magnitude: Double?, percent: Bool, prior: Double) -> Utility {
            func scaled(_ reference: Double, _ base: Double, _ reason: String) -> Utility {
                let multiple = magnitude.map { $0 / reference } ?? prior
                return (base * min(3, multiple), reason)
            }
            let spellsCrit = held.contains(.jeweledGauntlet)
            let bigShot = held.contains(.bigShot)
            let caster = held.contains(.puristCaster) || hastePerSpeed != nil
            let stackers = pressure.healthStackers >= 2
            let tanks = profile.tank || health >= 900
            switch kind {
            case .attackDamage, .abilityPower:
                let sourceAP = kind == .abilityPower
                let intoAD = conversion?.direction == .apToBonusAD || held.contains(.escapade)
                let intoAP = conversion?.direction == .bonusADToAP || held.contains(.adapt)
                guard !(intoAD && intoAP) else { return (0, "Check conversion order") }
                let usesAP = intoAP || (!intoAD && sourceAP)
                let converted = usesAP != sourceAP
                let affinity = usesAP ? profile.ap : profile.ad
                var weight = 12 + 60 * affinity
                if usesAP && (profile.isEnchanter || held.contains(.marksmage)) { weight = max(weight, 62) }
                if !usesAP && profile.attacks && !profile.favorsAP { weight = max(weight, 54) }
                if usesAP && MayhemItemTaxonomy.apAmplifier.intersects(items) { weight *= 1.20 }
                if held.contains(.goliath) || (!usesAP && bigShot) { weight *= 1.10 }
                let reference = sourceAP ? 30.0 : 18.0
                if let conversion {
                    let ratio = converted ? conversion.rate * reference / (usesAP ? 30 : 18) : 1
                    weight *= min(2, max(0, ratio * (1 + (conversion.destinationAmp ?? 0))))
                }
                if converted { return scaled(reference, weight, usesAP ? "Converts via ADAPt" : "Converts via escAPADe") }
                if affinity < 0.4 && weight < 40 { return scaled(reference, weight, "Low scaling") }
                return scaled(reference, weight, usesAP ? "Boost spell power" : "Boost attack damage")
            case .haste:
                return scaled(16, profile.mageClass || profile.support || profile.spellRotation ? 70 : 47, "Faster rotations")
            case .attackSpeed:
                if caster && bigShot { return (0, "Check conversion order") }
                if caster {
                    let factor = hastePerSpeed.map { min(2, $0 * 24 / 16) } ?? 1
                    return scaled(24, 70 * factor, "Purist → haste")
                }
                if bigShot { return scaled(24, 8 + crit * 78, "Big Shot → crit damage") }
                guard profile.attacks else { return scaled(24, 11, "Few basic attacks") }
                let primaryAttacks = !profile.favorsAP || profile.onHitDelivery ||
                    items.contains(MayhemItemID.nashorsTooth) || items.contains(MayhemItemID.guinsoosRageblade)
                if !primaryAttacks { return scaled(24, 34, "Secondary attack speed") }
                if stackers { return scaled(24, 85, "More hits vs tanks") }
                return scaled(24, profile.onHitDelivery || items.contains(MayhemItemID.bladeOfTheRuinedKing) ? 79 : 67, "Faster attacks")
            case .armor, .magicResist:
                let magic = kind == .magicResist
                let threat = magic ? pressure.magic : pressure.physical
                let other = magic ? pressure.physical : pressure.magic
                let share = threat + other > 0 ? threat / (threat + other) : 0.5
                let weight = 14 + share * 57 + (tanks ? 13 : 0) + (benefitsFromMana ? 14 : 0)
                if share >= 0.7 { return scaled(18, weight, magic ? "AP heavy · stack MR" : "AD heavy · armor") }
                if benefitsFromMana { return scaled(18, weight, "Protect mana-based HP") }
                return scaled(18, weight, magic ? "Reduce magic damage" : "Reduce physical damage")
            case .health, .healthAndSize:
                var weight = tanks ? 66.0 : 46.0
                if MayhemItemTaxonomy.healthToDamage.intersects(items) { weight += 12 }
                let reason: String
                if held.contains(.goliath) { weight *= MayhemAugmentSemantics.Marginal.goliathHealth; reason = "Goliath amplifies HP" }
                else if held.contains(.tankEngine) { weight += 22; reason = "Tank Engine scaling" }
                else { reason = "Survive burst" }
                if kind == .healthAndSize { return scaled(15, weight + (benefitsFromMana ? 18 : 8), reason) }
                return scaled(240, weight, reason)
            case .crit:
                guard crit < 1 else { return (0, "Over-caps crit — skip") }
                let offered = magnitude ?? 25 * prior
                let usable = min(offered, (1 - crit) * 100)
                let adAttacks = profile.attacks && !profile.favorsAP
                let weight = spellsCrit || bigShot ? 88.0 : (adAttacks ? 64.0 : 12.0)
                let reason = usable + 0.001 < offered ? "Partial crit overcap" :
                    (spellsCrit ? MayhemAugmentEffect.jeweledGauntlet.rawValue : (bigShot ? "Fuel Big Shot" : "Raise crit chance"))
                return (weight * usable / 25, reason)
            case .critDamage:
                return scaled(25, 6 + crit * (spellsCrit || (profile.attacks && !profile.favorsAP) ? 80 : 28),
                              crit < 0.25 ? "Needs more crit" : (spellsCrit ? "Amplify spell crits" : "Amplify crits"))
            case .lethality, .armorPen:
                let physical = (!profile.favorsAP && (profile.physicalDamage || profile.favorsAD || profile.marksmanClass)) ||
                    (profile.marksmage && profile.attacks)
                return scaled(12, physical ? (profile.assassinClass ? 79 : 60) : 10,
                              physical ? "Burst softer targets" : "Low physical output")
            case .magicPen:
                let magic = profile.magicDamage || profile.favorsAP
                if percent && magic && pressure.itemMR.filter({ $0 >= 40 }).count >= 2 {
                    return scaled(17.5, 90, "Pierce stacked MR")
                }
                return scaled(percent ? 17.5 : 12, magic ? (stackers ? 78 : 69) : 10,
                              magic ? (stackers ? "Pen vs HP stackers" : "Pierce magic resist") : "Low magic output")
            case .moveSpeed:
                return scaled(8, profile.carry ? 67 : 52, "Dodge and reposition")
            case .omnivamp:
                return scaled(8, profile.carry ? 67 : 34, "Sustain through trades")
            case .healShield:
                let healer = profile.isEnchanter || held.contains(.soulSiphon) || items.contains(MayhemItemID.moonstoneRenewer)
                return scaled(12, healer ? 84 : 16, healer ? "Amplify sustain" : "Little healing power")
            case .tenacity:
                let kits = pressure.reducibleControl
                return scaled(15, 12 + 21 * Double(min(kits, 4)), kits == 0 ? "No CC confirmed" : "\(kits) CC kits · break free")
            case .might, .swiftness, .unbreakable, .twoRandom, .fortune, .shardholder:
                return (0, "Check roll")
            }
        }
    }
}
