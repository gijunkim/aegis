import Foundation

/// A narrow qualitative timing comparison, not a combat simulation. Only
/// explicit cast-triggered self protection and the separately sourced R text
/// are interpreted. A name or champion class cannot substitute for that text.
enum MayhemUltimateDefense {
    typealias Assessment = MayhemOfferAssessment

    static func assess(augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog) -> Assessment? {
        let effect = MayhemCatalogDecoder.plainText(augment.effect).lowercased()
        guard let triggerRange = effect.range(of: #"(?:casting your ultimate|after using your ultimate|after casting your ultimate)[^.]{0,160}"#,
                                              options: .regularExpression) else { return nil }
        let trigger = String(effect[triggerRange])
        let invulnerability = trigger.contains("makes you invulnerable") || trigger.contains("gain invulnerability")
        let reduction = trigger.contains("damage reduction")
        guard invulnerability || reduction else { return nil }
        let protection = invulnerability ? "invulnerability" : "damage reduction"
        let duration = firstNumber(in: effect, pattern: invulnerability
            ? #"(?:invulnerable|invulnerability)\s+for\s+(\d+(?:\.\d+)?)\s+seconds?"#
            : #"damage reduction\s+for\s+(\d+(?:\.\d+)?)\s+seconds?"#)
        let window = duration.map { "the first \(format($0)) seconds after casting R" } ?? "the post-cast protection window"
        let scope = effectScope(effect, invulnerability: invulnerability, duration: duration)
        var tradeoffs = [
            "This is a timing inference from source descriptions, not measured damage prevented. R readiness, current health, enemy positions and incoming attacks are unknown.",
            invulnerability
                ? "Invulnerability does not itself grant crowd-control immunity; an enemy may still interrupt a channel."
                : "Damage reduction is not invulnerability or crowd-control immunity; it does not guarantee that a channel completes."
        ]
        if duration == nil { tradeoffs.append("The protection duration is unresolved; no exact overlap with your R is assumed.") }
        if let cooldown = firstNumber(in: effect, pattern: #"\((\d+(?:\.\d+)?)s cooldown\)"#) {
            tradeoffs.append("The augment source also lists a \(format(cooldown))-second internal cooldown. Repeated R casts do not prove that this protection is ready again.")
        }
        let confirmedHeld = context.heldSelectionConfirmed ? context.heldAugmentIDs.compactMap { catalog.augments[$0] }
            .filter { $0.evidence != .unknown && !$0.effect.isEmpty } : []
        if let sealing = confirmedHeld.first(where: {
            let text = MayhemCatalogDecoder.plainText($0.effect).lowercased()
            return text.contains("your ultimate ability is sealed") || text.contains("cannot use your ultimate ability")
        }) {
            let fullyBlocked = scope.onlyRDependentEffects
            return .init(assessed: fullyBlocked, score: fullyBlocked ? -6 : 0, label: fullyBlocked ? "Trigger unavailable" : "Needs review",
                         reasons: ["Your confirmed augment prevents the R trigger entirely. Confirmed held \(sealing.name) explicitly prevents using your ultimate, regardless of rank or its usual timing fit."] + scope.clauses,
                         tradeoffs: ["Only a confirmed held restriction is applied. Merely offered or unconfirmed augments do not disable R in this comparison.",
                                     fullyBlocked ? "Every recognized clause depends on a usable R. Ultimate-only haste cannot restore access to a sealed ultimate."
                                        : "The R-triggered portion is blocked, but other or unrecognized effects remain. The entire card is not declared unusable."] + scope.limits,
                         triggerBlocked: fullyBlocked)
        }
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        guard let raw = catalog.champions[key]?.ultimateDescription,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .init(assessed: false, score: 0, label: "Needs review",
                         reasons: scope.leadingReasons + ["Your R mechanics are missing; timing remains unassessed. This effect grants \(protection) after an ultimate cast, but the separate source description for your R is unavailable. No champion-specific timing fit is inferred."] + scope.clauses,
                         tradeoffs: tradeoffs + scope.limits)
        }
        let ultimate = MayhemCatalogDecoder.plainText(raw).lowercased()
        guard !ultimate.contains("[unknown") else {
            return .init(assessed: false, score: 0, label: "Needs review",
                         reasons: scope.leadingReasons + ["Your R source text is unresolved; its timing cannot support a local comparison of this defensive trigger."] + scope.clauses, tradeoffs: tradeoffs + scope.limits)
        }
        let laterMovement = ultimate.contains("can then launch himself") || ultimate.contains("can then launch herself")
            || ((ultimate.contains("reveal") || ultimate.contains("sight")) && ultimate.contains("teleport"))
        let remote = (ultimate.contains("across the map") && (ultimate.contains("fires") || ultimate.contains("damage")))
            || ((ultimate.contains("long-range") || ultimate.contains("long range")) && (ultimate.contains("barrages") || ultimate.contains("damage")))
            || matches(ultimate, #"\bdeals? (?:\w+\s+){0,3}damage to all enemy champions\b"#)
        let placedField = (ultimate.contains("on the field") && ultimate.contains("can be redirected"))
            || (ultimate.contains("rockets") && ultimate.contains("creating a wall of flames"))
        // Near a projectile/target area is not necessarily near the caster.
        // These literal formulations identify a caster-centered use without
        // treating every occurrence of "nearby" as personal exposure.
        let channels = matches(ultimate, #"\b(?:while (?:he|she|they) channels?|after channeling|channels? (?:a|an|for)|channeling for|immobilizes (?:himself|herself))\b"#)
        let nearby = (channels && ultimate.contains("nearest enemy champions"))
            || ultimate.contains("entangles surrounding enemy units")
            || ultimate.contains("summons a storm that strikes at nearby enemy champions")
            || ultimate.contains("drains health from nearby enemy champions")
        let engages = ultimate.contains("launches himself") || ultimate.contains("launches herself")
            || ultimate.contains("leaps to an enemy") || ultimate.contains("dashes to an enemy")
        let protectsAlly = ultimate.contains("makes an ally invulnerable") || ultimate.contains("grants an ally invulnerability")
        let existingInvulnerability = matches(ultimate, #"\b(?:becomes?|makes (?:himself|herself)|is) (?:invulnerable|untargetable)\b"#)
            || ((ultimate.contains("herself") || ultimate.contains("himself")) && ultimate.contains("untargetable"))
        let deathProtection = ultimate.contains("unable to die") || ultimate.contains("cannot die")
        var score: Int
        var label: String
        var reasons: [String]
        if laterMovement {
            score = 0; label = "Timing-dependent fit"
            reasons = ["A later movement cast may miss the protection window. Your R source describes sight or setup followed by a separate launch or teleport. The protection may begin on the first activation; no assumption is made that it restarts or remains active for the later movement."]
            tradeoffs.append("The delay and trigger behavior of the second activation are unobserved. Global sight is not global damage delivery, and a possible later engage is not an automatic strong pairing.")
        } else if remote && !nearby && !engages {
            score = -3; label = "Timing-dependent fit"
            reasons = ["A remote R can spend protection before enemy contact. Your R source describes remote damage delivery. Casting from safety can spend \(window) before you take damage, so the local model does not favor this pairing merely for having an ultimate."]
            if channels { tradeoffs.append("R also leaves you channeling or stationary. If enemies reach you during the opening of that cast, this protection can still matter; their distance is not observed.") }
            else { tradeoffs.append("A close-range defensive R cast can still use this window; the source's range does not prove that every cast is safe.") }
        } else if placedField {
            score = 0; label = "Timing-dependent fit"
            reasons = ["This protects you, not your placed damage field. Your R source describes a separately placed or redirected damaging area. \(protection.capitalized) during \(window) protects the caster, not the field or projectiles; its value depends on your exposure when casting, and your distance from enemies is unknown."]
            tradeoffs.append("The placed area does not by itself establish a safe cast or a dangerous cast. No automatic strong or weak pairing is inferred, and the protection does not imply a longer-lasting field.")
            if ultimate.contains("interrupting enemy channels") {
                tradeoffs.append("Interrupting enemy channels is an effect of R; it does not mean that you channel this ultimate.")
            }
        } else if protectsAlly {
            score = 2; label = "Conditional fit"
            reasons = ["Protecting an ally can also leave you needing protection. Your R source describes protecting an ally, while this augment protects you. An ally-targeted cast can protect different players, so ally invulnerability is not treated as automatic overlap with your own protection."]
            tradeoffs.append("The R target is not observed. If the game permits and you choose a self-cast, check whether the two protection windows overlap rather than assuming extra duration.")
        } else if existingInvulnerability {
            score = 0; label = "Conditional overlap"
            reasons = ["Existing self-protection can overlap with the added window. Your R already describes invulnerability or untargetability. The added window may overlap if R protects you, while casting it for another ally could protect both players instead; the target and exact overlap are not observed."]
        } else if deathProtection {
            score = 0; label = "Conditional overlap"
            reasons = ["Death prevention and damage prevention can overlap without matching. Your R already prevents death. Added \(protection) can reduce damage during \(window), but its survival benefit depends on whether that window overlaps your existing death protection."]
            tradeoffs.append("Preventing death and preventing damage are different effects; the model does not treat them as interchangeable.")
        } else if nearby || engages {
            score = 6; label = "Contextual fit"
            reasons = ["\(engages ? "Your engage can expose you during the protection window." : "Nearby enemies can threaten the opening of your R.") Your R source describes \(engages ? "movement that can initiate into enemies" : "affecting enemies near you"). Cast-triggered \(protection) can cover \(window), when that use of R can expose you to damage."]
            if channels { reasons.append("R explicitly channels near enemy champions, so this may preserve health during its opening; it does not prevent an interrupt.") }
        } else if channels {
            score = 3; label = "Possible fit"
            reasons = ["Protection may help while your R holds you still. Your R explicitly channels or holds you in place. \(protection.capitalized) can cover \(window) if enemies can damage you during that opening; the source alone does not establish their reach."]
        } else {
            return .init(assessed: false, score: 0, label: "Needs review",
                         reasons: scope.leadingReasons + ["Your ultimate grants the protection window. How much that window helps depends on where you are and which enemies can reach you."] + scope.clauses, tradeoffs: tradeoffs + scope.limits)
        }
        if let reset = confirmedHeld.first(where: {
            let text = MayhemCatalogDecoder.plainText($0.effect).lowercased()
            return text.contains("refresh your ultimate after casting it")
                || text.contains("reset your ultimate after casting it")
        }) {
            reasons.append("Confirmed held \(reset.name) explicitly refreshes R after a cast, offering another cast opportunity. That does not prove another defensive trigger: the augment's own cooldown and the delay before the next cast still matter.")
            tradeoffs.append("Reset availability and recast timing are not observed. No additional protected window or numerical reset-synergy bonus is assumed.")
        }
        if context.ultimateRank == 0 {
            tradeoffs.append("R is recorded as unlearned. This augment cannot trigger until R is learned; its potential later fit is still assessed, not discarded as useless.")
        } else if let rank = context.ultimateRank, rank > 0,
                  let cooldowns = catalog.champions[key]?.ultimateBaseCooldownSecondsByRank,
                  rank <= cooldowns.count, cooldowns[rank - 1].isFinite, cooldowns[rank - 1] >= 90 {
            let cooldown = cooldowns[rank - 1]
            tradeoffs.append("The source base cooldown for R rank \(rank) is \(format(cooldown)) seconds before haste, resets or mode adjustments. That can limit cast-triggered windows; it is not R's live remaining cooldown.")
        }
        if score > 0 {
            let owned = context.ownedItemIDs.compactMap { catalog.items[$0] }.filter { !$0.effect.isEmpty && $0.evidence != .unknown }
            if let item = owned.first(where: {
                let text = MayhemCatalogDecoder.plainText($0.effect).lowercased()
                return text.contains("ultimate ability haste") || text.contains("ultimate haste")
            }) {
                score += 1
                reasons.append("Owned \(item.name) explicitly supplies ultimate haste, which may provide more opportunities for this cast-triggered window; no R cooldown or trigger uptime is calculated.")
            }
            if let item = owned.first(where: { MayhemCatalogDecoder.plainText($0.effect).lowercased().contains("stasis") }) {
                score -= 1
                tradeoffs.append("Owned \(item.name) supplies a separate stasis option. That may reduce the need for another defensive window, but its readiness and overlap are unknown.")
            }
            let visibleOffense = context.enemies.contains { enemy in
                enemy.items.contains { id in
                    guard let item = catalog.items[id], item.evidence == .source || item.evidence == .curated else { return false }
                    return (item.stats["FlatPhysicalDamageMod"] ?? 0) > 0 || (item.stats["FlatMagicDamageMod"] ?? 0) > 0
                }
            }
            if visibleOffense {
                score += 1
                reasons.append("An enemy has source-listed offensive item stats. That supports a damage-pressure concern if they can reach your R window; it does not establish incoming damage or positioning.")
            } else if context.enemies.isEmpty {
                tradeoffs.append("No enemy composition is available, so this comparison cannot establish actual enemy pressure.")
            }
        }
        reasons = scope.leadingReasons + reasons + scope.clauses; tradeoffs += scope.limits
        return .init(assessed: !scope.partial, score: scope.partial ? 0 : score,
                     label: scope.partial ? "Needs review" : label, reasons: reasons, tradeoffs: tradeoffs)
    }

    private struct EffectScope {
        var partial: Bool
        var onlyRDependentEffects: Bool
        var clauses: [String]
        var limits: [String]
        var uncertaintyLead: String?
        var leadingReasons: [String] { uncertaintyLead.map { [$0] } ?? [] }
    }
    /// Exhaustive only for a deliberately small grammar. Unconsumed text is a
    /// residual effect, so neither a complete ranking nor a whole-card veto is
    /// justified. This is independent of champion-name or augment-ID lists.
    private static func effectScope(_ effect: String, invulnerability: Bool, duration: Double?) -> EffectScope {
        let value = #"(?:\d+(?:\.\d+)?%?|\[unknown[^\]]*\])"#
        let trigger = #"^(?:casting your ultimate|after using your ultimate|after casting your ultimate)\s*,?\s+"#
        let cooldown = #"(?:\s*\(\d+(?:\.\d+)?s?\s*(?:seconds?\s+)?cooldown\))?"#
        let defense: String
        if invulnerability {
            defense = trigger + #"(?:makes you invulnerable|gain invulnerability) for "# + value + #" seconds?"# + cooldown
        } else {
            defense = trigger + "gain " + value + " damage reduction for " + value + #" seconds?(?:, after which you taunt enemies inside for "# + value + #" seconds?)?"# + cooldown
        }
        let matchedDefense = effect.range(of: defense, options: .regularExpression) != nil
        var remaining = effect.replacingOccurrences(of: defense, with: "", options: .regularExpression)
        let hastePattern = #"^[.\s]*gain "# + value + #" ultimate(?: ability)? haste\b"#
        let separateHaste = remaining.range(of: hastePattern, options: .regularExpression) != nil
        remaining = remaining.replacingOccurrences(of: hastePattern, with: "", options: .regularExpression)
        let residual = !remaining.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))).isEmpty
        let taunt = effect.contains("taunt")
        let magnitudeKnown = invulnerability || matches(effect, #"\bgain \d+(?:\.\d+)?% damage reduction\b"#)
        var clauses: [String] = [], limits: [String] = []
        if !invulnerability {
            clauses.append(magnitudeKnown ? "The defense clause states a numeric damage-reduction percentage; it is distinct from invulnerability."
                : "The post-cast defense is described, but its damage-reduction magnitude is unresolved. No amount of damage prevented is estimated.")
        }
        if separateHaste {
            if let haste = firstNumber(in: effect, pattern: #"(?:^|\.\s*)gain (\d+(?:\.\d+)?) ultimate(?: ability)? haste\b"#, maximum: 1_000) {
                clauses.append("Separately, the card grants \(format(haste)) ultimate ability haste without requiring a cast. That affects future R cooldowns only while R is usable; no live cooldown or extra cast count is inferred.")
            } else {
                clauses.append("Separately, the card grants ultimate-only haste without requiring a cast, but its amount is unresolved; it cannot restore a sealed R.")
            }
        }
        if taunt {
            clauses.append("A later taunt affects enemies inside its area after the defense window. Enemy positions, control immunity and whether anyone remains inside are not observed, so its reliability is unassessed.")
            limits.append("Later control effects and their hit probability are not simulated; a good defensive timing case is not a complete valuation of this card.")
        }
        if residual { limits.append("Other independent or unrecognized effect text remains outside this timing model. The full card is unassessed, rather than treating those effects as worthless.") }
        let partial = duration == nil || !magnitudeKnown || taunt || residual || effect.contains("[unknown")
        if partial { limits.append("Only the supported timing clauses are explained. Missing magnitude or effect coverage prevents an overall local winner recommendation.") }
        let lead: String? = !partial ? nil : taunt && !magnitudeKnown
            ? "The taunt and unresolved reduction can change this pick."
            : taunt ? "The later taunt's reliability can change this pick."
            : "Unresolved effects prevent a complete comparison of this card."
        return .init(partial: partial, onlyRDependentEffects: matchedDefense && !residual, clauses: clauses, limits: limits, uncertaintyLead: lead)
    }

    private static func firstNumber(in text: String, pattern: String, maximum: Double = 30) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text), let value = Double(text[range]),
              value > 0, value <= maximum else { return nil }
        return value
    }
    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
    private static func format(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(value)
    }
}
