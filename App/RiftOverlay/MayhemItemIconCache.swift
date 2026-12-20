import AppKit
import ImageIO
import SwiftUI
import CryptoKit
import MayhemLiveCore

/// Lightweight RAM + disk icon cache for Data Dragon item artwork.
/// Keeps augment and build overlay icons instant (<1ms) with zero AsyncImage flicker.
@MainActor final class MayhemItemIconCache {
    static let shared = MayhemItemIconCache()

    typealias Fetch = @Sendable (URL) async throws -> Data

    private let memory = NSCache<NSString, NSImage>()
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private let diskDirectory: URL
    private let fetchData: Fetch

    init(diskDirectory: URL? = nil, fetch: Fetch? = nil) {
        memory.countLimit = 96
        memory.totalCostLimit = 8 * 1_024 * 1_024
        self.diskDirectory = diskDirectory ?? AegisLocalConfig.current.iconCacheDirectory
        self.fetchData = fetch ?? { try await Self.download($0) }
    }

    /// Release decoded NSImage memory when returning to idle standby; disk copies stay warm.
    func trimMemory() {
        memory.removeAllObjects()
    }

    static func validPatch(_ patch: String?) -> String? {
        guard let patch, !patch.isEmpty, patch.count <= 24,
              patch.range(of: #"^\d{1,3}\.\d{1,3}\.\d{1,3}$"#, options: .regularExpression) != nil else { return nil }
        return patch
    }

    static func iconURL(itemID: Int, patch: String?) -> URL? {
        guard itemID > 0, let patch = validPatch(patch) else { return nil }
        return URL(string: "https://ddragon.leagueoflegends.com/cdn/\(patch)/img/item/\(itemID).png")
    }

    private func cacheKey(itemID: Int, patch: String) -> String { "\(patch)/\(itemID)" }

    private func diskURL(itemID: Int, patch: String) -> URL {
        diskDirectory.appendingPathComponent(patch, isDirectory: true).appendingPathComponent("\(itemID).png")
    }

    /// Synchronous RAM lookup so cached icons paint on frame 1 with no placeholder flash.
    func cachedImage(itemID: Int, patch: String?) -> NSImage? {
        guard itemID > 0, let patch = Self.validPatch(patch) else { return nil }
        return memory.object(forKey: cacheKey(itemID: itemID, patch: patch) as NSString)
    }

    /// The URL includes the versioned asset family. Two cards sharing artwork
    /// share the same download, while an ID reused next patch never aliases it.
    private nonisolated static func augmentKey(_ url: URL) -> String? {
        guard url.absoluteString.utf8.count <= 320, !url.absoluteString.contains("%"),
              MayhemHeldAugmentDetector.validIconURL(url) else { return nil }
        return "aug/" + url.absoluteString
    }

    func cachedAugmentImage(url: URL?) -> NSImage? {
        guard let url, let key = Self.augmentKey(url) else { return nil }
        return memory.object(forKey: key as NSString)
    }

    func augmentImage(url: URL) async -> NSImage? {
        guard let key = Self.augmentKey(url) else { return nil }
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return await load(key: key, fileURL: diskDirectory.appendingPathComponent("augments/\(digest).png"),
                          candidates: [url], retry: false)
    }

    /// Checks memory, then disk, then static public artwork with deduplicated in-flight requests.
    func image(itemID: Int, patch: String?) async -> NSImage? {
        guard itemID > 0, let patch = Self.validPatch(patch),
              let url = Self.iconURL(itemID: itemID, patch: patch) else { return nil }
        let key = cacheKey(itemID: itemID, patch: patch)
        let baseURL = itemID >= 100_000 ? Self.iconURL(itemID: itemID % 10_000, patch: patch) : nil
        return await load(key: key, fileURL: diskURL(itemID: itemID, patch: patch),
                          candidates: [url, baseURL].compactMap { $0 }, retry: true)
    }

    private nonisolated static func diskData(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes + 1), isValidIconData(data) else { return nil }
        return data
    }

