import Foundation
import Testing
@testable import MayhemSubscriptionAI

struct SubscriptionComparisonTests {
    private let input = SubscriptionReviewInput(scenarioJSON: #"{"catalog":{"augments":{"a":{"effect":"Gain protection after casting your ultimate.","tags":[]},"b":{"effect":"Your ultimate grants a temporary damage window.","tags":[]},"c":{"effect":"Gain movement speed.","tags":[]}}}}"#,
        offeredChoiceIDs: ["a", "b", "c"], allowedItemIDs: ["item-a", "item-b"])
    private func alternative(_ id: String, _ assessment: String) -> [String: String] {
        ["choiceID": id, "assessment": assessment,
         "explanation": "Fits the source effect when its trigger is available.", "tradeoff": "Committing the ultimate may expose the champion."]
    }
    private func response(_ alternatives: [[String: String]], items: [String] = []) throws -> SubscriptionHTTPResponse {
        let review: [String: Any] = ["summary": "Missing timing can prevent a confident comparison.", "alternatives": alternatives,
            "itemRoutes": items.isEmpty ? [] : [["itemIDs": items, "buildConcept": "Spell pressure", "explanation": "Uses supplied damage and haste."]],
            "uncertainties": ["Ultimate readiness and exact exposure are unknown."]]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: review), as: UTF8.self)
        let event: [String: Any] = ["type": "response.completed", "response": ["status": "completed",
            "output": [["type": "message", "content": [["type": "output_text", "text": text]]]]]]
        let data = Data(("data: " + String(decoding: try JSONSerialization.data(withJSONObject: event), as: UTF8.self) + "\n\n").utf8)
        return SubscriptionHTTPResponse(data: data, status: 200, url: SubscriptionEndpoints.responses)
    }

    @Test func allRecognizedUntaggedOffersCanBeCompared() throws {
        let result = try SubscriptionReviewCodec.completedReview(response([
            alternative("c", "preferred"), alternative("a", "compared"), alternative("b", "compared")]), input: input)
        #expect(result.alternatives.count == 3)
        #expect(result.alternatives.first?.choiceID == "c")
    }

    @Test func generatedCardTextCannotPublishDataProviderNames() throws {
        var branded = alternative("a", "preferred")
        branded["explanation"] = "example.gg grades this card first."
        #expect(throws: SubscriptionAIError.self) {
            try SubscriptionReviewCodec.completedReview(response([branded, alternative("b", "compared"), alternative("c", "compared")]), input: input)
        }
    }

    @Test func partialComparisonCannotHideTheHardCard() throws {
        for entries in [[alternative("a", "preferred")], [alternative("a", "preferred"), alternative("b", "compared")]] {
            #expect(throws: SubscriptionAIError.self) {
                try SubscriptionReviewCodec.completedReview(response(entries), input: input)
            }
        }
    }

    @Test func oneUncertainCardPreventsAnOverallWinner() throws {
        #expect(throws: SubscriptionAIError.self) {
            try SubscriptionReviewCodec.completedReview(response([
                alternative("a", "preferred"), alternative("b", "compared"), alternative("c", "uncertain")]), input: input)
        }
        let result = try SubscriptionReviewCodec.completedReview(response([
            alternative("a", "compared"), alternative("b", "compared"), alternative("c", "uncertain")]), input: input)
        #expect(!result.alternatives.contains { $0.assessment == .preferred })
    }

    @Test func duplicatePreferencesAndMissingAssessmentsAreRejected() throws {
        #expect(throws: SubscriptionAIError.self) {
            try SubscriptionReviewCodec.completedReview(response([
                alternative("a", "preferred"), alternative("b", "preferred"), alternative("c", "compared")]), input: input)
        }
        var missing = alternative("a", "preferred"); missing.removeValue(forKey: "assessment")
        #expect(throws: SubscriptionAIError.self) {
            try SubscriptionReviewCodec.completedReview(response([missing, alternative("b", "compared"), alternative("c", "compared")]), input: input)
        }
    }

    @Test func fullAbstentionRemainsAValidExplicitResponse() throws {
        let result = try SubscriptionReviewCodec.completedReview(response([]), input: input)
        #expect(result.alternatives.isEmpty)
        #expect(!result.uncertainties.isEmpty)
    }

    @Test func absentEffectMustStayUncertainEvenWhenOtherChoicesAreKnown() throws {
        let unknown = SubscriptionReviewInput(scenarioJSON: #"{"catalog":{"augments":{"a":{"effect":"Known effect"},"b":{"effect":"Known effect"},"c":{"effect":""}}}}"#,
            offeredChoiceIDs: ["a", "b", "c"], allowedItemIDs: [])
        #expect(throws: SubscriptionAIError.self) {
            try SubscriptionReviewCodec.completedReview(response([
                alternative("a", "preferred"), alternative("b", "compared"), alternative("c", "compared")]), input: unknown)
        }
        let result = try SubscriptionReviewCodec.completedReview(response([
            alternative("a", "compared"), alternative("b", "compared"), alternative("c", "uncertain")]), input: unknown)
        #expect(result.alternatives.last?.assessment == .uncertain)
    }

    @Test func removingAnIllegalItemRoutePreservesTheWholeCardComparison() throws {
        let result = try SubscriptionReviewCodec.completedReview(response([
            alternative("a", "preferred"), alternative("b", "compared"), alternative("c", "compared")], items: ["item-a", "item-b"]), input: input)
        let cardsOnly = result.filteringItemRoutes { _ in false }
        #expect(cardsOnly.itemRoutes.isEmpty)
        #expect(cardsOnly.alternatives == result.alternatives)
        #expect(cardsOnly.summary == result.summary && cardsOnly.uncertainties == result.uncertainties)
    }

    @Test func promptRequiresFullCoverageAndChampionSpecificUltimateTradeoffs() throws {
        let data = try SubscriptionReviewCodec.request(input, model: "fixture-model")
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let prompt = try #require(root["instructions"] as? String)
        #expect(prompt.contains("EVERY offeredChoiceID"))
        #expect(prompt.contains("no recognized mechanic tags"))
        #expect(prompt.contains("ultimateDescription"))
        #expect(prompt.contains("channel/exposure"))
        #expect(prompt.contains("Order itemRoutes from most suitable"))
        #expect(prompt.contains("Give no numerical percentages"))
        #expect(prompt.contains("scenario.reviewScope"))
        #expect(prompt.contains("offeredAugmentsOnly"))
        #expect(prompt.contains("return no itemRoutes"))
        #expect(prompt.contains("scenario.augmentTiers"))
        #expect(prompt.contains("champion and overall tier"))
        #expect(prompt.contains("rankMetric"))
        #expect(prompt.contains("Keep the existing direction"))
    }
}

