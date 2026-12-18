import Testing
@testable import MayhemLiveCore

struct DamageProcOfferTests {
    private let forge = MayhemAugment(id: 2127, name: "Forged By The Master", effect: "Your Item and Augment damage are increased by 45% . Bonus Damage: [unknown live counter: f1.0]", evidence: .inferred)
    private let soul = MayhemAugment(id: 1416, name: "Hextech Soul", effect: "Periodically your next damaging Ability or Attack triggers a lightning blast, chaining through enemies to deal damage and Slow .", evidence: .inferred)
    private let infernal = MayhemAugment(id: 1046, name: "Infernal Soul", effect: "You gain the Infernal Soul, dealing bonus damage when you hit enemies with Abilities or Attacks. Damage Dealt to Champions: [unknown live counter: f2]", evidence: .inferred)
    private let state = MayhemContext(championKey: "draven", championName: "Draven")

    @Test func vulnerabilitySeparatesItemAndPeriodicDamageFromOrdinaryCritAndSoulDamage() throws {
        let card = MayhemAugment(id: 1092, name: "Vulnerability",
            effect: "Your Item and damage over time effects can Critically Strike for 145% extra damage . Gain 25% Crit chance . Damage Dealt: [unknown live counter: f2]", evidence: .inferred)
        let firecannon = MayhemItem(id: 3094, name: "Rapid Firecannon",
            effect: "Your Energized Attack deals 40 bonus magic damage and gains 35% bonus Attack Range.",
            evidence: .source, stats: ["FlatCritChanceMod": 0.25])
        let edge = MayhemItem(id: 3031, name: "Infinity Edge", effect: "30% Critical Strike Damage",
            evidence: .source, stats: ["FlatCritChanceMod": 0.25])
        let mist = MayhemItem(id: 3153, name: "Blade of The Ruined King",
            effect: "Attacks deal a percentage of enemy's current Health as bonus physical damage On-Hit.", evidence: .source)
        var context = state
        context.offeredAugmentIDs = [card.id]
        context.heldAugmentIDs = [soul.id]
        context.heldSelectionConfirmed = true
        var catalog = MayhemCatalog(items: [firecannon.id: firecannon, edge.id: edge, mist.id: mist],
                                    augments: [card.id: card, soul.id: soul])
        func assess() throws -> MayhemAugmentAdvice {
            try #require(MayhemCoachEngine.analyze(context: context, catalog: catalog).augmentAdvice.first)
        }
        context.ownedItemIDs = [edge.id]
        let plain = try assess()
        #expect(plain.isLocallyAssessed && plain.fitLabel == "Crit chance")
        context.ownedItemIDs += [firecannon.id, mist.id]
        let withItems = try assess()
        #expect(withItems.score > plain.score && withItems.fitLabel == "Proc crits")
        #expect(withItems.reasons.contains { $0.contains("Rapid Firecannon") && $0.contains(mist.name) })
        #expect(withItems.reasons.contains { $0.contains("50% to 75%") })
        #expect(!withItems.reasons.contains { $0.contains(soul.name) || $0.contains(edge.name) })

        var malzahar = MayhemChampion(key: "malzahar", name: "Malzahar", evidence: .source)
        malzahar.basicAbilities = ["E": .init(name: "Malefic Visions",
            description: "Malzahar infects his target's mind with cruel visions of their demise, dealing damage over time.", baseCooldownSecondsByRank: nil)]
        context.championKey = malzahar.key
        catalog.champions[malzahar.key] = malzahar
        context.ownedItemIDs = []
        #expect(try assess().reasons.contains { $0.contains("Malefic Visions") })
        catalog.augments[card.id]?.effect += " You can no longer attack."
        #expect(try !assess().isLocallyAssessed)
    }

    @Test func separateItemDamageAndConfirmedSoulAreRecognized() throws {
        let kraken = MayhemItem(id: 6672, name: "Kraken Slayer", effect: "Every third Attack deals bonus physical damage On-Hit , increased based on their missing Health.", evidence: .source)
        let dance = MayhemItem(id: 6333, name: "Death's Dance", effect: "A percentage of damage taken is dealt to you over 3 seconds instead.", evidence: .source)
        let catalog = MayhemCatalog(items: [kraken.id: kraken, dance.id: dance], augments: [soul.id: soul])
        var context = state
        context.ownedItemIDs = [dance.id]
        context.heldAugmentIDs = [soul.id]
        #expect(MayhemDamageProcOffers.assess(forge, context: context, catalog: catalog)?.assessed == false)
        context.ownedItemIDs.append(kraken.id)
        let itemOnly = try #require(MayhemDamageProcOffers.assess(forge, context: context, catalog: catalog))
        #expect(itemOnly.assessed && itemOnly.reasons[0].contains("Kraken Slayer"))
        #expect(!itemOnly.reasons[0].contains("Hextech Soul"))
        context.heldSelectionConfirmed = true
        let withSoul = try #require(MayhemDamageProcOffers.assess(forge, context: context, catalog: catalog))
        #expect(withSoul.score > itemOnly.score && withSoul.reasons[0].contains("Hextech Soul"))
    }

    @Test func soulsUseConfirmedAmplifierAndPreserveUnknownClauses() throws {
        let catalog = MayhemCatalog(augments: [forge.id: forge])
        var context = state
        context.heldAugmentIDs = [forge.id]
        for card in [infernal, soul] {
            context.heldSelectionConfirmed = false
            let initial = try #require(MayhemDamageProcOffers.assess(card, context: context, catalog: catalog))
            context.heldSelectionConfirmed = true
            let stronger = try #require(MayhemDamageProcOffers.assess(card, context: context, catalog: catalog))
            #expect(stronger.score > initial.score && stronger.reasons[0].contains(forge.name))
            var changed = card
            changed.effect += " Your basic attacks are disabled."
            changed.tags = [.attack, .magicDamage]
            #expect(MayhemDamageProcOffers.assess(changed, context: context, catalog: catalog)?.assessed == false)
            var fullCatalog = catalog
            fullCatalog.augments[changed.id] = changed
            var offer = state
            fullCatalog.augments[7] = .init(id: 7, name: "Damage", effect: "Gain attack damage.", tags: [.attackDamage], evidence: .source)
            offer.offeredAugmentIDs = [changed.id, forge.id, 7]
            let advice = MayhemCoachEngine.analyze(context: offer, catalog: fullCatalog).augmentAdvice
            #expect(advice.first { $0.id == changed.id }?.isLocallyAssessed == false)
            #expect(MayhemCoachEngine.preferredLocalAugmentID(offeredIDs: offer.offeredAugmentIDs, advice: advice) == nil)
        }
    }
}
