import MayhemLiveCore

extension MayhemCompAugmentFit {
    typealias Hit = (weight: Int, tag: String, reason: String)

    /// A build is one source of evidence. The engine already credits an
    /// explicit plan and linked/curated equipment. Only add the remainder.
    private static func equipmentCredit(_ card: MayhemAugment, _ context: MayhemContext) -> Int {
        let gear = context.ownedItemIDs
        let entry = MayhemAugmentItemGuide.bundled.entries[card.id]
        let curated = entry?.matches(card) == true ? entry?.items ?? [] : []
        let count = Set(curated).intersection(gear).count
        let linked = card.linkedItemIDs?.contains(where: gear.contains) == true
        return MayhemAegisRating.equipmentCredit(count: count, itemFit: linked ? 5 : 0)
    }

    static func situational(_ card: MayhemAugment, effect: MayhemAugmentEffect?, tags: Set<MechanicTag>,
                            match: MatchProfile, context: MayhemContext, defense: Bool,
                            tacticalDefense: Bool, credited: Int?) -> [Hit] {
        typealias Rules = MayhemAugmentSemantics
        var hits = [Hit]()
        let build = match.build
        let intent = build.intent
        let damage = [.crit, .onHit, .lethality, .apBurn, .apBurst].contains(intent)
        let attacks = Rules.hasTrait(.attackScaling, effect: effect) || !tags.isDisjoint(with: [.onHit, .attackSpeed])
        let spells = Rules.hasTrait(.spellScaling, effect: effect) || !tags.isDisjoint(with: [.abilityPower, .magicPenetration])
        let crit = Rules.hasTrait(.critPayoff, effect: effect) || tags.contains(.criticalStrike)
        let cappedDefense = effect == .tankItOrLeaveIt && !build.critPayoff
        let needsDamage = match.playerIsBacklineCarry && match.allyFrontlineExcludingPlayer >= 2 &&
            match.allyCarriesExcludingPlayer <= 1
        let pureDefense = cappedDefense || (defense && !tacticalDefense)
        let losesAP = effect == .marksmage && (build.conversion == .apToBonusAD ||
            (intent == .onHit && build.abilityPower == 0))
        let onPlan = losesAP ? 0 : Rules.adjustment(for: card, intent: intent)

        // Only observed gear supplies the Auto preference. Never reward a
        // source stat twice after conversion or promise an unverified proc.
        if build.declared == .auto && intent != .auto && card.statConversion == nil {
            var points = max(-4, min(5, onPlan))
            if build.conversion != nil && !tags.isDisjoint(with: [.attackDamage, .abilityPower]) { points = 0 }
            if damage && pureDefense && (match.allyCount < 2 || match.allyFrontlineExcludingPlayer > 0) {
                points = needsDamage ? 0 : -3
            }
            if match.playerCanFrontline && intent == .tank && (defense || tacticalDefense) {
                if defense || Rules.hasTrait(.defense, effect: effect) { points = max(4, points) }
            }
            if points > 0 {
                points -= credited ?? equipmentCredit(card, context)
                if points > 0 { hits.append((points, intent.title.uppercased(), "Amplifies your \(intent.title) core")) }
            } else if points < 0 {
                hits.append((min(-3, points), "OFF BUILD", "Low payoff for your \(intent.title) core"))
            }
        } else if build.declared != .auto && damage && pureDefense && !needsDamage && onPlan == 0 &&
                    (match.allyCount < 2 || match.allyFrontlineExcludingPlayer > 0) {
            hits.append((-3, "OFF BUILD", "Low payoff for your \(intent.title) core"))
        }
        if intent == .crit && effect == .shadowRunner && match.mobileAttacker {
            hits.append((3, "KITING", "Use the speed after repositioning to keep landing crits"))
        }

        // Opportunity cost of a protected backline. Targeted answers to
        // live burst, hard control or dive retain their defensive value.
        if needsDamage {
            if pureDefense {
                let why = cappedDefense ? "Allied frontline covers you. Crit defense chance caps at 50%" :
                    "Allied frontline covers you. Prioritize damage"
                hits.append((match.allyCarriesExcludingPlayer == 0 ? -5 : -3, "ENOUGH FRONTLINE", why))
            } else if !cappedDefense && (onPlan >= 4 || intent == .auto) &&
                        ((attacks && match.attackCarry) || (crit && intent == .crit) || (spells && match.spellCarry)) {
                let reason = intent == .onHit ? "Your frontline needs sustained On-Hit damage" :
                    "Your frontline needs sustained damage behind it"
                hits.append((match.allyCarriesExcludingPlayer == 0 ? 3 : 2, "NEED DPS", reason))
            }
        }
        if match.allySupports >= 2 && damage {
            if Rules.hasTrait(.supportOnly, effect: effect) {
                hits.append((-3, "SUPPORT COVERED", "Allies already cover team protection"))
            } else if !needsDamage && (onPlan > 0 || tags.contains(.crowdControl)) {
                hits.append((2, "NEED DPS", "Two supports can keep your damage online"))
            }
        }
        if match.playerCanMixDamage && match.allyCount >= 3 {
            let physical = tags.contains(.physicalDamage) && !tags.contains(.magicDamage)
            let magic = tags.contains(.magicDamage) && !tags.contains(.physicalDamage)
            if (match.allyAP >= 3 && physical) || (match.allyAD >= 3 && magic) {
                hits.append((2, "MIX DAMAGE", "Split damage makes one-resist builds less effective"))
            }
        }
        // The patch curve is already added by the rating. Supply a small
        // fallback only for unmeasured slots, never a second timing bonus.
        let stacking = Rules.hasTrait(.slowStacks, effect: effect)
        let immediate = Rules.hasTrait(.immediateProtection, effect: effect)
        if stacking || immediate {
            let slot = match.round
            let curve = MayhemMetaPriors.bundled.slotTimingSignal(for: card.id, slot: slot)
            let hasAnchor = effect == .steelYourHeart && context.ownedItemIDs.contains(MayhemItemID.heartsteel)
            if curve == nil && !hasAnchor {
                if stacking && slot == 1 && context.gameTime < 300 {
                    hits.append((2, "EARLY STACKS", "Time to stack across several fights"))
                } else if stacking && (slot >= 3 || context.gameTime >= 720) {
                    let late = slot == 4 || context.gameTime >= 900
                    hits.append((late ? -4 : -2, "LATE STACKS", "Few fights left to build stacks"))
                } else if immediate && slot == 4 {
                    hits.append((2, "FIGHT NOW", "Protection is ready for the next fight"))
                }
            }
        }
        return hits
    }
}
