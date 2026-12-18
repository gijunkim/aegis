import Foundation

/// Bounded qualitative comparisons of literal source mechanics. These scores
/// are ordering hints, not damage estimates, measured strength or win chances.
/// A recognized family can still return `assessed == false`: seeing a trigger
/// word is not evidence that the player can use it or that all clauses are known.
enum MayhemContextualOffers {
    typealias Assessment = MayhemOfferAssessment

    static func conversionBlock(_ card: MayhemAugment, active: MayhemStatConversion?) -> Assessment? {
        guard active?.direction == .apToBonusAD, card.attackAPRatio.map({ $0 > 0 }) == true else { return nil }
        return .init(assessed: true, score: -12, label: "AP converted",
            reasons: ["escAPADe converts the AP this attack bonus needs into bonus AD."],
            tradeoffs: ["Choose a payoff that scales with the converted stat."], triggerBlocked: true)
    }

    static func assess(augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog,
                       plannedItemIDs: [Int] = []) -> Assessment? {
        let effect = clean(augment.effect)
        let summary = clean(augment.sourceSummary ?? "")
        guard !effect.isEmpty, augment.evidence != .unknown,
              augment.statConversion == nil, (augment.statRules ?? []).isEmpty,
              augment.attackAPRatio == nil else { return nil }
        let facts = Facts(context: context, catalog: catalog, planned: plannedItemIDs)
        if effect.contains("lifesteal on critical strikes") || effect.contains("attack speed on critical strikes") {
            return criticalAttack(effect, facts: facts)
        }
        if effect.hasPrefix("executing enemies with the collector's passive") {
            return collector(effect, facts: facts)
        }
        if matches(effect, #"^gain [0-9]+(?:\.[0-9]+)?% omnivamp\.?$"#) {
            let cut = facts.healingReductionItem
            return result(score: facts.damageItems.isEmpty && !facts.attackDelivery ? 1 : cut == nil ? 4 : 2,
                label: "Damage sustain", reason: cut.map { "Heal from damage you deal. Enemy \($0.name) can cut that healing." }
                    ?? "Heal from damage you deal. More damage and time on target give more sustain.",
                limits: ["Actual healing depends on damage dealt and missing health."])
        }
        if effect.hasPrefix("damaging enemies shreds") && effect.contains("armor and magic resist") {
            return erosion(effect, facts: facts)
        }
        if summary.hasPrefix("every second, apply a stacking burn to nearby enemy champions, scaling with your max health")
            || effect.hasPrefix("every second, apply a stacking burn to nearby enemy champions, scaling with your max health") {
            let source = summary.isEmpty ? effect : summary
            guard matches(source, #"^every second, apply a stacking burn to nearby enemy champions, scaling with your max health\. quest: deal burn damage to enemy champions\. reward\s*: size and damage increase per quest level\.?$"#) else {
                return unknown("The nearby-burn source contains additional or unresolved clauses; its complete tradeoff is not assessed.")
            }
            return nearbyBurn(facts, unresolvedState: effect.contains("[unknown"))
        }
        if effect.contains("item haste") && effect.contains("item abilities") {
            return itemHaste(effect, facts: facts)
        }
        if matches(effect, #"^gain [0-9.]+ health,? but you deal [0-9.]+% less damage\.?$"#) {
            return healthForDamage(facts)
        }
        if matches(effect, #"^become large, gaining [0-9.]+% health and [0-9.]+% adaptive force\.?$"#) {
            return healthAndForce(facts)
        }
        if effect.hasPrefix("your summons gain") {
            guard matches(effect, #"^your summons gain [0-9.]+% increased size, health, and damage\.?$"#) else {
                return unknown("The summon bonus contains an unresolved or additional clause; its full effect is not assessed.")
            }
            return summons(facts)
        }
        if effect.hasPrefix("your slowing effects reduce movement speed") {
            guard matches(effect, #"^your slowing effects reduce movement speed by an extra [0-9.]+\.?$"#) else {
                return unknown("The slow modification is unresolved; no numeric slow or full-card comparison is invented.")
            }
            return slowing(facts)
        }
        if effect.hasPrefix("each time you immobilize or ground an enemy") {
            guard matches(effect, #"^each time you immobilize or ground an enemy, gain a stack granting [0-9.]+ adaptive force\. lose [0-9.]+% stacks on death\.?$"#) else {
                return unknown("The crowd-control stacking effect has an unresolved or additional clause.")
            }
            return immobilizing(facts)
        }
        if matches(effect, #"^gain (?:[0-9.]+(?: \(ranged\) or [0-9.]+ \(melee\))?|\[unknown[^\]]*\]) (?:% )?attack range\.?$"#) {
            guard !effect.contains("[unknown") else {
                return unknown("Attack range is the stated benefit, but the amount is unresolved; no complete comparison is made.")
            }
            return range(effect, facts: facts)
        }
        if matches(effect, #"^gain [0-9.]+% (?:crit chance|critical strike chance)\.?$"#) {
            return criticalChance(facts)
        }
        if effect.hasPrefix("you can critically defend using your crit chance") {
            guard matches(effect, #"^you can critically defend using your crit chance \(max [0-9.]+% chance\), giving you a chance to reduce damage taken by [0-9.]+%\. gain [0-9.]+% crit chance\.?$"#) else {
                return unknown("The critical-defense rule is not fully resolved; no guaranteed damage reduction is assigned.")
            }
            return criticalDefense(facts)
        }
        if effect.contains("your flash") || effect.contains("your snowball") || effect.hasPrefix("snowball gains")
            || effect.contains("summoner spell") {
            return summoner(effect, summary: summary, context: context, facts: facts)
        }
        return nil
    }

