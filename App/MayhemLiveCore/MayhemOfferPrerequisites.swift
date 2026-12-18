import Foundation

enum MayhemOfferPrerequisites {
    private static func assessment(_ score: Int?, _ reason: String, _ tradeoff: String, label: String? = nil) -> MayhemOfferAssessment {
        MayhemOfferAssessment(assessed: score != nil, score: score ?? 0,
            label: label ?? score.map { $0 >= 6 ? "Contextual fit" : $0 > 0 ? "Possible fit" : "No clear preference" } ?? "Needs review",
            reasons: [reason], tradeoffs: [tradeoff])
    }

    static func assess(_ augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog, plan: [Int]) -> MayhemOfferAssessment? {
        let text = augment.effect.lowercased()
        if augment.requiresAbilityBinding == true {
            guard let slot = augment.boundAbilitySlot else {
                let what = (augment.sourceSummary ?? augment.effect)
                    .replacingOccurrences(of: "[unknown selected ability]", with: "the assigned spell")
                    .replacingOccurrences(of: #"\[unknown[^\]]*\]"#, with: "?", options: .regularExpression)
                return assessment(nil, "Check which spell. " + what,
                    "Its value depends on the assigned ability and how often you use it.", label: "Check spell")
            }
            if text.range(of: #"^your [qwe] ability gains [0-9]+(?:\.[0-9]+)? ability haste\.$"#, options: .regularExpression) != nil,
               let ability = catalog.champions[context.championKey]?.basicAbilities?[slot] {
                return haste(slot: slot, ability: ability, context: context, catalog: catalog)
            }
            return assessment(nil, "The effect refers to \(slot), but its interaction with the current ability is unresolved.",
                "Slot-specific effects only apply to that spell.")
        }
        if let assessment = MayhemStackAndManaOffers.assess(augment, context: context, catalog: catalog) { return assessment }
        if text.hasPrefix("your spin abilities gain") {
            return assessment(nil, "This card only enhances spells classified as spins. That classification is missing from the champion data.",
                "The damage and haste grants cannot be applied to every spell that looks like a spin.")
        }
        if text.hasPrefix("reduce max health by"), text.contains("[unknown value:") {
            return assessment(nil, "You give up maximum health. The true-damage amount for your champion is unresolved.",
                "Treat the health term as a cost. Its sign matters when comparing survival against the extra damage.")
        }
        if text.hasPrefix("on ability damage, fire"), text.contains("missiles"), text.contains("[unknown value:") {
            return assessment(nil, "The critical-strike grant is known. The triggered missiles have unresolved count or damage.",
                "A critical-strike item alone cannot determine whether the whole card beats the alternatives.")
        }
        if text.contains("ignore pain is increased to"), text.contains("[unknown value:") {
            return assessment(nil, "The named item's damage deferral and takedown healing are unresolved for your champion.",
                "Owning Death's Dance enables its passive, but does not determine what the upgrade adds.")
        }
        if text.range(of: #"^damaging with your ultimate polymorphs enemies for [0-9.]+ seconds? \([0-9.]+ second cooldown\)\.$"#, options: .regularExpression) != nil {
            return ultimateHit(context: context, catalog: catalog)
        }
        let draw = (text.contains("random") && (text.contains("augment") || text.contains("dragon soul"))) ||
            (text.contains("gain ") && (text.contains("stat anvil") || text.contains("statanvil%")))
        if draw && (text.hasPrefix("gain") || text.hasPrefix("transmute")) {
            let exchangesHeld = text.hasPrefix("transmute all of your augments")
            let reason = exchangesHeld && context.heldSelectionConfirmed && !context.heldAugmentIDs.isEmpty
                ? "This exchanges your \(context.heldAugmentIDs.count) confirmed held augment(s), including their present synergies."
                : "The potential reward is known, but the next draw is unknown."
            return assessment(nil, reason, "The available draws and their probabilities are needed to compare this gamble with a guaranteed effect. Nothing has been rolled yet.", label: "Random reward")
        }
        if let amount = numeral(in: text, pattern: #"^receive (\d+) gold\."#) {
            guard let next = plan.first, let item = catalog.items[next],
                  let cost = MayhemCoachEngine.completionCost(item: item, owned: context.ownedItemIDs, catalog: catalog) else {
                return assessment(nil, "This adds \(amount) gold. No next purchase has been established.", "The equipment and shop timing determine its impact.")
            }
            let gap = max(0, cost - Int(context.gold))
            if gap == 0 { return assessment(1, "\(item.name) is already affordable.", "The gold can help a later purchase, while another card could deliver its effect sooner.") }
            if gap <= amount { return assessment(6, "The gold covers your \(gap)-gold gap to \(item.name).", "You still need a shop opportunity. The other cards can offer benefits beyond that one purchase.") }
            return assessment(2, "You would still need \(gap - amount) gold for \(item.name).", "The grant advances that purchase without completing it at your next shop by itself.")
        }
        guard let linked = augment.linkedItemIDs, !linked.isEmpty else { return nil }
        if text.contains("heartsteel") && text.contains("stacks") && (text.contains("quest") || text.contains("requirement")) {
            let owned = context.ownedItemIDs.contains(MayhemItemID.heartsteel)
            return assessment(nil, owned ? "You already own Heartsteel; its current item stack count is missing." : "The payoff requires buying and stacking Heartsteel.",
                "Kill counts and augment-stack counts cannot establish when this item quest will pay out.")
        }
        if linked.count > 1 && text.contains("quest: gain") {
            let owned = linked.filter(context.ownedItemIDs.contains).count
            return assessment(nil, "Your inventory contains \(owned) of the \(linked.count) named quest items.",
                "This quest tracks acquisitions. Current inventory does not tell us which purchases have already counted toward the reward.")
        }
        if linked.count > 1 && (text.contains("quest: possess") || text.contains("requirement: possess")) {
            let missing = linked.filter { !context.ownedItemIDs.contains($0) }
            let names = missing.compactMap { catalog.items[$0]?.name }.joined(separator: " and ")
            if missing.isEmpty { return assessment(7, "You already own the equipment named in the possession requirement.", "The reward depends on keeping those items until the quest resolves.") }
            let inPlan = !plan.isEmpty && missing.allSatisfy(plan.contains)
            return assessment(inPlan ? 3 : 0, "The quest still requires \(names.isEmpty ? "additional equipment" : names).",
                inPlan ? "Your route already includes each missing item, but the reward arrives after those purchases." : "Completing it changes at least one planned purchase or requires committing to a new build.")
        }
        return nil
    }

    /// Only direct damage identified in the isolated R description qualifies.
    /// A form's subsequent attacks, or damage mentioned as a condition, are ambiguous.
    private static func ultimateHit(context: MayhemContext, catalog: MayhemCatalog) -> MayhemOfferAssessment {
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let ultimate = catalog.champions[key]?.ultimateDescription?.lowercased() ?? ""
        let sealed = context.heldSelectionConfirmed && context.heldAugmentIDs.contains { id in
            guard let a = catalog.augments[id], a.evidence != .unknown else { return false }
            let effect = a.effect.lowercased()
            return effect.contains("your ultimate ability is sealed") || effect.contains("cannot use your ultimate ability")
        }
        if sealed {
            return MayhemOfferAssessment(assessed: true, score: -6, label: "Trigger unavailable",
                reasons: ["Your confirmed augment seals R. You cannot land the required damaging ultimate."],
                tradeoffs: ["Only a confirmed seal disables the trigger."], triggerBlocked: true)
        }
        let hit = ultimate.range(of: #"\b(?:deals?|dealing|does) (?:physical |magic |true |heavy )?damage\b|\b(?:damages|damaging) (?:nearby |all )?(?:enemies|champions)\b|lunge at a marked target for heavy damage"#, options: .regularExpression) != nil
        guard hit, !ultimate.contains("first attack in this form"), !ultimate.contains("[unknown") else {
            return assessment(nil, "The source does not establish that R itself applies qualifying damage for this champion.",
                "Damage from a follow-up attack, a teammate, or another spell cannot be assumed to trigger the polymorph.")
        }
        let charm = ultimate.contains("charms enemies hit") || ultimate.contains("stuns the first champion hit")
        let nearby = ultimate.contains("damages nearby enemies") && ultimate.contains("he gains")
        let enemyMelee = context.enemies.filter {
            let tags = catalog.champions[$0.championKey]?.tags ?? []
            return tags.contains(.fighter) || tags.contains(.tank)
        }.count
        if charm {
            return assessment(3, "Your R deals damage and already controls the target. Polymorph may overlap that control.",
                "Overlapping control durations cannot be added together as extra disabled time.")
        }
        if nearby {
            return assessment(enemyMelee >= 2 ? 6 : 3, enemyMelee >= 2
                ? "Your R damages enemies near you. Multiple opposing fighters or tanks can give you targets in that radius."
                : "Your R damages enemies near you. Reaching an opponent is the limiting step.",
                "Team roles suggest possible contact. Positions, immunity and the augment cooldown still limit the proc.")
        }
        return assessment(5, "The R description identifies direct damage that can trigger the polymorph.",
            "The ultimate must hit a champion. Multiple ticks or targets do not guarantee multiple polymorphs through the augment cooldown.")
    }

    private static func haste(slot: String, ability: MayhemBasicAbility, context: MayhemContext, catalog: MayhemCatalog) -> MayhemOfferAssessment {
        let text = ability.description.lowercased()
        let identified = "\(slot) (\(ability.name))"
        let variableForm = text.contains("main-hand weapon") || (text.contains("hammer stance") && text.contains("cannon stance"))
        guard !variableForm else {
            return assessment(nil, "The effect of \(identified) depends on the current weapon or form.",
                "The snapshot does not identify which version will be available for the next cast.")
        }
        // "Super charges themself" describes a buff, even when the rest of the
        // description independently contains a real charge or recast mechanic.
        let timingText = text.replacingOccurrences(of: #"\bsuper[- ]?charges?\b"#, with: "empowers", options: .regularExpression)
        guard !["recast", "toggle", "charges", "resets the cooldown", "switches between", "transforms into"].contains(where: timingText.contains) else {
            return assessment(nil, "The haste applies to \(identified). Its repeat-cast timing is unresolved.", "Charge recovery, recasts and alternate forms can use different timing rules.")
        }
        let rank = context.spellRanks?[slot]
        if rank == 0 {
            return assessment(0, "\(identified) is unlearned. This gives you no extra casts yet.",
                "The haste can help once you learn the spell.")
        }
        guard let cooldowns = ability.baseCooldownSecondsByRank, let shortest = cooldowns.min(), let longest = cooldowns.max() else {
            return assessment(nil, "The haste applies to \(identified). Its base cooldown is unknown.", "Its repeat-cast timing is unresolved.")
        }
        func seconds(_ value: Double) -> String {
            value.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...2))) + "s"
        }
        let timing: String
        let shortestRelevantCooldown: Double
        if let rank {
            guard (1...6).contains(rank), cooldowns.indices.contains(rank - 1) else {
                return assessment(nil, "The source has no base cooldown for \(identified) at the observed rank.",
                    "Its current repeat-cast timing is unresolved.")
            }
            shortestRelevantCooldown = cooldowns[rank - 1]
            timing = "At rank \(rank), its listed base cooldown is \(seconds(shortestRelevantCooldown))."
        } else {
            shortestRelevantCooldown = shortest
            let range = shortest == longest ? seconds(shortest) : "\(seconds(shortest))–\(seconds(longest))"
            timing = "Its listed base cooldown is \(range) across published ranks. Your rank is unknown."
        }
        guard shortestRelevantCooldown >= 2 else {
            return assessment(nil, "The haste applies to \(identified); the value of further shortening its cooldown is unresolved.", timing)
        }
        let control = text.range(of: #"\b(stunn?ing|stuns?|roots?|rooting|knocks? up|immobili[sz]es?|taunts?|charms?) (?:all |nearby |the |his |her |an? )?(?:enemies|enemy|targets?|opponents?|them)\b"#, options: .regularExpression) != nil
        let protection = text.range(of: #"\b(shields?|heals?) (?:a |an |nearby |target |targeted |all )?(?:allies|ally|allied)"#, options: .regularExpression) != nil
        let selfShield = text.contains("pulls up a shield, protecting") || text.contains("shields herself") || text.contains("shields himself")
        let damage = text.range(of: #"\b(?:deals?|dealing|does|inflicts?) (?:additional |bonus |heavy )?(?:magic |physical |true )?damage\b|\b(?:damages|damaging) (?:a |an |nearby |all )?(?:target|enemy|enemies)\b|blasts an enemy unit with magic damage"#, options: .regularExpression) != nil
        let attacks = text.contains("next attack") || text.contains("next basic attack")
        let properties = context.ownedItemIDs.compactMap { catalog.items[$0] }
        let attacksSupported = properties.contains { ($0.stats["PercentAttackSpeedMod"] ?? 0) > 0 || ($0.stats["FlatPhysicalDamageMod"] ?? 0) > 0 }
        let allyCarry = context.allies.contains { catalog.champions[$0.championKey]?.tags.contains(.marksman) == true }
        let frontlineEnemy = context.enemies.contains { catalog.champions[$0.championKey]?.tags.contains(.fighter) == true || catalog.champions[$0.championKey]?.tags.contains(.assassin) == true }
        let trade = "\(timing) Range, mana and opportunities to cast still limit the benefit."
        if protection { return assessment(allyCarry ? 6 : 4, "More casts of \(identified) can protect \(allyCarry ? "your allied marksman" : "an ally").", trade) }
        if control { return assessment(frontlineEnemy ? 6 : 4, "More casts of \(identified) give you another control tool\(frontlineEnemy ? " against a potential dive" : "").", trade) }
        if selfShield {
            return assessment(4, "More casts of \(identified) can give you another self-shield.", trade)
        }
        let selfSpeed = text.range(of: #"\b(?:themself|themselves|himself|herself) to (?:get|gain) (?:dramatically )?increased (?:move|movement) and attack speed\b"#, options: .regularExpression) != nil
        if selfSpeed {
            let limit = text.contains("temporarily slowed after the effect ends") ? "\(trade) The spell also slows you after each speed burst." : trade
            return assessment(attacksSupported ? 5 : 3, "More casts of \(identified) give you more opportunities to reposition with the movement-speed burst or attack during its attack-speed window.", limit)
        }
        if attacks && attacksSupported { return assessment(5, "The haste on \(identified) supports repeated empowered attacks with your attack build.", trade) }
        if damage { return assessment(3, "The haste can bring the damage from \(identified) back sooner.", trade) }
        return assessment(nil, "The affected ability is \(identified); its role in this fight is unclear.", trade)
    }

    private static func numeral(in text: String, pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text), let value = Int(text[range]), (1...100_000).contains(value) else { return nil }
        return value
    }
}
