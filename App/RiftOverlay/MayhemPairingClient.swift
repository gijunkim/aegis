import Foundation
import MayhemDomainCore

extension MayhemPairingGuide {
    static func fetch(championID: String) async throws -> Self {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        return try await fetch(championID: championID) { url in
            let (bytes, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url else {
                throw URLError(.badServerResponse)
            }
            return bytes
        }
    }
}