    private struct Facts {
        let context: MayhemContext
        let catalog: MayhemCatalog
        let champion: MayhemChampion?
        let kit: String
        let owned: [MayhemItem]
        let planned: [MayhemItem]
        let held: [MayhemAugment]
        let consumesAttackSpeed: Bool
        init(context: MayhemContext, catalog: MayhemCatalog, planned: [Int]) {
            self.context = context; self.catalog = catalog
            champion = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]
            kit = champion?.evidence == .unknown ? "" : clean(champion?.effect ?? "")
            owned = context.ownedItemIDs.compactMap { catalog.items[$0] }.filter { $0.evidence != .unknown }
            self.planned = planned.compactMap { catalog.items[$0] }.filter {
                $0.evidence != .unknown && $0.purchasable && $0.isMayhemShopVerified && !context.ownedItemIDs.contains($0.id)
            }
            held = context.heldSelectionConfirmed ? context.heldAugmentIDs.compactMap { catalog.augments[$0] }
                .filter { $0.evidence != .unknown && !$0.effect.isEmpty && !$0.effect.contains("[unknown text") } : []
            consumesAttackSpeed = MayhemStatProjection.owned(context: context, catalog: catalog).consumesAttackSpeed
        }
        var attackItems: [MayhemItem] { owned.filter { (!consumesAttackSpeed && stat($0, "PercentAttackSpeedMod") > 0) || stat($0, "FlatCritChanceMod") > 0 } }
        var criticalItems: [MayhemItem] { owned.filter { stat($0, "FlatCritChanceMod") > 0 } }
        var attackDelivery: Bool {
            // A rare empowered next attack on a spellcaster is not an ADC identity.
            let marksman = champion?.tags.contains(.marksman) == true
            let attackKit = matches(kit, #"\b(?:basic attacks|next (?:basic )?attack (?:will )?deals? bonus|attacks (?:are empowered|with|deal|slow|apply)|on.hit)\b"#)
            return (marksman && attackKit) || attackItems.count >= 2
        }
        var healingReductionItem: MayhemItem? {
            context.enemies.flatMap(\.items).compactMap { catalog.items[$0] }.first {
                $0.evidence != .unknown && ($0.tags.contains(.antiHeal) || clean($0.effect).contains("grievous wounds"))
            }
        }
        func tank(in players: [MayhemPlayer]) -> MayhemChampion? {
            players.compactMap { catalog.champions[MayhemCatalogDecoder.normalizeChampionKey($0.championKey)] }
                .first { $0.evidence != .unknown && $0.tags.contains(.tank) }
        }
        var defenseItems: [MayhemItem] {
            owned.filter { stat($0, "FlatPhysicalDamageMod") + stat($0, "FlatMagicDamageMod") == 0 &&
                stat($0, "FlatHPPoolMod") + stat($0, "FlatArmorMod") + stat($0, "FlatSpellBlockMod") > 0 }
        }
        var damageItems: [MayhemItem] { owned.filter { stat($0, "FlatPhysicalDamageMod") + stat($0, "FlatMagicDamageMod") > 0 } }
        var consumesHealth: Bool { held.contains { matches(clean($0.effect), #"\b(?:bonus )?health is converted\b"#) } }
        var roleKnown: Bool { champion?.evidence != .unknown && !(champion?.tags ?? []).isEmpty }
        var frontline: Bool { champion?.tags.contains(.tank) == true && defenseItems.count >= damageItems.count }
        var alliedFrontlineMissing: Bool {
            guard context.allies.count == 4 else { return false }
            let allies = context.allies.compactMap { catalog.champions[MayhemCatalogDecoder.normalizeChampionKey($0.championKey)] }
            return allies.count == 4 && allies.allSatisfy { $0.evidence != .unknown && !$0.tags.isEmpty && !$0.tags.contains(.tank) }
        }
        var rosterLimits: [String] {
            var lines: [String] = []
            if context.allies.isEmpty { lines.append("Ally composition is unavailable; no missing-frontline or ally payoff is assumed.") }
            if context.enemies.isEmpty { lines.append("Enemy composition is unavailable; no specific counter-matchup is claimed.") }
            return lines
        }
    }

    private static func itemHaste(_ effect: String, facts: Facts) -> Assessment {
        guard matches(effect, #"^gain [0-9.]+ item haste \(equivalent to [0-9.]+% item cdr\)\. item haste reduces the cooldown of all item abilities\.?$"#) else {
            return unknown("The item-haste rule has unresolved or additional effect text; no complete assessment is made.")
        }
        let owned = facts.owned.filter(itemHasOwnCooldown)
        let planned = facts.planned.filter(itemHasOwnCooldown)
        guard !owned.isEmpty || !planned.isEmpty else {
            return unknown("No owned or planned item has an explicit item cooldown in the available source text. Ability haste and spell-cooldown refunds are not evidence for an item-haste payoff.",
                tradeoff: "Some item descriptions omit cooldowns; missing text does not prove that the item has none.")
        }
        let names = (owned.isEmpty ? planned : owned).prefix(2).map(\.name).joined(separator: ", ")
        return result(score: owned.isEmpty ? 1 : 4, label: owned.isEmpty ? "Purchase-dependent" : "Item-cooldown fit",
            reason: owned.isEmpty ? "The planned \(names) has an explicit item cooldown, so the payoff begins only after that purchase."
                : "Owned \(names) has an explicit item cooldown that the source item-haste rule can shorten.",
            limits: ["Item haste does not grant ability haste, shorten every spell cooldown, or increase cooldown-free on-hit damage. Current item readiness and activations per fight are unknown."])
    }
    private static func itemHasOwnCooldown(_ item: MayhemItem) -> Bool {
        let text = clean(item.effect)
        if let cooldown = item.sourceCooldownSeconds, cooldown.isFinite, cooldown > 0,
           item.isMayhemShopVerified, !text.isEmpty { return true }
        return matches(text, #"\([1-9][0-9]*(?:\.[0-9]+)? (?:second|seconds) cooldown\)"#)
            || matches(text, #"\bactive [1-9][0-9]*(?:\.[0-9]+)?s\b"#)
            || text.contains("reduce the cooldown of this item") || text.contains("reduce this cooldown")
    }
    private static func healthForDamage(_ facts: Facts) -> Assessment {
        guard !facts.consumesHealth else { return unknown("A confirmed held effect consumes bonus health through conversion; the offered health gain cannot be counted as ordinary durability without resolving that interaction.") }
        guard facts.roleKnown || !facts.owned.isEmpty else { return unknown("The health gain and damage penalty are known, but your role and build are unavailable; their tradeoff cannot be assessed.") }
        var score = 0
        var reason = "The health gain comes with a penalty to damage you deal; durability alone does not establish a better pick."
        if facts.frontline {
            score = 3
            reason = "Your source tank role and current defensive investment support the health gain, while the damage penalty still reduces your contribution."
        } else if facts.damageItems.count >= 2 || facts.attackDelivery {
            score = -2
            reason = "Your current damage/attack investment pays the damage penalty as well as gaining health; this is a survival tradeoff, not a free damage upgrade."
        }
        if facts.frontline && facts.alliedFrontlineMissing { score += 1; reason += " The complete ally roster has no other source-classified tank; this is a role inference." }
        var limits = ["Current health, incoming damage and future survival are unknown. Health does not supply armor, magic resistance or crowd-control immunity."] + facts.rosterLimits
        if enemyHealthDamage(facts) { limits.append("A visible enemy item explicitly deals target-health-based attack damage; added health does not counter that mechanic by itself.") }
        return result(score: score, label: score > 0 ? "Durability tradeoff" : "Damage cost", reason: reason, limits: limits)
    }
    private static func healthAndForce(_ facts: Facts) -> Assessment {
        guard !facts.consumesHealth else { return unknown("A confirmed held effect converts bonus health. The health/adaptive-force tradeoff needs that conversion resolved before a full comparison.") }
        guard facts.roleKnown || !facts.owned.isEmpty else { return unknown("The health and adaptive-force grants are known, but the available state does not establish how this build uses them.") }
        let hybrid = !facts.damageItems.isEmpty && (facts.frontline || !facts.defenseItems.isEmpty)
        var limits = ["Increased size can change exposure. Adaptive force is not a simultaneous full AD and AP grant; conversion and multiplier ordering are not calculated."] + facts.rosterLimits
        if enemyHealthDamage(facts) { limits.append("Visible target-health-based enemy item damage limits treating a larger health pool as an unconditional counter.") }
        return result(score: hybrid ? 3 : facts.frontline ? 2 : 0, label: hybrid ? "Health-and-damage fit" : "Mixed stat grant",
            reason: hybrid ? "Your visible build invests in both damage and durability, matching the card's separate health and adaptive-force grants."
                : "This grants health and adaptive force together, but neither source class nor a generic stat overlap proves a decisive advantage.", limits: limits)
    }
    private static func enemyHealthDamage(_ facts: Facts) -> Bool {
        facts.context.enemies.flatMap(\.items).compactMap { facts.catalog.items[$0] }.contains { item in
            let text = clean(item.effect)
            return item.evidence != .unknown && matches(text, #"\battacks deal[^.]{0,90}(?:target.s|their) (?:current|maximum|max) health\b"#)
        }
    }
    private static func summons(_ facts: Facts) -> Assessment {
        let pet = matches(facts.kit, #"\b(?:lays down|deploys?|summons?|raise[sd]?|spawn[sd]?|grows?)\b[^.]{0,100}\b(?:cannon turret|turrets|voidlings?|ghouls?|mist walkers?|pets?)\b"#)
            || matches(facts.kit, #"\bplants?\b[^.]{0,80}\b(?:attack|attacks|fire|fires|strike|strikes)\b"#)
        guard pet else {
            return unknown("The available kit does not establish an attacking summon with its own health/damage. A summoned sword, storm or visual effect is not treated as a pet.",
                tradeoff: "Ally summons do not satisfy 'your summons'. Missing kit detail or special summon interactions remain unknown.")
        }
        return result(score: 4, label: "Summon fit", reason: "Your source kit describes an attacking summoned unit, providing a concrete recipient for the summon health and damage bonus.",
            limits: ["Summon count, uptime, placement and whether enemies can remove them are unknown. The bonus is not applied to every spell that uses the word summon."])
    }
    private static func slowing(_ facts: Facts) -> Assessment {
        let kit = sourceSlow(facts.kit)
        let item = facts.owned.first { sourceSlow(clean($0.effect), applicationOnly: true) }
        let held = facts.held.first { sourceSlow(clean($0.effect), applicationOnly: true) }
        guard kit || item != nil || held != nil else {
            return unknown("No source-described outgoing slow is established in your kit, owned items or confirmed augments. A generic control tag or an ally's slow is insufficient.",
                tradeoff: "Missing kit or held-augment evidence is not treated as proof that you cannot slow.")
        }
        let repeated = matches(facts.kit, #"\battacks slow (?:their|the) target\b"#)
        let origin = repeated ? "Your source kit explicitly slows through attacks" : kit ? "Your source kit describes an outgoing slow"
            : item.map { "Owned \($0.name) describes an outgoing slow" } ?? "Confirmed held \(held!.name) describes an outgoing slow"
        return result(score: repeated ? 4 : 2, label: "Slow interaction", reason: origin + "; that establishes a trigger for the additional slow strength.",
            limits: ["An extra slow amount is not an equal movement-speed reduction after every game rule. Target slow resistance, immunity, positioning and application uptime are unknown."])
    }
    private static func sourceSlow(_ text: String, applicationOnly: Bool = false) -> Bool {
        let verb = applicationOnly ? "slows?" : "(?:slows?|slowing|slowed)"
        return matches(text, #"\b"# + verb + #"\s+(?:nearby |surrounding |all |the |an? )*(?:enem(?:y|ies)|targets?|their target)\b"#)
            || matches(text, #"\b(?:enem(?:y|ies)|targets?)\b[^.]{0,40}\b(?:are slowed|and slows?|and slowing)\b"#)
    }
    private static func immobilizing(_ facts: Facts) -> Assessment {
        let kitTrigger = hardControl(facts.kit)
        let item = facts.owned.first { appliesHardControl(clean($0.effect)) }
        // A held "after immobilizing" reward does not itself provide control.
        // Held control grants need a separately bound application rule; the
        // generic prerequisite matcher is intentionally never used for them.
        guard kitTrigger || item != nil else {
            return unknown("A damaging slow alone does not establish the required immobilize/ground trigger. No qualifying self-applied control is resolved in the available source facts.",
                tradeoff: "Ally crowd control cannot be credited as your trigger. Missing kit details or unconfirmed held augments remain unknown.")
        }
        let origin = kitTrigger ? "Your source kit describes hard control" : "Owned \(item!.name) describes hard control"
        return result(score: 3, label: "Control-trigger fit", reason: origin + ", giving this stack-on-immobilize/ground effect a supported trigger.",
            limits: ["No stack total is inferred from takedowns or champion class. Repeated hits, control immunity and the stated loss of stacks on death change the payoff."])
    }
    private static func hardControl(_ text: String) -> Bool {
        matches(text, #"\b(?:stuns?|stunning|roots?|rooting|immobilizes?|immobilizing|grounds?|grounding|charms?|charming|taunts?|taunting|fears?)\b[^.]{0,65}\b(?:enem(?:y|ies)|targets?|anyone)\b"#)
            || matches(text, #"\b(?:enem(?:y|ies)|targets?)\b[^.]{0,65}\b(?:stunned|rooted|immobilized|grounded|charmed|taunted|feared)\b"#)
            || matches(text, #"\bknock(?:s|ing)? (?:up|back|away)\b[^.]{0,40}\b(?:enem(?:y|ies)|targets?)\b"#)
    }
    private static func appliesHardControl(_ text: String) -> Bool {
        // Finite application plus an explicit target. "On immobilizing an
        // enemy" on Mandate/Bandlepipes is a prerequisite, not an application.
        matches(text, #"\b(?:stuns?|roots?|immobilizes?|grounds?|charms?|taunts?|fears?|knocks? (?:up|back|away)) (?:the |an? |all |nearby |surrounding )*(?:enem(?:y|ies)|targets?)\b"#)
    }
    private static func range(_ effect: String, facts: Facts) -> Assessment {
        if let melee = facts.held.first(where: { clean($0.effect).contains("you are now melee") }) {
            return unknown("\(melee.name) changes your attack form. Check how the two range effects combine.")
        }
        let amount = effect.dropFirst("gain ".count).components(separatedBy: " attack range")[0]
        let reason = facts.attackDelivery ? "+\(amount) range gives your attacks more room." : "+\(amount) attack range. Most spells keep their usual reach."
        return result(score: facts.attackDelivery ? 4 : 1, label: "Attack range", reason: reason,
            limits: ["Live positions and access to targets are unknown."] + facts.rosterLimits)
    }

    private static func criticalAttack(_ effect: String, facts: Facts) -> Assessment {
        let heals = effect.contains("lifesteal on critical strikes")
        let pattern = heals
            ? #"^gain (\d+(?:\.\d+)?)% crit chance and (\d+(?:\.\d+)?)% lifesteal on critical strikes\.?$"#
            : #"^your basic attack stacks (\d+(?:\.\d+)?)% attack speed on critical strikes up to (\d+) stacks\. gain (\d+(?:\.\d+)?)% crit chance\.?$"#
        guard let parts = amounts(effect, pattern) else {
            return unknown("The crit trigger is visible. Part of its effect is unresolved.")
        }
        let chance = heals ? parts[0] : parts[2]
        let trigger = heals ? "\(parts[1])% healing on crits" : "+\(parts[0])% attack speed per attack crit, up to \(parts[1]) stacks"
        if !heals && facts.consumesAttackSpeed {
            return unknown("+\(chance)% crit. Check how your attack-speed conversion treats temporary stacks.")
        }
        if !heals && facts.kit.contains("attack speed is fixed") {
            return unknown("+\(chance)% crit. Your fixed attack speed changes the payoff from stacks.")
        }
        var score = facts.attackDelivery ? 4 : 1
        let reason: String
        let knownCrit = facts.criticalItems.reduce(0.0) { $0 + stat($1, "FlatCritChanceMod") }
            + facts.held.reduce(0.0) { $0 + MayhemCriticalStrike.grantedChance($1) }
        if heals, let cut = facts.healingReductionItem {
            score = max(1, score - 2); reason = "Enemy \(cut.name) can reduce the \(parts[1])% healing from crits."
        } else if facts.attackDelivery && knownCrit >= 1 {
            reason = "Already at 100% crit from known grants. You still gain \(trigger)."
        } else if facts.attackDelivery && knownCrit > 0 {
            score += 2
            reason = heals ? "Your existing crit helps trigger \(parts[1])% healing on crit damage."
                : "Your existing crit helps build \(parts[0])% attack speed per stack."
        } else if !heals && facts.attackDelivery, let enemy = facts.tank(in: facts.context.enemies) {
            score += 1; reason = "Long trades into \(enemy.name) give time to stack \(parts[0])% attack speed per crit."
        } else if facts.attackDelivery, let ally = facts.tank(in: facts.context.allies) {
            score += 1; reason = "\(ally.name) can buy time to attack for \(heals ? "crit healing" : "attack-speed stacks")."
        } else {
            reason = facts.attackDelivery ? "+\(chance)% crit and \(trigger)." : "If you can keep attacking, gain \(trigger)."
        }
        return result(score: score, label: heals ? "Crit sustain" : "Ramping attack speed", reason: reason,
            limits: [heals ? "Healing depends on actual critical damage and missing health." : "Attack speed builds through crits. No current stacks or continuous attack uptime are assumed."])
    }

    private static func collector(_ effect: String, facts: Facts) -> Assessment {
        let pattern = #"^executing enemies with the collector's passive increases execute threshold by (\d+(?:\.\d+)?)% and grant additional (\d+) gold\. gain (\d+) gold\.?$"#
        guard let values = amounts(effect, pattern) else { return unknown("Check the execute and gold amounts on the Collector upgrade.") }
        let owned = facts.owned.contains { $0.id == MayhemItemID.theCollector }
        let planned = facts.planned.contains { $0.id == MayhemItemID.theCollector }
        let reason = owned ? "You own Collector. Each item execute raises its threshold by \(values[0])% and pays \(values[1]) extra gold."
            : "\(values[2]) gold now. \(planned ? "Your planned Collector enables" : "Only buying Collector enables") the execute bonus."
        return result(score: owned ? 6 : planned ? 3 : 1, label: owned ? "Collector ready" : "Collector needed",
            reason: reason, limits: ["Only The Collector’s own passive executions qualify. Champion executes and ordinary takedowns are separate."])
    }

    private static func amounts(_ effect: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: effect, range: NSRange(effect.startIndex..., in: effect)) else { return nil }
        return (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: effect).map { String(effect[$0]) } }
    }
    private static func criticalChance(_ facts: Facts) -> Assessment {
        let spells = facts.held.first { clean($0.effect).contains("your abilities can critically strike") }
        guard facts.attackDelivery || spells != nil else {
            return unknown("The crit grant is known, but neither supported attack delivery nor a confirmed ability-crit effect is available; generic spell damage is not assumed to crit.")
        }
        if facts.kit.contains("critical strikes deal no bonus damage") {
            return unknown("Your kit explicitly changes critical strikes instead of granting normal crit damage; its exact crit-scaling payoff is not supplied, so ordinary crit damage is not credited.")
        }
        let reason = spells.map { "Confirmed \($0.name) explicitly allows ability crits, providing an additional use for the crit-chance grant." }
            ?? "Your source attack delivery or existing attack-item investment can use the crit-chance grant."
        return result(score: facts.criticalItems.isEmpty ? 2 : 3, label: "Critical-strike fit", reason: reason,
            limits: ["Existing crit and unusual crit modifiers can change the marginal benefit. No guaranteed critical hit, cap interaction or average damage is simulated."])
    }
    private static func criticalDefense(_ facts: Facts) -> Assessment {
        guard !facts.criticalItems.isEmpty || facts.attackDelivery else { return unknown("The card grants crit and probabilistic defense, but your kit/build does not establish a contextual crit use; the defensive chance is not treated as guaranteed protection.") }
        return result(score: facts.criticalItems.isEmpty ? 1 : 3, label: "Crit-and-defense fit",
            reason: facts.criticalItems.isEmpty ? "Supported attack delivery can use the crit grant, with a separate chance-based defensive benefit."
                : "Your owned crit items support the card's crit-dependent defensive chance as well as its crit grant.",
            limits: ["The source caps the defensive chance. It is not constant damage reduction and cannot be relied on to survive the next hit; current health and incoming damage are unknown."])
    }
    private static func erosion(_ effect: String, facts: Facts) -> Assessment {
        guard matches(effect, #"^damaging enemies shreds [0-9.]+% armor and magic resist for [0-9.]+s, up to (?:[0-9.]+|\[unknown value: [^\]]+\])% at [0-9]+ stacks\.?$"#) else {
            return unknown("The stacking resistance-shred trigger is identified, but its duration, cap or other source text remains unresolved.")
        }
        let repeated = facts.attackDelivery || matches(facts.kit, #"\b(?:burns?|drains?|damage (?:each|every) second|damage over [0-9.]+ seconds)\b"#)
        guard repeated else { return unknown("No sustained attack or periodic-damage pattern is established in your source kit/build; a stacking shred is not treated as instantly reaching its cap.") }
        let enemies = facts.context.enemies.flatMap(\.items).compactMap { facts.catalog.items[$0] }.filter { $0.evidence != .unknown }
        let hasArmor = enemies.contains { stat($0, "FlatArmorMod") > 0 }
        let hasMR = enemies.contains { stat($0, "FlatSpellBlockMod") > 0 }
        var score = (hasArmor || hasMR) ? 4 : 2
        var reason = "Your supported repeated-damage pattern offers opportunities to build the resistance-shred stacks."
        if hasArmor || hasMR { reason += " Visible enemies own \(hasArmor && hasMR ? "armor and magic resistance" : hasArmor ? "armor" : "magic resistance"), providing a concrete resistance target." }
        var allyTypes = Set<String>()
        for ally in facts.context.allies {
            let champion = facts.catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(ally.championKey)]
            let descriptions = (champion?.evidence != .unknown ? [champion?.effect ?? ""] : [])
                + ally.items.compactMap { facts.catalog.items[$0] }.filter { $0.evidence != .unknown }.map(\.effect)
            for text in descriptions.map(clean) {
                if text.contains("physical damage") { allyTypes.insert("physical") }
                if text.contains("magic damage") { allyTypes.insert("magic") }
            }
        }
        if allyTypes.count == 2 {
            score += 1
            reason += " Allied source effects include both physical and magic damage, so the target-side dual-resistance debuff has recipients beyond your own damage."
        }
        let unresolvedCap = effect.contains("[unknown")
        if unresolvedCap { reason += " The maximum shred value remains unresolved, so these trigger relationships do not establish a complete comparison." }
        return Assessment(assessed: !unresolvedCap, score: unresolvedCap ? 0 : score,
            label: unresolvedCap ? "Needs review" : "Stacking shred fit", reasons: [reason],
            tradeoffs: ["Repeated hits must land before the short stack duration expires. No cap uptime, damage gain, debuff-stacking order or ally focus fire is simulated."] + facts.rosterLimits)
    }
    private static func nearbyBurn(_ facts: Facts, unresolvedState: Bool) -> Assessment {
        guard !facts.consumesHealth else { return unknown("A confirmed held effect consumes bonus health. Original item health cannot establish the burn's current max-health scaling after that conversion.") }
        let closeKit = matches(facts.kit, #"\b(?:nearby enemy champions|surrounding enemy|dash(?:es)? to (?:them|an enemy)|leaps? to an enemy)\b"#)
        let health = facts.owned.reduce(0.0) { $0 + stat($1, "FlatHPPoolMod") }
        guard closeKit && (health > 0 || facts.frontline) else {
            let buildFact = health > 0
                ? "Your items supply \(String(format: "%.0f", health)) listed bonus health for the burn, but the kit does not establish sustained proximity."
                : "Your owned items supply no listed bonus health for the burn; the kit and build do not establish both durability and proximity."
            return unknown(buildFact,
                tradeoff: "A tank class alone does not prove sustained enemy contact. Neither current health nor enemy positions are observed.")
        }
        let reason = "Your source kit can bring you near enemy champions, and your health/frontline investment matches the burn's stated max-health scaling."
            + (unresolvedState ? " The current tooltip phase or quest rewards remain unresolved, so this partial trigger fit cannot support a complete ranking." : "")
        return Assessment(assessed: !unresolvedState, score: unresolvedState ? 0 : health > 0 ? 4 : 2,
            label: unresolvedState ? "Needs review" : "Nearby health-scaling fit", reasons: [reason],
            tradeoffs: ["The source describes a stacking burn and a size/damage quest, not guaranteed quest completion. Exact burn damage, current quest progress and contact duration are not calculated. Increased size can increase exposure."] + facts.rosterLimits)
    }
    private static func summoner(_ effect: String, summary: String, context: MayhemContext, facts: Facts) -> Assessment {
        let allText = effect + " " + summary
        let explicitGrant = allText.contains("gain a second flash") || allText.contains("as a summoner spell")
            || allText.contains("replace a summoner spell") || allText.contains("if you don't have one, gain a snowball")
        if explicitGrant {
            return unknown("This explicitly grants or replaces a summoner spell; lacking the original spell does not block it. The slot tradeoff and situational use need a separate comparison.",
                tradeoff: "The local model does not invent a replacement choice, terrain access, current spell readiness or an extra safe escape.")
        }
        let needed: String
        if effect.contains("your flash") { needed = "Flash" }
        else if effect.contains("your snowball") || effect.hasPrefix("snowball gains") { needed = "Mark" }
        else { return unknown("The summoner interaction is not bound to a resolved spell and trigger; the local model cannot assess it.") }
        let flashCharges = matches(effect, #"^your flash has [0-9]+ charges\. after [0-9]+ seconds, regain all charges\.?$"#)
        let snowHaste = matches(effect, #"^(?:your )?snowball gains [0-9]+ ability haste and deals [0-9]+% increased damage\.?$"#)
        let flashBlast = matches(effect, #"^your flash causes an explosion that deals (?:[0-9.]+|\[unknown value: [^\]]+\]) damage and slows \(resets on death\)\.?$"#)
        let observed = context.summonerSpells
        guard let observed, !observed.isEmpty else { return unknown("The effect depends on \(needed), but the player's summoner loadout is unavailable; presence and absence are both unknown.") }
        if !observed.contains(needed) {
            guard observed.count == 2, Set(observed).count == 2 else { return unknown("Only a partial summoner loadout is observed; absence of \(needed) is unverified.") }
            // Restrict blocking to a wholly spell-dependent source effect. A
            // separate grant or unbound textual clause must not be zeroed out.
            if !(flashCharges || snowHaste || flashBlast) { return unknown("The visible spell dependency lacks \(needed), but additional or unresolved effect text remains; the whole card is not declared blocked.") }
            return Assessment(assessed: true, score: -3, label: "Missing summoner trigger",
                reasons: ["Both observed summoner slots lack \(needed), and this effect modifies an existing \(needed) rather than granting it."],
                tradeoffs: ["This is a current-loadout constraint, not a statement about the card's strength when that spell is equipped."], triggerBlocked: true)
        }
        if effect.contains("[unknown") { return unknown("Your observed \(needed) supplies the trigger, but unresolved effect values or clauses prevent a full comparison.") }
        guard flashCharges || snowHaste else { return unknown("The observed \(needed) supplies a trigger, but its complete situational effect is outside this local model.") }
        return result(score: 2, label: "Observed spell fit", reason: "Your observed \(needed) directly matches the spell this effect modifies.",
            limits: [flashCharges ? "Charges and recharge are distinct from a guaranteed escape. Current charges, terrain and timing are unknown."
                : "Summoner-specific haste does not speed up Q/W/E/R. Hit reliability, recast commitment and the spell's live cooldown are unknown."])
    }

    private static func result(score: Int, label: String, reason: String, limits: [String]) -> Assessment {
        .init(assessed: true, score: score, label: label, reasons: [reason], tradeoffs: limits)
    }
    private static func unknown(_ reason: String, tradeoff: String = "No complete local ranking is inferred from a name, generic tag or missing mechanic.") -> Assessment {
        .init(assessed: false, score: 0, label: "Needs review", reasons: [reason], tradeoffs: [tradeoff])
    }
    private static func clean(_ text: String) -> String {
        MayhemCatalogDecoder.plainText(text).lowercased()
            .replacingOccurrences(of: #"%i:[^%]+%"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?:damage reduced|damage dealt(?: to champions)?|total healing done):.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: " ,", with: ",").replacingOccurrences(of: " .", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func matches(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
    private static func stat(_ item: MayhemItem, _ name: String) -> Double {
        let value = item.stats[name] ?? 0
        return value.isFinite ? max(0, value) : 0
    }
}
