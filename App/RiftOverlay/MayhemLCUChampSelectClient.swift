import AppKit
import CoreGraphics
import Foundation
import OSLog
import RiftCore
import Security
import MayhemLiveCore
import MayhemDomainCore

// MARK: - League Client Surface Discovery & Multi-Monitor Screen Picking

enum LeagueClientSurface {
    static func clientPIDs() -> Set<pid_t> {
        var pids = Set<pid_t>()
        for app in NSWorkspace.shared.runningApplications {
            let bid = app.bundleIdentifier?.lowercased() ?? ""
            let name = app.localizedName?.lowercased() ?? ""
            // Match LeagueClientUx (the lobby/champ-select client), never the fullscreen game binary.
            let isGameBinary = bid.contains("gameclient") || name.contains("league of legends (tm)")
            if !isGameBinary && (bid.contains("leagueclient") || name.contains("leagueclient")) {
                pids.insert(app.processIdentifier)
            }
        }
        return pids
    }

    static var isClientRunning: Bool { !clientPIDs().isEmpty }

    /// Finds the macOS League Client window frame without artificial width caps (supports 4K/ultrawide).
    static func current() -> (frame: CGRect, layer: Int, foreground: Bool)? {
        let validPIDs = clientPIDs()
        guard !validPIDs.isEmpty,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let myPID = ProcessInfo.processInfo.processIdentifier
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var best: (frame: CGRect, layer: Int, foreground: Bool, area: CGFloat)?

        for window in info {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  validPIDs.contains(pid), pid != myPID else { continue }
            guard let raw = window[kCGWindowBounds as String] as? [String: Any],
                  let cgRect = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  cgRect.width >= 800, cgRect.height >= 450 else { continue }
            let appKitRect = CGRect(x: cgRect.minX, y: primaryHeight - cgRect.maxY, width: cgRect.width, height: cgRect.height)
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            let area = cgRect.width * cgRect.height
            let foreground = (frontPID == pid) || (frontPID == myPID)
            if best == nil || area > best!.area {
                best = (appKitRect, layer, foreground, area)
            }
        }
        guard let best else { return nil }
        return (best.frame, best.layer, best.foreground)
    }

    /// Selects the display with the greatest intersection area for multi-monitor & straddling windows.
    static func bestScreen(for frame: CGRect) -> CGRect {
        let best = NSScreen.screens.max { a, b in
            let ia = a.frame.intersection(frame)
            let ib = b.frame.intersection(frame)
            let areaA = ia.isNull ? 0 : ia.width * ia.height
            let areaB = ib.isNull ? 0 : ib.width * ib.height
            return areaA < areaB
        }
        let fallbackWidth: CGFloat = 1920
        return best?.visibleFrame ?? NSScreen.main?.visibleFrame ??
            CGRect(x: 0, y: 0, width: fallbackWidth, height: fallbackWidth * 9 / 16)
    }
}

// MARK: - Hardened Read-Only LCU Champ Select Client (HTTPS-Only, Pinned Riot CA, Redirect-Denied)

