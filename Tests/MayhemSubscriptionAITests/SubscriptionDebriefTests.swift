import Foundation
import Testing
@testable import MayhemSubscriptionAI

struct SubscriptionDebriefTests {
    typealias Codec = SubscriptionDebriefCodec
    let input = SubscriptionDebriefInput(
        augment: [.init(event: .pickGapPoints, minute: 10, magnitude: 17), .init(event: .keptBest, minute: 4, magnitude: 0)],
        build: [.init(event: .healingUncovered, minute: 11, magnitude: 0)],
        tempo: [.init(event: .resetUnobserved, minute: 0, magnitude: 0)])

    private func stream(_ choices: [String: String]) throws -> SubscriptionHTTPResponse {
        let text = String(decoding: try JSONEncoder().encode(choices), as: UTF8.self)
        let frame: [String: Any] = ["type": "response.completed", "response": ["status": "completed",
            "output": [["type": "message", "content": [["type": "output_text", "text": text]]]]]]
        let json = String(decoding: try JSONSerialization.data(withJSONObject: frame), as: UTF8.self)
        return .init(data: Data("data: \(json)\n\ndata: [DONE]\n\n".utf8), status: 200, url: SubscriptionEndpoints.responses)
    }

    @Test func envelopeIsAnAllowlistOfNumbersAndClosedEvents() throws {
        let body = try Codec.request(input, model: "example-model")
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(object.keys) == ["model", "store", "stream", "instructions", "input", "text"])
        #expect(object["store"] as? Bool == false)
        let messages = try #require(object["input"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: String]])
        let payload = try #require(content.first?["text"])
        let facts = try #require(JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: [[String: Any]]])
        #expect(Set(facts.keys) == ["augment", "build", "tempo"])
        #expect(facts.values.joined().allSatisfy { Set($0.keys) == ["event", "minute", "magnitude"] })
        let valid = ["augment": "1_self", "build": "0_team", "tempo": "0_self"]
        let result = try Codec.completed(stream(valid), input: input)
        #expect(result.matches(input) && result.choices[0].index == 1 && result.choices[1].team)
        for (field, value) in [("build", "1_self"), ("augment", "1_unverified"), ("tempo", "0_team"),
                               ("diagnostics", "private"), ("build", "0_self\n"), ("tempo", "../private")] {
            var invalid = valid
            invalid[field] = value
            #expect(throws: SubscriptionAIError.self) { try Codec.completed(stream(invalid), input: input) }
        }
    }

    @Test func wrongCategoryUnboundedNumberOrModelIsRejected() throws {
        for wrong in [input.build, [], Array(repeating: input.augment[0], count: 5),
                      [.init(event: .pickGapPoints, minute: 200, magnitude: 1)],
                      [.init(event: .pickGapPoints, minute: 3, magnitude: -1)],
                      [.init(event: .pickGapPoints, minute: 1, magnitude: 1234567)]] {
            let malformed = SubscriptionDebriefInput(augment: wrong, build: input.build, tempo: input.tempo)
            #expect(throws: SubscriptionAIError.self) { try Codec.request(malformed, model: "example") }
        }
        #expect(throws: SubscriptionAIError.self) { try Codec.request(input, model: "/private/sample") }
        let bad = SubscriptionDebrief(choices: Array(repeating: .init(index: -1, team: true), count: 3))
        #expect(!bad.matches(input))
    }
}
