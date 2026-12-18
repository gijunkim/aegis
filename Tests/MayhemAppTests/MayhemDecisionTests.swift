import Foundation
import MayhemLiveCore
import MayhemSubscriptionAI
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemDecisionTests {
    @MainActor @Test func cardWarningsUsePlayerOwnershipAndLeaveGeneralTipsAvailable() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store, scenario: .tactical)
        let snapshot = store.cachedOfferSnapshot
        let ethereal = try #require(snapshot.recommendations[1029])
        let typhoon = try #require(snapshot.recommendations[1087])
        #expect(ethereal.avoid == nil && ethereal.tip != nil)
        #expect(typhoon.avoid == nil && typhoon.tip != nil)
        let guide = MayhemAugmentItemGuide.bundled
        var c = try #require(store.context)
        #expect(c.enemies.contains { $0.augments.contains(3049) })
        var data = store.data.catalog
        c.heldAugmentIDs = [3049]
        #expect(guide.entry(for: 1029, catalog: data, context: c)?.avoid != nil)
        c.heldSelectionConfirmed = false
        #expect(guide.entry(for: 1029, catalog: data, context: c)?.avoid == nil)
        c.heldSelectionConfirmed = true
        c.heldAugmentIDs = [1029]
        #expect(guide.entry(for: 3049, catalog: data, context: c)?.avoid != nil)
        data.augments[1029]?.name = "Changed identity"
        #expect(guide.entry(for: 3049, catalog: data, context: c)?.avoid == nil)
        #expect(guide.recommend(for: 1087, context: c, catalog: data, plannedItemIDs: [3085])?.avoid != nil)
        data.augments[2018] = .init(id: 2018, name: "Purist - Caster")
        data.augments[3060] = .init(id: 3060, name: "One Hit Wonder")
        #expect(guide.entry(for: 3060, catalog: data, context: c)?.avoid != nil)
        c.heldAugmentIDs = [2018]
        #expect(guide.entry(for: 3060, catalog: data, context: c)?.avoid == nil)
    }

    private func cards(_ ids: [Int]) -> [RecognizedCard] {
        let xs = ids.count == 4 ? [0.22, 0.41, 0.59, 0.78] : [0.32, 0.50, 0.69]
        return zip(ids, xs).map { .init(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
    }

    private func ratings(_ values: [Int: Int]) -> [Int: MayhemAegisRating] {
        values.mapValues { score in
            .init(score: score, tier: MayhemAegisRating.tier(for: score), confidence: .medium,
                  hasMixedSignals: false, liveBonus: 0, bonusTag: nil, summary: "")
        }
    }

    @Test func rerollsProtectTheFallbackAndRespectSampleSizeAndRarity() {
        let row = [1, 2, 3]
        let history = MayhemRerollHistory()
        let values = ratings([1: 59, 2: 30, 3: 40])
        let silver = [1: "Silver", 2: "Silver", 3: "Silver"]
        func target(_ draws: [Double], _ rarities: [Int: String] = [:]) -> Int? {
            history.target(in: row, ratings: values, rarities: rarities, pool: ["Silver": draws])
        }
        let high = Array(repeating: 70.0, count: 15)
        #expect(target(high) == nil)
        #expect(target(Array(high.dropLast()), silver) == nil)
        #expect(target([90] + Array(repeating: 40, count: 14), silver) == nil)
        #expect(target(high, silver) == 2)
        #expect(target(high, [1: "Silver", 2: "Prismatic", 3: "Silver"]) == 3)
        #expect(history.target(in: row, ratings: ratings([1: 52, 2: 35, 3: 40]),
                               rarities: [1: "Silver", 2: "Gold", 3: "Prismatic"], pool: [:]) == 2)
        #expect(history.target(in: row, ratings: ratings([1: 52, 2: 35, 3: 40]),
                               rarities: [1: "Silver", 2: "Gold"], pool: [:]) == nil)
        #expect(history.target(in: row, ratings: ratings([1: 63, 2: 30, 3: 40]),
                               rarities: silver, pool: ["Silver": high]) == nil)
        #expect(history.target(in: [1, 1, 2], ratings: values, rarities: silver, pool: ["Silver": high]) == nil)
        #expect(history.target(in: [1, 2, 4], ratings: values, rarities: silver, pool: ["Silver": high]) == nil)
    }

    @Test func commandShowsOnePlayableFallbackAndTheMarginalValueOfItsBestRoll() throws {
        var history = MayhemRerollHistory()
        history.observe([1, 2, 3])
        let silver = [1: "Silver", 2: "Silver", 3: "Silver"]
        let draws = Array(repeating: 72.0, count: 10) + Array(repeating: 35.0, count: 10)
        let result = history.decision(in: [1,2,3], ratings: ratings([1: 60, 2: 35, 3: 45]),
                                     rarities: silver, pool: ["Silver": draws])
        #expect(result.fallback == 1 && result.target == 2)
        #expect(result.cue(for: 1) == "KEEP" && result.cue(for: 2) == "REROLL +6 EV")
        #expect(result.cue(for: 3) == nil && result.lanes[1].poolSize == 20 && result.gain == 6)
        let weak = ratings([1: 50, 2: 35, 3: 45])
        let noUpside = history.decision(in: [1,2,3], ratings: weak, rarities: silver, pool: ["Silver": Array(repeating: 40, count: 20)])
        #expect(noUpside.target == nil && noUpside.lanes.last?.reason == "no_upside")
        let sparse = history.decision(in: [1,2,3], ratings: weak, rarities: silver, pool: ["Silver": [99]])
        #expect(sparse.cue(for: 2) == "REROLL" && sparse.gain == nil)
        let unsafe = history.decision(in: [1,2,3], ratings: weak, rarities: silver, pool: [:], unsafe: [1])
        #expect(unsafe.fallback == 3 && unsafe.target != 3)
        #expect(history.decision(in: [1,2,3], ratings: weak, rarities: silver, pool: [:], unsafe: [1,2,3]).target == nil)
        history.observe([1, 4, 3])
        let spent = history.decision(in: [1,4,3], ratings: ratings([1: 60, 4: 35, 3: 45]),
                                     rarities: [1: "Silver", 4: "Silver", 3: "Silver"], pool: ["Silver": draws])
        #expect(spent.target == 3 && spent.spent == [1] && spent.lanes[1].reason == "spent")
    }

    @Test func thinDrawsTakeProbabilityMassWithoutAuthorizingAReroll() throws {
        let hand = [1: "Silver", 2: "Silver", 3: "Silver"]
        let row = [1, 2, 3], history = MayhemRerollHistory()
        func estimate(_ strong: Int, _ thin: Int) -> MayhemRerollHistory.Decision {
            history.decision(in: row, ratings: ratings([1: 58, 2: 35, 3: 42]), rarities: hand,
                pool: ["Silver": Array(repeating: 64, count: strong)], limited: ["Silver": Array(repeating: 66, count: thin), "Gold": [94]])
        }
        #expect(estimate(15, 0).gain == 6)
        let sparse = estimate(15, 15)
        let lane = try #require(sparse.lanes.first { $0.id == 2 })
        #expect(lane.gain == 7 && lane.supportedGain == 3 && lane.limitedCount == 15 && lane.poolSize == 15)
        #expect(sparse.target == nil && sparse.reason == "hold")
        #expect(estimate(14, 100).lanes.allSatisfy { $0.gain == nil })
    }

    @Test func mixedTierUpsideRespectsTheSameSampleCapsAsDisplayedCards() throws {
        let strong = MayhemRerollHistory.Draw(score: 83, ceiling: 84)
        let thin = MayhemRerollHistory.Draw(score: 70, ceiling: 71, limited: true)
        let dead = MayhemRerollHistory.Draw(score: 0, limited: true)
        #expect(strong.points(premium: 8) == 84 && thin.points(premium: 8) == 71)
        #expect(dead.points(premium: 8) == 0)
        let result = MayhemRerollHistory().decision(in: [1, 2, 3],
            ratings: ratings([1: 50, 2: 23, 3: 33]), rarities: [1: "Silver", 2: "Prismatic", 3: "Silver"],
            draws: ["Prismatic": Array(repeating: strong, count: 15) + [thin, dead]], unsafe: [2])
        let lane = try #require(result.lanes.first { $0.id == 2 })
        #expect(lane.poolSize == 15 && lane.limitedCount == 2)
        #expect(lane.supportedGain == 30)
        #expect(abs((lane.gain ?? 0) - 531.0 / 17) < 1e-9)
        #expect(result.fallback == 1 && result.target == 2)
    }

    @Test func mixedHandBreaksTiesByRarityWithoutDisplacingALowerTierSynergy() {
        let hand = [1: "Prismatic", 2: "Gold", 3: "Silver"]
        let history = MayhemRerollHistory()
        func decide(_ scores: [Int:Int]) -> MayhemRerollHistory.Decision {
            history.decision(in: [1,2,3], ratings: ratings(scores), rarities: hand, pool: [:])
        }
        let tie = decide([1: 50, 2: 50, 3: 50])
        #expect(tie.fallback == 1 && tie.target != 1)
        let synergy = decide([1: 71, 2: 74, 3: 92])
        #expect(synergy.fallback == 3 && synergy.target == nil && synergy.cue(for: 3) == nil)
        let weak = decide([1: 30, 2: 50, 3: 34])
        #expect(weak.fallback == 2 && weak.target == 3 && weak.lanes[0].reason == "unique_high")
    }

    @Test func equipmentMatchCountsOnceAcrossLinkedItemsGuideAndRating() throws {
        var card = MayhemAugment(id: 9, name: "Upgrade", effect: "Empowers your equipment.", tags: [.haste], evidence: .source)
        card.linkedItemIDs = [100]
        var item = MayhemItem(id: 101, name: "Evolved")
        item.purchaseFormID = 100
        let data = MayhemCatalog(items: [101: item], augments: [9: card])
        let state = MayhemContext(championKey: "ivern", championName: "Ivern", ownedItemIDs: [101], offeredAugmentIDs: [9])
        func advice(_ ids: [Int]) throws -> MayhemAugmentAdvice {
            try #require(MayhemCoachEngine.analyze(context: state, catalog: data, curatedSynergyItems: [9: ids]).augmentAdvice.first)
        }
        let owned = try advice([100, 100])
        #expect(owned.score == 5)
        #expect(try advice([]).score == owned.score)
        let adjusted = try #require(MayhemAegisRating.evaluate(.init(advice: owned, mayhemChampionDelta: (500, 0),
                                                                    ownedCuratedItemCount: 1)))
        #expect(adjusted.score == 63)
        let local = try #require(MayhemAegisRating.evaluate(.init(advice: owned, ownedCuratedItemCount: 1)))
        #expect(local.score == 67)
        #expect(local.liveBonus == 0)
        var blocked = owned
        blocked.triggerBlocked = true
        #expect(MayhemAegisRating.evaluate(.init(advice: blocked, ownedCuratedItemCount: 1))?.score == 16)
    }

    @Test func replacementHistorySurvivesMissesAndResetsOnNewRounds() {
        var history = MayhemRerollHistory()
        let values = ratings([1: 40, 2: 52, 3: 43, 4: 30, 5: 41, 6: 33, 7: 37, 8: 49])
        func target(_ row: [Int]) -> Int? {
            history.observe(row)
            return history.target(in: row, ratings: values, rarities: [:], pool: [:])
        }
        #expect(target([1, 2, 3]) == 1)
        #expect(target([4, 2, 3]) == 3)
        #expect(target([4, 2]) == nil)
        #expect(target([4, 2, 6]) == nil) // only the best remains unrolled
        #expect(target([4, 5, 6]) == nil)
        #expect(history.seen == Set(1...6))
        #expect(target([1, 2, 3]) == 1)
        #expect(target([1, 2, 3, 4]) == 4)
        #expect(target([1, 2, 3, 8]) == 1)
        #expect(target([7, 2, 3, 8]) == 3)
    }

    @MainActor @Test func kitWarningOutranksEvenAFavoredPairAndHighChampionPrior() throws {
        let ids = [1029, 4001, 4002]
        let estimates: [String: [Double]] = ["1029": [6, 900, 56], "4001": [0, 500, 50], "4002": [-1, 500, 49]]
        let priors = MayhemMetaPriors(version: 1, patch: "16.24", classCurves: [:], championWR: [:],
            slotTiming: [:], empiricalPairs: ["1029|4003": [8, 1000]],
            championAugments: ["talon": estimates, "xinzhao": estimates])
        for key in ["talon", "xinzhao"] {
            let store = MayhemLiveStore(metaPriors: priors)
            store.data.catalog = .init(augments: [1029: .init(id: 1029, name: "Ethereal Weapon"),
                4001: .init(id: 4001, name: "Second"), 4002: .init(id: 4002, name: "Third"),
                4003: .init(id: 4003, name: "Partner")], patch: "16.24.1")
            store.data.loaded = true
            store.context = .init(championKey: key, championName: key)
            store.setHeld(4003)
            store.observeOfferedCards(cards(ids), choiceVisible: true, exactTriple: true)
            let rating = try #require(store.aegisRatings[1029])
            #expect(rating.score > 60)
            #expect((rating.bonusTag == "CHAMP TRAP") == (key == "talon"))
            #expect((store.heldSynergySignal(for: 1029) == nil) == (key == "talon"))
            #expect(store.augmentPresentations[1029]?.suggested == (key != "talon"))
        }
    }

    @MainActor @Test func oneRerollCueMovesAcrossXinZhaoOfferAndStopsAfterLastReplacement() throws {
        let ids = [1390, 2043, 1358, 1036, 2096, 1020]
        let priors = MayhemMetaPriors(version: 1, patch: "16.24", classCurves: [:], championWR: [:],
            slotTiming: [:], empiricalPairs: [:],
            championAugments: ["xinzhao": Dictionary(uniqueKeysWithValues: ids.map { (String($0), [-3, 200, 47]) })])
        let store = MayhemLiveStore(metaPriors: priors)
        store.data.catalog = .init(augments: Dictionary(uniqueKeysWithValues: ids.map {
            ($0, MayhemAugment(id: $0, name: "Card \($0)", effect: "Gain ability power.", evidence: .source))
        }), patch: "16.24.1")
        store.data.loaded = true
        store.context = .init(championKey: "xinzhao", championName: "Xin Zhao")
        let start = Date()
        let rows = [[1390, 2043, 1358], [1390, 2043, 1036], [2096, 2043, 1036], [2096, 1020, 1036]]
        for (step, row) in rows.enumerated() {
            store.observeOfferedCards(cards(row), choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(Double(step)))
            // An item-only review has no opinion about which card to take.
            store.aiReview = try JSONDecoder().decode(SubscriptionReview.self, from:
                Data(#"{"summary":"Items","alternatives":[],"uncertainties":[],"itemRoutes":[]}"#.utf8))
            #expect(store.cachedOfferSnapshot.rerollID == [1390, 1390, 2043, nil][step])
            #expect(store.augmentPresentations.values.allSatisfy { !$0.suggested })
        }
    }

    @MainActor @Test func rerollRaceCannotCommitOutgoingCardAndUnchangedLaneRecovers() {
        let start = Date()
        for (delay, nextID, expected) in [(0.4, 2, []), (0.4, 4, [4]), (1.7, 2, [2])] {
            let store = MayhemLiveStore()
            store.observeOfferedCards(cards([1, 2, 3]), choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: .init(x: 0.5, y: 0.29), now: start)
            #expect(store.cards.map(\.id) == [1, 3])
            let t = start.addingTimeInterval(delay)
            store.observeOfferedCards(cards([1, nextID, 3]), choiceVisible: true, exactTriple: true, now: t)
            store.observePointerClick(normalizedPoint: .init(x: 0.5, y: 0.42), now: t)
            for dt in [0.2, 1] {
                store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: t.addingTimeInterval(dt))
            }
            #expect(store.heldIDs == expected)
        }
    }

    @MainActor @Test func fourLanePartialReadKeepsTheOuterCardInItsOriginalPosition() {
        let row = cards([1074, 3116, 2119, 1038])
        for (x, expected) in [(0.778, [1038]), (0.662, [])] {
            let store = MayhemLiveStore()
            let start = Date()
            store.observeOfferedCards(row, choiceVisible: true, exactTriple: true, now: start)
            let partial = [row[0], RecognizedCard(id: 1038, anchor: .init(x: 0.693, y: 0.55))]
            for delay in [0.4, 1.1] {
                store.observeOfferedCards(partial, choiceVisible: true, exactTriple: false,
                                          exactCardIDs: [1074, 1038], now: start.addingTimeInterval(delay))
                store.observePointerClick(normalizedPoint: .init(x: x, y: 0.403), now: start.addingTimeInterval(delay + 0.1))
            }
            for delay in [1.4, 2.2] {
                store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(delay))
            }
            #expect(store.heldIDs == expected)
        }
    }
}
