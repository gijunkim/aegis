import Foundation
import MayhemLiveCore

public typealias SubscriptionDebriefInput = MayhemDebriefInput
public typealias SubscriptionDebrief = MayhemDebrief

enum SubscriptionDebriefCodec {
    static let fields = ["augment", "build", "tempo"]
    private static func tokens(_ facts: [SubscriptionDebriefInput.Fact]) -> [String] {
        facts.indices.flatMap { i in
            facts[i].event.missing ? ["\(i)_self"] : ["\(i)_self", "\(i)_team"]
        }
    }

    static func request(_ input: SubscriptionDebriefInput, model: String) throws -> Data {
        guard input.valid, model.range(of: #"\A[A-Za-z0-9._:-]{1,120}\z"#, options: .regularExpression) != nil else {
            throw SubscriptionAIError(.invalidInput)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let facts = try encoder.encode(input)
        let properties = Dictionary(uniqueKeysWithValues: zip(fields, input.sections).map { key, section in
            (key, ["type": "string", "enum": tokens(section)] as [String: Any])
        })
        let schema: [String: Any] = ["type": "object", "additionalProperties": false, "required": fields, "properties": properties]
        let instructions = """
        Coach a finished ARAM Mayhem game. Choose one actual decision per section and an emphasis using the allowed tokens.
        The digit is the zero-based event index. self means individual execution, team means coordination or composition.
        Prioritize repeatable mistakes over praise. A reroll loss or gain is an observed rating swing. Reroll upside is
        only an estimate. Value a clear rating gap or lost recommendation over a speculative redraw, missing healing
        coverage over a different legal core, and an affordable missed purchase or stagger over a large bank alone.
        Magnitude is rating points or gold as indicated by the event. Minutes are game time. Never infer an outcome,
        identify a player or invent observations. Missing evidence must remain unobserved. No tools.
        """
        return try JSONSerialization.data(withJSONObject: [
            "store": false, "stream": true, "model": model, "instructions": instructions,
            "input": [["role": "user", "content": [["type": "input_text", "text": String(decoding: facts, as: UTF8.self)]]]],
            "text": ["format": ["type": "json_schema", "name": "post_game", "strict": true, "schema": schema]]
        ], options: [.sortedKeys])
    }

    static func completed(_ response: SubscriptionHTTPResponse, input: SubscriptionDebriefInput) throws -> SubscriptionDebrief {
        guard input.valid, response.data.count <= 512_000 else { throw SubscriptionAIError(.invalidResponse) }
        let text = try SubscriptionReviewCodec.completedText(response, maxBytes: 512)
        guard let obj = try? JSONDecoder().decode([String: String].self, from: Data(text.utf8)),
              Set(obj.keys) == Set(fields) else { throw SubscriptionAIError(.invalidResponse) }
        let choices = try zip(fields, input.sections).map { key, facts -> SubscriptionDebrief.Choice in
            guard let token = obj[key], tokens(facts).contains(token), let index = Int(token.prefix(1))
            else { throw SubscriptionAIError(.invalidResponse) }
            return .init(index: index, team: token.hasSuffix("_team"))
        }
        let result = SubscriptionDebrief(choices: choices)
        guard result.matches(input) else { throw SubscriptionAIError(.invalidResponse) }
        return result
    }
}
