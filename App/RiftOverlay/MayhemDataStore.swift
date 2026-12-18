import Foundation
import Combine
import MayhemLiveCore

@MainActor final class MayhemDataStore: ObservableObject {
    @Published var catalog = MayhemCatalog()
    @Published var status = "Loading game mechanics…"
    @Published var loaded = false
    @Published var revision = 0
    @Published var augmentIcons: [MayhemAugmentIcon] = []
    @Published private(set) var fallbackCatalogLabel: String?
    typealias Fetch = @Sendable (String) async throws -> Data
    private let fetchData: Fetch
    private var loadGeneration = UUID()
    private var catalogGeneration = UUID()
    private(set) var lastCurrentPatchCheck = Date.distantPast
    private var unnamedAugmentCount = 0
    private var detailedChampions = Set<String>()
    private var attemptedKits = Set<String>()
    private var spellIDsByChampion: [String: [String]] = [:]
    private var lastScalingAttempt: [String: Date] = [:]
    private var championFiles: [String: String] = [:]
    private var championKeysByID: [Int: String] = [:]

    init(fetch: @escaping Fetch = { try await MayhemDataStore.fetch($0) }) {
        fetchData = fetch
    }

    /// Data Dragon's case-sensitive ID, e.g. MonkeyKing for Wukong.
    func canonicalChampionID(for key: String) -> String? { championFiles[key] }

    /// Normalized champion key for Riot's numeric champion ID (used by LCU champ select).
    func championKey(forNumericID id: Int) -> String? { championKeysByID[id] }

    /// Numeric champion ID for a normalized champion key.
    func numericChampionID(forKey key: String) -> Int? {
        let normalized = MayhemCatalogDecoder.normalizeChampionKey(key)
        return championKeysByID.first(where: { $0.value == normalized })?.key
    }

    private func advertisedPatches() async throws -> [String] {
        let bytes = try await fetchData("https://ddragon.leagueoflegends.com/api/versions.json")
        return try Self.candidatePatches(JSONDecoder().decode([String].self, from: bytes))
    }

    /// A menu-bar process can outlive a game patch. Check at match boundaries
    /// before combining previously downloaded mechanics with a new item guide.
    func refreshForMatch() async {
        guard !Task.isCancelled else { return }
        guard loaded, let current = catalog.patch else { await load(); return }
        let generation = UUID()
        loadGeneration = generation
        markPatchCheckPending()
        do {
            let candidates = try await advertisedPatches()
            guard generation == loadGeneration, !Task.isCancelled else { return }
            if current != candidates.first {
                await load(knownPatches: candidates, keepingAdvertisedFallback: candidates.dropFirst().contains(current))
            } else {
                fallbackCatalogLabel = nil
                lastCurrentPatchCheck = Date()
                status = catalogStatus
            }
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            fallbackCatalogLabel = "Catalog \(Self.family(current)) · patch check unavailable"
            status = "Using catalog \(current). Could not check the current patch for this match."
        }
    }

    private var checkingPatchLabel: String? {
        catalog.patch.map { "Catalog \(Self.family($0)) · checking patch" }
    }

    var isPendingNextPatch: Bool { fallbackCatalogLabel?.hasSuffix(" pending") == true }

    var allowsPatchMatchedStats: Bool {
        fallbackCatalogLabel == nil || fallbackCatalogLabel == checkingPatchLabel || isPendingNextPatch
    }

    func markPatchCheckPending() {
        guard fallbackCatalogLabel == nil else { return }
        fallbackCatalogLabel = checkingPatchLabel
    }

    private var catalogStatus: String {
        var message = "Catalog \(catalog.patch ?? "unknown") · \(catalog.items.values.filter(\.purchasable).count) shop items · \(catalog.augments.count) augments"
        if unnamedAugmentCount > 0 { message += " · \(unnamedAugmentCount) unnamed source augment(s) excluded" }
        if let fallbackCatalogLabel { message += " · \(fallbackCatalogLabel) · running patch unverified" }
        return message
    }

    func load() async { await load(knownPatches: nil, keepingAdvertisedFallback: false) }

    private func resetEnrichment() {
        catalogGeneration = UUID()
        detailedChampions = []; attemptedKits = []; spellIDsByChampion = [:]; lastScalingAttempt = [:]
    }

