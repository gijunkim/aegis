import Foundation
import MayhemLiveCore
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

@MainActor
struct LiveCardStripTests {
    private func store(_ key: String, inventory: [Int], offered: Int, held: [Int] = [],
                       verified: Bool = true) throws -> MayhemLiveStore {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        data.augments[1205] = .init(id: 1205, name: "ADAPt",
            statConversion: .init(direction: .bonusADToAP, rate: 1, destinationAmp: 0.15))
        data.augments[1206] = .init(id: 1206, name: "escAPADe",
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        data.augments[1029] = .init(id: 1029, name: "Ethereal Weapon", tags: [.onHit])
        data.augments[1129] = .init(id: 1129, name: "Marksmage")
        if !verified { data.items[2501]?.isMayhemShopVerified = false }
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = data
        store.data.loaded = true
        store.context = .init(championKey: key, championName: key, level: 12, gameTime: 680, ownedItemIDs: inventory)
        for id in held { store.setHeld(id) }
        store.observeOfferedCards(zip([offered, 1103, 1105], [0.31, 0.50, 0.69]).map {
            RecognizedCard(id: $0, anchor: .init(x: $1, y: 0.55))
        }, choiceVisible: true, exactTriple: true)
        return store
    }

    @Test func conditionalPivotsPromoteAVisibleShopItemWithoutChangingTheHeldBuild() throws {
        let cases: [(String, [Int], Int, Int, String)] = [
            ("vladimir", [4633], 1205, 2501, "BLOODMAIL → AP"),
            ("caitlyn", [3031, 3006], 1206, 3089, "DEATHCAP → AD"),
            ("kayle", [3115, 3057], 1029, 2510, "ON-HIT · DUSK & DAWN"),
            ("viktor", [6655], 1180, 3089, "DEATHCAP → SHIELD")
        ]
        for (key, inventory, offer, item, label) in cases {
            let store = try store(key, inventory: inventory, offered: offer)
            let strip = try #require(store.cachedOfferSnapshot.recommendations[offer])
            #expect(strip.pivot == label && strip.items.first?.id == item, "\(key) → \(strip.items.map(\.id))")
            #expect(strip.items.count <= 5 && Set(strip.items.map(\.id)).count == strip.items.count)
            #expect(store.heldIDs.isEmpty && store.context?.ownedItemIDs == inventory)
            let rating = store.cachedOfferSnapshot.ratings[offer]
            store.showRecommendedItems = false
            #expect(store.cachedOfferSnapshot.recommendations.isEmpty && store.aegisRatings[offer] == rating)
        }
    }

    @Test func conflictsUnavailableEquipmentAndWrongKitsSuppressPivots() throws {
        let conflict = try store("kayle", inventory: [3115], offered: 1029, held: [1129])
        #expect(conflict.cachedOfferSnapshot.heldPartners[1029]?.hasPrefix("Clashes") == true)
        #expect(conflict.cachedOfferSnapshot.recommendations[1029]?.pivot == nil)
        let trap = try store("talon", inventory: [3115], offered: 1029)
        #expect(trap.cachedOfferSnapshot.recommendations[1029]?.pivot == nil)
        let missing = try store("vladimir", inventory: [4633], offered: 1205, verified: false)
        #expect(missing.cachedOfferSnapshot.recommendations[1205]?.pivot == nil)
        let opposing = try store("vladimir", inventory: [4633], offered: 1205, held: [1206])
        #expect(opposing.cachedOfferSnapshot.recommendations[1205]?.pivot == nil)
    }

    @Test func aStablePickerCannotFreezeTheClockAcrossTheStackingCutoff() throws {
        let store = MayhemLiveStore(metaPriors: .empty)
        store.isPreview = true
        let item = MayhemItem(id: 126697, name: "Hubris", effect: "Gain Attack Damage.", tags: [.attackDamage],
                              evidence: .source, totalCost: 3000, stats: ["FlatPhysicalDamageMod": 55], isMayhemShopVerified: true)
        let cards = (1...3).map { MayhemAugment(id: $0, name: "Card \($0)", tags: [.attackDamage]) }
        store.data.catalog = .init(items: [item.id: item], augments: Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) }),
                                   champions: ["talon": .init(key: "talon", name: "Talon", tags: [.assassin])])
        store.data.loaded = true
        store.context = .init(championKey: "talon", championName: "Talon", level: 16, gameTime: 899)
        store.setPreviewOffers([1, 2, 3])
        #expect(store.overlayNextCoreItemID == 126697)
        store.context?.gameTime = 901
        store.reanalyze()
        #expect(!store.overlayBuildItemIDs.contains(126697))
    }
}
