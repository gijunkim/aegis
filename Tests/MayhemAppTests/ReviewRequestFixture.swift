import Foundation
import Testing
@testable import MayhemSubscriptionAI

/// Inspect the encoded request body so wire-format tests cover the actual
/// transmission envelope as well as the nested scenario.
enum ReviewRequestFixture {
    static func decode<T: Decodable>(_ type: T.Type, input: SubscriptionReviewInput, model: String) throws -> T {
        let body = try SubscriptionReviewCodec.request(input, model: model)
        let object = try JSONSerialization.jsonObject(with: body)
        let request = try #require(object as? [String: Any])
        let messages = try #require(request["input"] as? [[String: Any]])
        let parts = try #require(messages.first?["content"] as? [[String: String]])
        let json = try #require(parts.first?["text"])
        return try JSONDecoder().decode(type, from: Data(json.utf8))
    }
}
