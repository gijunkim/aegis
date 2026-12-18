import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct AegisCalibrationTests {
    typealias Rating = MayhemAegisRating

    @Test func shrinkBothDirectionsExactlyOnceAndPreserveExceptionalSamples() throws {
        let fluke = try #require(Rating.evaluate(.init(mayhemChampionDelta: (25, 6))))
        let staple = try #require(Rating.evaluate(.init(mayhemChampionDelta: (2500, 3.8))))
        #expect(fluke.score == 67 && fluke.confidence == .low)
        #expect(staple.score == 82 && staple.score > fluke.score)
        #expect(Rating.evaluate(.init(mayhemChampionDelta: (25, -6)))?.score == 53)
        #expect(Rating.evaluate(.init(mayhemChampionDelta: (25, 1.2), deltaKind: .posterior)) == fluke)
        #expect(Rating.evaluate(.init(mayhemChampionDelta: (19, 50), mayhemChampionGrade: "OP")) == nil)
        #expect(Rating.evaluate(.init(mayhemChampionDelta: (500, .nan))) == nil)
        let scores = try [5.5, 6.0, 6.5, 8.0].map { lift in
            try #require(Rating.evaluate(.init(mayhemChampionDelta: (5000, lift)))).score
        }
        #expect(scores == [92, 95, 97, 99])
    }

    @Test func confidenceAndSampleCeilingSurviveContextAndRarity() throws {
        let timing = try #require(MayhemMetaPriors.bundled.slotTimingSignal(for: 3163, slot: 1))
        var sample = Rating.Input(pairingChampionGrade: "OP", pairingChampionPicks: 60,
            pairingChampionWinRate: 80, championBaselineWinRate: 50, mayhemChampionDelta: (70, 25),
            heldSynergyPartner: "Protein Shake", ownedCuratedItemCount: 4,
            compFit: .init(delta: 10, badgeTag: "KIT SYNERGY", reasons: []), slotTiming: timing)
        let small = try #require(Rating.evaluate(sample))
        let op = try #require(Rating.evaluate(.init(mayhemChampionDelta: (2500, 7))))
        let rarities = [1: "Prismatic", 2: "Gold", 3: "Silver"]
        let rated = MayhemMixedTier.calibrate([1: small, 2: small, 3: op], offered: [1, 2, 3], rarities: rarities)
        #expect(small.confidence == .low && small.scoreCeiling == 79)
        #expect(rated[1]?.score == 79 && rated[1]?.crossTier == nil)
        #expect(rated[3]?.tier == "OP")
        sample.isOffRoleSupportFallback = true
        #expect(Rating.evaluate(sample)?.score == 56)
        sample.pairingChampionPicks = 25
        sample.pairingChampionGrade = "F"
        sample.pairingChampionWinRate = 40
        sample.mayhemChampionDelta = (2500, 7)
        sample.heldSynergyPartner = nil
        sample.compFit = .neutral
        sample.ownedCuratedItemCount = 0
        sample.slotTiming = nil
        let strong = try #require(Rating.evaluate(sample))
        #expect(strong.tier == "OP" && strong.hasMixedSignals)
    }

    @Test func localComponentsOnlyContributeOnce() throws {
        let state = MayhemContext(championKey: "nasus", championName: "Nasus",
            enemies: [.init(championKey: "ornn", name: "Ornn"), .init(championKey: "braum", name: "Braum")],
            ownedItemIDs: [3071], heldAugmentIDs: [1084], offeredAugmentIDs: [1028], heldSelectionConfirmed: true)
        let catalog = MayhemCatalog(augments: [
            1084: .init(id: 1084, name: "Thread the Needle", effect: "Gain armor penetration.", tags: [.armorPenetration], evidence: .source),
            1028: .init(id: 1028, name: "Erosion", effect: "Reduce enemy armor.", tags: [.armorPenetration], evidence: .source)
        ], champions: [
            "ornn": .init(key: "ornn", name: "Ornn", tags: [.tank]),
            "braum": .init(key: "braum", name: "Braum", tags: [.tank])
        ])
        let analysis = MayhemCoachEngine.analyze(context: state, catalog: catalog, curatedSynergyItems: [1028: [3071]])
        let advice = try #require(analysis.augmentAdvice.first)
        #expect(advice.heldFitScore == 4)
        #expect(advice.compositionFitScore == 2)
        #expect(advice.ownedItemFitScore == 3)
        let signal = Rating.SynergySignal(delta: 4, badgeTag: "COMBO", pillText: nil, isAntiSynergy: false, summary: nil)
        let rating = try #require(Rating.evaluate(.init(advice: advice, mayhemChampionDelta: (1000, 0),
            synergySignal: signal, ownedCuratedItemCount: 1,
            compFit: .init(delta: 3, badgeTag: "VS TANKS", reasons: []))))
        #expect(rating.liveBonus == 4 + 3 + 3 && rating.score == 70)
    }

    @Test func patchRowsKeepVerifiedIdentitiesAndSuppressLosingPairs() throws {
        let model = MayhemMetaPriors.bundled
        let all = Set(model.championAugments.values.flatMap { $0.keys })
        #expect(all.count == 234 && model.championAugments.values.reduce(0) { $0 + $1.count } == 22984)
        #expect(all.allSatisfy { model.name(for: Int($0) ?? 0) != nil })
        let bees = MayhemAugment(id: 3048, name: "Bouncing Bees")
        #expect(model.canHunt(bees, championKey: "Lucian", slot: 1))
        #expect(!model.canHunt(bees, championKey: "Lucian", slot: 3))
        #expect(!model.canHunt(bees, championKey: "Jinx", slot: 1))
        #expect(!model.matches(MayhemAugment(id: 3048, name: "Reassigned")))
        #expect(model.slotTimingSignal(for: 3048, slot: 1)?.scoreDelta == 3)
        #expect(model.slotTimingSignal(for: 3048, slot: 2)?.scoreDelta == -3)
        #expect(model.slotTimingSignal(for: 3048, slot: 4) == nil)
        #expect(model.slotTimingSignal(for: 1103, slot: 2) == nil)
        let positive = try #require(model.pairSignal(firstID: 1058, secondID: 1029))
        #expect(positive.games == 3658 && positive.diff == 5.2 && positive.winRate == 55.77)
        #expect(positive.points == 6)
        #expect(model.empiricalPair(firstID: 1211, secondID: 3159)?.diff == 4.78)
        #expect(model.pairSignal(firstID: 1211, secondID: 3159) == nil)
    }

    @MainActor @Test func livePriorUsesStoredPosteriorAndRejectsReassignedOrMismatchedCards() throws {
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = .init(augments: [1001: .init(id: 1001, name: "Titan's Resolve")], patch: "16.23.1")
        store.data.loaded = true
        store.context = .init(championKey: "aatrox", championName: "Aatrox")
        let rating = try #require(store.aegisRating(for: 1001))
        #expect(rating.score == 86)
        store.context?.patch = "16.24.1"
        #expect(store.aegisRating(for: 1001) == nil)
        store.data.catalog.patch = "16.24.1"
        #expect(store.aramMayhemBadgeRating(for: 1001)?.detail.contains("Previous patch") == true)
        store.data.catalog.augments[1001]?.name = "Different card"
        #expect(store.aegisRating(for: 1001) == nil)
    }

    @MainActor @Test func hardClashesOverrideStrongPairsInBothPickOrders() throws {
        let store = MayhemLiveStore()
        store.isPreview = true
        store.heldConfirmed = true
        for (offered, held) in [(1029, [1058, 3049]), (3049, [3265, 1029]),
                                (1004, [1349]), (1349, [2087, 1004]), (1205, [1206])] {
            store.heldIDs = held
            let signal = try #require(store.heldSynergySignal(for: offered))
            #expect(signal.isAntiSynergy && signal.delta < 0 && signal.positivePartner == nil)
        }
        store.heldIDs = [1058, 1054, 1058]
        let attack = try #require(store.heldSynergySignal(for: 1029))
        #expect(attack.delta == 8 && attack.partnerIDs == [1054, 1058])
        store.heldIDs = [3265]
        #expect(store.heldSynergySignal(for: 3049)?.delta == 6)
        store.heldIDs = [1002]
        #expect(store.heldSynergySignal(for: 3163) == nil)
        store.context = .init(championKey: "sona", championName: "Sona", ownedItemIDs: [3107])
        #expect(store.heldSynergySignal(for: 3163)?.delta == 6)
        store.heldConfirmed = false
        #expect(store.heldSynergySignal(for: 3163) == nil)
    }
}
