import Foundation

public struct SubscriptionHTTPResponse: Sendable {
    public let data: Data
    public let status: Int
    public let url: URL
    public let requestID: String?
    public init(data: Data, status: Int, url: URL, requestID: String? = nil) {
        self.data = data; self.status = status; self.url = url; self.requestID = requestID
    }
}

public protocol SubscriptionHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> SubscriptionHTTPResponse
}

final class SubscriptionRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

struct SubscriptionURLTransport: SubscriptionHTTPTransport {
    func send(_ request: URLRequest) async throws -> SubscriptionHTTPResponse {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil; config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false; config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 75; config.timeoutIntervalForResource = 100
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: SubscriptionRedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (stream, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.url == request.url, let url = http.url else {
                throw SubscriptionAIError(.invalidResponse)
            }
            var bytes = Data()
            for try await byte in stream {
                try Task.checkCancellation()
                guard bytes.count < 2_000_000 else { throw SubscriptionAIError(.invalidResponse) }
                bytes.append(byte)
            }
            return SubscriptionHTTPResponse(data: bytes, status: http.statusCode, url: url,
                requestID: http.value(forHTTPHeaderField: "x-request-id") ?? http.value(forHTTPHeaderField: "openai-request-id"))
        } catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as SubscriptionAIError { throw error }
        catch { throw SubscriptionAIError(.unavailable) }
    }
}

enum SubscriptionEndpoints {
    static let issuer = "https://auth.openai.com"
    static let discovery = URL(string: issuer + "/.well-known/openid-configuration")!
    static let authorize = URL(string: issuer + "/api/accounts/authorize")!
    static let token = URL(string: issuer + "/api/accounts/oauth/token")!
    static let resource = "https://api.openai.com/v1"
    static let models = URL(string: resource + "/models")!
    static let responses = URL(string: resource + "/responses")!

    static func authURL(_ value: Any?) throws -> URL {
        guard let string = value as? String, let url = URL(string: string),
              url.scheme == "https", url.host == "auth.openai.com", url.port == nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            throw SubscriptionAIError(.invalidResponse)
        }
        return url
    }
}

func subscriptionRequest(_ url: URL, method: String = "GET", token: String? = nil, data: Data? = nil,
                         contentType: String = "application/json") -> URLRequest {
    var request = URLRequest(url: url)
    request.httpMethod = method; request.timeoutInterval = 75
    request.cachePolicy = .reloadIgnoringLocalCacheData; request.httpBody = data
    request.setValue(contentType, forHTTPHeaderField: "Content-Type")
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    return request
}

func subscriptionForm(_ fields: [String: String]) -> Data {
    let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return Data(fields.sorted { $0.key < $1.key }.map {
        "\($0.key.addingPercentEncoding(withAllowedCharacters: safe)!)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe)!)"
    }.joined(separator: "&").utf8)
}

func subscriptionServerError(_ response: SubscriptionHTTPResponse, object: [String: Any]? = nil) -> SubscriptionAIError {
    if response.status >= 500 || response.status == 408 {
        return SubscriptionAIError(.unavailable, httpStatus: response.status, requestID: response.requestID)
    }
    let body = object ?? ((try? JSONSerialization.jsonObject(with: response.data)) as? [String: Any]) ?? [:]
    let error = body["error"] as? [String: Any]
    let code = (error?["code"] as? String) ?? (body["error"] as? String)
    let reason: SubscriptionAIError.Reason
    switch code {
    case "subscription_sharing_usage_limit_exceeded": reason = .usageLimit
    case "subscription_sharing_user_not_eligible": reason = .ineligible
    case "subscription_sharing_unsupported_capability", "subscription_sharing_route_not_supported": reason = .unsupported
    case "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
         "refresh_token_invalidated", "refresh_token_reused", "subscription_sharing_invalid_user": reason = .signedOut
    default:
        switch response.status {
        case 401: reason = .signedOut
        case 403: reason = .permission
        case 429: reason = .usageLimit
        default: reason = .unavailable
        }
    }
    return SubscriptionAIError(reason, httpStatus: response.status, code: code, requestID: response.requestID)
}
