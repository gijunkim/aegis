import Foundation
import Testing
@testable import MayhemSubscriptionAI

struct SubscriptionLiveCoachTests {
    @Test func positionalTipsAreNotMisclassifiedAsReferences() {
        #expect(SubscriptionReviewCodec.safeProse(["Stay inside the healing circle."]))
        #expect(!SubscriptionReviewCodec.safeProse(["See example.gg for options."]))
    }
    @Test func preferredModelMustHaveBeenListed() {
        func pick(_ ids: [String]) -> String? {
            SubscriptionModel.preferredID(in: ids.map { .init(id: $0, displayName: "Fixture") })
        }
        #expect(pick([]) == nil)
        #expect(pick(["other", "fallback"]) == "other")
        #expect(pick(["other", "gpt-5-mini"]) == "gpt-5-mini")
        #expect(pick(["gpt-5-mini", "gpt-5.4-fast"]) == "gpt-5.4-fast")
        #expect(pick(["gpt-5.4", "gpt-6-preview"]) == "gpt-6-preview")
        #expect(pick(["gpt-6", "other-astra"]) == "other-astra")
        #expect(pick(["other-astra", "gpt-6", "gpt-6.3-astra"]) == "gpt-6.3-astra")
    }

    private let valid = ["category": "tempo", "urgency": "action", "headline": "Hold the bridge",
                         "tip": "Clear from range. Wait for Leona.", "focus": "Save R for the dive"]
    private func response(_ payload: [String: String], prefix: String = "") throws -> SubscriptionHTTPResponse {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        let frame: [String: Any] = ["type": "response.completed", "response": ["status": "completed",
            "output": [["type": "message", "content": [["type": "output_text", "text": text]]]]]]
        let json = String(decoding: try JSONSerialization.data(withJSONObject: frame), as: UTF8.self)
        return .init(data: Data((prefix + "data: " + json + "\r\n\r\ndata: [DONE]\r\n\r\n").utf8),
                     status: 200, url: SubscriptionEndpoints.responses)
    }

    @Test func exactSchemaAndStreamEnvelope() throws {
        let input = SubscriptionLiveCoachInput(trigger: .opening, player: .init(champion: "Kayle", level: 3, items: []),
                                               gold: 1400, gameTime: 12)
        let data = try SubscriptionLiveCoachCodec.request(input, model: "fixture")
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(root.keys) == ["model", "store", "stream", "input", "text", "instructions"])
        #expect(root["store"] as? Bool == false && root["stream"] as? Bool == true)
        #expect(root["input"] is [[String: Any]])
        let format = try #require((root["text"] as? [String: Any])?["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema" && format["strict"] as? Bool == true)
        let schema = try #require(format["schema"] as? [String: Any])
        #expect(schema["additionalProperties"] as? Bool == false)
        #expect(Set(schema["required"] as? [String] ?? []) == Set(valid.keys))
        let tip = try SubscriptionLiveCoachCodec.completedTip(response(valid))
        #expect(tip.category == .tempo && tip.urgency == .action && tip.focus == valid["focus"])
        var bad = input
        bad.threats = ["Private#123"]
        #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.request(bad, model: "fixture") }
        bad.threats = []
        bad.allies = Array(repeating: input.player, count: 5)
        #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.request(bad, model: "fixture") }
    }

    @Test func deathRequestCoachesTheNextFightWithOptionalBoundedHealth() throws {
        var input = SubscriptionLiveCoachInput(trigger: .death, player: .init(champion: "Kayle", level: 12, items: []),
                                              gold: 1200, gameTime: 520)
        #expect(!String(decoding: try JSONEncoder().encode(input), as: UTF8.self).contains("playerHealthPercent"))
        input.playerHealthPercent = 0
        let data = try SubscriptionLiveCoachCodec.request(input, model: "fixture")
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let instructions = try #require(root["instructions"] as? String)
        #expect(instructions.contains("buy or adapt") && instructions.contains("next fight after respawning"))
        #expect(instructions.contains("one or two punchy sentences"))
        let messages = try #require(root["input"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: String]])
        let text = try #require(content.first?["text"])
        let payload = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(payload["trigger"] as? String == "death" && payload["playerHealthPercent"] as? Int == 0)
        for invalid in [-1, 101] {
            input.playerHealthPercent = invalid
            #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.request(input, model: "fixture") }
        }
    }

    @Test func rejectUnlistedModelBeforeAnyRequest() async throws {
        let input = SubscriptionLiveCoachInput(trigger: .manual, player: .init(champion: "Kayle", level: 3, items: []),
                                               gold: 0, gameTime: 50)
        do {
            _ = try await ChatGPTSubscriptionClient().liveCoach(input: input, model: "gpt-6.3-astra")
            Issue.record("Accepted a model without discovery")
        } catch let issue as SubscriptionAIError { #expect(issue.reason == .invalidInput) }
    }

    @Test func rejectUntrustedClaimsAndMalformedOrOversizedResponses() throws {
        for (key, value) in [("extra", "field"), ("urgency", "panic"), ("category", "build"),
            ("headline", "  "), ("tip", "Move\nnow"), ("tip", "Try sample.gg"), ("headline", "OpenAI says go"),
            ("tip", "Visit a-site.com"), ("tip", "Try ＯＰ．ＧＧ"), ("headline", "Open AI says go"),
            ("tip", "52.1% win rate"), ("focus", "winrate 70"), ("focus", "40 percent odds"), ("tip", "Private#123"),
            ("tip", String(repeating: "a", count: 161)), ("focus", String(repeating: "a", count: 65)),
            ("headline", String(repeating: "a", count: 45))] {
            var sample = valid
            sample[key] = value
            #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.completedTip(response(sample)) }
        }
        for type in ["response.incomplete", "response.refusal.done", "response.refusal.delta", "response.failed"] {
            let prefix = "data: {\"type\":\"\(type)\"}\n\n"
            #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.completedTip(response(valid, prefix: prefix)) }
        }
        let large = try response(valid, prefix: String(repeating: "\n", count: 512_001))
        #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.completedTip(large) }
        var missing = valid
        missing["focus"] = nil
        #expect(throws: SubscriptionAIError.self) { try SubscriptionLiveCoachCodec.completedTip(response(missing)) }
    }
}
