import Foundation
import Testing
@testable import MayhemAI

private actor StubTransport: AIReviewTransport {
    let bytes: Data
    let status: Int
    let responseURL: URL
    let failure: Error?
    private(set) var requests: [URLRequest] = []

    init(bytes: Data, status: Int = 200,
         responseURL: URL = AIReviewClient.endpoint, failure: Error? = nil) {
        self.bytes = bytes
        self.status = status
        self.responseURL = responseURL
        self.failure = failure
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if let failure { throw failure }
        return (bytes, HTTPURLResponse(url: responseURL, statusCode: status,
                                      httpVersion: nil, headerFields: nil)!)
    }
}

struct AIReviewClientTests {
    private let input = AIReviewInput(
        scenarioJSON: #"{"kind":"fictional","champion":"Example","facts":["Example item grants armor"]}"#,
        baseAnalysisJSON: #"{"summary":"Armor may help against physical damage."}"#,
        offeredChoiceIDs: ["armor-choice", "utility-choice"], allowedItemIDs: ["armor-item", "utility-item"])
    private let key = "test-only-placeholder-never-real"

    private func object(summary: String = "Armor is a conditional option.", choice: String = "armor-choice",
                        items: [String] = ["armor-item"]) -> [String: Any] {
        ["summary": summary,
         "alternatives": [["choiceID": choice, "explanation": "Matches the supplied physical damage scenario.",
                            "tradeoff": "Provides less utility."]],
         "itemRoutes": [["itemIDs": items, "explanation": "Start with the supplied armor option."]],
         "uncertainties": ["Future enemy purchases are unknown."]]
    }

    private func envelope(_ object: [String: Any], status: String = "completed") throws -> Data {
        let text = String(data: try JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
        return try JSONSerialization.data(withJSONObject: ["status": status,
            "output": [["type": "message", "role": "assistant",
                        "content": [["type": "output_text", "text": text]]]]])
    }

    private func assertError(_ expected: AIReviewError, transport: StubTransport,
                             input: AIReviewInput? = nil, apiKey: String? = nil,
                             model: String = "test-model") async {
        do {
            _ = try await AIReviewClient(transport: transport).review(input: input ?? self.input,
                                                                     apiKey: apiKey ?? key, model: model)
            Issue.record("Expected a rejected response")
        } catch {
            #expect(error as? AIReviewError == expected)
            #expect(!error.localizedDescription.contains(key))
        }
    }

    @Test
    func testExplicitRequestUsesFixedEndpointNoStorageNoToolsAndSchema() async throws {
        let transport = StubTransport(bytes: try envelope(object()))
        let client = AIReviewClient(transport: transport)
        let before = await transport.requests
        #expect(before.isEmpty)
        let review = try await client.review(input: input, apiKey: key, model: "test-model")
        #expect(review.alternatives.first?.choiceID == "armor-choice")
        let requests = await transport.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.httpMethod == "POST")
        #expect(request.timeoutInterval == 45)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(key)")
        let bytes = try #require(request.httpBody)
        #expect(!String(decoding: bytes, as: UTF8.self).contains(key))
        let body = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(body["store"] as? Bool == false)
        #expect(body["tools"] == nil)
        #expect(body["previous_response_id"] == nil)
        let text = try #require(body["text"] as? [String: Any])
        let format = try #require(text["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(format["strict"] as? Bool == true)
        #expect((body["instructions"] as? String)?.contains("offline learning only") == true)
    }

    @Test
    func testRejectsUnknownChoiceAndItemIDs() async throws {
        await assertError(.unsupportedRecommendation, transport: StubTransport(bytes: try envelope(object(choice: "invented"))))
        await assertError(.unsupportedRecommendation, transport: StubTransport(bytes: try envelope(object(items: ["invented"]))))
    }

    @Test
    func testReviewAfterChoosingAugmentAcceptsEmptyOffersAndKeepsItemRoutes() async throws {
        let chosenInput = AIReviewInput(scenarioJSON: input.scenarioJSON,
                                       baseAnalysisJSON: input.baseAnalysisJSON,
                                       offeredChoiceIDs: [], allowedItemIDs: input.allowedItemIDs)
        var routeOnly = object()
        routeOnly["alternatives"] = [[String: Any]]()
        let transport = StubTransport(bytes: try envelope(routeOnly))
        let review = try await AIReviewClient(transport: transport).review(input: chosenInput, apiKey: key, model: "test-model")
        #expect(review.alternatives.isEmpty)
        #expect(review.itemRoutes.first?.itemIDs == ["armor-item"])
        let requests = await transport.requests
        let requestBytes = try #require(requests.first?.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: requestBytes) as? [String: Any])
        let text = try #require(body["text"] as? [String: Any])
        let format = try #require(text["format"] as? [String: Any])
        let schema = try #require(format["schema"] as? [String: Any])
        let properties = try #require(schema["properties"] as? [String: Any])
        let alternatives = try #require(properties["alternatives"] as? [String: Any])
        #expect(alternatives["maxItems"] as? Int == 0)
        await assertError(.unsupportedRecommendation, transport: StubTransport(bytes: try envelope(object())), input: chosenInput)
    }