    private func load(knownPatches: [String]?, keepingAdvertisedFallback: Bool) async {
        guard !Task.isCancelled else { return }
        let generation = UUID()
        loadGeneration = generation
        if keepingAdvertisedFallback, let current = catalog.patch, let latest = knownPatches?.first {
            fallbackCatalogLabel = "Catalog \(Self.family(current)) · \(Self.family(latest)) pending"
            status = catalogStatus
        } else {
            loaded = false; catalog = MayhemCatalog(); augmentIcons = []; fallbackCatalogLabel = nil
            championFiles = [:]; championKeysByID = [:]; unnamedAugmentCount = 0; resetEnrichment()
            status = "Loading current game and Mayhem shop data…"
        }
        do {
            let candidates: [String]
            if let knownPatches { candidates = knownPatches }
            else { candidates = try await advertisedPatches() }
            for (index, patch) in candidates.enumerated() {
                guard loadGeneration == generation, !Task.isCancelled else { return }
                // This exact, coherent bundle is already installed in memory.
                if keepingAdvertisedFallback, patch == catalog.patch { return }
                if index > 0 { status = "Current Mayhem data is incomplete; checking coherent catalog \(patch)…" }
                do {
                    let bundle = try await Self.bundle(patch: patch, fetch: fetchData)
                    guard loadGeneration == generation, !Task.isCancelled else { return }
                    let fallback = index == 0 ? nil : "Catalog \(Self.family(patch)) · \(Self.family(candidates[0])) pending"
                    // Publish only after every source for this one patch family
                    // has decoded. Never mix a new item catalog with older effects.
                    resetEnrichment()
                    catalog = bundle.catalog; augmentIcons = bundle.icons
                    championFiles = bundle.championFiles; championKeysByID = bundle.championKeysByID
                    fallbackCatalogLabel = fallback
                    unnamedAugmentCount = bundle.unnamedAugmentCount
                    if index == 0 { lastCurrentPatchCheck = Date() }
                    revision += 1; loaded = true
                    status = catalogStatus
                    return
                } catch is CancellationError { return }
                catch { continue }
            }
            throw URLError(.cannotParseResponse)
        } catch {
            guard loadGeneration == generation, !Task.isCancelled else { return }
            status = "Game data unavailable. Retry when connected; no invented item or augment facts."
        }
    }

    private struct Bundle: Sendable {
        let catalog: MayhemCatalog
        let icons: [MayhemAugmentIcon]
        let championFiles: [String: String]
        let championKeysByID: [Int: String]
        let unnamedAugmentCount: Int
    }