extension SubscriptionComparisonTests {
    @Test func nestedIdentityAndPathMarkersAreRejectedBeforeInference() throws {
        for value in [
            #"{"player":{"riotId":"Untrusted"}}"#, #"{"context":{"summonerName":"Untrusted"}}"#,
            #"{"team":[{"PUUID":"Untrusted"}]}"#, #"{"game_id":123}"#, #"{"matchId":"Untrusted"}"#,
            #"{"name":"LocalCanary#TEST"}"#, #"{"name":"LocalCanary＃TEST"}"#,
            #"{"name":"NA1_12345678"}"#, #"{"name":"\/Users\/Untrusted\/record"}"#,
            #"{"name":"file:///tmp/Untrusted"}"#, #"{"localPath":"a"}"#, #"{"name":"test@example.test"}"#
        ] {
            for first in [true, false] {
                let bad = SubscriptionReviewInput(scenarioJSON: first ? value : "{}", baseAnalysisJSON: first ? "{}" : value,
                                                  offeredChoiceIDs: [], allowedItemIDs: [])
                #expect(throws: SubscriptionAIError.self) { try SubscriptionReviewCodec.request(bad, model: "fixture") }
            }
        }
        for value in ["/Users/Untrusted", "AB1-123456789", "file:///tmp/local"] {
            let bad = SubscriptionLiveCoachInput(trigger: .death, player: .init(champion: value, level: 3, items: []),
                                                 gold: 450, gameTime: 108)
            #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.request(bad, model: "fixture") }
        }
    }
}