    @Test
    func testRejectsDuplicateItemsAndUnexpectedFields() async throws {
        await assertError(.unsupportedRecommendation,
                          transport: StubTransport(bytes: try envelope(object(items: ["armor-item", "armor-item"]))))
        var extra = object()
        extra["winRate"] = 0.9
        await assertError(.invalidResponse, transport: StubTransport(bytes: try envelope(extra)))
    }

    @Test
    func testRejectsRouteLongerThanCoreTwoItemHorizon() async throws {
        await assertError(.invalidResponse, transport: StubTransport(bytes: try envelope(object(items:
            ["armor-item", "utility-item", "armor-item"]))))
    }

    @Test
    func testRejectsOutcomeStatisticsAndOversizedText() async throws {
        for summary in ["This has a 72% win rate.", "The win probability is 0.8.", "Expect 65 percent success."] {
            await assertError(.ungroundedStatistics, transport: StubTransport(bytes: try envelope(object(summary: summary))))
        }
        await assertError(.invalidResponse,
                          transport: StubTransport(bytes: try envelope(object(summary: String(repeating: "a", count: 1601)))))
    }

    @Test
    func testHandlesRefusalAndIncompleteWithoutExposingProviderText() async throws {
        let refusal = try JSONSerialization.data(withJSONObject: ["status": "completed", "output": [
            ["type": "message", "content": [["type": "refusal", "refusal": key]]]]])
        await assertError(.refused, transport: StubTransport(bytes: refusal))
        await assertError(.incomplete, transport: StubTransport(bytes: try envelope(object(), status: "incomplete")))
    }

    @Test
    func testSanitizesHTTPAndTransportErrors() async throws {
        for (status, expected) in [(401, AIReviewError.unauthorized), (403, .unauthorized),
                                   (429, .rateLimited), (500, .unavailable), (302, .unavailable)] {
            await assertError(expected, transport: StubTransport(bytes: Data(key.utf8), status: status))
        }
        let error = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: key])
        await assertError(.unavailable, transport: StubTransport(bytes: Data(), failure: error))
        await assertError(.invalidResponse, transport: StubTransport(bytes: Data(key.utf8)))
    }

    @Test
    func testRejectsChangedResponseEndpoint() async throws {
        await assertError(.invalidResponse, transport: StubTransport(bytes: try envelope(object()),
                          responseURL: URL(string: "https://example.invalid/redirect")!))
    }

    @Test
    func testRejectsAllRedirectsWithoutForwardingAuthorization() {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: AIReviewClient.endpoint)
        let redirect = HTTPURLResponse(url: AIReviewClient.endpoint, statusCode: 307,
                                      httpVersion: nil, headerFields: nil)!
        for url in [AIReviewClient.endpoint, URL(string: "https://example.invalid/")!] {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            var invoked = false
            RejectAIReviewRedirects().urlSession(session, task: task, willPerformHTTPRedirection: redirect,
                                                newRequest: request) { forwarded in
                invoked = true
                #expect(forwarded == nil)
            }
            #expect(invoked)
        }
        task.cancel()
    }

    @Test
    func testInvalidInputsNeverReachTransport() async throws {
        let transport = StubTransport(bytes: try envelope(object()))
        let invalid = AIReviewInput(scenarioJSON: "not JSON", baseAnalysisJSON: "{}",
                                    offeredChoiceIDs: ["choice"], allowedItemIDs: [])
        await assertError(.invalidInput, transport: transport, input: invalid)
        await assertError(.invalidCredentials, transport: transport, apiKey: "fake\nheader")
        await assertError(.invalidModel, transport: transport, model: "https://elsewhere.invalid")
        let requests = await transport.requests
        #expect(requests.isEmpty)
    }

    @Test
    func testCancellationIsNotReportedAsProviderFailure() async throws {
        let transport = StubTransport(bytes: Data(), failure: URLError(.cancelled))
        do {
            _ = try await AIReviewClient(transport: transport).review(input: input, apiKey: key, model: "test-model")
            Issue.record("Expected cancellation")
        } catch {
            #expect(error is CancellationError)
        }
    }
}
