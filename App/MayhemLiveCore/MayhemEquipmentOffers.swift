import Foundation

enum MayhemEquipmentOffers {
    static func convertsItemMana(_ augment: MayhemAugment) -> Bool {
        let effect = augment.effect.lowercased().replacingOccurrences(of: " .", with: ".")
        let rule = "mana from your items is converted into ability power. ( 10 mana to 1 ability power ) increase your total ability power by 15%."
        return augment.evidence != .unknown && (effect == rule || effect == rule + " bonus ability power: [unknown live counter: f1.1]")
    }

    static func assess(_ augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog) -> MayhemOfferAssessment? {
        guard augment.evidence != .unknown else { return nil }
        let effect = augment.effect.lowercased().replacingOccurrences(of: " .", with: ".")
        let healthExchange = "bonus health is converted into lethality. ( 100 health to 5 lethality ) gain [unknown value: calc_bonuslethality] lethality."
        if effect == healthExchange || effect == healthExchange + " bonus lethality: [unknown live counter: f1.1]" {
            var reasons = ["The exchange costs 100 bonus health per 5 lethality. The converted health no longer protects you."]
            let items = context.ownedItemIDs.compactMap { catalog.items[$0] }
            if items.count == context.ownedItemIDs.count, items.allSatisfy({ $0.evidence == .source &&
                (0...100_000).contains($0.stats["FlatHPPoolMod"] ?? 0) }) {
                let health = items.reduce(0.0) { $0 + ($1.stats["FlatHPPoolMod"] ?? 0) }
                if health > 0 { reasons.append("Your owned items list \(number(health)) flat bonus health before other effects.") }
            }
            return MayhemOfferAssessment(assessed: false, score: 0, label: "Health for lethality", reasons: reasons,
                tradeoffs: ["The additional lethality grant and live total are unresolved. Weigh physical damage against the health this build gives up."])
        }
        let resistRule = "gain 20% tenacity. increase your bonus armor and magic resist by 16%. increased to 32% armor , magic resist , and 40% tenacity while below 40% maximum health."
        let isManaRule = convertsItemMana(augment)
        guard isManaRule || effect == resistRule else { return nil }

        let items = context.ownedItemIDs.compactMap { catalog.items[$0] }
        let keys = isManaRule ? ["FlatMPPoolMod", "FlatMagicDamageMod"] : ["FlatArmorMod", "FlatSpellBlockMod"]
        guard items.count == context.ownedItemIDs.count, items.allSatisfy({ item in
            item.evidence == .source && keys.allSatisfy { (0...100_000).contains(item.stats[$0] ?? 0) }
        }) else {
            return MayhemOfferAssessment(assessed: false, score: 0, label: "Needs review",
                reasons: ["The effect is known, but the relevant stats of some owned items are unverified."], tradeoffs: [])
        }
        let first = items.reduce(0.0) { $0 + ($1.stats[keys[0]] ?? 0) }
        let second = items.reduce(0.0) { $0 + ($1.stats[keys[1]] ?? 0) }
        if isManaRule {
            let converted = first / 10
            let held = context.heldAugmentIDs.compactMap { catalog.augments[$0] }
            if context.heldSelectionConfirmed && (held.count != context.heldAugmentIDs.count || held.contains(where: {
                $0.id != augment.id && ($0.statConversion != nil || $0.tags.contains(.convertsADToAP) ||
                    $0.tags.contains(.convertsAPToAD) || $0.effect.localizedCaseInsensitiveContains("convert"))
            })) {
                return MayhemOfferAssessment(assessed: false, score: 0, label: "Needs review",
                    reasons: ["The card exchanges 10 item mana for 1 AP and raises total AP by 15%."],
                    tradeoffs: ["The other stat conversions or held selections need verification before comparing the resulting AP."])
            }
            let champion = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]
            let scalesWithAP = champion?.spellScalings?.contains { $0.stat == .abilityPower && $0.coefficient > 0 } == true
            let investedInAP = second > 0 || scalesWithAP
            let label = investedInAP && converted + second > 0 ? "AP item fit" : "Conditional AP fit"
            let score = investedInAP ? (converted > 0 ? 5 : (second > 0 ? 3 : 1)) : 0
            return MayhemOfferAssessment(assessed: true, score: score, label: label,
                reasons: ["Your items supply \(number(first)) mana. The exchange gives \(number(converted)) AP from that mana before the 15% total AP bonus. Your items also list \(number(second)) AP."],
                tradeoffs: ["Converted item mana no longer supports your mana pool or mana scaling. Other effects, including unobserved augments, can change the final AP total."])
        }
        let control = context.enemies.contains { enemy in
            catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(enemy.championKey)]?.hasReducibleSpellCC == true
        }
        var reasons = ["The listed armor and magic resist on your items add \(number(first * 0.16)) armor and \(number(second * 0.16)) MR through this effect. Below 40% health those gains rise to \(number(first * 0.32)) armor and \(number(second * 0.32)) MR."]
        if control { reasons.append("An enemy kit has tenacity-reducible control. The card grants 20% tenacity, rising to 40% below the health threshold.") }
        return MayhemOfferAssessment(assessed: true, score: (first + second > 0 ? 3 : 1) + (control ? 2 : 0),
            label: first + second > 0 ? "Resistance item fit" : "Conditional defense", reasons: reasons,
            tradeoffs: ["These are contributions from listed item stats. Time below 40% health and the duration of incoming control are unknown."])
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).precision(.fractionLength(0...2)))
    }
}