actor MayhemLCUChampSelectClient {
    struct Connection: Equatable, Sendable {
        let port: Int
        let token: String

        static func parseLockfile(_ text: String) -> Connection? {
            let fields = text.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: ":", maxSplits: 4, omittingEmptySubsequences: false)
            guard fields.count == 5,
                  let port = Int(fields[2]), (1...65535).contains(port),
                  !fields[3].isEmpty,
                  fields[4].lowercased() == "https" else { return nil }
            return Connection(port: port, token: String(fields[3]))
        }

        static func discover() -> Connection? {
            let home = FileManager.default.homeDirectoryForCurrentUser
            var candidates: [URL] = []
            if let overrideURL = AegisLocalConfig.current.lcuLockfileOverride {
                candidates.append(overrideURL)
            }
            for app in NSWorkspace.shared.runningApplications {
                let bid = app.bundleIdentifier?.lowercased() ?? ""
                let name = app.localizedName?.lowercased() ?? ""
                guard bid.contains("leagueclient") || name.contains("leagueclient"),
                      var bundle = app.bundleURL else { continue }
                // Walk up from LeagueClientUx.app inside League of Legends.app/Contents/LoL/.
                for _ in 0..<5 {
                    let candidate = bundle.appendingPathComponent("lockfile")
                    if !candidates.contains(candidate) { candidates.append(candidate) }
                    let nested = bundle.appendingPathComponent("Contents/LoL/lockfile")
                    if !candidates.contains(nested) { candidates.append(nested) }
                    let parent = bundle.deletingLastPathComponent()
                    if parent == bundle { break }
                    bundle = parent
                }
            }
            for standard in [
                URL(fileURLWithPath: "/Applications/League of Legends.app/Contents/LoL/lockfile"),
                home.appendingPathComponent("Applications/League of Legends.app/Contents/LoL/lockfile"),
                home.appendingPathComponent("Library/Application Support/Riot Games/League of Legends/lockfile")
            ] where !candidates.contains(standard) {
                candidates.append(standard)
            }
            for url in candidates {
                guard let text = try? String(contentsOf: url, encoding: .utf8),
                      let parsed = parseLockfile(text) else { continue }
                return parsed
            }
            return nil
        }
    }

    /// Pins loopback LCU TLS against Riot's bundled root certificate and denies all HTTP redirects.
    private final class PinnedLoopbackTrust: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
        let port: Int
        init(port: Int) { self.port = port }

        private static let certificate: SecCertificate? = {
            let app = Bundle.main
            let file: URL?
            if app.bundleURL.pathExtension == "app" {
                file = app.url(forResource: "riotgames", withExtension: "pem")
                    ?? app.url(forResource: "riotgames", withExtension: "pem", subdirectory: "Aegis_Aegis.bundle")
            } else {
                file = Bundle.module.url(forResource: "riotgames", withExtension: "pem")
            }
            guard let file, let pem = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let stripped = pem
                .replacingOccurrences(of: "-----BEGIN CERTIFICATE-----", with: "")
                .replacingOccurrences(of: "-----END CERTIFICATE-----", with: "")
            guard let bytes = Data(base64Encoded: stripped, options: .ignoreUnknownCharacters) else { return nil }
            return SecCertificateCreateWithData(nil, bytes as CFData)
        }()

        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            let space = challenge.protectionSpace
            guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  space.host == "127.0.0.1", space.port == port,
                  let trust = space.serverTrust,
                  let anchor = Self.certificate,
                  LocalGameCertificateTrust.evaluate(trust, anchor: anchor) else {
                Logger(subsystem: "local.aegis.app", category: "LCU").error("LCU loopback TLS certificate failed pinned Riot CA verification")
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private struct FlowSession: Decodable {
        struct GameData: Decodable {
            struct Queue: Decodable {
                let id: Int?
                let gameMode: String?
            }
            let gameMode: String?
            let queue: Queue?
        }
        let gameData: GameData?
    }

    private struct RawChampSelect: Decodable {
        struct Member: Decodable {
            let cellId: Int
            let championId: Int
            let championPickIntent: Int?
        }
        struct BenchEntry: Decodable {
            let championId: Int
        }
        struct TimerInfo: Decodable {
            let adjustedTimeLeftInPhase: Int?
        }
        let localPlayerCellId: Int
        let myTeam: [Member]
        let benchEnabled: Bool?
        let benchChampions: [BenchEntry]?
        let timer: TimerInfo?
    }

    private struct ChampSummary: Decodable {
        let id: Int
        let alias: String
    }

    private var connection: Connection?
    private var trust: PinnedLoopbackTrust?
    private var session: URLSession?
    private var fallbackKeysByID: [Int: String] = [:]

    deinit { session?.invalidateAndCancel() }

    private func ensureSession() -> (Connection, URLSession)? {
        guard let discovered = Connection.discover() else {
            resetConnection()
            return nil
        }
        if discovered != connection || session == nil {
            resetConnection()
            let t = PinnedLoopbackTrust(port: discovered.port)
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 1.5
            cfg.timeoutIntervalForResource = 2.5
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.httpShouldSetCookies = false
            cfg.httpCookieStorage = nil
            cfg.urlCredentialStorage = nil
            cfg.urlCache = nil
            cfg.connectionProxyDictionary = [:]
            connection = discovered
            trust = t
            session = URLSession(configuration: cfg, delegate: t, delegateQueue: nil)
        }
        guard let conn = connection, let sess = session else { return nil }
        return (conn, sess)
    }

    private func resetConnection() {
        session?.invalidateAndCancel()
        session = nil
        trust = nil
        connection = nil
        fallbackKeysByID = [:]
    }

    private static func get<T: Decodable>(_ path: String, using transport: (Connection, URLSession), as type: T.Type = T.self) async throws -> T {
        let (conn, sess) = transport
        guard let url = URL(string: "https://127.0.0.1:\(conn.port)\(path)") else {
            throw URLError(.cannotConnectToHost)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let auth = Data("riot:\(conn.token)".utf8).base64EncodedString()
        req.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await sess.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.url?.host == "127.0.0.1", http.url?.port == conn.port else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Polls LCU phase and returns a live `MayhemChampSelectSession` when inside ARAM / ARAM Mayhem Champ Select.
    /// Fetches opening personal Champion Cards (`subset-champion-list`) alongside `benchChampions`,
    /// strictly gates Mayhem stats on confirmed KIWI / queue 2400, and revalidates phase after async reads.
    func pollSession() async -> (inChampSelect: Bool, session: MayhemChampSelectSession?, fallbackKeys: [Int: String]) {
        guard let transport = ensureSession() else { return (false, nil, [:]) }
        do {
            let phase: String = try await Self.get("/lol-gameflow/v1/gameflow-phase", using: transport)
            guard phase == "ChampSelect" else { return (false, nil, [:]) }

            if fallbackKeysByID.isEmpty,
               let summaries: [ChampSummary] = try? await Self.get("/lol-game-data/assets/v1/champion-summary.json", using: transport) {
                var map: [Int: String] = [:]
                for item in summaries where item.id > 0 {
                    map[item.id] = MayhemCatalogDecoder.normalizeChampionKey(item.alias)
                }
                guard session === transport.1, !Task.isCancelled else { return (false, nil, [:]) }
                fallbackKeysByID = map
            }

            async let flowReq: FlowSession? = try? Self.get("/lol-gameflow/v1/session", using: transport, as: FlowSession.self)
            async let rawReq: RawChampSelect = Self.get("/lol-champ-select/v1/session", using: transport)
            async let personalCardsReq: [Int]? = try? Self.get("/lol-lobby-team-builder/champ-select/v1/subset-champion-list", using: transport, as: [Int].self)
            let (flow, raw, personalCards) = try await (flowReq, rawReq, personalCardsReq)

            // Revalidate phase after async reads so leaving Champ Select mid-poll never publishes stale state.
            let phaseAfter: String? = try? await Self.get("/lol-gameflow/v1/gameflow-phase", using: transport)
            guard phaseAfter == "ChampSelect", session === transport.1, !Task.isCancelled else { return (false, nil, [:]) }

            let mode = (flow?.gameData?.queue?.gameMode ?? flow?.gameData?.gameMode ?? "").uppercased()
            let queueID = flow?.gameData?.queue?.id
            let isMayhemQueue = (mode == "KIWI" || queueID == 2400)
            let isClassicARAM = (mode == "ARAM" || queueID == 450)
            guard isMayhemQueue || isClassicARAM else { return (true, nil, [:]) }

            let localMember = raw.myTeam.first { $0.cellId == raw.localPlayerCellId }
            let localID = (localMember?.championId ?? 0) > 0
                ? (localMember?.championId ?? 0)
                : (localMember?.championPickIntent ?? 0)
            let allies = raw.myTeam
                .filter { $0.cellId != raw.localPlayerCellId }
                .map { $0.championId > 0 ? $0.championId : ($0.championPickIntent ?? 0) }
                .filter { $0 > 0 }
            let bench = (raw.benchChampions ?? []).map(\.championId).filter { $0 > 0 }
            let openingCards = (personalCards ?? []).filter { $0 > 0 }
            let seconds = raw.timer?.adjustedTimeLeftInPhase.map { max(0, $0 / 1000) }
            let queueLabel = isMayhemQueue ? "ARAM Mayhem" : "ARAM"

            return (true, MayhemChampSelectSession(
                localChampionID: localID,
                allyChampionIDs: allies,
                benchChampionIDs: bench,
                personalCardIDs: openingCards,
                timeLeftSeconds: seconds,
                queueLabel: queueLabel,
                isMayhemQueue: isMayhemQueue
            ), fallbackKeysByID)
        } catch {
            return (false, nil, [:])
        }
    }
}