    /// Try the current family, then at most the preceding family advertised by
    /// Riot. Do not silently fall back through arbitrarily old game mechanics.
    nonisolated static func candidatePatches(_ versions: [String]) throws -> [String] {
        func valid(_ patch: String) -> Bool { patch.range(of: #"^\d{1,3}\.\d{1,3}\.\d{1,3}$"#, options: .regularExpression) != nil }
        guard versions.count <= 2_000, let current = versions.first, valid(current) else { throw URLError(.cannotParseResponse) }
        if let previous = versions.dropFirst().first(where: { valid($0) && family($0) != family(current) }) {
            return [current, previous]
        }
        return [current]
    }

    private nonisolated static func family(_ patch: String) -> String { patch.split(separator: ".").prefix(2).joined(separator: ".") }

    private nonisolated static func bundle(patch: String, fetch: Fetch) async throws -> Bundle {
        let base = "https://ddragon.leagueoflegends.com/cdn/\(patch)/data/en_US/"
        let assetPatch = family(patch)
        let assetBase = "https://raw.communitydragon.org/\(assetPatch)/game/"
        async let itemData = fetch(base + "item.json")
        async let championData = fetch(base + "champion.json")
        async let augmentData = fetch(assetBase + "maps/modespecificdata/kiwi.bin.json")
        async let stringData = fetch(assetBase + "en_us/data/menu/en_us/lol.stringtable.json")
        async let mapData = fetch(assetBase + "data/maps/shipping/map12/map12.bin.json")
        async let shopData = fetch(assetBase + "items.cdtb.bin.json")
        let (items, champions, augments, strings, map, shop) = try await (itemData, championData, augmentData, stringData, mapData, shopData)
        try Task.checkCancellation()
        guard (try JSONSerialization.jsonObject(with: items) as? [String: Any])?["version"] as? String == patch,
              (try JSONSerialization.jsonObject(with: champions) as? [String: Any])?["version"] as? String == patch else {
            throw URLError(.cannotParseResponse)
        }
        let completeAugments = try MayhemCatalogDecoder.kiwiAugments(gameData: augments, strings: strings)
        let completeIcons = try MayhemAugmentIconCatalog.decode(kiwiData: augments, patch: assetPatch)
        guard Set(completeAugments.keys) == Set(completeIcons.map(\.id)),
              completeAugments.values.allSatisfy({ !$0.effect.isEmpty }) else { throw URLError(.cannotParseResponse) }
        // Some enabled game records intentionally localize to whitespace (for
        // example KIWI 3176 in 16.22). They cannot be named or recognized safely.
        // Missing localization keys still fail the complete ID-set check above.
        let resolvedAugments = completeAugments.filter { !$0.value.name.isEmpty }
        guard !resolvedAugments.isEmpty else { throw URLError(.cannotParseResponse) }
        let icons = completeIcons.filter { resolvedAugments[$0.id] != nil }
        let unnamedCount = completeAugments.count - resolvedAugments.count
        let shopItems = try MayhemCatalogDecoder.applyingKiwiShop(items: MayhemCatalogDecoder.items(from: items), mapData: map, itemData: shop)
        guard shopItems.values.contains(where: { $0.purchasable && $0.isMayhemShopVerified }) else { throw URLError(.cannotParseResponse) }
        let championObject = (try JSONSerialization.jsonObject(with: champions) as? [String: Any])?["data"] as? [String: [String: Any]] ?? [:]
        var files: [String: String] = [:]
        var keysByID: [Int: String] = [:]
        for (key, entry) in championObject {
            let normalized = MayhemCatalogDecoder.normalizeChampionKey(key)
            guard files[normalized] == nil, key.range(of: #"^[A-Za-z0-9]{1,100}$"#, options: .regularExpression) != nil else { throw URLError(.cannotParseResponse) }
            files[normalized] = key
            if let rawID = entry["key"] as? String, let numericID = Int(rawID), numericID > 0 {
                keysByID[numericID] = normalized
            } else if let numericID = entry["key"] as? Int, numericID > 0 {
                keysByID[numericID] = normalized
            }
        }
        let exclusion = unnamedCount == 0 ? "" : " \(unnamedCount) unnamed enabled source augment(s) excluded."
        let catalog = MayhemCatalog(items: shopItems, augments: resolvedAugments,
            champions: try MayhemCatalogDecoder.champions(from: champions), patch: patch,
            source: "Game catalog \(patch) with Mayhem assets for \(assetPatch). Running match patch is unverified." + exclusion)
        return Bundle(catalog: catalog, icons: icons, championFiles: files, championKeysByID: keysByID, unnamedAugmentCount: unnamedCount)
    }

    func enrichChampions(_ keys: [String], playerKey: String? = nil) async {
        guard loaded, let patch = catalog.patch else { return }
        let generation = catalogGeneration
        if let playerKey {
            await enrichKit(playerKey, patch: patch, generation: generation)
            await enrichScalings(playerKey, patch: patch, generation: generation)
        }
        for key in Set(keys).filter({ $0 != playerKey }).sorted() {
            await enrichKit(key, patch: patch, generation: generation)
        }
    }

    func isAwaitingFirstKit(_ key: String) -> Bool {
        championFiles[key] != nil && !attemptedKits.contains(key)
    }

    private func enrichKit(_ key: String, patch: String, generation: UUID) async {
        guard catalogGeneration == generation, loaded, let file = championFiles[key],
              !detailedChampions.contains(key) else { return }
        detailedChampions.insert(key)
        defer { if catalogGeneration == generation { attemptedKits.insert(key) } }
        do {
            let data = try await fetchData("https://ddragon.leagueoflegends.com/cdn/\(patch)/data/en_US/champion/\(file).json")
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["version"] as? String == patch,
                  let values = object["data"] as? [String: [String: Any]], let entry = values[file],
                  var champion = catalog.champions[key], catalog.patch == patch,
                  catalogGeneration == generation, loaded else { return }
            var facts: [String] = []
            if let passive = entry["passive"] as? [String: Any], let description = passive["description"] as? String {
                facts.append("Passive: " + Self.plain(description))
            }
            let spells = Array((entry["spells"] as? [[String: Any]] ?? []).prefix(4))
            MayhemCatalogDecoder.applyUltimate(from: spells, to: &champion)
            MayhemCatalogDecoder.applyBasicAbilities(from: spells, to: &champion)
            let spellIDs = spells.compactMap { $0["id"] as? String }
            if spellIDs.count == 4 { spellIDsByChampion[key] = spellIDs }
            for spell in spells {
                if let description = spell["description"] as? String {
                    facts.append((spell["name"] as? String ?? "Ability") + ": " + Self.plain(description))
                }
            }
            champion.effect = facts.joined(separator: "\n")
            catalog.champions[key] = champion
            revision += 1
        } catch {
            guard catalogGeneration == generation else { return }
            detailedChampions.remove(key)
        }
    }

    private func enrichScalings(_ playerKey: String, patch: String, generation: UUID) async {
        guard catalogGeneration == generation, loaded, let file = championFiles[playerKey],
              let spellIDs = spellIDsByChampion[playerKey], catalog.champions[playerKey]?.spellScalings == nil,
              Date().timeIntervalSince(lastScalingAttempt[playerKey] ?? .distantPast) > 300 else { return }
        lastScalingAttempt[playerKey] = Date()
        let character = file.lowercased()
        let base = "https://raw.communitydragon.org/" + Self.family(patch) + "/game/data/characters/"
        do {
            let data = try await fetchData(base + character + "/" + character + ".bin.json")
            let terms = try MayhemCatalogDecoder.championSpellScalings(gameData: data, spellIDs: spellIDs)
            guard catalogGeneration == generation, loaded, !terms.isEmpty else { return }
            catalog.champions[playerKey]?.spellScalings = terms
            revision += 1
        } catch {
            // Optional source detail. Preserve the base kit and ordered guides.
        }
    }

    static func plain(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func fetch(_ address: String) async throws -> Data {
        guard let url = URL(string: address), url.scheme == "https",
              ["ddragon.leagueoflegends.com", "raw.communitydragon.org"].contains(url.host ?? "") else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 MayhemCoach", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 40_000_000 else { throw URLError(.badServerResponse) }
        return data
    }
}
