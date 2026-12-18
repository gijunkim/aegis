import AppKit
import MayhemLiveCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemPivotsTests {
    private let priors = MayhemMetaPriors.bundled
    private let guide = MayhemAugmentItemGuide.bundled

    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        for id in [1004, 1029, 1353, 3018, 3081] {
            data.augments[id] = .init(id: id, name: try #require(guide.entries[id]?.name))
        }
        data.augments[1205] = .init(id: 1205, name: "ADAPt",
            statConversion: .init(direction: .bonusADToAP, rate: 1, destinationAmp: 0.15))
        data.augments[1206] = .init(id: 1206, name: "escAPADe",
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        return data
    }

    @Test func eachPivotMatchesAnIndependentLegalHeldPlan() throws {
        let data = try catalog()
        let hints = (map: guide.plannerSynergyMap(catalog: data), chooseOne: guide.chooseOneAugmentIDs(catalog: data))
        let hands: [(String, [Int], [Int])] = [
            ("caitlyn", [3031, 3006], [1206, 3018, 3081]),
            ("vladimir", [4633], [1205, 1004, 1353, 1056]),
            ("kayle", [3115, 3057], [1029, 1045, 1180])
        ]
        for (key, inventory, ids) in hands {
            let state = MayhemContext(championKey: key, championName: key, level: 12, gameTime: 680,
                                      ownedItemIDs: inventory, offeredAugmentIDs: ids)
            let builds = priors.empiricalBuilds(for: key)
            let routes = builds.map(\.items)
            let counts = Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max)
            func plan(_ sample: MayhemContext) -> MayhemAnalysis {
                MayhemCoachEngine.analyze(context: sample, catalog: data, routeCandidates: routes, routeSampleCounts: counts,
                    empiricalItemPickRates: priors.empiricalItemPickRates(for: key), curatedSynergyItems: hints.map,
                    chooseOneAugmentIDs: hints.chooseOne, now: state.capturedAt)
            }
            let analysis = plan(state)
            let before = try #require(analysis.itemRoutes.first?.itemIDs)
            let result = MayhemPivots.make(context: state, catalog: data, analysis: analysis, routes: routes, counts: counts,
                hints: hints, priors: priors, synergy: { _ in nil }, now: state.capturedAt)
            for id in ids {
                var picked = state
                picked.offeredAugmentIDs = []
                picked.heldSelectionConfirmed = true
                picked.heldAugmentIDs = [id]
                let after = try #require(plan(picked).itemRoutes.first?.itemIDs)
                let expected = MayhemPivots.Diff.compare(before, after, catalog: data, owned: inventory)
                #expect(result.diffs[id] == expected, "\(key) / \(id) · \(before) → \(after)")
                if let change = result.diffs[id] {
                    #expect(MayhemCoachEngine.validateRoute(itemIDs: change.after, context: picked, catalog: data, now: state.capturedAt))
                    #expect(Set(change.added).isDisjoint(with: inventory))
                    #expect(Set(change.removed).isSubset(of: Set(before)))
                }
            }
            if key == "caitlyn" {
                let change = try #require(result.diffs[1206])
                #expect(change.added.contains(3089))
                #expect(change.label == "PIVOT → +Rabadon's Deathcap · +500g")
            }
            #expect(state.heldAugmentIDs.isEmpty && state.ownedItemIDs == inventory && analysis.itemRoutes.first?.itemIDs == before)
            #expect(result.hunt.isEmpty)
        }
    }

    @Test func reorderNeverMasqueradesAsANewItem() throws {
        var data = try catalog()
        let change = try #require(MayhemPivots.Diff.compare([3089, 2501], [2501, 3089], catalog: data))
        #expect(change.label.contains("↑") && change.added.isEmpty && change.removed.isEmpty)
        #expect(MayhemPivots.Diff.compare([3089], [3089], catalog: data) == nil)
        data.items[2501]?.isMayhemShopVerified = false
        #expect(MayhemPivots.Diff.compare([3089], [2501], catalog: data) == nil)
    }

    @Test func namedPivotsDoNotRequireAGuideToRunThePlanner() {
        for name in ["ADAPt", "escAPADe", "Ethereal Weapon", "Big Shot", "Weapon of Destiny",
                     "Tank Engine", "Back To Basics", "Mind to Matter", "Purist - Caster"] {
            #expect(MayhemPivots.shouldSimulate(.init(id: 500, name: name), hints: ([:], [])))
        }
        #expect(!MayhemPivots.shouldSimulate(.init(id: 500, name: "Two Random Shards"), hints: ([:], [])))
    }

    @MainActor @Test func liveStoreRespectsTheCuratedPickOrderAndKeepsPreviewInventoryIntact() throws {
        let store = MayhemLiveStore()
        var data = try catalog()
        data.augments[3060] = .init(id: 3060, name: "One Hit Wonder")
        store.isPreview = true
        store.data.catalog = data
        store.data.loaded = true
        store.context = .init(championKey: "caitlyn", championName: "Caitlyn", level: 12, gameTime: 680,
                              ownedItemIDs: [3031, 3006])
        store.setPreviewOffers([1206, 1028, 1045])
        let change = try #require(store.pivots.diffs[1206])
        #expect(change.added.contains(3089))
        #expect(store.analysis?.itemRoutes.first?.itemIDs == change.before)
        #expect(store.heldIDs.isEmpty && store.context?.ownedItemIDs == [3031, 3006])
        store.setHeld(2018)
        #expect(store.pivots.diffs.isEmpty)
        #expect(store.pivots.hunt.contains { $0.id == 3060 })
        store.setPreviewOffers([3060, 1028, 1045])
        #expect(!store.pivots.hunt.contains { $0.id == 3060 })
        store.removeHeld(2018)
        store.setHeld(3060)
        #expect(!store.pivots.hunt.contains { $0.id == 2018 })
    }

    @Test func blockedConflictingAndStaleOffersHaveNoPivot() throws {
        let data = try catalog()
        let hints = (map: guide.plannerSynergyMap(catalog: data), chooseOne: guide.chooseOneAugmentIDs(catalog: data))
        var state = MayhemContext(championKey: "talon", championName: "Talon", heldAugmentIDs: [1205],
                                  offeredAugmentIDs: [1029, 1206, 1353, 3018], heldSelectionConfirmed: true)
        var analysis = MayhemCoachEngine.analyze(context: state, catalog: data, now: state.capturedAt)
        let blocked = try #require(analysis.augmentAdvice.firstIndex { $0.id == 3018 })
        analysis.augmentAdvice[blocked].triggerBlocked = true
        let clash = MayhemAegisRating.SynergySignal(delta: -8, badgeTag: "ORDER BUG", pillText: nil,
                                                     isAntiSynergy: true, summary: nil)
        let value = MayhemPivots.make(context: state, catalog: data, analysis: analysis, routes: [], counts: [:],
            hints: hints, priors: priors, synergy: { $0 == 1353 ? clash : nil }, now: state.capturedAt)
        #expect(value.diffs.isEmpty)
        state.capturedAt = Date(timeIntervalSince1970: 0)
        let stale = MayhemPivots.make(context: state, catalog: data, analysis: analysis, routes: [], counts: [:],
                                       hints: hints, priors: priors, synergy: { _ in nil })
        #expect(stale.diffs.isEmpty && stale.hunt.isEmpty)
    }

    @Test func huntBlendsCuratedAndPairLiftWithChampionPriorsAndPrunesInvalidTargets() {
        let ids = Array(40...49) + [1029, 3171]
        var data = MayhemCatalog(augments: Dictionary(uniqueKeysWithValues: ids.map {
            ($0, MayhemAugment(id: $0, name: "Card \($0)"))
        }))
        data.augments[1029]?.name = "Ethereal Weapon"
        data.augments[46]?.evidence = .source
        data.augments[46]?.effect = "Your Flash has 3 charges. After 30 seconds, regain all charges."
        let model = MayhemMetaPriors(version: 1, patch: "16.23", classCurves: [:], championWR: [:], slotTiming: [:],
            empiricalPairs: ["40|41": [9, 400], "40|42": [5, 400], "40|43": [5, 400], "40|44": [-6, 400],
                             "40|46": [20, 500], "40|47": [20, 500], "40|48": [30, 2], "40|49": [12, 200],
                             "40|1029": [9, 500], "40|3171": [9, 500]],
            championAugments: ["talon": ["42": [1, 300, 51], "43": [2, 300, 52], "49": [-6, 500, 44]]])
        var state = MayhemContext(championKey: "talon", championName: "Talon", heldAugmentIDs: [40],
                                  offeredAugmentIDs: [41], heldSelectionConfirmed: true)
        state.summonerSpells = ["Mark", "Ghost"]
        func hunt(_ previous: MayhemPivots? = nil) -> MayhemPivots {
            let analysis = MayhemCoachEngine.analyze(context: state, catalog: data, now: state.capturedAt)
            return MayhemPivots.make(context: state, catalog: data, analysis: analysis, routes: [], counts: [:],
                hints: ([:], []), priors: model, routeKey: "same equipment", previous: previous, synergy: { id in
                    guard [45, 47].contains(id) else { return nil }
                    return .init(delta: id == 45 ? 9 : -8, badgeTag: nil, pillText: nil, positivePartner: "Card 40",
                                 isAntiSynergy: id == 47, summary: nil)
                }, now: state.capturedAt)
        }
        let first = hunt()
        #expect(first.hunt.map(\.id) == [45, 43, 42])
        #expect(first.hunt.first?.reason == "Pairs with Card 40")
        state.offeredAugmentIDs = [42]
        let next = hunt(first)
        #expect(next.hunt.map(\.id) == [45, 41, 43])
        state.offeredAugmentIDs = []
        #expect(hunt(next).hunt.map(\.id) == [45, 41, 43, 42])
        state.heldSelectionConfirmed = false
        #expect(hunt().hunt.isEmpty)
        state.heldSelectionConfirmed = true
        state.heldAugmentIDs = [40, 41, 42, 43]
        #expect(hunt().hunt.isEmpty)
    }

    private func ratings(_ scores: [Int]) -> [Int: MayhemAegisRating] {
        Dictionary(uniqueKeysWithValues: scores.enumerated().map { index, score in
            (index, MayhemAegisRating(score: score, tier: MayhemAegisRating.tier(for: score), confidence: .medium,
                hasMixedSignals: false, liveBonus: 0, bonusTag: nil, summary: "Within tier"))
        })
    }

    @Test func mixedTierScoresAreIdempotentTransparentAndBounded() {
        let raw = ratings([67, 69, 70])
        let hand = [0: "Prismatic", 1: "Gold", 2: "Silver"]
        func adjust(_ input: [Int: MayhemAegisRating]) -> [Int: MayhemAegisRating] {
            MayhemMixedTier.calibrate(input, offered: [0, 1, 2], rarities: hand)
        }
        let result = adjust(raw)
        #expect(result.mapValues(\.score) == [0: 75, 1: 71, 2: 70])
        #expect(result[0]?.crossTierLabel == "Prismatic +8" && result[0]?.tier == "A")
        #expect(result[1]?.crossTierLabel == "Gold +2" && result[2]?.crossTierLabel == nil)
        #expect(adjust(result) == result)
        let homogeneous = hand.mapValues { _ in "Gold" }
        #expect(MayhemMixedTier.calibrate(result, offered: [0, 1, 2], rarities: homogeneous) == raw)
        let high = adjust(ratings([89, 84, 90]))
        #expect(high[0]!.score < high[2]!.score && high[2]?.tier == "S+")
        let winner = MayhemRerollHistory().decision(in: [0, 1, 2], ratings: result, rarities: hand, pool: [:])
        #expect(winner.fallback == 0 && winner.target == nil)
        let synergy = MayhemRerollHistory().decision(in: [0, 1, 2], ratings: high, rarities: hand, pool: [:])
        #expect(synergy.fallback == 2)
        var capped = ratings([78, 78, 80])
        capped[0]?.scoreCeiling = 79
        #expect(adjust(capped)[0]?.crossTierLabel == "Prismatic +1")
        for premium in [2, 6, 8] {
            let calibrated = (0...99).map { $0 + MayhemMixedTier.points(for: Double($0), premium: premium) }
            #expect(calibrated == calibrated.sorted() && calibrated.last == 99)
        }
    }

    @Test func mixedTierRejectsPartialDuplicateUnknownAndBlockedCards() throws {
        let raw = ratings([66, 68, 59])
        let hand = [0: "Prismatic", 1: "Gold", 2: "Gold"]
        for invalid in [[0, 1], [0, 0, 1], [0, 1, 2, 3]] {
            #expect(MayhemMixedTier.calibrate(raw, offered: invalid, rarities: hand) == raw)
        }
        let unknown = [0: "Prismatic", 1: "Gold", 2: "Bronze"]
        #expect(MayhemMixedTier.calibrate(raw, offered: [0, 1, 2], rarities: unknown) == raw)
        let good = MayhemMixedTier.calibrate(raw, offered: [0, 1, 2], rarities: hand)
        #expect(good[0]?.score == 72 && good[0]?.crossTierLabel == "Prismatic +6")
        var blocked = raw
        blocked[0] = .init(score: 16, tier: "D", confidence: .high, hasMixedSignals: false,
                           liveBonus: -40, bonusTag: "BLOCKED", summary: "Trigger blocked")
        #expect(MayhemMixedTier.calibrate(blocked, offered: [0, 1, 2], rarities: hand) == blocked)
    }

    @Test func mixedTierRerollEVUsesTheLanePremiumExactlyOnce() {
        let hand = [0: "Silver", 1: "Prismatic", 2: "Prismatic", 3: "Gold"]
        let row = [0, 1, 2, 3]
        let raw = ratings([60, 29, 33, 34])
        let adjusted = MayhemMixedTier.calibrate(raw, offered: row, rarities: hand)
        let draws = Array(repeating: 59.0, count: 20)
        let pool = ["Prismatic": draws, "Silver": draws, "Gold": draws]
        let history = MayhemRerollHistory()
        let decision = history.decision(in: row, ratings: adjusted, rarities: hand, pool: pool)
        #expect(decision == history.decision(in: row, ratings: raw, rarities: hand, pool: pool))
        #expect(decision.fallback == 0 && decision.target == 1)
        #expect(decision.gain == 7 && decision.lanes.last?.gain == 1)
        #expect(decision.cue(for: 1) == "REROLL +7 EV" && decision.cue(for: 0) == "KEEP")
    }

    @MainActor @Test func pivotAndPremiumFitTogetherAtRetinaScaleInFourCardLanes() throws {
        let data = try catalog()
        let equipment = [2501, 3089, 2510, 3115, 3057].map { id in
            MayhemAugmentItemGuide.RecommendedItem(id: id, name: data.items[id]!.name, owned: false, planned: false)
        }
        let strip = MayhemAugmentItemGuide.ResolvedRecommendation(items: equipment, origin: .curated,
                                                                  avoid: "Pen before IE", tip: nil)
        let mixed = MayhemMixedTier.calibrate(ratings([66, 68, 60, 54]), offered: [0, 1, 2, 3],
            rarities: [0: "Prismatic", 1: "Gold", 2: "Silver", 3: "Gold"])
        let height = MayhemAugmentBadge.renderedHeight(isPick: true, hasItems: true, hasWarning: true,
                                                       hasPartner: true, hasPivot: true, mixed: true)
        let plain = MayhemAugmentBadge.renderedHeight(isPick: true, hasItems: true, hasWarning: true, hasPartner: true)
        #expect(height == plain + 36)
        let game = CGRect(x: 0, y: 0, width: 1120, height: 700)
        let anchors: [Int: CGPoint] = [0: .init(x: 0.20, y: 0.55), 1: .init(x: 0.41, y: 0.55),
                                      2: .init(x: 0.59, y: 0.55), 3: .init(x: 0.80, y: 0.55)]
        let panels = MayhemAugmentBadgeGeometry.frames(anchors: anchors, gameFrame: game, bounds: game,
                                                       scale: 1, heights: anchors.mapValues { _ in height })
        #expect(panels.count == 4)
        for (id, panel) in panels {
            #expect(game.contains(panel) && panel.height == height)
            #expect(!panels.contains { $0.key != id && $0.value.intersects(panel) })
        }
        let title = MayhemAugmentPresentation(source: "Aegis", label: "Aegis A", detail: "Mixed offer", suggested: true)
        for width in [CGFloat(140), MayhemAugmentBadge.width] {
            let available = width - (width < 160 ? 4 : 8)
            for item in data.items.values where item.isFinished && item.isMayhemShopVerified {
                for suffix in ["", " · +1250g", " · strands 1200g"] {
                    let text = MayhemAugmentBadge.fittingPivot("PIVOT → +" + item.name + suffix, width: width)
                    let size = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .bold)])
                    #expect(text.hasSuffix(suffix) && size.width * 0.7 <= available, "\(text) exceeds \(width)pt")
                }
            }
            let badge = MayhemAugmentBadge(name: "ADAPt", presentation: title, aegisRating: mixed[0],
                pivot: "PIVOT → +Overlord's Bloodmail · strands 1200g", recommendation: strip, heldPartner: "Goliath", contentWidth: width)
            let renderer = ImageRenderer(content: badge.preferredColorScheme(.dark))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == Int(width * 2) && image.height == Int(height * 2))
        }
    }

    @MainActor @Test func fourLongestHuntNamesFitTheNarrowBuildPanel() throws {
        let panel = CompactAdvice.preferredWidth(coreCount: 3, hasBoots: true) - 24
        let column = (panel - 5) / 2
        let font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        let targets = guide.entries.values.map {
            MayhemPivots.Target(id: $0.id, name: $0.name, reason: "Kit fit")
        }
        func width(_ target: MayhemPivots.Target) -> CGFloat {
            (target.compactName as NSString).size(withAttributes: [.font: font]).width
        }
        let widest = Array(targets.sorted { width($0) > width($1) }.prefix(4))
        #expect(widest.count == 4)
        for target in widest {
            #expect(width(target) * 0.72 <= column, "\(target.name) exceeds \(column)pt")
        }
        let renderer = ImageRenderer(content: MayhemHuntStrip(targets: widest).frame(width: panel))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(panel * 2) && image.height <= 100)
    }
}
