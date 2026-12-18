import Combine
import Foundation
import MayhemDomainCore
import MayhemLiveCore
import RiftCore

/// Publish only successful report mutations, preserving the order of the UI update.
@MainActor final class ARAMTierReports: ObservableObject {
    typealias ReportError = ARAMTierReportStore.ReportError
    static let reportURL = URL(string: "\(PublicOrigins.report)/?desktop=1&category=broadcast&table=dailyVerticalReport")!
    static let tierURL = URL(string: "\(PublicOrigins.report)/tier-list")!

    @Published private(set) var revision = 0
    private let store: ARAMTierReportStore

    init(fileURL: URL = AegisLocalConfig.current.tierReportsFile) {
        store = ARAMTierReportStore(fileURL: fileURL)
    }

    func refreshPublisherReport() {
        store.refreshPublisherReport()
        revision += 1
    }

    func publisherSummary(catalog: MayhemCatalog) -> String? { store.publisherSummary(catalog: catalog) }

    func row(for id: Int, championKey: String?, catalog: MayhemCatalog) -> ARAMTierEvidence? {
        store.row(for: id, championKey: championKey, catalog: catalog)
    }

    func savedCount(patch: String?, championKey: String?) -> Int {
        store.savedCount(patch: patch, championKey: championKey)
    }

    func remove(patch: String?, championKey: String?) throws {
        if try store.remove(patch: patch, championKey: championKey) { revision += 1 }
    }

    @discardableResult func importTable(text: String, patch: String, championKey: String?, catalog: MayhemCatalog,
                                        aliases: ARAMTierAliases = .init()) throws -> Int {
        let count = try store.importTable(text: text, patch: patch, championKey: championKey, catalog: catalog, aliases: aliases)
        revision += 1
        return count
    }
}

extension ARAMTierAliases {
    static func korean(patch: String) async throws -> Self {
        guard patch.range(of: #"^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$"#, options: .regularExpression) != nil else { throw URLError(.badURL) }
        let family = patch.split(separator: ".").prefix(2).joined(separator: ".")
        async let a = publicFile("https://raw.communitydragon.org/\(family)/plugins/rcp-be-lol-game-data/global/ko_kr/v1/cherry-augments.json")
        async let c = publicFile("https://ddragon.leagueoflegends.com/cdn/\(patch)/data/ko_KR/champion.json")
        let (augmentBytes, championBytes) = try await (a, c)
        struct Card: Decodable { let id: Int; let nameTRA: String }
        struct Champions: Decodable {
            struct Champion: Decodable { let id: String; let name: String }
            let version: String
            let data: [String: Champion]
        }
        let cards = try JSONDecoder().decode([Card].self, from: augmentBytes)
        let roster = try JSONDecoder().decode(Champions.self, from: championBytes)
        guard roster.version == patch else { throw URLError(.cannotParseResponse) }
        var aliases = Self()
        let grouped = Dictionary(grouping: cards, by: \.id)
        for (id, values) in grouped where Set(values.map(\.nameTRA)).count == 1 { aliases.augments[id] = values[0].nameTRA }
        for c in roster.data.values { aliases.champions[MayhemCatalogDecoder.normalizeChampionKey(c.id)] = c.name }
        return aliases
    }
    private static func publicFile(_ uri: String) async throws -> Data {
        guard let url = URL(string: uri) else { throw URLError(.badURL) }
        let (bytes, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200, bytes.count <= 4_000_000 else { throw URLError(.badServerResponse) }
        return bytes
    }
}
