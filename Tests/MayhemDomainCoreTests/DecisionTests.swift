import Foundation
import MayhemLiveCore
import Testing
@testable import MayhemDomainCore

/// These tests link the decision engines without the executable or subscription client.
struct DecisionTests {
    private func keys(_ tracker: inout MayhemDecisionTracker, _ sample: MayhemContext,
                      local: Bool = false, revision: Int = 1) -> MayhemDecisionTracker.Keys {
        tracker.keys(for: sample, catalog: .init(patch: "16.24.1"), revision: revision,
                     evidence: .init([]), guidePatch: "", priorsPatch: nil, hasLocalEvidence: local)
    }

    @Test func overlappingBuildWindowsKeepOrderAndPeakCohort() {
        let routes = MayhemRouteEvidence([
            .init(items: [2, 1], games: 20), .init(items: [1, 2], games: 30),
            .init(items: [2, 1], games: 45), .init(items: [1, 2], games: 12)
        ])
        #expect(routes.routes == [[2, 1], [1, 2]])
        #expect(routes.counts == [[2, 1]: 45, [1, 2]: 30])
    }

    @Test func offerAnchorSeparatesPurchaseAndReviewInvalidation() {
        var tracker = MayhemDecisionTracker()
        var sample = MayhemContext(championKey: "test", championName: "Test", gold: 500, gameTime: 610,
                                   offeredAugmentIDs: [3, 1, 2])
        let base = keys(&tracker, sample)
        sample.capturedAt = sample.capturedAt.addingTimeInterval(59)
        sample.offeredAugmentIDs = [1, 2, 3]
        sample.gold += 249
        sample.gameTime += 59
        let same = keys(&tracker, sample)
        #expect(same.review == base.review && same.analysis == base.analysis && same.route == base.route)
        sample.offeredAugmentIDs = [1, 2, 4]
        let reroll = keys(&tracker, sample)
        #expect(reroll.analysis != same.analysis && reroll.review != same.review && reroll.route == same.route)
        let enriched = keys(&tracker, sample, local: true)
        #expect(enriched.review != reroll.review && enriched.analysis == reroll.analysis)
        let catalog = keys(&tracker, sample, revision: 2)
        #expect(catalog.route != reroll.route && catalog.review == reroll.review)
        sample.gold += 1
        let newBudget = keys(&tracker, sample)
        #expect(newBudget.review != reroll.review && newBudget.route != reroll.route)
    }

    @Test(arguments: [720.0, 900.0])
    func timingBoundariesBreakTheOfferAnchor(threshold: Double) {
        var tracker = MayhemDecisionTracker()
        var sample = MayhemContext(championKey: "test", championName: "Test", gameTime: threshold - 1,
                                   offeredAugmentIDs: [1, 2, 3])
        let before = keys(&tracker, sample)
        sample.gameTime = threshold
        let after = keys(&tracker, sample)
        #expect(before.route != after.route && before.review != after.review)
    }

    @Test func offerAndHuntSlotsRespectOpeningAndConfirmedPicks() {
        let levels = [3, 5, 6, 9, 10, 13, 14, 18]
        #expect(levels.map { MayhemMetaPriors.slot(level: $0, heldCount: 0) } == [1, 1, 2, 2, 3, 3, 4, 4])
        #expect(MayhemMetaPriors.slot(level: 3, heldCount: 0, minimum: 2) == 2)
        #expect(MayhemMetaPriors.slot(level: 3, heldCount: 4) == 4)
        #expect(MayhemMetaPriors.slot(level: nil, heldCount: 2) == 1)
    }

    @Test func visibleAndUnseenCardsShareSampleCeilings() {
        let counts = [0, 1, 49, 50, 99, 100, 199, 200]
        #expect(counts.map { MayhemAegisRating.sampleCeiling(games: $0) } == [79, 71, 71, 79, 79, 84, 84, 99])
        #expect(MayhemAegisRating.sampleCeiling(games: 99, offRoleSupport: true) == 56)
        #expect(MayhemAegisRating.sampleCeiling(games: 100, offRoleSupport: true) == 84)
    }

    @Test func confirmedPairVetoPrecedesFallbackAndRating() {
        let held = MayhemAugmentID.oneHitWonder
        let offered = MayhemAugmentID.puristCaster
        let facts = MayhemOfferContext(context: nil, catalog: .init(), confirmedHeldIDs: [held, held], advice: [])
        func unexpectedFallback() -> String? {
            Issue.record("Curated interactions should short-circuit the fallback")
            return nil
        }
        let signal = facts.synergy(for: offered, stats: nil, priors: nil, fallbackPartner: unexpectedFallback())
        #expect(signal?.badgeTag == "ORDER BUG" && signal?.partnerIDs == [held])
        #expect(facts.unsafe(offered))
        let ids = [offered, 2, 3]
        let cards = Dictionary(uniqueKeysWithValues: ids.map { ($0, MayhemAugmentPresentation.waiting) })
        let result = facts.endorsements(cards, offeredIDs: ids,
            ratings: [offered: .preview(score: 99), 2: .preview(score: 78), 3: .preview(score: 70)],
            freshComplete: true, hasReview: false)
        #expect(result[offered]?.suggested == false && result[2]?.suggested == true)
    }

    @Test func tierEvidenceContainsOnlyOfferedAndConfirmedIDsAndExplicitNulls() throws {
        var sample = MayhemContext(championKey: "test", championName: "Test",
                                   heldAugmentIDs: [1, 2], offeredAugmentIDs: [3, 2, 3])
        func comparisons() -> [MayhemCardTierComparison] {
            MayhemCardTierComparison.make(for: sample, pairingPatch: nil,
                                          pairingRow: { _ in nil }, importedTier: { _ in nil })
        }
        #expect(comparisons().map(\.augmentID) == [2, 3])
        sample.heldSelectionConfirmed = true
        let rows = comparisons()
        #expect(rows.map(\.augmentID) == [1, 2, 3])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rows))
        let payload = try #require(json as? [[String: Any]])
        #expect(payload.allSatisfy { $0["pairing"] is NSNull && $0["aramMayhem"] is NSNull })
    }
}
