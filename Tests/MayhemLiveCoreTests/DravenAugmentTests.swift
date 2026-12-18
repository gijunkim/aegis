import Foundation
import Testing
@testable import MayhemLiveCore

struct DravenAugmentTests {
    // CommunityDragon KIWI 16.23 resolved tooltips and Data Dragon 16.23.1
    // champion Q. The replay footer contains held IDs, never rejected cards.
    private let source = MayhemCatalog(
        items: [
            6676: .init(id: 6676, name: "The Collector", evidence: .source, totalCost: 3000, stats: ["FlatCritChanceMod": 0.25], isMayhemShopVerified: true),
            3033: .init(id: 3033, name: "Mortal Reminder", tags: [.antiHeal], evidence: .source)
        ], augments: [
            1077: .init(id: 1077, name: "Soul Siphon", effect: "Gain 25% Crit Chance and 12% Lifesteal on Critical Strikes . Total Healing Done: [unknown live counter: f2]", evidence: .inferred),
            1170: .init(id: 1170, name: "Scoped Weapons", effect: "Gain 50 (ranged) or 75 (melee) Attack Range.", evidence: .inferred),
            1320: .init(id: 1320, name: "Upgrade Collector", effect: "Executing enemies with The Collector's Passive increases execute threshold by 0.5% and grant additional 50 Gold . Gain 250 Gold .", evidence: .inferred),
            1328: .init(id: 1328, name: "Critical Rhythm", effect: "Your basic Attack stacks 6% Attack Speed on Critical Strikes up to 10 stacks. Gain 25% Crit chance .", evidence: .inferred)
        ], champions: [
            "draven": .init(key: "draven", name: "Draven", effect: "Draven's next attack will deal bonus physical damage. If Draven catches it, he automatically readies another Spinning Axe.", tags: [.marksman], evidence: .source),
            "shen": .init(key: "shen", name: "Shen", tags: [.tank], evidence: .source),
            "ornn": .init(key: "ornn", name: "Ornn", tags: [.tank], evidence: .source),
            "malzahar": .init(key: "malzahar", name: "Malzahar", tags: [.mage], evidence: .source)
        ], patch: "16.23")
    private var state: MayhemContext { .init(championKey: "draven", championName: "Draven", level: 11, patch: "16.23") }
    private func advice(_ ids: [Int], _ context: MayhemContext, _ catalog: MayhemCatalog? = nil) -> [Int: MayhemAugmentAdvice] {
        var ctx = context
        ctx.offeredAugmentIDs = ids
        return Dictionary(uniqueKeysWithValues: MayhemCoachEngine.analyze(context: ctx, catalog: catalog ?? source,
            now: ctx.capturedAt).augmentAdvice.map { ($0.id, $0) })
    }

    @Test func replayHeldCardsEachHavePrePickAssessmentsEvenBeforeAnItem() throws {
        for ids in [[1077, 1170, 1320], [1170, 1320, 1328]] {
            let rows = advice(ids, state)
            #expect(rows.count == 3 && rows.values.allSatisfy { $0.isLocallyAssessed })
            #expect(rows[1170]?.reasons.last?.contains("50 (ranged)") == true)
            #expect(rows[1320]?.reasons.last?.contains("250 gold now") == true)
        }
        var mixed = state
        mixed.ownedItemIDs = [6676]
        let enabled = try #require(advice([1320], mixed)[1320])
        #expect(enabled.reasons.last?.contains("Each item execute") == true)
        #expect(enabled.score > (advice([1320], state)[1320]?.score ?? 99))
    }

    @Test func criterionCanChangeWithEitherTeamBuildChampionAndConfirmedHeldCard() throws {
        let ids = [1077, 1170, 1328]
        let neutral = advice(ids, state)
        var ctx = state
        ctx.enemies = [.init(championKey: "shen", name: "Shen", items: [3033])]
        let enemy = advice(ids, ctx)
        #expect(try #require(enemy[1077]).score < #require(neutral[1077]).score)
        #expect(try #require(enemy[1328]).score > #require(neutral[1328]).score)
        #expect(MayhemCoachEngine.preferredLocalAugmentID(offeredIDs: ids, advice: Array(enemy.values)) == 1328)
        ctx.enemies = []
        ctx.allies = [.init(championKey: "ornn", name: "Ornn")]
        #expect(advice(ids, ctx)[1077]?.reasons.last?.contains("Ornn") == true)
        ctx.allies = []; ctx.ownedItemIDs = [6676]
        #expect(advice(ids, ctx)[1328]?.reasons.last?.contains("existing crit") == true)
        ctx.ownedItemIDs = []; ctx.heldAugmentIDs = [1077]
        #expect(advice([1328], ctx)[1328]?.score == neutral[1328]?.score)
        ctx.heldSelectionConfirmed = true
        #expect(try #require(advice([1328], ctx)[1328]).score > #require(neutral[1328]).score)
        ctx = state; ctx.championKey = "malzahar"
        #expect(try #require(advice(ids, ctx)[1328]).score < #require(neutral[1328]).score)
    }

    @Test func unfamiliarCritClauseDoesNotGetPromotedByItsKnownWords() throws {
        var catalog = source
        catalog.augments[1328]?.effect += " Lose maximum health per stack."
        let row = try #require(advice([1328], state, catalog)[1328])
        #expect(!row.isLocallyAssessed && row.score == 0)
    }
}
