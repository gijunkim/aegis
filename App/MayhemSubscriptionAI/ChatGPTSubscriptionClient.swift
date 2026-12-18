import Darwin
import Foundation
import MayhemLiveCore

private func secureDirectory(_ directory: URL) throws {
    let manager = FileManager.default
    try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
    guard try manager.attributesOfItem(atPath: directory.path)[.type] as? FileAttributeType == .typeDirectory else {
        throw SubscriptionAIError(.storage)
    }
    try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
}

// Reject symlinks, hard links and special files before reading any bytes.
private func privateData(_ directory: URL, name: String, limit: Int) throws -> Data? {
    let manager = FileManager.default
    guard manager.fileExists(atPath: directory.path) else { return nil }
    try secureDirectory(directory)
    let fd = open(directory.appendingPathComponent(name).path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard fd >= 0 else {
        if errno == ENOENT { return nil }
        throw SubscriptionAIError(.storage)
    }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? file.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
          info.st_size <= limit, fchmod(fd, 0o600) == 0,
          let data = try file.read(upToCount: limit + 1), data.count <= limit else {
        throw SubscriptionAIError(.storage)
    }
    return data
}

struct SubscriptionRegistration: Codable, Sendable {
    var clientID: String
    var subject: String?
    var name: String
    var email: String
    var agentName: String? = nil
    var account: SubscriptionAccount {
        SubscriptionAccount(id: clientID, displayName: name, email: email, planUsageEnabled: false)
    }
}

/// Only nonsecret host/registration metadata. Never contains OAuth tokens.
struct SubscriptionRegistrationStore: Codable {
    var hostID: String
    var selectedClientID: String?
    var registrations: [SubscriptionRegistration]
    static func load(_ directory: URL) throws -> Self {
        do {
            guard let bytes = try privateData(directory, name: "registrations.json", limit: 100_000) else {
                return Self(hostID: "urn:uuid:" + UUID().uuidString.lowercased(), registrations: [])
            }
            let value = try JSONDecoder().decode(Self.self, from: bytes)
            guard value.hostID.hasPrefix("urn:uuid:"), UUID(uuidString: String(value.hostID.dropFirst(9))) != nil,
                  value.registrations.count <= 32,
                  Set(value.registrations.map(\.clientID)).count == value.registrations.count else {
                throw SubscriptionAIError(.storage)
            }
            return value
        } catch { throw SubscriptionAIError(.storage) }
    }
    func save(_ directory: URL) throws {
        do {
            try secureDirectory(directory)
            let url = directory.appendingPathComponent("registrations.json")
            try JSONEncoder().encode(self).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { throw SubscriptionAIError(.storage) }
    }
}

struct SubscriptionSession: Codable, Sendable {
    var account: SubscriptionAccount
    var subject: String
    var accessToken: String
    var refreshToken: String?
    var idToken: String
    var expiresAt: Date
    // A rotation can finish while the signing-key service is offline.
    var pendingVerification: Bool? = nil

    private static let limit = 128 * 1024

    static func load(_ directory: URL) throws -> Self? {
        do {
            guard let data = try privateData(directory, name: "session.json", limit: limit) else { return nil }
            let value = try JSONDecoder().decode(Self.self, from: data)
            guard value.account.id.range(of: #"\A[A-Za-z0-9_.-]{1,256}\z"#, options: .regularExpression) != nil,
                  value.account.id != "dynamic_agent_client", (1...512).contains(value.subject.count),
                  (1...32_000).contains(value.idToken.utf8.count),
                  !value.account.planUsageEnabled || !value.accessToken.isEmpty,
                  value.accessToken.utf8.count <= 32_000,
                  value.accessToken.utf8.allSatisfy({ (33...126).contains($0) }),
                  value.refreshToken.map({ (1...32_000).contains($0.utf8.count) }) ?? true,
                  value.expiresAt.timeIntervalSinceReferenceDate.isFinite else {
                throw SubscriptionAIError(.invalidIdentity)
            }
            if FileManager.default.fileExists(atPath: directory.appendingPathComponent("registrations.json").path) {
                let store = try SubscriptionRegistrationStore.load(directory)
                guard let registration = store.registrations.first(where: { $0.clientID == value.account.id }),
                      registration.subject == nil || registration.subject == value.subject else {
                    throw SubscriptionAIError(.invalidIdentity)
                }
            }
            return value
        } catch {
            _ = remove(directory)
            throw SubscriptionAIError(.invalidIdentity)
        }
    }

    func save(_ directory: URL) throws {
        do {
            try secureDirectory(directory)
            let url = directory.appendingPathComponent("session.json")
            let bytes = try JSONEncoder().encode(self)
            guard bytes.count <= Self.limit else { throw SubscriptionAIError(.storage) }
            try bytes.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { throw SubscriptionAIError(.storage) }
    }

    static func remove(_ directory: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: directory.path) else { return true }
        guard (try? secureDirectory(directory)) != nil else { return false }
        return unlink(directory.appendingPathComponent("session.json").path) == 0 || errno == ENOENT
    }
}

/// Direct public SIWC integration. It never reads another app's credentials,
/// environment tokens, browser cookies, auth.json, or Keychain.
public actor ChatGPTSubscriptionClient {
    private static let currentAgentName = "Aegis"
    private let directory: URL
    private let transport: any SubscriptionHTTPTransport
    private var session: SubscriptionSession?
    private var discovery: [String: String]?
    private var epoch = UUID()
    private var authorizing = false
    private var refreshing = false
    private var reviewing = false
    private var coaching = false
    private var pendingReview: CheckedContinuation<Void, Never>?
    private var listener: SubscriptionLoopback?
    private var inferenceTask: Task<SubscriptionHTTPResponse, Error>?
    private var availableModelIDs: Set<String> = []

    public init(registrationDirectory: URL? = nil) {
        directory = registrationDirectory ?? AegisLocalConfig.current.subscriptionDirectory
        transport = SubscriptionURLTransport()
    }

    public init(registrationDirectory: URL, transport: any SubscriptionHTTPTransport) {
        directory = registrationDirectory
        self.transport = transport
    }

    public func savedAccounts() throws -> [SubscriptionAccount] {
        let store = try SubscriptionRegistrationStore.load(directory)
        return store.registrations.map { registration in
            if let session, session.pendingVerification != true, session.account.id == registration.clientID {
                return session.account
            }
            return registration.account
        }
    }

    public func restoreSession() async throws -> SubscriptionAccount? {
        guard !authorizing, !refreshing else { throw SubscriptionAIError(.busy) }
        if let session, session.pendingVerification != true, session.account.planUsageEnabled,
           session.expiresAt.timeIntervalSinceNow > 60 { return session.account }
        if session == nil { session = try SubscriptionSession.load(directory) }
        guard session != nil else { return nil }
        return try await validSession().account
    }

    private func install(_ next: SubscriptionSession) throws {
        do { try next.save(directory) }
        catch {
            // An older rotating token is no longer safe to reuse.
            clearSession()
            throw error
        }
        session = next
    }

    @discardableResult private func clearSession() -> Bool {
        session = nil
        availableModelIDs = []
        return SubscriptionSession.remove(directory)
    }

    public func signIn(accountID: String? = nil, addAccount: Bool = false,
                       openBrowser: @escaping @Sendable (URL) async throws -> Void) async throws -> SubscriptionAccount {
        guard !authorizing, !reviewing, pendingReview == nil, !refreshing else { throw SubscriptionAIError(.busy) }
        authorizing = true
        defer { authorizing = false; listener?.cancel(); listener = nil }
        let attempt = UUID(); epoch = attempt
        var store = try SubscriptionRegistrationStore.load(directory)
        // Persist the host before the first authorization request, even if it is later declined.
        try store.save(directory)
        let selectedID = addAccount ? nil : (accountID ?? store.selectedClientID)
        var registration = selectedID.flatMap { id in store.registrations.first { $0.clientID == id } }
        if selectedID != nil && registration == nil { throw SubscriptionAIError(.invalidInput) }
        // Only default interactive sign-in replaces a legacy client. Keep it available for session restore.
        if accountID == nil && !addAccount && registration?.agentName != Self.currentAgentName {
            registration = nil
        }
        let state = try SubscriptionCrypto.random(), nonce = try SubscriptionCrypto.random()
        let verifier = try SubscriptionCrypto.random()
        let local = try SubscriptionLoopback(state: state); listener = local
        let redirect = try await local.start()
        try ensureCurrent(attempt)
        var auth = URLComponents(url: SubscriptionEndpoints.authorize, resolvingAgainstBaseURL: false)!
        var parameters = [
            "client_id": registration?.clientID ?? "dynamic_agent_client",
            "ext_agent_host_id": store.hostID, "response_type": "code", "redirect_uri": redirect.absoluteString,
            "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
            "resource": SubscriptionEndpoints.resource, "state": state, "nonce": nonce,
            "code_challenge_method": "S256", "code_challenge": SubscriptionCrypto.challenge(verifier)
        ]
        if registration == nil { parameters["agent_name_hint"] = Self.currentAgentName }
        // A retained ID hint belongs to this exact registration
        // and is sent only to OpenAI's documented authorization endpoint.
        if let current = session, current.pendingVerification != true, current.account.id == registration?.clientID {
            parameters["id_token_hint"] = current.idToken
            if !current.account.planUsageEnabled { parameters["prompt"] = "consent" }
        }
        auth.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = auth.url else { throw SubscriptionAIError(.invalidInput) }
        do { try await openBrowser(url) } catch { throw SubscriptionAIError(.unavailable) }
        let callbackURL = try await local.callback()
        try ensureCurrent(attempt)
        let callback = try SubscriptionCallback.parse(callbackURL, expectedState: state, previousClientID: registration?.clientID)
        // Keep the newly issued nonsecret client ID even when code exchange fails.
        if registration == nil {
            guard store.registrations.count < 32 else { throw SubscriptionAIError(.storage) }
            guard !store.registrations.contains(where: { $0.clientID == callback.clientID }) else {
                throw SubscriptionAIError(.invalidCallback)
            }
            store.registrations.append(SubscriptionRegistration(clientID: callback.clientID, subject: nil,
                                                                 name: "ChatGPT registration", email: "",
                                                                 agentName: Self.currentAgentName))
            store.selectedClientID = callback.clientID
            try store.save(directory)
        }
        let tokenResponse = try await send(subscriptionRequest(SubscriptionEndpoints.token, method: "POST",
            data: subscriptionForm(["grant_type": "authorization_code", "client_id": callback.clientID,
                "code": callback.code, "code_verifier": verifier, "redirect_uri": redirect.absoluteString,
                "resource": SubscriptionEndpoints.resource]), contentType: "application/x-www-form-urlencoded"))
        let tokenObject = try object(tokenResponse)
        guard let idToken = tokenObject["id_token"] as? String else { throw SubscriptionAIError(.invalidIdentity) }
        let endpoints = try await discoveryEndpoints()
        let jwks = try await send(subscriptionRequest(URL(string: endpoints["jwks_uri"]!)!))
        let identity = try SubscriptionJWT.verify(idToken, jwks: jwks.data, clientID: callback.clientID, nonce: nonce)
        guard registration?.subject == nil || registration?.subject == identity.subject else {
            throw SubscriptionAIError(.invalidIdentity)
        }
        let next = try makeSession(tokenObject, subject: identity.subject, clientID: callback.clientID, old: nil)
        try ensureCurrent(attempt)
        guard let index = store.registrations.firstIndex(where: { $0.clientID == callback.clientID }) else {
            throw SubscriptionAIError(.storage)
        }
        // Verification updates the account without relabeling explicitly selected legacy clients.
        store.registrations[index].subject = identity.subject
        store.registrations[index].name = next.account.displayName
        store.registrations[index].email = next.account.email
        store.selectedClientID = callback.clientID; try store.save(directory)
        try install(next)
        availableModelIDs = []
        return next.account
    }

    private func authenticated<T>(_ operation: () async throws -> T) async throws -> T {
        let attempt = epoch
        var retried = false
        while true {
            do { return try await operation() }
            catch let error as SubscriptionAIError {
                guard epoch == attempt, var active = session else { throw error }
                if !retried, error.reason == .signedOut, error.code == "token_expired", active.refreshToken != nil {
                    // The server expired access earlier than the local clock predicted.
                    retried = true
                    active.expiresAt = .distantPast
                    try install(active)
                    continue
                }
                if [.signedOut, .invalidIdentity, .permission].contains(error.reason) { clearSession() }
                throw error
            }
        }
    }

    public func models() async throws -> [SubscriptionModel] {
        try await authenticated { try await fetchModels() }
    }

    private func fetchModels() async throws -> [SubscriptionModel] {
        let attempt = epoch, active = try await validSession()
        let response = try await send(subscriptionRequest(SubscriptionEndpoints.models, token: active.accessToken))
        let body = try object(response)
        guard let models = body["models"] as? [[String: Any]], models.count <= 500 else {
            throw SubscriptionAIError(.invalidResponse)
        }
        let result = models.compactMap { model -> SubscriptionModel? in
            guard model["visibility"] as? String == "list", let slug = model["slug"] as? String,
                  slug.range(of: #"\A[A-Za-z0-9._:-]{1,120}\z"#, options: .regularExpression) != nil,
                  let name = model["display_name"] as? String else { return nil }
            return SubscriptionModel(id: slug, displayName: String(name.prefix(200)))
        }
        try ensureCurrent(attempt); availableModelIDs = Set(result.map(\.id))
        return result
    }

    public func review(input: SubscriptionReviewInput, model: String) async throws -> SubscriptionReview {
        try await authenticated {
            let response = try await infer(SubscriptionReviewCodec.request(input, model: model), model: model, ambient: false)
            return try SubscriptionReviewCodec.completedReview(response, input: input)
        }
    }

    public func liveCoach(input: SubscriptionLiveCoachInput, model: String) async throws -> SubscriptionLiveTip {
        try await authenticated {
            let timeout = input.trigger == .death ? TimeInterval(min(14, max(6, input.clock.deadlineSeconds ?? 12))) : nil
            let response = try await infer(SubscriptionLiveCoachCodec.request(input, model: model), model: model,
                                           ambient: true, timeout: timeout)
            return try SubscriptionLiveCoachCodec.completedTip(response)
        }
    }

    public func debrief(input: SubscriptionDebriefInput, model: String) async throws -> SubscriptionDebrief {
        try await authenticated {
            let response = try await infer(SubscriptionDebriefCodec.request(input, model: model), model: model, ambient: true)
            return try SubscriptionDebriefCodec.completed(response, input: input)
        }
    }

    private func infer(_ body: @autoclosure () throws -> Data, model: String, ambient: Bool,
                       timeout: TimeInterval? = nil) async throws -> SubscriptionHTTPResponse {
        guard availableModelIDs.contains(model) else { throw SubscriptionAIError(.invalidInput) }
        guard !authorizing, pendingReview == nil else { throw SubscriptionAIError(.busy) }
        let attempt = epoch
        if coaching && !ambient {
            // Reserve the next turn while the ambient request unwinds, including any session refresh.
            inferenceTask?.cancel()
            await withCheckedContinuation { pendingReview = $0 }
            pendingReview = nil
            try ensureCurrent(attempt)
        }
        try Task.checkCancellation()
        guard !reviewing else { throw SubscriptionAIError(.busy) }
        let data = try body()
        reviewing = true
        coaching = ambient
        defer {
            reviewing = false
            coaching = false
            inferenceTask = nil
            pendingReview?.resume()
        }
        let active = try await validSession()
        try Task.checkCancellation()
        if ambient && pendingReview != nil { throw CancellationError() }
        var request = subscriptionRequest(SubscriptionEndpoints.responses, method: "POST", token: active.accessToken, data: data)
        if let timeout { request.timeoutInterval = timeout }
        let transport = self.transport
        let task = Task { try await transport.send(request) }; inferenceTask = task
        let response: SubscriptionHTTPResponse
        do {
            response = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch is CancellationError { throw CancellationError() }
        catch let error as SubscriptionAIError { throw error }
        catch { throw SubscriptionAIError(.unavailable) }
        try ensureCurrent(attempt)
        guard response.url == request.url else { throw SubscriptionAIError(.invalidResponse) }
        guard (200..<300).contains(response.status) else { throw subscriptionServerError(response) }
        try Task.checkCancellation()
        if ambient && pendingReview != nil { throw CancellationError() }
        return response
    }

    /// Clears local credentials even when remote revocation cannot be confirmed.
    /// False means the UI should link to ChatGPT Settings to disconnect remotely.
    public func signOut() async -> Bool {
        // A concurrent refresh can rotate the server token before this revocation
        // arrives. Clearing local state is reliable; claiming remote revocation in
        // that race is not. Report it as unconfirmed so the UI links to Settings.
        let credentialOperationWasInFlight = refreshing || authorizing
        epoch = UUID(); listener?.cancel(); inferenceTask?.cancel()
        let old = session ?? (try? SubscriptionSession.load(directory))
        let removed = clearSession()
        guard let token = old?.refreshToken, let clientID = old?.account.id else {
            return removed && old == nil && !credentialOperationWasInFlight
        }
        do {
            let endpoints = try await discoveryEndpoints()
            guard let raw = endpoints["revocation_endpoint"], let url = URL(string: raw) else { return false }
            let response = try await send(subscriptionRequest(url, method: "POST",
                data: subscriptionForm(["token": token, "token_type_hint": "refresh_token", "client_id": clientID]),
                contentType: "application/x-www-form-urlencoded"))
            return removed && response.status == 200 && !credentialOperationWasInFlight
        } catch { return false }
    }

    private func validSession() async throws -> SubscriptionSession {
        guard var old = session else { throw SubscriptionAIError(.signedOut) }
        guard !refreshing else { throw SubscriptionAIError(.busy) }
        refreshing = true
        defer { refreshing = false }
        let attempt = epoch
        do {
            guard old.account.planUsageEnabled else { throw SubscriptionAIError(.permission) }
            if old.pendingVerification == true { old = try await verifyRotation(old, attempt: attempt) }
            if old.expiresAt.timeIntervalSinceNow > 60 { return old }
            guard let refreshToken = old.refreshToken else { throw SubscriptionAIError(.signedOut) }
            try ensureCurrent(attempt)
            let request = subscriptionRequest(SubscriptionEndpoints.token, method: "POST",
                data: subscriptionForm(["grant_type": "refresh_token", "client_id": old.account.id,
                    "refresh_token": refreshToken, "resource": SubscriptionEndpoints.resource]),
                contentType: "application/x-www-form-urlencoded")
            // Cancelling a tip must not discard a rotation already accepted by the server.
            let response = try await Task { try await self.send(request) }.value
            guard epoch == attempt else { throw CancellationError() }
            let body = try object(response)
            var next = try makeSession(body, subject: old.subject, clientID: old.account.id, old: old)
            guard next.account.planUsageEnabled else { throw SubscriptionAIError(.permission) }
            // Checkpoint before any further suspension, including discovery/JWKS.
            if body["id_token"] != nil { next.pendingVerification = true }
            try install(next)
            try ensureCurrent(attempt)
            if next.pendingVerification == true { return try await verifyRotation(next, attempt: attempt) }
            return next
        } catch let error as SubscriptionAIError {
            if epoch == attempt && [.signedOut, .invalidIdentity, .permission].contains(error.reason) { clearSession() }
            throw error
        }
    }

    private func verifyRotation(_ pending: SubscriptionSession, attempt: UUID) async throws -> SubscriptionSession {
        let endpoints = try await discoveryEndpoints()
        let jwks = try await send(subscriptionRequest(URL(string: endpoints["jwks_uri"]!)!))
        try ensureCurrent(attempt)
        let identity = try SubscriptionJWT.verify(pending.idToken, jwks: jwks.data, clientID: pending.account.id, nonce: nil)
        guard identity.subject == pending.subject else { throw SubscriptionAIError(.invalidIdentity) }
        var verified = pending
        verified.pendingVerification = nil
        try install(verified)
        return verified
    }

    private func makeSession(_ body: [String: Any], subject: String,
                             clientID: String, old: SubscriptionSession?) throws -> SubscriptionSession {
        let scope = (body["scope"] as? String)?.split(separator: " ").map(String.init) ?? []
        // An omitted scope on refresh keeps the original grant. Explicit scope changes still apply.
        let permitted = body["scope"] == nil ? old?.account.planUsageEnabled == true :
            scope.contains("chatgpt.tokens.use.direct") && scope.contains("resource.invoke")
        let access = body["access_token"] as? String ?? ""
        let expiry = body["expires_in"] as? Double ?? 3600
        guard (!permitted || !access.isEmpty), access.utf8.count <= 32_000,
              access.utf8.allSatisfy({ $0 >= 33 && $0 <= 126 }),
              (access.isEmpty || (body["token_type"] as? String)?.lowercased() == "bearer"),
              expiry > 0, expiry <= 86_400,
              let idToken = body["id_token"] as? String ?? old?.idToken,
              (1...32_000).contains(idToken.utf8.count) else { throw SubscriptionAIError(.invalidIdentity) }
        let refresh = body["refresh_token"] as? String
        if let refresh, refresh.isEmpty || refresh.utf8.count > 32_000 { throw SubscriptionAIError(.invalidIdentity) }
        // Never reuse the old rotating refresh token after a successful refresh.
        if old != nil && refresh == nil { throw SubscriptionAIError(.invalidIdentity) }
        let account = SubscriptionAccount(id: clientID, displayName: "ChatGPT account", email: "",
            planUsageEnabled: permitted)
        return SubscriptionSession(account: account, subject: subject, accessToken: access, refreshToken: refresh,
            idToken: idToken, expiresAt: Date().addingTimeInterval(expiry))
    }

    private func discoveryEndpoints() async throws -> [String: String] {
        if let discovery { return discovery }
        let response = try await send(subscriptionRequest(SubscriptionEndpoints.discovery))
        let body = try object(response)
        guard body["issuer"] as? String == SubscriptionEndpoints.issuer,
              try SubscriptionEndpoints.authURL(body["authorization_endpoint"]) == SubscriptionEndpoints.authorize,
              try SubscriptionEndpoints.authURL(body["token_endpoint"]) == SubscriptionEndpoints.token else {
            throw SubscriptionAIError(.invalidResponse)
        }
        var result = ["jwks_uri": try SubscriptionEndpoints.authURL(body["jwks_uri"]).absoluteString]
        if body["revocation_endpoint"] != nil {
            result["revocation_endpoint"] = try SubscriptionEndpoints.authURL(body["revocation_endpoint"]).absoluteString
        }
        discovery = result; return result
    }

    private func send(_ request: URLRequest) async throws -> SubscriptionHTTPResponse {
        do {
            let response = try await transport.send(request)
            try Task.checkCancellation()
            guard response.url == request.url, response.data.count <= 2_000_000 else { throw SubscriptionAIError(.invalidResponse) }
            guard (200..<300).contains(response.status) else { throw subscriptionServerError(response) }
            return response
        } catch is CancellationError { throw CancellationError() }
        catch let error as SubscriptionAIError { throw error }
        catch { throw SubscriptionAIError(.unavailable) }
    }
    private func object(_ response: SubscriptionHTTPResponse) throws -> [String: Any] {
        guard let value = (try? JSONSerialization.jsonObject(with: response.data)) as? [String: Any] else {
            throw SubscriptionAIError(.invalidResponse)
        }
        return value
    }
    private func ensureCurrent(_ id: UUID) throws {
        try Task.checkCancellation()
        guard epoch == id else { throw CancellationError() }
    }
}
