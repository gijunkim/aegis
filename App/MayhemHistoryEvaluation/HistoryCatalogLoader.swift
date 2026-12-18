import Foundation
import CryptoKit
import MayhemLiveCore
import RiftCore

struct HistoryLoadedCatalog {
    let catalog: MayhemCatalog
    let numericChampions: [Int: String]
}
struct HistoryLoadedGuide {
    let spec: HistoryGuideSpec
    let routes: [[Int]]
    let routeSampleCounts: [[Int]: Int]
    init(spec: HistoryGuideSpec, routes: [[Int]], routeSampleCounts: [[Int]: Int] = [:]) {
        self.spec = spec; self.routes = routes; self.routeSampleCounts = routeSampleCounts
    }
}

enum HistoryCatalogLoader {
    static func family(_ value: String) -> String { value.split(separator: ".").prefix(2).joined(separator: ".") }
    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func bounded(_ url: URL, maximum: Int = 40_000_000) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? maximum + 1
        guard size > 0, size <= maximum else { throw HistoryEvaluationError.invalid("Source exceeds size bound: \(url.lastPathComponent)") }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }
    static func load(_ spec: HistoryCatalogSpec, base: URL, evidence: inout [HistoryFileEvidence]) throws -> HistoryLoadedCatalog {
        guard family(spec.patch) == spec.assetPatch, spec.patch.split(separator: ".").count >= 3 else {
            throw HistoryEvaluationError.invalid("Catalog and asset patches differ in manifest (\(spec.patch) / \(spec.assetPatch))")
        }
        func read(_ path: String) throws -> Data {
            let url = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL
            let data = try bounded(url)
            evidence.append(.init(path: url.path, sha256: sha256(data), bytes: data.count, sourceURL: spec.sourceURLs?[path]))
            return data
        }
        let itemData = try read(spec.itemData), championData = try read(spec.championData)
        for data in [itemData, championData] {
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard root?["version"] as? String == spec.patch else { throw HistoryEvaluationError.invalid("Catalog version differs from manifest \(spec.patch)") }
        }
        let items = try MayhemCatalogDecoder.applyingKiwiShop(items: MayhemCatalogDecoder.items(from: itemData),
            mapData: read(spec.mapData), itemData: read(spec.shopData))
        let augments = try MayhemCatalogDecoder.kiwiAugments(gameData: read(spec.kiwiData), strings: read(spec.stringData))
            .filter { !$0.value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var champions = try MayhemCatalogDecoder.champions(from: championData)
        let rawChampions = (try JSONSerialization.jsonObject(with: championData) as? [String: Any])?["data"] as? [String: [String: Any]] ?? [:]
        var numeric: [Int: String] = [:]
        for (file, record) in rawChampions {
            if let id = (record["key"] as? String).flatMap(Int.init) { numeric[id] = MayhemCatalogDecoder.normalizeChampionKey(file) }
        }
        for (rawKey, path) in spec.championDetails ?? [:] {
            let key = MayhemCatalogDecoder.normalizeChampionKey(rawKey), data = try read(path)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], root["version"] as? String == spec.patch,
                  let records = root["data"] as? [String: [String: Any]],
                  let entry = records.first(where: { MayhemCatalogDecoder.normalizeChampionKey($0.key) == key })?.value,
                  var champion = champions[key] else { throw HistoryEvaluationError.invalid("Invalid champion detail \(rawKey) / \(spec.patch)") }
            var facts: [String] = []
            if let passive = entry["passive"] as? [String: Any], let description = passive["description"] as? String { facts.append("Passive: " + plain(description)) }
            let spells = Array((entry["spells"] as? [[String: Any]] ?? []).prefix(4))
            MayhemCatalogDecoder.applyUltimate(from: spells, to: &champion)
            MayhemCatalogDecoder.applyBasicAbilities(from: spells, to: &champion)
            for spell in spells { if let text = spell["description"] as? String { facts.append((spell["name"] as? String ?? "Ability") + ": " + plain(text)) } }
            champion.effect = facts.joined(separator: "\n")
            if let binPath = spec.championBins?[rawKey] {
                let spellIDs = spells.compactMap { $0["id"] as? String }
                guard spellIDs.count == 4 else { throw HistoryEvaluationError.invalid("Four spell IDs required for \(rawKey)") }
                champion.spellScalings = try MayhemCatalogDecoder.championSpellScalings(gameData: read(binPath), spellIDs: spellIDs)
            }
            champions[key] = champion
        }
        return HistoryLoadedCatalog(catalog: .init(items: items, augments: augments, champions: champions,
            patch: spec.patch, source: "Frozen catalog \(spec.patch) and declared assets \(spec.assetPatch). Source hashes recorded."), numericChampions: numeric)
    }
    static func guide(_ spec: HistoryGuideSpec, base: URL, evidence: inout [HistoryFileEvidence]) throws -> HistoryLoadedGuide {
        let url = URL(fileURLWithPath: spec.htmlPath, relativeTo: base).standardizedFileURL
        let data = try bounded(url, maximum: 20_000_000)
        guard let html = String(data: data, encoding: .utf8) else { throw HistoryEvaluationError.invalid("Guide is not UTF-8") }
        let page = try GuideParser.parse(html)
        guard let patch = page.patch, family(patch) == family(spec.patch) else { throw HistoryEvaluationError.invalid("Frozen guide patch missing or differs from manifest: \(spec.championKey)") }
        evidence.append(.init(path: url.path, sha256: sha256(data), bytes: data.count, sourceURL: spec.sourceURL))
        let builds = Array(page.itemBuilds.prefix(50))
        var counts: [[Int]: Int] = [:]
        for build in builds where build.games > 0 { counts[build.items.map(\.id)] = max(counts[build.items.map(\.id)] ?? 0, build.games) }
        return .init(spec: spec, routes: builds.map { $0.items.map(\.id) }.filter { !$0.isEmpty }, routeSampleCounts: counts)
    }
    private static func plain(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
