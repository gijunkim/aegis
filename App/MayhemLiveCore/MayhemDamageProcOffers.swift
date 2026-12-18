import Foundation

/// Damage attributed to an item or augment is distinct from basic attack
/// damage, crit damage, executes and damage redirected back onto the player.
enum MayhemDamageProcOffers {
    private static let amplifier = "your item and augment damage are increased by 45%."
    private static let infernal = "you gain the infernal soul, dealing bonus damage when you hit enemies with abilities or attacks."
    private static let lightning = "periodically your next damaging ability or attack triggers a lightning blast, chaining through enemies to deal damage and slow."
    private static let vulnerability = "your item and damage over time effects can critically strike for 145% extra damage. gain 25% crit chance."

    enum ItemProcRule { case critical, amplified }

    static func itemProcRule(_ augment: MayhemAugment) -> ItemProcRule? {
        guard augment.evidence != .unknown else { return nil }
        switch mechanic(augment) {
        case vulnerability: return .critical
        case amplifier: return .amplified
        default: return nil
        }
    }

    private static func mechanic(_ augment: MayhemAugment) -> String {
        augment.effect.lowercased()
            .replacingOccurrences(of: #"\s*(?:bonus damage|damage dealt(?: to champions)?):\s*\[unknown live counter:[^\]]+\]\s*$"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: " .", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func assess(_ augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog) -> MayhemOfferAssessment? {
        let effect = mechanic(augment)
        let knownEffects = [amplifier, infernal, lightning, vulnerability]
        guard MayhemAugmentSemantics.damageProcs.contains(augment.id) || knownEffects.contains(where: effect.hasPrefix) else { return nil }
        guard augment.evidence != .unknown, knownEffects.contains(effect) else {
            return .init(assessed: false, score: 0, label: "Check effect",
                         reasons: ["Check the current trigger and restrictions. The full damage interaction is unresolved."], tradeoffs: [])
        }
        let held = context.heldSelectionConfirmed
            ? context.heldAugmentIDs.compactMap { catalog.augments[$0] }.filter { $0.evidence != .unknown } : []
        if effect == vulnerability {
            let items = context.ownedItemIDs.compactMap { catalog.items[$0] }.filter { $0.evidence != .unknown }
            var sources = items.filter(hasDamageProc).map(\.name)
            let champion = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]
            if let champion, champion.evidence != .unknown {
                for slot in ["Q", "W", "E"] {
                    guard let ability = champion.basicAbilities?[slot] else { continue }
                    let text = ability.description.lowercased()
                    if text.contains("dealing damage over time") || text.contains("deals damage over time") {
                        sources.append(ability.name)
                    }
                }
            }
            let itemChance = items.reduce(0.0) { $0 + max(0, min(1, $1.stats["FlatCritChanceMod"] ?? 0)) }
            let heldChance = held.filter { $0.id != augment.id }.reduce(0.0) { $0 + MayhemCriticalStrike.grantedChance($1) }
            let chance = min(1, itemChance + heldChance)
            let after = min(1, chance + MayhemCriticalStrike.grantedChance(augment))
            let known = "Listed crit from equipment and confirmed cards goes from \(Int((chance * 100).rounded()))% to \(Int((after * 100).rounded()))% before champion passives."
            let reason = sources.isEmpty ? "The damage bonus needs an item damage proc or a damage-over-time effect."
                : "\(sources.prefix(3).joined(separator: ", ")) can benefit from item or damage-over-time crits."
            let score = (after > chance ? 2 : 0) + (sources.isEmpty ? 0 : 2 + min(3, Set(sources).count))
            return .init(assessed: true, score: score, label: sources.isEmpty ? "Crit chance" : "Proc crits",
                         reasons: [reason, known], tradeoffs: ["Actual damage depends on how often eligible effects hit and crit."])
        }
        if effect == amplifier {
            let items = context.ownedItemIDs.compactMap { catalog.items[$0] }
            let sources = items.filter(hasDamageProc).map(\.name)
                + held.filter { [infernal, lightning].contains(mechanic($0)) }.map(\.name)
            guard !sources.isEmpty else {
                return .init(assessed: false, score: 0, label: "Needs damage proc",
                             reasons: ["Look for an item or augment that deals damage itself. A regular crit gains no direct bonus."],
                             tradeoffs: ["No qualifying damage source has been identified in your current loadout."])
            }
            let names = sources.prefix(2).joined(separator: " and ")
            return .init(assessed: true, score: Set(sources).count > 1 ? 6 : 4, label: "Amplifies procs",
                         reasons: ["Boosts the separate damage from \(names) by 45%."],
                         tradeoffs: ["Its value depends on how often those effects hit. Ordinary attack and spell damage gains no direct bonus."])
        }
        let amp = held.first { mechanic($0) == amplifier }
        let isChain = effect == lightning
        let reason = isChain
            ? "A damaging spell or attack can start a chain slow. It reaches additional enemies when they stand close together."
            : "A spell or attack that hits can trigger extra damage, including poke before an all-in."
        return .init(assessed: true, score: amp == nil ? 3 : 5, label: isChain ? "Chain slow" : "Extra damage",
                     reasons: [amp.map { "\(reason) Your \($0.name) amplifies that damage." } ?? reason],
                     tradeoffs: ["The source gives no proc damage or exact cooldown. Frequency and total fight damage are unknown."])
    }

    static func hasDamageProc(_ item: MayhemItem) -> Bool {
        guard item.evidence != .unknown else { return false }
        let text = item.effect.lowercased()
        return text.contains("damage on-hit") && (text.contains("attacks deal") || text.contains("every third attack deals"))
            || text.contains("damaging abilities burn enemies for") && text.contains("magic damage per second")
            || text.contains("your energized attacks fire chain lightning") && text.contains("dealing magic damage")
            || text.contains("your energized attack deals") && text.contains("bonus magic damage")
    }
}