    private func load(key: String, fileURL: URL, candidates: [URL], retry: Bool) async -> NSImage? {
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let existing = inFlight[key] {
            guard let data = await existing.value else { return nil }
            return storeInMemory(data: data, key: key)
        }

        let fetch = fetchData
        let task = Task.detached(priority: .utility) { () -> Data? in
            if let data = Self.diskData(fileURL) { return data }
            guard !CommandLine.arguments.contains("--snapshot-preview") else { return nil }
            try? FileManager.default.removeItem(at: fileURL)
            for candidate in candidates {
                let result = retry ? try? await Self.download(candidate, using: fetch) : try? await fetch(candidate)
                guard let data = result, Self.isValidIconData(data) else { continue }
                try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: fileURL, options: .atomic)
                return data
            }
            return nil
        }
        inFlight[key] = task
        let data = await task.value
        inFlight.removeValue(forKey: key)
        guard let data else { return nil }
        return storeInMemory(data: data, key: key)
    }

    /// Snapshot exports are deterministic offline. Only consult the local art cache.
    func warmSnapshot(patch: String, items: [Int], champions: [String]) {
        guard Self.validPatch(patch) != nil else { return }
        for id in items {
            if let data = Self.diskData(diskURL(itemID: id, patch: patch)) {
                _ = storeInMemory(data: data, key: cacheKey(itemID: id, patch: patch))
            }
        }
        for name in champions where Self.championIconURL(canonicalID: name, patch: patch) != nil {
            let url = diskDirectory.appendingPathComponent("champions/\(patch)/\(name).png")
            if let data = Self.diskData(url) {
                _ = storeInMemory(data: data, key: "champ/\(patch)/\(name)")
            }
        }
    }

    private func storeInMemory(data: Data, key: String) -> NSImage? {
        if let hit = memory.object(forKey: key as NSString) { return hit }
        guard let image = NSImage(data: data) else { return nil }
        let rep = image.representations.first
        let pxW = rep?.pixelsWide ?? Int(image.size.width)
        let pxH = rep?.pixelsHigh ?? Int(image.size.height)
        guard pxW >= 16, pxH >= 16 else { return nil }
        // Normalize DPI-scaled PNGs (e.g., Riot 300-DPI 64x64 icons whose NSImage.size reports 15.36pt).
        image.size = NSSize(width: pxW, height: pxH)
        let cost = max(1, pxW * pxH * 4)
        memory.setObject(image, forKey: key as NSString, cost: cost)
        return image
    }

    private nonisolated static let maxBytes = 256 * 1_024

    private nonisolated static func isValidIconData(_ data: Data) -> Bool {
        autoreleasepool {
            guard data.count >= 32, data.count <= maxBytes,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(source) as String? == "public.png", CGImageSourceGetCount(source) == 1,
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = props[kCGImagePropertyPixelWidth] as? Int, (16...512).contains(width),
                  let height = props[kCGImagePropertyPixelHeight] as? Int, (16...512).contains(height),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return false }
            return image.width >= 16 && image.height >= 16
        }
    }

    /// Warms memory + disk cache in the background with bounded concurrency (max 6).
    func prefetch(itemIDs: [Int], patch: String?) {
        guard let patch = Self.validPatch(patch), !itemIDs.isEmpty else { return }
        let unique = Array(Set(itemIDs.filter { $0 > 0 && cachedImage(itemID: $0, patch: patch) == nil })).sorted()
        guard !unique.isEmpty else { return }
        Task(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                var index = 0
                let concurrency = min(6, unique.count)
                for _ in 0..<concurrency {
                    let id = unique[index]; index += 1
                    group.addTask { _ = await self.image(itemID: id, patch: patch) }
                }
                for await _ in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    if index < unique.count {
                        let id = unique[index]; index += 1
                        group.addTask { _ = await self.image(itemID: id, patch: patch) }
                    }
                }
            }
        }
    }

    static func championIconURL(canonicalID: String, patch: String?) -> URL? {
        guard !canonicalID.isEmpty,
              canonicalID.range(of: #"^[A-Za-z0-9]{1,60}$"#, options: .regularExpression) != nil,
              let patch = validPatch(patch) else { return nil }
        return URL(string: "https://ddragon.leagueoflegends.com/cdn/\(patch)/img/champion/\(canonicalID).png")
    }

    func cachedChampionImage(canonicalID: String, patch: String?) -> NSImage? {
        guard !canonicalID.isEmpty, let patch = Self.validPatch(patch) else { return nil }
        return memory.object(forKey: "champ/\(patch)/\(canonicalID)" as NSString)
    }

    func championImage(canonicalID: String, patch: String?) async -> NSImage? {
        guard let patch = Self.validPatch(patch),
              let url = Self.championIconURL(canonicalID: canonicalID, patch: patch) else { return nil }
        let key = "champ/\(patch)/\(canonicalID)"
        let fileURL = diskDirectory.appendingPathComponent("champions/\(patch)/\(canonicalID).png")
        return await load(key: key, fileURL: fileURL, candidates: [url], retry: false)
    }

    private nonisolated static func download(_ url: URL, using fetch: Fetch) async throws -> Data {
        do {
            return try await fetch(url)
        } catch let error as URLError {
            switch error.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
                 .dnsLookupFailed, .notConnectedToInternet, .resourceUnavailable:
                try await Task.sleep(for: .milliseconds(350))
                return try await fetch(url)
            default:
                throw error
            }
        }
    }

    private nonisolated static func download(_ url: URL) async throws -> Data {
        guard (url.scheme == "https" && url.host == "ddragon.leagueoflegends.com") || augmentKey(url) != nil
            else { throw URLError(.badURL) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: MayhemIconRedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 Aegis", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if [408, 429, 500, 502, 503, 504].contains(http.statusCode) { throw URLError(.resourceUnavailable) }
        guard http.statusCode == 200, http.expectedContentLength <= maxBytes else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}

/// Instant item icon view backed by `MayhemItemIconCache`.
struct MayhemCachedItemIcon: View {
    let id: Int
    let name: String
    let patch: String?
    let size: CGFloat
    var cornerRadius: CGFloat = 5
    var cache: MayhemItemIconCache = .shared

    @State private var loaded: (key: String, image: NSImage)?

    private var requestKey: String { "\(patch ?? "")-\(id)" }

    private var activeImage: NSImage? {
        if let loaded, loaded.key == requestKey { return loaded.image }
        return cache.cachedImage(itemID: id, patch: patch)
    }

    var body: some View {
        Group {
            if let img = activeImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Text(monogram)
                    .font(.system(size: max(8, size * 0.31), weight: .bold))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.08))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: requestKey) {
            let key = requestKey
            guard activeImage == nil else { return }
            if let img = await cache.image(itemID: id, patch: patch) {
                guard !Task.isCancelled else { return }
                loaded = (key, img)
            }
        }
    }

    private var monogram: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? String(id % 100) : String(letters).uppercased()
    }
}

