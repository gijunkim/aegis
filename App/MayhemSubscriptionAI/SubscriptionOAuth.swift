import CryptoKit
import Foundation
import Network
import Security

enum SubscriptionCrypto {
    static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw SubscriptionAIError(.unavailable)
        }
        return encode(Data(bytes))
    }
    static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func decode(_ text: String) -> Data? {
        guard text.range(of: #"\A[A-Za-z0-9_-]*\z"#, options: .regularExpression) != nil else { return nil }
        let base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base + String(repeating: "=", count: (4 - base.count % 4) % 4))
    }
    static func equal(_ left: String, _ right: String) -> Bool {
        let a = Array(left.utf8), b = Array(right.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
    static func challenge(_ verifier: String) -> String { encode(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    static func der(_ tag: UInt8, _ value: Data) -> Data {
        var length = value.count
        var bytes: [UInt8] = []
        while length > 0 { bytes.insert(UInt8(length & 255), at: 0); length >>= 8 }
        let prefix = value.count < 128 ? [UInt8(value.count)] : [0x80 | UInt8(bytes.count)] + bytes
        return Data([tag] + prefix) + value
    }
    static func integer(_ bytes: Data) -> Data {
        var result = Data(bytes.drop(while: { $0 == 0 }))
        if result.isEmpty { result.append(0) }
        if result.first! & 0x80 != 0 { result.insert(0, at: 0) }
        return der(0x02, result)
    }
}

struct SubscriptionIdentity: Sendable {
    let subject: String
    let email: String
    let name: String
}

enum SubscriptionJWT {
    static func verify(_ jwt: String, jwks: Data, clientID: String, nonce: String?,
                       now: Date = Date()) throws -> SubscriptionIdentity {
        guard jwt.utf8.count <= 32_000 else { throw SubscriptionAIError(.invalidIdentity) }
        let pieces = jwt.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count == 3,
              let headerBytes = SubscriptionCrypto.decode(pieces[0]),
              let payloadBytes = SubscriptionCrypto.decode(pieces[1]),
              let signature = SubscriptionCrypto.decode(pieces[2]),
              let header = (try? JSONSerialization.jsonObject(with: headerBytes)) as? [String: Any],
              let payload = (try? JSONSerialization.jsonObject(with: payloadBytes)) as? [String: Any],
              let keySet = (try? JSONSerialization.jsonObject(with: jwks)) as? [String: Any],
              let keys = keySet["keys"] as? [[String: Any]],
              let kid = header["kid"] as? String, let alg = header["alg"] as? String,
              header["crit"] == nil, ["RS256", "ES256"].contains(alg) else {
            throw SubscriptionAIError(.invalidIdentity)
        }
        let matching = keys.filter { ($0["kid"] as? String) == kid &&
            ($0["use"] == nil || ($0["use"] as? String) == "sig") &&
            ($0["alg"] == nil || ($0["alg"] as? String) == alg) }
        guard matching.count == 1 else { throw SubscriptionAIError(.invalidIdentity) }
        let jwk = matching[0]
        let publicBytes: Data, keyType: CFString, algorithm: SecKeyAlgorithm, actualSignature: Data
        if alg == "RS256" {
            guard jwk["kty"] as? String == "RSA", let n = jwk["n"] as? String, let e = jwk["e"] as? String,
                  let modulus = SubscriptionCrypto.decode(n), let exponent = SubscriptionCrypto.decode(e),
                  (256...1024).contains(modulus.count), (1...8).contains(exponent.count) else {
                throw SubscriptionAIError(.invalidIdentity)
            }
            publicBytes = SubscriptionCrypto.der(0x30, SubscriptionCrypto.integer(modulus) + SubscriptionCrypto.integer(exponent))
            keyType = kSecAttrKeyTypeRSA; algorithm = .rsaSignatureMessagePKCS1v15SHA256; actualSignature = signature
        } else {
            guard jwk["kty"] as? String == "EC", jwk["crv"] as? String == "P-256",
                  let x = jwk["x"] as? String, let y = jwk["y"] as? String,
                  let xb = SubscriptionCrypto.decode(x), let yb = SubscriptionCrypto.decode(y),
                  xb.count == 32, yb.count == 32, signature.count == 64 else {
                throw SubscriptionAIError(.invalidIdentity)
            }
            publicBytes = Data([4]) + xb + yb; keyType = kSecAttrKeyTypeECSECPrimeRandom
            algorithm = .ecdsaSignatureMessageX962SHA256
            actualSignature = SubscriptionCrypto.der(0x30,
                SubscriptionCrypto.integer(signature.prefix(32)) + SubscriptionCrypto.integer(signature.suffix(32)))
        }
        // These Security calls create an ephemeral PUBLIC key only. No Keychain API is used.
        guard let key = SecKeyCreateWithData(publicBytes as CFData,
            [kSecAttrKeyType: keyType, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil),
              SecKeyVerifySignature(key, algorithm, Data((pieces[0] + "." + pieces[1]).utf8) as CFData,
                                    actualSignature as CFData, nil) else { throw SubscriptionAIError(.invalidIdentity) }
        let audiences = (payload["aud"] as? [String]) ?? (payload["aud"] as? String).map { [$0] } ?? []
        let timestamp = now.timeIntervalSince1970
        guard payload["iss"] as? String == SubscriptionEndpoints.issuer, audiences.contains(clientID),
              let subject = payload["sub"] as? String, !subject.isEmpty, subject.count <= 512,
              let exp = number(payload["exp"]), let issued = number(payload["iat"]),
              exp > timestamp - 5, issued <= timestamp + 5, exp > issued,
              payload["nbf"] == nil || (number(payload["nbf"]) ?? .infinity) <= timestamp + 5,
              (audiences.count <= 1 || payload["azp"] as? String == clientID),
              payload["azp"] == nil || payload["azp"] as? String == clientID else {
            throw SubscriptionAIError(.invalidIdentity)
        }
        if let nonce {
            guard let returned = payload["nonce"] as? String, SubscriptionCrypto.equal(returned, nonce) else {
                throw SubscriptionAIError(.invalidIdentity)
            }
        }
        return SubscriptionIdentity(subject: subject, email: String((payload["email"] as? String ?? "").prefix(320)),
            name: String((payload["name"] as? String ?? "ChatGPT account").prefix(200)))
    }

    private static func number(_ object: Any?) -> Double? {
        guard let value = object as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        return value.doubleValue.isFinite ? value.doubleValue : nil
    }
}

struct SubscriptionCallback {
    let code: String
    let clientID: String
    static func parse(_ url: URL, expectedState: String, previousClientID: String?) throws -> Self {
        guard url.scheme == "http", url.host == "127.0.0.1", url.path == "/auth/callback",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            throw SubscriptionAIError(.invalidCallback)
        }
        var values: [String: String] = [:]
        for item in items {
            guard values[item.name] == nil, let value = item.value else { throw SubscriptionAIError(.invalidCallback) }
            values[item.name] = value
        }
        guard let state = values["state"], SubscriptionCrypto.equal(state, expectedState) else {
            throw SubscriptionAIError(.invalidCallback)
        }
        if values["error"] != nil { throw SubscriptionAIError(.declined) }
        guard let code = values["code"], !code.isEmpty, code.utf8.count <= 8_000,
              let clientID = values["client_id"] ?? previousClientID,
              clientID != "dynamic_agent_client",
              clientID.range(of: #"\A[A-Za-z0-9_.-]{1,256}\z"#, options: .regularExpression) != nil,
              previousClientID == nil || clientID == previousClientID else { throw SubscriptionAIError(.invalidCallback) }
        return Self(code: code, clientID: clientID)
    }
}

/// Accepts only HTTP on IPv4 loopback. All mutable state stays on its serial queue.
final class SubscriptionLoopback: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mayhem-coach.subscription-callback")
    private let listener: NWListener
    private let state: String
    private var ready: CheckedContinuation<URL, Error>?
    private var waiting: CheckedContinuation<URL, Error>?
    private var result: Result<URL, Error>?
    private var callbackURL: URL?
    private var timeout: DispatchWorkItem?

    init(state: String) throws {
        self.state = state
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    if let result = self.result { continuation.resume(with: result); return }
                    self.ready = continuation
                    self.listener.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            guard let port = self.listener.port,
                                  let url = URL(string: "http://127.0.0.1:\(port.rawValue)/auth/callback") else {
                                self.finish(.failure(SubscriptionAIError(.unavailable))); return
                            }
                            self.callbackURL = url; self.ready?.resume(returning: url); self.ready = nil
                        case .failed: self.finish(.failure(SubscriptionAIError(.unavailable)))
                        default: break
                        }
                    }
                    self.listener.newConnectionHandler = { connection in
                        connection.start(queue: self.queue)
                        self.read(connection, bytes: Data())
                    }
                    let timeout = DispatchWorkItem { self.finish(.failure(SubscriptionAIError(.timedOut))) }
                    self.timeout = timeout
                    self.queue.asyncAfter(deadline: .now() + 180, execute: timeout)
                    self.listener.start(queue: self.queue)
                }
            }
        } onCancel: { self.cancel() }
    }

    func callback() async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    if let result = self.result { continuation.resume(with: result) }
                    else { self.waiting = continuation }
                }
            }
        } onCancel: { self.cancel() }
    }

    func cancel() { queue.async { self.finish(.failure(CancellationError())) } }

    private func finish(_ outcome: Result<URL, Error>) {
        guard result == nil else { return }
        result = outcome; timeout?.cancel(); timeout = nil
        ready?.resume(with: outcome); ready = nil
        waiting?.resume(with: outcome); waiting = nil
        listener.cancel()
    }

    private func read(_ connection: NWConnection, bytes: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, complete, error in
            let accumulated = bytes + (data ?? Data())
            guard accumulated.count <= 16_384, error == nil else { connection.cancel(); return }
            guard let request = String(data: accumulated, encoding: .utf8), request.contains("\r\n\r\n") else {
                if !complete { self.read(connection, bytes: accumulated) } else { connection.cancel() }
                return
            }
            let lines = request.components(separatedBy: "\r\n")
            let first = (lines.first ?? "").split(separator: " ")
            guard first.count == 3, first[0] == "GET", let base = self.callbackURL,
                  let port = base.port, let url = URL(string: "http://127.0.0.1:\(port)" + String(first[1])),
                  url.path == "/auth/callback", url.host == "127.0.0.1", url.port == port,
                  lines.contains(where: { $0.lowercased() == "host: 127.0.0.1:\(port)" }),
                  let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                  query.filter({ $0.name == "state" }).count == 1,
                  let returned = query.first(where: { $0.name == "state" })?.value,
                  SubscriptionCrypto.equal(returned, self.state) else {
                self.reply(connection, accepted: false); return
            }
            self.reply(connection, accepted: true)
            self.finish(.success(url))
        }
    }

    private func reply(_ connection: NWConnection, accepted: Bool) {
        let body = accepted ? "Sign-in received. Return to Aegis." : "Invalid callback. Return to the app and try again."
        let text = "HTTP/1.1 \(accepted ? "200 OK" : "400 Bad Request")\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
