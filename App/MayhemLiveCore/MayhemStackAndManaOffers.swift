import Foundation

enum MayhemStackAndManaOffers {
    static func assess(_ augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog) -> MayhemOfferAssessment? {
        guard augment.evidence != .unknown else { return nil }
        let effect = augment.effect.lowercased()
        let champion = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]
        if effect.hasPrefix("when you gain permanent stacks of an ability,") {
            guard effect == "when you gain permanent stacks of an ability, gain 100% more!" else {
                return review("The permanent-stack modifier has an unresolved amount or additional clause.", "A whole-card comparison requires resolving that source change.")
            }
            return permanentStacks(champion)
        }
        let summary = augment.sourceSummary?.lowercased().replacingOccurrences(of: " .", with: ".")
        if effect.contains("manatohealthcalc") || summary == "increase max health by half of your mana." {
            guard summary == "increase max health by half of your mana.",
                  effect.range(of: #"^gain (?:\[unknown value: manatohealthcalc\]|[0-9]+(?:\.[0-9]+)?) health\s*\.$"#, options: .regularExpression) != nil else {
                return review("The sourced mana-to-health rule is incomplete or includes another effect.", "An exact ratio and a complete source effect are needed for the equipment comparison.")
            }
            return manaHealth(champion, context: context, catalog: catalog)
        }
        return nil
    }

    private static func review(_ reason: String, _ limit: String) -> MayhemOfferAssessment {
        MayhemOfferAssessment(assessed: false, score: 0, label: "Needs review", reasons: [reason], tradeoffs: [limit])
    }

    private static func permanentStacks(_ champion: MayhemChampion?) -> MayhemOfferAssessment {
        let limit = "Only future eligible stacks count. Spell availability, last hits and remaining farm are unknown."
        guard let champion, champion.evidence != .unknown else {
            return review("The champion's ability descriptions are missing, so the source of permanent stacks is unknown.", limit)
        }
        for slot in ["Q", "W", "E"] {
            guard let ability = champion.basicAbilities?[slot] else { continue }
            let text = ability.description.lowercased()
            guard !text.contains("[unknown"), !text.contains("for a short time") else { continue }
            let futureSpell = text.range(of: #"increasing the power of (?:his|her|their|its) future [^.!?]{1,70} if (?:he|she|they|it) (?:kills?|slays?) (?:his|her|their|its|the) target"#, options: .regularExpression) != nil
            guard futureSpell else { continue }
            return MayhemOfferAssessment(assessed: true, score: 4, label: "Permanent spell growth",
                reasons: ["\(slot) (\(ability.name)) strengthens future casts when it kills its target. Those last hits give this stack bonus a clear use."],
                tradeoffs: [limit, "The score assumes opportunities to earn more stacks. Existing stacks are not doubled retroactively."])
        }
        let kit = champion.effect.lowercased()
        if kit.contains("fragments") && kit.contains("permanently augments an active ability") {
            return review("The source describes collecting fragments to unlock spell evolutions. It does not establish that those fragments are eligible ability stacks.", limit)
        }
        if kit.contains("plundering gold for each enemy unit killed") {
            return review("A spell kill can pay gold. That currency does not establish that the spell gains a permanent ability stack.", limit)
        }
        return review("The supplied kit does not identify a spell gaining eligible permanent stacks. Eligibility is unresolved.", limit)
    }

    private static func manaHealth(_ champion: MayhemChampion?, context: MayhemContext, catalog: MayhemCatalog) -> MayhemOfferAssessment {
        let limit = "This equipment-only calculation excludes base mana, level growth, item stacks and other modifiers. It does not give your full health or predict survival."
        guard let champion, champion.evidence != .unknown, champion.resourceType == "Mana" else {
            return review("The card scales from mana. The source has not established a mana pool for this champion.", limit)
        }
        let owned = context.ownedItemIDs.compactMap { catalog.items[$0] }
        guard owned.count == context.ownedItemIDs.count, owned.allSatisfy({ $0.evidence == .source }) else {
            return review("The champion uses mana, but some owned item data is missing or unsourced.", limit)
        }
        var mana = 0.0
        var sources: [String] = []
        for item in owned {
            let listed = item.stats["FlatMPPoolMod"] ?? 0
            guard listed.isFinite && (0...100_000).contains(listed) else {
                return review("The listed item mana is invalid. The equipment contribution is unresolved.", limit)
            }
            if listed > 0 { mana += listed; sources.append(item.name) }
        }
        let held = context.heldAugmentIDs.compactMap { catalog.augments[$0] }
        if context.heldSelectionConfirmed, let conversion = held.first(where: {
            $0.evidence != .unknown && $0.effect.range(of: #"\b(?:mana from (?:your )?items|item mana) is converted\b"#,
                options: [.regularExpression, .caseInsensitive]) != nil
        }) {
            return review("\(conversion.name) converts mana from your items. This health grant scales with your mana, and the order of the two effects is unverified.",
                "Use your remaining mana pool to judge the health gain. The listed item mana alone cannot establish it.")
        }
        let hasRestriction = held.contains { card in
            let text = (card.effect + " " + (card.sourceSummary ?? "")).lowercased()
            return card.evidence == .unknown || card.effect.isEmpty || text.contains("[unknown text reference") || text.contains("[unknown dynamic text reference") ||
                text.range(of: #"\b(?:(?:bonus |maximum |max )?(?:health|mana) (?:is |are )?converted|convert(?:s)? (?:all (?:of )?)?(?:your )?(?:bonus |maximum |max )?(?:health|mana)|cannot gain (?:bonus |maximum |max )?(?:health|mana))\b"#, options: .regularExpression) != nil
        }
        guard context.heldSelectionConfirmed, context.heldAugmentCoverage == .complete,
              held.count == context.heldAugmentIDs.count, !hasRestriction else {
            return review("The source links mana to health, but an unresolved held effect or conversion could change the health you actually keep.", limit)
        }
        guard mana > 0 else {
            return review("You use mana, but the owned items supply no listed flat mana. Your unobserved base and bonus mana determine the health this card gives.", limit)
        }
        func number(_ value: Double) -> String {
            String(format: value.rounded() == value ? "%.0f" : "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
        let contribution = mana / 2
        // The ordinal score credits an established equipment interaction; it is not one point per unit of health.
        return MayhemOfferAssessment(assessed: true, score: 3, label: "Mana item fit",
            reasons: ["\(sources.joined(separator: ", ")) supplies \(number(mana)) listed mana. The half-mana rule attributes \(number(contribution)) additional maximum health to that gear before other modifiers."],
            tradeoffs: [limit])
    }
}
