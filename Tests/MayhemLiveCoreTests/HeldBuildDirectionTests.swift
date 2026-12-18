import Testing
@testable import MayhemLiveCore

struct HeldBuildDirectionTests {
    let mage = MayhemChampion(key: "lux", name: "Lux", effect: "Deals magic damage.",
                              tags: [.mage, .magicDamage, .abilityPower], evidence: .source)
    let manaCard = MayhemAugment(id: 3059, name: "No Mana, No Problem",
        effect: "Mana from your items is converted into Ability Power. ( 10 Mana to 1 Ability Power ) Increase your total Ability Power by 15%.",
        evidence: .source)
    let procCard = MayhemAugment(id: 3150, name: "Forged By The Master",
        effect: "Your item and augment damage are increased by 45%.", evidence: .source)

    func spellItem(_ id: Int, ap: Double, mana: Double = 0, burn: Bool = false) -> MayhemItem {
        MayhemItem(id: id, name: "Spell item \(id)",
            effect: burn ? "Damaging abilities burn enemies for bonus magic damage per second." : "Gain Ability Power.",
            tags: [.abilityPower], evidence: .source, totalCost: 2800,
            stats: ["FlatMagicDamageMod": ap, "FlatMPPoolMod": mana], isMayhemShopVerified: true)
    }

    func route(_ items: [MayhemItem], _ card: MayhemAugment, held: Bool, confirmed: Bool = true) throws -> MayhemItemRoute {
        let data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }),
            augments: [card.id: card], champions: [mage.key: mage])
        let state = MayhemContext(championKey: mage.key, championName: mage.name, level: 12,
            heldAugmentIDs: held ? [card.id] : [], offeredAugmentIDs: held ? [] : [card.id],
            heldSelectionConfirmed: confirmed)
        return try #require(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first)
    }

    @Test func manaCardPivotsNextBuyOnlyOnceConfirmed() throws {
        let options = [spellItem(1, ap: 90), spellItem(2, ap: 60, mana: 600)]
        let before = try route(options, manaCard, held: false)
        #expect(before.itemIDs.first == 1)
        #expect(try route(options, manaCard, held: true, confirmed: false).itemIDs == before.itemIDs)
        let after = try route(options, manaCard, held: true)
        #expect(after.itemIDs.first == 2)
        #expect(after.buildConcept == "Mana-stacking AP")
        #expect(after.hudReason?.contains("60 AP") == true)
        #expect(after.hudReason?.contains(manaCard.name) == true)
    }

    @Test func boostedItemDamageCanPivotACloseBuildButPreservesAnAlreadyFittingBuy() throws {
        let close = [spellItem(1, ap: 90), spellItem(2, ap: 80, burn: true)]
        #expect(try route(close, procCard, held: false).itemIDs.first == 1)
        let pivot = try route(close, procCard, held: true)
        #expect(pivot.itemIDs.first == 2)
        #expect(pivot.hudReason?.contains("45%") == true)
        let clear = [spellItem(1, ap: 40), spellItem(2, ap: 90, burn: true)]
        let original = try route(clear, procCard, held: false)
        let kept = try route(clear, procCard, held: true)
        #expect(original.itemIDs.first == 2)
        #expect(kept.itemIDs == original.itemIDs)
        #expect(kept.buildConcept == "Amplified item damage")
        #expect(kept.hudReason?.contains(procCard.name) == true)
        var changed = procCard
        changed.effect = "Future effect."
        #expect(try route(close, changed, held: true).itemIDs.first == 1)
    }

    @Test func completedEquipmentRetainsBuildConceptAndReason() throws {
        let gear = (1...6).map { spellItem($0, ap: 50) }
        let data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: gear.map { ($0.id, $0) }), champions: [mage.key: mage])
        var state = MayhemContext(championKey: mage.key, championName: mage.name, ownedItemIDs: gear.map(\.id))
        let full = try #require(MayhemCoachEngine.equippedBuildSummary(context: state, catalog: data))
        #expect(!full.concept.isEmpty && full.reason.contains("300"))
        state.ownedItemIDs.removeLast()
        #expect(MayhemCoachEngine.equippedBuildSummary(context: state, catalog: data) == nil)
    }
}