/// Instant champion portrait icon view backed by `MayhemItemIconCache`.
struct MayhemCachedChampionIcon: View {
    let canonicalID: String
    let name: String
    let patch: String?
    let size: CGFloat
    var cornerRadius: CGFloat = 6
    var cache: MayhemItemIconCache = .shared

    @State private var loaded: (key: String, image: NSImage)?

    private var requestKey: String { "champ-\(patch ?? "")-\(canonicalID)" }

    private var activeImage: NSImage? {
        if let loaded, loaded.key == requestKey { return loaded.image }
        return cache.cachedChampionImage(canonicalID: canonicalID, patch: patch)
    }

    var body: some View {
        Group {
            if let img = activeImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Text(String(name.prefix(2)).uppercased())
                    .font(.system(size: max(8, size * 0.34), weight: .bold))
                    .foregroundStyle(.white.opacity(0.70))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.08))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: requestKey) {
            let key = requestKey
            guard activeImage == nil else { return }
            if let img = await cache.championImage(canonicalID: canonicalID, patch: patch) {
                guard !Task.isCancelled else { return }
                loaded = (key, img)
            }
        }
    }
}

/// A stable, rarity-coded tile even when a patch has no local icon yet.
struct MayhemCachedAugmentIcon: View {
    let name: String
    let rarity: String?
    let url: URL?
    let size: CGFloat
    var cache: MayhemItemIconCache = .shared
    @State private var loaded: (url: URL, image: NSImage)?

    private var tint: Color {
        switch rarity?.lowercased() {
        case "prismatic": return Color(red: 0.55, green: 0.88, blue: 1)
        case "gold": return goldSoft
        case "silver": return Color(red: 0.77, green: 0.81, blue: 0.89)
        default: return synergyViolet
        }
    }

    private var art: NSImage? {
        if let loaded, loaded.url == url { return loaded.image }
        return cache.cachedAugmentImage(url: url)
    }

    private var emblem: String {
        // Keep the most common chase choices distinguishable even on a
        // cold cache. Color still conveys rarity across every patch.
        switch MayhemAugmentSemantics.resolve(name: name, matching: .caseInsensitive) {
        case .dualWield: return "bolt.horizontal.fill"
        case .scopierWeapons, .scopedWeapons, .scopiestWeapons: return "scope"
        case .tapDancer: return "figure.walk"
        case .bluntForce: return "burst.fill"
        case .steelYourHeart: return "heart.fill"
        case .titansResolve: return "shield.fill"
        case .tankEngine: return "gearshape.fill"
        case .backToBasics: return "arrow.counterclockwise"
        case .heavyHitter: return "flame.fill"
        case .bladeWaltz: return "tornado"
        case .goredrink: return "drop.fill"
        case .bees: return "hexagon.fill"
        case .typhoon: return "wind"
        case .etherealWeapon: return "wand.and.stars"
        default: break
        }
        switch rarity?.lowercased() {
        case "prismatic": return "sparkles"
        case "gold": return "star.fill"
        case "silver": return "diamond.fill"
        default: return "hexagon.fill"
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.11))
            if let art {
                Image(nsImage: art).resizable().interpolation(.high).scaledToFit().padding(1)
            } else {
                Image(systemName: emblem).font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(tint.opacity(0.66), lineWidth: 1))
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .task(id: url) {
            guard let url, art == nil, let image = await cache.augmentImage(url: url), !Task.isCancelled else { return }
            loaded = (url, image)
        }
    }
}
