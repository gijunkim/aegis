import Foundation
import Testing
import MayhemLiveCore
import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemAugmentPresentationTests {
    private func advice(_ id: Int, score: Int, assessed: Bool = true) throws -> MayhemAugmentAdvice {
        let object: [String: Any] = ["id": id, "name": "Card \(id)",
            "fitLabel": assessed ? "Contextual fit" : "Needs review",
            "reasons": ["Effect: Source description.", "Fits the known trigger."],
            "tradeoffs": [assessed ? "Requires a safe timing window." : "The effect has not been assessed by local rules."],
            "eligible": true, "confidence": assessed ? "Moderate" : "Low", "score": score]
        return try JSONDecoder().decode(MayhemAugmentAdvice.self, from: JSONSerialization.data(withJSONObject: object))
    }
    private func strongLocal() throws -> [MayhemAugmentAdvice] {
        try [advice(1, score: 12), advice(2, score: 9), advice(3, score: 7)]
    }
    private func review(_ entries: [(Int, String)]) throws -> SubscriptionReview {
        let alternatives = entries.map { id, assessment in
            ["choiceID": String(id), "assessment": assessment,
             "explanation": "Compare the actual ultimate trigger and exposure.", "tradeoff": "It may delay the safer effect."]
        }
        let object: [String: Any] = ["summary": "Cannot choose without the missing timing facts.",
            "alternatives": alternatives, "itemRoutes": [], "uncertainties": ["Ultimate readiness is unknown."]]
        return try JSONDecoder().decode(SubscriptionReview.self, from: JSONSerialization.data(withJSONObject: object))
    }

    @Test func completeLocalComparisonMayNameItsUniquePositivePreference() throws {
        let result = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: try strongLocal(), review: nil)
        #expect(result[1]?.suggested == true)
        #expect(result.values.filter { $0.suggested }.count == 1)
        #expect(result.values.allSatisfy { $0.source == "Local" })
    }

    @Test func oneOrTwoRecognizedOrManuallyEnteredOffersNeverNameAnOverallWinner() throws {
        for ids in [[1], [1, 2]] {
            let rows = try strongLocal().filter { ids.contains($0.id) }
            let local = MayhemAugmentPresentation.make(offeredIDs: ids, advice: rows, review: nil)
            #expect(!local.values.contains { $0.suggested })
            let entries = ids.map { ($0, $0 == 1 ? "preferred" : "compared") }
            let ai = MayhemAugmentPresentation.make(offeredIDs: ids, advice: rows, review: try review(entries))
            #expect(!ai.values.contains { $0.suggested })
            #expect(ai.values.allSatisfy { $0.label == "Partial review" })
        }
    }

    @Test func aiComparisonRequiresEligibilityEvidenceForEveryCard() throws {
        let rows = try Array(strongLocal().prefix(2))
        let result = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows,
            review: try review([(1, "preferred"), (2, "compared"), (3, "compared")]))
        #expect(!result.values.contains { $0.suggested })
        #expect(result.count == 3)
    }

    @Test func eligibleUnassessedAlternativeKeepsItsExplanationBesideTheLocalPick() throws {
        let rows = try [advice(1, score: 12), advice(2, score: 9), advice(3, score: -1, assessed: false)]
        let result = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil)
        #expect(result.values.filter(\.suggested).count == 1)
        #expect(result[1]?.label == "Suggested · 2 rated")
        #expect(result[3]?.label == "Conditional")
        #expect(result[3]?.detail == "Fits the known trigger.")
        let missing = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: Array(rows.prefix(2)), review: nil)
        #expect(!missing.values.contains(where: { $0.suggested }))
        #expect(missing[3]?.label == "Reading card")
    }

    @Test func aSourcedEffectIsReadableWithoutPromotingItToAnAssessment() throws {
        var card = try advice(3, score: 0, assessed: false)
        card.reasons = ["Effect: Gain [unknown value: Amount] stacks."]
        let rows = try [advice(1, score: 12), advice(2, score: 9), card]
        let result = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil)
        #expect(result[3]?.label == "Effect only")
        #expect(result[3]?.detail == "Gain ? stacks.")
        #expect(result[1]?.suggested == true && result[3]?.suggested == false)
        card.fitLabel = "Mechanics unavailable"
        let missing = MayhemAugmentPresentation.make(offeredIDs: [3], advice: [card], review: nil)
        #expect(missing[3]?.label == "No effect data")
    }

    @Test func explicitMechanicsAssessmentSupportsCustomLocalFitLabels() throws {
        var custom = try advice(1, score: 12)
        custom.fitLabel = "Conditional timing"
        custom.mechanicsAssessed = true
        let result = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3],
            advice: [custom, try advice(2, score: 9), try advice(3, score: 7)], review: nil)
        #expect(result[1]?.suggested == true)
        custom.mechanicsAssessed = false
        let unknown = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3],
            advice: [custom, try advice(2, score: 9), try advice(3, score: 7)], review: nil)
        #expect(unknown[2]?.suggested == true && unknown[1]?.suggested == false)
    }

    @Test func incompleteAIKeepsTheIndependentLocalRecommendation() throws {
        let partial = try review([(2, "preferred"), (3, "compared")])
        let uncertain = try review([(2, "compared"), (1, "compared"), (3, "uncertain")])
        for (ai, rejected) in [(try review([]), false), (partial, false), (uncertain, false), (nil, true)] {
            let cards = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: try strongLocal(),
                review: ai, aiComparisonIncomplete: rejected)
            #expect(cards.values.filter(\.suggested).count == 1)
            #expect(cards[1]?.source == "Local" && cards[1]?.suggested == true)
            #expect(cards[1]?.detail.contains("Fits the known trigger.") == true)
            #expect(cards[2]?.suggested == false && cards[3]?.suggested == false)
        }
        let noFacts = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: [], review: try review([]))
        #expect(noFacts.values.allSatisfy { !$0.suggested && $0.label == "Reading card" })
    }

    @Test func uniquePositiveFitOutranksGuideGradesAndDisclosesHowManyWereRated() throws {
        let other = try advice(3, score: 99, assessed: false)
        for count in [1, 2] {
            let second = try advice(2, score: 3, assessed: count == 2)
            let choices = [try advice(1, score: 8), second, other]
            let cards = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: choices, review: nil,
                championGrades: [1: "C", 2: "A", 3: "OP"], championName: "Senna")
            #expect(cards.values.filter(\.suggested).count == 1)
            #expect(cards[1]?.label == "Suggested · \(count) rated" && cards[1]?.source == "Local")
            #expect(cards[1]?.detail.contains("unrated") == true)
        }
    }

    @Test func verifiedChampionGradesCanResolveATieOrSupplyABaseline() throws {
        let tied = try [advice(1, score: 6), advice(2, score: 6), advice(3, score: 1)]
        let guide: [Int: String] = [1: "B", 2: "A", 3: "OP"]
        let localTie = MayhemAugmentPresentation.make(offeredIDs: [3, 2, 1], advice: tied, review: nil,
            championGrades: guide, championName: "Senna")
        #expect(localTie[2]?.suggested == true && localTie[2]?.source == "Champion guide")
        #expect(localTie[2]?.detail.contains("Breaks the local tie on Senna.") == true)
        let unknown = try (1...3).map { try advice($0, score: 0, assessed: false) }
        let baseline = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: unknown, review: nil,
            championGrades: guide, championName: "Senna")
        #expect(baseline[3]?.label == "Guide pick · OP" && baseline[3]?.suggested == true)
        #expect(baseline[3]?.detail.contains("Champion baseline on Senna.") == true)
        for invalid in [[1: "C", 3: "OP"], [1: "B", 2: "?", 3: "OP"]] {
            let cards = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: unknown, review: nil,
                championGrades: invalid, championName: "Senna")
            #expect(cards.values.allSatisfy { $0.source != "Champion guide" })
        }
    }

    @Test func publishedOverallGradeBreaksOnlyComparableRemainingTies() throws {
        let equal = try [advice(1, score: 6), advice(2, score: 6), advice(3, score: 3)]
        func winner(_ rows: [MayhemAugmentAdvice], _ overall: [Int: String], champion: [Int: String] = [:]) -> MayhemAugmentPresentation? {
            MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil,
                championGrades: champion, championName: "Senna", publisherOverallGrades: overall).values.first(where: \.suggested)
        }
        let overall = [1: "D", 2: "A", 3: "S"]
        let guided = winner(equal, overall, champion: [1: "B", 2: "B", 3: "A"])
        #expect(guided?.source == "Match stats" && guided?.label == "Guide pick")
        #expect(guided?.detail.contains("overall A grade") == true)
        #expect(winner(equal, [1: "D"])?.source != "Match stats")
        #expect(winner(equal, [1: "D", 2: "?"])?.source != "Match stats")
        #expect(winner(equal, overall, champion: [1: "S", 2: "A"])?.source == "Champion guide")
        #expect(winner(try strongLocal(), overall)?.source == "Local")
        var unavailable = try [advice(1, score: 0), advice(2, score: 0), advice(3, score: -1)]
        for isBlocked in [false, true] {
            unavailable[2].triggerBlocked = isBlocked
            #expect(winner(unavailable, overall)?.detail.contains("overall A grade") == true)
        }
    }

    @Test func trueTiesAndUnrankedOffersAbstainInsteadOfAwardingAlphabeticalBestPick() throws {
        let graded = [1: "A", 2: "A", 3: "A"]
        var rows = try (1...3).map { try advice($0, score: 0, assessed: false) }
        rows[0].name = "Zulu"; rows[1].name = "Alpha"; rows[2].name = "Bravo"
        for order in [[1, 2, 3], [3, 1, 2]] {
            for grades in [[:], graded] {
                let cards = MayhemAugmentPresentation.make(offeredIDs: order, advice: rows.reversed(), review: nil,
                    championGrades: grades, championName: "Senna")
                #expect(cards.values.allSatisfy { !$0.suggested })
            }
        }
        rows[1].reasons = ["No source description."]
        let partialText = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil)
        #expect(partialText.values.allSatisfy { !$0.suggested })
        let tiedGrades = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil,
            championGrades: graded, championName: "Senna")
        #expect(tiedGrades.values.allSatisfy { !$0.suggested })
        for index in rows.indices { rows[index].reasons = ["No source description."] }
        let noFacts = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil)
        #expect(noFacts.values.allSatisfy { !$0.suggested })
    }

    @Test func championPickCountsOnlyBreakComparableWellSampledTies() throws {
        var rows = try (1...3).map { try advice($0, score: 4) }
        let counts = [1: 12, 2: 56, 3: 28], gold = [1: "Gold", 2: "Gold", 3: "Gold"]
        func pick(_ counts: [Int: Int], _ rarity: [Int: String], grades: [Int: String] = [:]) -> MayhemAugmentPresentation? {
            MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows, review: nil,
                championGrades: grades, championName: "Senna", championPicks: counts, championRarities: rarity)
                .values.first(where: \.suggested)
        }
        #expect(pick(counts, gold)?.label == "Common pick")
        #expect(pick(counts, gold)?.detail.contains("56 gold picks on Senna, vs 28") == true)
        #expect(pick(counts, gold, grades: [1: "S", 2: "S", 3: "A"])?.label == "Common pick")
        for invalid in [[1: 10, 2: 29, 3: 7], [1: 12, 2: 56, 3: 29], [1: 0, 2: 56, 3: 22], [1: 12, 2: 56]] {
            #expect(pick(invalid, gold)?.label != "Common pick")
        }
        #expect(pick(counts, [1: "Gold", 2: "Prismatic", 3: "Gold"])?.label != "Common pick")
        #expect(pick(counts, [1: "Gold", 2: "Gold"])?.label != "Common pick")
        #expect(pick(counts, gold, grades: [1: "S", 2: "B", 3: "A"])?.label == "Guide pick · S")
        rows[0].score += 1
        #expect(pick(counts, gold)?.source == "Local")
    }

    @Test func invalidOrBlockedOffersNeverGetPromotedByAIGradeOrFallback() throws {
        var rows = try strongLocal()
        rows[0].triggerBlocked = true
        let grade = [1: "OP", 2: "B", 3: "D"]
        let ai = try review([(1, "preferred"), (2, "compared"), (3, "compared")])
        let ids = [1, 2, 3]
        let safe = MayhemAugmentPresentation.make(offeredIDs: ids, advice: rows, review: ai,
            championGrades: grade, championName: "Senna")
        #expect(safe[1]?.suggested == false && safe[2]?.suggested == true)
        rows[1].triggerBlocked = true; rows[2].triggerBlocked = true
        let blocked = MayhemAugmentPresentation.make(offeredIDs: ids, advice: rows, review: ai,
            championGrades: grade, championName: "Senna")
        #expect(blocked.values.allSatisfy { !$0.suggested })
        for unstable in [[1, 1, 3], [3, 1], []] {
            let cards = MayhemAugmentPresentation.make(offeredIDs: unstable, advice: try strongLocal(), review: ai,
                championGrades: grade, championName: "Senna")
            #expect(cards.values.allSatisfy { !$0.suggested })
        }
        rows = try strongLocal(); rows[0].eligible = false
        let ineligible = MayhemAugmentPresentation.make(offeredIDs: ids, advice: rows, review: ai,
            championGrades: grade, championName: "Senna")
        #expect(ineligible.values.allSatisfy { !$0.suggested })
    }

    @Test func completeAIReviewCanEvaluateALocallyUntaggedCardWithoutBorrowingLocalLabels() throws {
        let rows = try [advice(1, score: 12), advice(2, score: 9), advice(3, score: -1, assessed: false)]
        let result = MayhemAugmentPresentation.make(offeredIDs: [1, 2, 3], advice: rows,
            review: try review([(3, "preferred"), (1, "compared"), (2, "compared")]))
        #expect(result[3]?.suggested == true && result[3]?.source == "AI")
        #expect(result[1]?.label == "Alternative" && result[1]?.suggested == false)
        #expect(result[3]?.detail.contains("ultimate trigger") == true)
        #expect(result[3]?.detail.contains("safer effect") == true)
    }

    @Test func commonResolutionBadgesStayInBoundsAndDoNotCollide() throws {
        for size in [CGSize(width: 1280, height: 720), CGSize(width: 1440, height: 900), CGSize(width: 1920, height: 1080),
                     CGSize(width: 2560, height: 1440), CGSize(width: 3440, height: 1440)] {
            let bounds = CGRect(origin: CGPoint(x: 80, y: 40), size: size)
            let scale = min(CGFloat(1.25), size.width / 980, size.height / 700)
            let frames = MayhemAugmentBadgeGeometry.frames(anchors: [1: CGPoint(x: 0.3, y: 0.55),
                2: CGPoint(x: 0.5, y: 0.55), 3: CGPoint(x: 0.7, y: 0.55)], gameFrame: bounds, bounds: bounds, scale: scale)
            #expect(frames.count == 3)
            for frame in frames.values {
                #expect(bounds.contains(frame))
                #expect(abs(frame.width / scale - MayhemAugmentBadge.width) < 0.01)
            }
            let a = try #require(frames[1]), b = try #require(frames[2]), c = try #require(frames[3])
            #expect(!a.intersects(b) && !b.intersects(c) && !a.intersects(c))
        }
    }

    @Test func crowdedTitlesNarrowTheLaneWithoutShrinkingFontsOrOverlapping() throws {
        let bounds = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let frames = MayhemAugmentBadgeGeometry.frames(anchors: [1: CGPoint(x: 0.38, y: 0.55),
            2: CGPoint(x: 0.5, y: 0.55), 3: CGPoint(x: 0.62, y: 0.55)], gameFrame: bounds, bounds: bounds, scale: 1)
        let middle = try #require(frames[2])
        #expect(middle.width < MayhemAugmentBadge.width)
        #expect(middle.height == MayhemAugmentBadge.height)
        let left = try #require(frames[1]), right = try #require(frames[3])
        #expect(!left.intersects(middle))
        #expect(!right.intersects(middle))
    }

    @Test @MainActor func publishedPartnersKeepTheCoachReasonAndRespectTheNeighboringCard() throws {
        let bounds = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let anchors = [1: CGPoint(x: 0.4, y: 0.97), 2: CGPoint(x: 0.5, y: 0.97), 3: CGPoint(x: 0.6, y: 0.97)]
        let layout = MayhemAugmentBadgeGeometry.frames(anchors: anchors, gameFrame: bounds, bounds: bounds,
                                                      scale: 1, picks: [2])
        let middle = try #require(layout[2]), left = try #require(layout[1]), right = try #require(layout[3])
        #expect(bounds.contains(middle))
        #expect(middle.height > left.height && left.height == MayhemAugmentBadge.height)
        #expect(!middle.intersects(left) && !middle.intersects(right))

        let reason = "Existing crit helps you stack attack speed."
        let card = MayhemAugmentPresentation(source: "Local", label: "Crit stacking", detail: reason)
        let pairs = ["Soul Siphon", "Dual Wield", "Draw Your Sword"]
        let reference = try #require(MayhemAugmentReference(partners: pairs, hasHeldPartner: true, picks: 817, champion: "Draven"))
        #expect(reference.pairingGrade == nil && reference.detail.contains("You already hold Soul Siphon."))
        let unheld = try #require(MayhemAugmentReference(partners: pairs, hasHeldPartner: false, picks: 817, champion: "Draven"))
        #expect(!unheld.detail.contains("already hold") && unheld.detail.contains("817 picks on Draven"))
        let noCount = try #require(MayhemAugmentReference(partners: pairs, hasHeldPartner: false, picks: nil, champion: "Draven"))
        #expect(noCount.pairingGrade == nil && !noCount.detail.contains("picks"))
        #expect(MayhemAugmentReference(partners: [], hasHeldPartner: false, picks: 817, champion: nil) == nil)
        let badge = MayhemAugmentBadge(name: "Critical Rhythm", presentation: card, reference: reference)
        #expect(badge.presentation == card && !badge.presentation.suggested)
        #expect(badge.accessibilityDetail == reason + " You already hold Soul Siphon. 817 picks on Draven for this augment. Common pairs include Soul Siphon, Dual Wield, Draw Your Sword")
        #expect(MayhemAugmentBadge(name: "Critical Rhythm", presentation: card).accessibilityDetail == reason)
    }

    @Test @MainActor func championTierIsAttributedSeparatelyFromTheCoachAndPrefersAHeldPair() throws {
        let partners = ["Soul Siphon", "Dual Wield"]
        let held = try #require(MayhemAugmentReference(partners: partners, hasHeldPartner: true, picks: 85,
                                                      champion: "Draven", championTier: "OP"))
        #expect(held.pairingGrade == "OP" && held.detail.contains("You already hold Soul Siphon."))
        let coach = MayhemAugmentPresentation(source: "AI", label: "Alternative", detail: "You need a defensive option.")
        let badge = MayhemAugmentBadge(name: "Critical Rhythm", presentation: coach, reference: held)
        #expect(badge.presentation == coach)
        #expect(badge.accessibilityDetail.contains(coach.detail + " Guide grade OP for Draven."))
        #expect(badge.accessibilityDetail.contains("You already hold Soul Siphon."))
        #expect(badge.accessibilityDetail.contains("85 picks on Draven"))

        let unheld = try #require(MayhemAugmentReference(partners: partners, hasHeldPartner: false, picks: 85,
                                                        champion: "Draven", championTier: "OP"))
        #expect(unheld.pairingGrade == "OP")
        #expect(!unheld.detail.contains("already hold"))
        let tierOnly = try #require(MayhemAugmentReference(partners: [], hasHeldPartner: false, picks: nil,
                                                          champion: "Draven", championTier: "A"))
        #expect(tierOnly.pairingGrade == "A" && tierOnly.detail.contains("for Draven"))
        #expect(MayhemAugmentReference(partners: [], hasHeldPartner: false, picks: nil,
                                      champion: nil, championTier: "A") == nil)
    }
    @Test @MainActor func compactBadgesIdentifyTheActualPickAndPreserveSeparateSources() throws {
        let references = try #require(MayhemAugmentReference(partners: [], hasHeldPartner: false, picks: nil,
            champion: "Senna", championTier: "S", aramMayhem: ("A", "Match grade A overall.")))
        #expect(references.pairingGrade == "S" && references.aramMayhemValue == "A")
        for (source, verdict, title) in [("AI", "Suggested", "AI pick"), ("Local", "Suggested · 2 rated", "Local pick"),
            ("Champion guide", "Guide pick · S", "Guide pick"), ("Champion guide", "Common pick", "Common pick"),
            ("Coach", "Default pick", "Default pick"), ("Coach", "Tiebreak pick", "Tiebreak pick")] {
            let result = MayhemAugmentPresentation(source: source, label: verdict, detail: "Full reasoning.", suggested: true)
            let badge = MayhemAugmentBadge(name: "Example", presentation: result, reference: references)
            #expect(badge.pickTitle == title && badge.accessibilityDetail.contains("Full reasoning."))
            #expect(badge.accessibilityDetail.contains("A overall"))
        }
        let alternate = MayhemAugmentBadge(name: "Other", presentation:
            MayhemAugmentPresentation(source: "AI", label: "Alternative", detail: "Tradeoff."))
        #expect(alternate.pickTitle == nil)
        let webOnly = try #require(MayhemAugmentReference(partners: [], hasHeldPartner: false, picks: nil,
            champion: nil, aramMayhem: ("#3", "Third overall.")))
        #expect(webOnly.pairingGrade == nil && webOnly.aramMayhemValue == "#3")
    }

}
