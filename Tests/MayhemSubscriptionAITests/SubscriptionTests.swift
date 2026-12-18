import CryptoKit
import Foundation
import Testing
@testable import MayhemSubscriptionAI

private struct JWTFixture: @unchecked Sendable {
    let key = P256.Signing.PrivateKey()
    var jwks: Data {
        let point = key.publicKey.x963Representation
        return try! JSONSerialization.data(withJSONObject: ["keys": [["kid": "fixture", "kty": "EC", "crv": "P-256",
            "use": "sig", "alg": "ES256", "x": SubscriptionCrypto.encode(point[1..<33]),
            "y": SubscriptionCrypto.encode(point[33..<65])]]])
    }
    func token(nonce: String = "nonce", overrides: [String: Any] = [:], algorithm: String = "ES256") throws -> String {
        var claims: [String: Any] = ["iss": "https://auth.openai.com", "sub": "test-subject", "aud": ["oaiapp_fixture"],
            "iat": Date().timeIntervalSince1970 - 5, "exp": Date().timeIntervalSince1970 + 3600,
            "nonce": nonce, "email": "example@example.invalid", "name": "Fixture Account"]
        claims.merge(overrides) { _, value in value }
        let header = SubscriptionCrypto.encode(try JSONSerialization.data(withJSONObject: ["kid": "fixture", "alg": algorithm]))
        let payload = SubscriptionCrypto.encode(try JSONSerialization.data(withJSONObject: claims))
        let message = header + "." + payload
        return message + "." + SubscriptionCrypto.encode(try key.signature(for: Data(message.utf8)).rawRepresentation)
    }
}

private func completedStream(summary: String = "Prioritize the supplied defensive option.",
                             choice: String? = "augment-a", items: [String] = ["item-a"]) throws -> Data {
    let review: [String: Any] = ["summary": summary,
        "alternatives": choice.map { [
            ["choiceID": $0, "assessment": "preferred", "explanation": "Fits the supplied mechanics.", "tradeoff": "Less utility."],
            ["choiceID": "augment-b", "assessment": "compared", "explanation": "Offers a different supported effect.", "tradeoff": "Less immediate protection."]
        ] } ?? [],
        "itemRoutes": items.isEmpty ? [] : [["itemIDs": items, "buildConcept": "Sustained attacks", "explanation": "Matches the visible composition."]],
        "uncertainties": ["Future purchases are unknown."]]
    let text = String(decoding: try JSONSerialization.data(withJSONObject: review), as: UTF8.self)
    return try eventStream(["type": "response.completed", "response": ["status": "completed",
        "output": [["type": "message", "content": [["type": "output_text", "text": text]]]]]])
}

private func eventStream(_ event: [String: Any]) throws -> Data {
    Data(("data: " + String(decoding: try JSONSerialization.data(withJSONObject: event), as: UTF8.self) + "\n\n").utf8)
}

private actor MockSIWCTransport: SubscriptionHTTPTransport {
    let fixture = JWTFixture()
    var nonce = "nonce"
    var expireInitial = false
    var grantUsage = true
    private var failure: (path: String, status: Int, code: String)?
    func failNext(_ path: String, status: Int, code: String = "unavailable") {
        failure = (path, status, code)
    }
    var holdRefresh = false
    var heldRefresh: CheckedContinuation<Void, Never>?
    var holdCodeExchange = false
    var heldCodeExchange: CheckedContinuation<Void, Never>?
    var reviewData = try! completedStream()
    private(set) var requests: [URLRequest] = []
    func setNonce(_ value: String) { nonce = value }
    func setExpireInitial() { expireInitial = true }
    func setIdentityOnly() { grantUsage = false }
    func holdNextRefresh() { holdRefresh = true }
    func isRefreshWaiting() -> Bool { heldRefresh != nil }
    func releaseRefresh() { heldRefresh?.resume(); heldRefresh = nil }
    func holdNextCodeExchange() { holdCodeExchange = true }
    func isCodeExchangeWaiting() -> Bool { heldCodeExchange != nil }
    func releaseCodeExchange() { heldCodeExchange?.resume(); heldCodeExchange = nil }
    func setReview(_ data: Data) { reviewData = data }
    func send(_ request: URLRequest) async throws -> SubscriptionHTTPResponse {
        requests.append(request)
        let url = request.url!
        if let next = failure, next.path == url.path {
            failure = nil
            if next.status == 0 { throw URLError(.timedOut) }
            let body = try JSONSerialization.data(withJSONObject: ["error": next.code])
            return .init(data: body, status: next.status, url: url)
        }
        let data: Data
        switch url.path {
        case "/.well-known/openid-configuration":
            data = try JSONSerialization.data(withJSONObject: ["issuer": "https://auth.openai.com",
                "authorization_endpoint": SubscriptionEndpoints.authorize.absoluteString,
                "token_endpoint": SubscriptionEndpoints.token.absoluteString,
                "jwks_uri": "https://auth.openai.com/.well-known/jwks.json",
                "revocation_endpoint": "https://auth.openai.com/api/accounts/oauth/revoke"])
        case "/.well-known/jwks.json": data = fixture.jwks
        case "/api/accounts/oauth/token":
            let fields = formFields(request.httpBody!)
            let refresh = fields["grant_type"] == "refresh_token"
            if refresh && holdRefresh {
                holdRefresh = false
                await withCheckedContinuation { heldRefresh = $0 }
            }
            if !refresh && holdCodeExchange {
                holdCodeExchange = false
                await withCheckedContinuation { heldCodeExchange = $0 }
            }
            var result: [String: Any] = ["id_token": try fixture.token(nonce: nonce), "token_type": "Bearer",
                "expires_in": (!refresh && expireInitial) ? 1 : 3600,
                "scope": grantUsage ? "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct" : "openid profile email"]
            if grantUsage {
                result["access_token"] = refresh ? "fake-access-rotated" : "fake-access-initial"
                result["refresh_token"] = refresh ? "fake-refresh-rotated" : "fake-refresh-initial"
            }
            data = try JSONSerialization.data(withJSONObject: result)
        case "/v1/models":
            data = try JSONSerialization.data(withJSONObject: ["models": [
                ["slug": "fixture-model", "display_name": "Fixture Model", "visibility": "list"],
                ["slug": "hidden", "display_name": "Hidden", "visibility": "hide"]]])
        case "/v1/responses": data = reviewData
        case "/api/accounts/oauth/revoke": data = Data()
        default: throw SubscriptionAIError(.invalidResponse)
        }
        return SubscriptionHTTPResponse(data: data, status: 200, url: url)
    }
}

private func formFields(_ data: Data) -> [String: String] {
    let items = URLComponents(string: "http://localhost/?" + String(decoding: data, as: UTF8.self))!.queryItems!
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

struct SubscriptionTests {
    private let input = SubscriptionReviewInput(scenarioJSON: #"{"champion":"fixture","mechanics":"Defensive option grants armor"}"#,
                                                offeredChoiceIDs: ["augment-a", "augment-b"], allowedItemIDs: ["item-a", "item-b"])
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aegis-siwc-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private func signIn(_ client: ChatGPTSubscriptionClient, transport: MockSIWCTransport,
                        expectedClientID: String = "dynamic_agent_client") async throws -> SubscriptionAccount {
        try await client.signIn { url in
            #expect(url.host == "auth.openai.com")
            let parameters = Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
            #expect(parameters["client_id"] == expectedClientID)
            if expectedClientID == "dynamic_agent_client" {
                #expect(parameters["agent_name_hint"] == "Aegis")
                #expect(parameters["id_token_hint"] == nil)
            } else {
                #expect(parameters["agent_name_hint"] == nil)
            }
            #expect(parameters["code_challenge_method"] == "S256")
            #expect(parameters["resource"] == "https://api.openai.com/v1")
            #expect(parameters["scope"]?.contains("chatgpt.tokens.use.direct") == true)
            await transport.setNonce(try #require(parameters["nonce"]))
            let redirect = try #require(parameters["redirect_uri"])
            var callback = try #require(URLComponents(string: redirect))
            #expect(callback.host == "127.0.0.1")
            #expect(callback.path == "/auth/callback")
            callback.queryItems = [URLQueryItem(name: "state", value: parameters["state"]),
                URLQueryItem(name: "code", value: "fake-authorization-code"),
                URLQueryItem(name: "client_id", value: "oaiapp_fixture")]
            // Only the local test callback is requested. All OpenAI traffic is mocked.
            let local = URLSession(configuration: .ephemeral)
            defer { local.invalidateAndCancel() }
            let (body, response) = try await local.data(from: #require(callback.url))
            #expect(String(decoding: body, as: UTF8.self).contains("Return to Aegis."))
            #expect((response as? HTTPURLResponse)?.statusCode == 200)
        }
    }
    private func expectError(_ reason: SubscriptionAIError.Reason, operation: () async throws -> Void) async {
        do { try await operation(); Issue.record("Expected rejection") }
        catch { #expect((error as? SubscriptionAIError)?.reason == reason) }
    }

    private func seed(_ directory: URL, lifetime: TimeInterval = -60, enabled: Bool = true,
                      clientID: String = "oaiapp_fixture") throws {
        let account = SubscriptionAccount(id: clientID, displayName: "ChatGPT account",
                                          email: "", planUsageEnabled: enabled)
        try SubscriptionSession(account: account, subject: "test-subject", accessToken: "fake-access-initial",
            refreshToken: "fake-refresh-initial", idToken: "fake-id-initial",
            expiresAt: Date().addingTimeInterval(lifetime)).save(directory)
    }

    private func checkRestart(_ directory: URL, transport: MockSIWCTransport) async throws {
        let file = directory.appendingPathComponent("session.json")
        let manager = FileManager.default
        func mode(_ url: URL) throws -> Int? {
            try manager.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        }
        #expect(try mode(directory) == 0o700)
        #expect(try mode(file) == 0o600)
        let original = try JSONDecoder().decode(SubscriptionSession.self, from: Data(contentsOf: file))
        let second = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(try await second.restoreSession() == original.account)
        #expect(try await second.restoreSession() == original.account)
        let rotated = try JSONDecoder().decode(SubscriptionSession.self, from: Data(contentsOf: file))
        #expect(try mode(file) == 0o600)
        #expect(rotated.accessToken == "fake-access-rotated")
        #expect(rotated.refreshToken == "fake-refresh-rotated")
        #expect(rotated.pendingVerification == nil)
        let metadata = directory.appendingPathComponent("registrations.json")
        if manager.fileExists(atPath: metadata.path) {
            let text = try String(contentsOf: metadata)
            for forbidden in ["fake-access", "fake-refresh", original.idToken, rotated.idToken, "id_token",
                              "accessToken", "refreshToken", "idToken", "example@example.invalid", "Fixture Account"] {
                #expect(!text.contains(forbidden))
            }
        }
        let requests = await transport.requests.filter { $0.url == SubscriptionEndpoints.token }
        let refresh = try #require(requests.last)
        #expect(formFields(try #require(refresh.httpBody))["refresh_token"] == "fake-refresh-initial")
        #expect(requests.filter { formFields($0.httpBody!)["grant_type"] == "refresh_token" }.count == 1)
        #expect(try await second.models().map(\.id) == ["fixture-model"])
        let tip = #"{"category":"fight","urgency":"action","headline":"Hold","tip":"Wait for your team.","focus":"Watch the flank"}"#
        await transport.setReview(try eventStream(["type": "response.completed", "response": ["status": "completed",
            "output": [["type": "message", "content": [["type": "output_text", "text": tip]]]]]]))
        let input = SubscriptionLiveCoachInput(trigger: .death, player: .init(champion: "Kayle", level: 9, items: []),
                                               gold: 700, gameTime: 400)
        #expect(try await second.liveCoach(input: input, model: "fixture-model").headline == "Hold")
        #expect(await transport.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer fake-access-rotated")
        #expect(await second.signOut())
        #expect(!manager.fileExists(atPath: file.path))
        #expect(try await second.restoreSession() == nil)
        let revoke = try #require(await transport.requests.last?.httpBody)
        #expect(formFields(revoke)["token"] == "fake-refresh-rotated")
    }

    @Test func signInPersistsAcrossRestartAndRotatesBeforeCoaching() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        await transport.setExpireInitial()
        do {
            let first = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
            _ = try await signIn(first, transport: transport)
        }
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("registrations.json").path))
        try await checkRestart(directory, transport: transport)
    }

    @Test func persistedSessionRotatesAndCoachesWithoutLoopback() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        try seed(directory)
        try await checkRestart(directory, transport: MockSIWCTransport())
    }

    @Test func restoreSurvivesOfflineTimeoutAndServerFailureButRejectsInvalidGrant() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("session.json")
        let transport = MockSIWCTransport()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(try await client.restoreSession() == nil)
        try seed(directory, lifetime: 45)
        let original = try Data(contentsOf: file)
        for status in [0, 408, 503] {
            await transport.failNext(SubscriptionEndpoints.token.path, status: status, code: "invalid_grant")
            await expectError(.unavailable) { _ = try await client.restoreSession() }
            #expect(try Data(contentsOf: file) == original)
        }
        #expect(try await client.restoreSession()?.planUsageEnabled == true)
        for code in ["invalid_grant", "refresh_token_reused", "token_expired"] {
            try seed(directory)
            let next = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
            await transport.failNext(SubscriptionEndpoints.token.path, status: 400, code: code)
            await expectError(.signedOut) { _ = try await next.restoreSession() }
            #expect(!FileManager.default.fileExists(atPath: file.path))
            #expect(try await next.restoreSession() == nil)
        }
    }

    @Test func rotationSurvivesOfflineSigningKeysAndAnotherRestart() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        try seed(directory)
        await transport.failNext("/.well-known/jwks.json", status: 503)
        let first = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        await expectError(.unavailable) { _ = try await first.restoreSession() }
        let pending = try #require(try SubscriptionSession.load(directory))
        #expect(pending.pendingVerification == true && pending.refreshToken == "fake-refresh-rotated")
        #expect(!(await transport.requests).contains { $0.url == SubscriptionEndpoints.models })
        let second = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(try await second.restoreSession()?.planUsageEnabled == true)
        #expect(try SubscriptionSession.load(directory)?.pendingVerification == nil)
        #expect(await transport.requests.filter { $0.url == SubscriptionEndpoints.token }.count == 1)
    }

    @Test func expiredAccessRecoversOnceAndTerminalModelErrorsClearSession() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        try seed(directory, lifetime: 3600)
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        _ = try await client.restoreSession()
        #expect(await transport.requests.isEmpty)
        await transport.failNext("/v1/models", status: 401, code: "token_expired")
        #expect(try await client.models().count == 1)
        #expect(try SubscriptionSession.load(directory)?.refreshToken == "fake-refresh-rotated")
        await transport.failNext("/v1/models", status: 401, code: "invalid_grant")
        await expectError(.signedOut) { _ = try await client.models() }
        #expect(try SubscriptionSession.load(directory) == nil)
    }

    @Test func restoreRejectsCorruptionOversizeWrongRegistrationAndMissingPermission() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        let file = directory.appendingPathComponent("session.json")
        try seed(directory, enabled: false)
        await expectError(.permission) { _ = try await client.restoreSession() }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try seed(directory)
        let valid = try Data(contentsOf: file)
        let registration = SubscriptionRegistration(clientID: "another", subject: nil, name: "Fixture", email: "")
        try SubscriptionRegistrationStore(hostID: "urn:uuid:" + UUID().uuidString, registrations: [registration]).save(directory)
        await expectError(.invalidIdentity) { _ = try await client.restoreSession() }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.removeItem(at: directory.appendingPathComponent("registrations.json"))
        for bytes in [Data("{".utf8), valid + Data(repeating: 32, count: 128 * 1024)] {
            try bytes.write(to: file)
            await expectError(.invalidIdentity) { _ = try await client.restoreSession() }
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test func cancelledRequestKeepsRotationUnlessExplicitlySignedOut() async throws {
        for logout in [false, true] {
            let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
            try seed(directory)
            let transport = MockSIWCTransport()
            await transport.holdNextRefresh()
            let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
            let task = Task { try await client.restoreSession() }
            for _ in 0..<200 {
                if await transport.isRefreshWaiting() { break }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            let waiting = await transport.isRefreshWaiting()
            if logout {
                #expect(!(await client.signOut()))
                #expect(try SubscriptionSession.load(directory) == nil)
            } else {
                task.cancel()
            }
            await transport.releaseRefresh()
            try #require(waiting)
            do { _ = try await task.value; Issue.record("Cancelled restore completed") }
            catch { #expect(error is CancellationError) }
            let next = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
            if logout {
                #expect(try await next.restoreSession() == nil)
            } else {
                #expect(try SubscriptionSession.load(directory)?.refreshToken == "fake-refresh-rotated")
                #expect(try await next.restoreSession()?.planUsageEnabled == true)
                #expect(await transport.requests.filter { $0.url == SubscriptionEndpoints.token }.count == 1)
            }
        }
    }

    @Test func pendingIdentityMustVerifyBeforeAnyAccess() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        try seed(directory)
        await transport.failNext("/.well-known/jwks.json", status: 503)
        let first = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        await expectError(.unavailable) { _ = try await first.restoreSession() }
        let wrongSigner = MockSIWCTransport()
        let second = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: wrongSigner)
        await expectError(.invalidIdentity) { _ = try await second.restoreSession() }
        #expect(try SubscriptionSession.load(directory) == nil)
        #expect(!(await wrongSigner.requests).contains { $0.url == SubscriptionEndpoints.models })
    }

    @Test func offlineRevocationStillDeletesUnrestoredSession() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        try seed(directory)
        await transport.failNext("/api/accounts/oauth/revoke", status: 503)
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(!(await client.signOut()))
        #expect(try await client.restoreSession() == nil)
        #expect(try SubscriptionSession.load(directory) == nil)
    }

    @Test func validatesSignatureNonceIssuerAudienceAndExpiry() throws {
        let fixture = JWTFixture()
        let good = try fixture.token()
        let identity = try SubscriptionJWT.verify(good, jwks: fixture.jwks, clientID: "oaiapp_fixture", nonce: "nonce")
        #expect(identity.subject == "test-subject")
        for claims in [["iss": "https://example.invalid"], ["aud": ["another-client"]],
                       ["nonce": "other"], ["exp": Date().timeIntervalSince1970 - 60],
                       ["aud": ["oaiapp_fixture", "another"], "azp": "another"]] as [[String: Any]] {
            #expect(throws: (any Error).self) {
                try SubscriptionJWT.verify(fixture.token(overrides: claims), jwks: fixture.jwks,
                                           clientID: "oaiapp_fixture", nonce: "nonce")
            }
        }
        #expect(throws: (any Error).self) {
            try SubscriptionJWT.verify(good, jwks: JWTFixture().jwks, clientID: "oaiapp_fixture", nonce: "nonce")
        }
        #expect(throws: (any Error).self) {
            try SubscriptionJWT.verify(fixture.token(algorithm: "none"), jwks: fixture.jwks,
                                       clientID: "oaiapp_fixture", nonce: "nonce")
        }
    }

    @Test func rejectsUnboundCallbacksAndDuplicateParameters() throws {
        for suffix in ["state=wrong&code=x&client_id=oaiapp_fixture", "state=s&state=s&code=x&client_id=oaiapp_fixture",
                       "state=s&code=x&client_id=dynamic_agent_client", "state=s&code=x&client_id=other"] {
            #expect(throws: (any Error).self) {
                try SubscriptionCallback.parse(URL(string: "http://127.0.0.1:1234/auth/callback?" + suffix)!,
                                               expectedState: "s", previousClientID: "oaiapp_fixture")
            }
        }
        let callback = try SubscriptionCallback.parse(URL(string: "http://127.0.0.1:1234/auth/callback?state=s&code=x")!,
                                                      expectedState: "s", previousClientID: "oaiapp_fixture")
        #expect(callback.clientID == "oaiapp_fixture")
    }

    @Test func completeMockedSignInModelsInferenceAndLogout() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(try await client.savedAccounts().isEmpty)
        #expect(await transport.requests.isEmpty)
        let account = try await signIn(client, transport: transport)
        #expect(account.planUsageEnabled)
        #expect(account.id == "oaiapp_fixture")
        let models = try await client.models()
        #expect(models.map(\.id) == ["fixture-model"])
        let review = try await client.review(input: input, model: "fixture-model")
        #expect(review.alternatives.first?.choiceID == "augment-a")
        let requests = await transport.requests
        let inference = try #require(requests.last)
        #expect(inference.url == SubscriptionEndpoints.responses)
        let bodyData = try #require(inference.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        #expect(body["store"] as? Bool == false)
        #expect((body["instructions"] as? String)?.hasPrefix("You are Aegis, an advisory ARAM Mayhem build assistant.") == true)
        #expect(body["stream"] as? Bool == true)
        #expect(body["input"] is [Any])
        for forbidden in ["max_output_tokens", "background", "conversation", "previous_response_id", "tools", "temperature"] {
            #expect(body[forbidden] == nil)
        }
        let saved = try String(contentsOf: directory.appendingPathComponent("registrations.json"))
        #expect(!saved.contains("fake-access")); #expect(!saved.contains("fake-refresh")); #expect(!saved.contains("id_token"))
        #expect(await client.signOut())
        let revoke = try #require(await transport.requests.last)
        let revokeData = try #require(revoke.httpBody)
        #expect(formFields(revokeData)["token"] == "fake-refresh-initial")
        await expectError(.signedOut) { _ = try await client.models() }
        #expect(try await client.savedAccounts().count == 1)
    }

    @Test func identityOnlyConsentDoesNotAuthorizeInference() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport(); await transport.setIdentityOnly()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        let account = try await signIn(client, transport: transport)
        #expect(!account.planUsageEnabled)
        await expectError(.permission) { _ = try await client.models() }
        #expect(!(await transport.requests).contains { $0.url?.path == "/v1/models" })
        _ = await client.signOut()
    }

    @Test func refreshRotatesTokensAndUsesSavedIssuedClient() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport(); await transport.setExpireInitial()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        _ = try await signIn(client, transport: transport)
        _ = try await client.models()
        let requests = await transport.requests
        let refresh = try #require(requests.first { request in
            request.url == SubscriptionEndpoints.token && formFields(request.httpBody!)["grant_type"] == "refresh_token"
        })
        let fields = formFields(try #require(refresh.httpBody))
        #expect(fields["client_id"] == "oaiapp_fixture")
        #expect(fields["refresh_token"] == "fake-refresh-initial")
        #expect(fields["scope"] == nil)
        #expect(requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer fake-access-rotated")
        #expect(await client.signOut())
        let revoke = try #require(await transport.requests.last)
        let revokeData = try #require(revoke.httpBody)
        #expect(formFields(revokeData)["token"] == "fake-refresh-rotated")
    }

    @Test func requiresCompletedSSEAndRejectsPartialFailure() async throws {
        let partial = try eventStream(["type": "response.output_text.delta", "delta": "partial"])
        await expectError(.incomplete) { _ = try SubscriptionReviewCodec.completedReview(
            SubscriptionHTTPResponse(data: partial, status: 200, url: SubscriptionEndpoints.responses), input: input) }
        let failure = try eventStream(["type": "response.failed", "response": ["error": [
            "code": "subscription_sharing_usage_limit_exceeded", "message": "do not display this raw text"]]])
        await expectError(.usageLimit) { _ = try SubscriptionReviewCodec.completedReview(
            SubscriptionHTTPResponse(data: partial + failure, status: 200, url: SubscriptionEndpoints.responses), input: input) }
        let invalid = try completedStream() + failure
        await expectError(.usageLimit) { _ = try SubscriptionReviewCodec.completedReview(
            SubscriptionHTTPResponse(data: invalid, status: 200, url: SubscriptionEndpoints.responses), input: input) }
    }

    @Test func logoutDuringRefreshClearsSessionAndDoesNotClaimRemoteRevocation() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport(); await transport.setExpireInitial()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        _ = try await signIn(client, transport: transport)
        await transport.holdNextRefresh()
        let refresh = Task { try await client.models() }
        for _ in 0..<100 {
            if await transport.isRefreshWaiting() { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let waiting = await transport.isRefreshWaiting()
        #expect(waiting)
        #expect(!(await client.signOut()))
        await transport.releaseRefresh()
        do { _ = try await refresh.value; Issue.record("A signed-out request must be discarded") }
        catch { #expect(error is CancellationError) }
        await expectError(.signedOut) { _ = try await client.models() }
    }

    @Test func logoutDuringCodeExchangeDoesNotAcceptNewSessionOrClaimRemoteRevocation() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport(); await transport.holdNextCodeExchange()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        let login = Task { try await signIn(client, transport: transport) }
        for _ in 0..<100 {
            if await transport.isCodeExchangeWaiting() { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let waiting = await transport.isCodeExchangeWaiting()
        #expect(waiting)
        #expect(try SubscriptionRegistrationStore.load(directory).registrations.first?.agentName == "Aegis")
        #expect(!(await client.signOut()))
        await transport.releaseCodeExchange()
        do { _ = try await login.value; Issue.record("A canceled sign-in must not install credentials") }
        catch { #expect(error is CancellationError) }
        await expectError(.signedOut) { _ = try await client.models() }
    }

    @Test func rejectsUnknownIDsPercentagesAndDuplicateItems() async throws {
        for data in [try completedStream(choice: "unknown"), try completedStream(items: ["unknown"]),
                     try completedStream(items: ["item-a", "item-a"]), try completedStream(summary: "This wins 75% of games.")] {
            await expectError(.invalidResponse) { _ = try SubscriptionReviewCodec.completedReview(
                SubscriptionHTTPResponse(data: data, status: 200, url: SubscriptionEndpoints.responses), input: input) }
        }
        let noneOffered = SubscriptionReviewInput(scenarioJSON: "{}", offeredChoiceIDs: [], allowedItemIDs: ["item-a"])
        let review = try SubscriptionReviewCodec.completedReview(SubscriptionHTTPResponse(data: completedStream(choice: nil),
            status: 200, url: SubscriptionEndpoints.responses), input: noneOffered)
        #expect(review.alternatives.isEmpty)
    }

    @Test func fullBuildAcceptsSixFutureItemsAndRejectsSeventh() throws {
        let ids = (1...7).map { "item-\($0)" }
        let request = SubscriptionReviewInput(scenarioJSON: "{}", offeredChoiceIDs: [], allowedItemIDs: ids)
        let review = try SubscriptionReviewCodec.completedReview(SubscriptionHTTPResponse(
            data: completedStream(choice: nil, items: Array(ids.prefix(6))), status: 200,
            url: SubscriptionEndpoints.responses), input: request)
        #expect(review.itemRoutes.first?.itemIDs == Array(ids.prefix(6)))
        #expect(throws: SubscriptionAIError.self) {
            try SubscriptionReviewCodec.completedReview(SubscriptionHTTPResponse(
                data: completedStream(choice: nil, items: ids), status: 200,
                url: SubscriptionEndpoints.responses), input: request)
        }
    }

    @Test func rejectRedirectsAndSanitizeErrors() throws {
        let session = URLSession(configuration: .ephemeral); defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: SubscriptionEndpoints.responses)
        let response = HTTPURLResponse(url: SubscriptionEndpoints.responses, statusCode: 307, httpVersion: nil, headerFields: nil)!
        var called = false
        SubscriptionRedirectGuard().urlSession(session, task: task, willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: URL(string: "https://example.invalid")!)) { forwarded in
                called = true; #expect(forwarded == nil)
            }
        #expect(called); task.cancel()
        let body = Data(#"{"error":{"code":"subscription_sharing_usage_limit_exceeded","message":"fake-secret"}}"#.utf8)
        let error = subscriptionServerError(SubscriptionHTTPResponse(data: body, status: 429, url: SubscriptionEndpoints.responses))
        #expect(error.reason == .usageLimit)
        #expect(!error.localizedDescription.contains("fake-secret"))
        #expect(error.code == "subscription_sharing_usage_limit_exceeded")
    }

    private func seedLegacyRegistration(_ directory: URL, agentName: String? = nil) throws {
        let legacy = SubscriptionRegistration(clientID: "oaiapp_legacy", subject: "test-subject",
                                              name: "ChatGPT account", email: "", agentName: agentName)
        try SubscriptionRegistrationStore(hostID: "urn:uuid:" + UUID().uuidString, selectedClientID: legacy.clientID,
                                          registrations: [legacy]).save(directory)
        try seed(directory, lifetime: 3600, clientID: legacy.clientID)
    }

    @Test func legacyRegistrationWithoutAgentNameRestoresWithoutLoopback() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        try seedLegacyRegistration(directory)
        let metadata = try String(contentsOf: directory.appendingPathComponent("registrations.json"), encoding: .utf8)
        #expect(!metadata.contains("agentName"))
        let transport = MockSIWCTransport()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(try await client.restoreSession()?.id == "oaiapp_legacy")
        #expect(await transport.requests.isEmpty)
    }

    @Test(arguments: [nil, "Mayhem Coach"] as [String?])
    func defaultSignInReplacesLegacyRegistrationAndReusesAegis(agentName: String?) async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        try seedLegacyRegistration(directory, agentName: agentName)
        let transport = MockSIWCTransport()
        let client = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        #expect(try await client.restoreSession()?.id == "oaiapp_legacy")
        _ = try await signIn(client, transport: transport)
        let saved = try SubscriptionRegistrationStore.load(directory)
        #expect(saved.selectedClientID == "oaiapp_fixture")
        #expect(saved.registrations.first { $0.clientID == "oaiapp_fixture" }?.agentName == "Aegis")
        let restarted = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        _ = try await signIn(restarted, transport: transport, expectedClientID: "oaiapp_fixture")
        #expect(try SubscriptionRegistrationStore.load(directory).registrations.count == saved.registrations.count)
    }

    @Test func reusesNonsecretHostAndRegistrationAfterRestart() async throws {
        let directory = try temporaryDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let transport = MockSIWCTransport()
        let first = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        _ = try await signIn(first, transport: transport)
        let before = try SubscriptionRegistrationStore.load(directory)
        _ = await first.signOut()
        let second = ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport)
        await expectError(.signedOut) { _ = try await second.models() }
        _ = try await signIn(second, transport: transport, expectedClientID: "oaiapp_fixture")
        let after = try SubscriptionRegistrationStore.load(directory)
        #expect(after.hostID == before.hostID)
        #expect(after.registrations.count == 1)
        _ = await second.signOut()
    }
}
