import RiftCore
import Foundation

/// The public English KR Mayhem guide loads these pages when a reader selects
/// a champion and scrolls. The guide lists partners in display order; it does
/// not expose a pair sample size or establish that the pairs are champion-specific.
public struct MayhemPairingGuide: Sendable, Equatable {
    public static let rarities: Set<String> = ["Silver", "Gold", "Prismatic"]
    public static let championGrades = ["OP", "S", "A", "B", "C", "D", "F"]

    public struct Card: Decodable, Sendable, Equatable {
        public let id: Int
        public let name: String

        enum CodingKeys: String, CodingKey { case id = "augmentId", name }

        var isValid: Bool {
            id > 0 && name.utf8.count <= 200 && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        }
    }

    public struct Row: Sendable, Equatable {
        public static let minimumReliableChampionPicks = 25

        public let card: Card
        public let partners: [Card]
        public let championPicks: Int?
        public let championWinRate: Double?
        public let championTier: String?
        public let overallTier: String?
        public let rarity: String?

        /// Champion-specific tier only when backed by sufficient sample count (or unspecified in synthetic tests).
        public var reliableChampionTier: String? {
            guard let championTier else { return nil }
            if let championPicks, championPicks < Self.minimumReliableChampionPicks { return nil }
            return championTier
        }

        public init(card: Card, partners: [Card], championPicks: Int? = nil, championTier: String? = nil,
             overallTier: String? = nil, rarity: String? = nil, championWinRate: Double? = nil) {
            self.card = card
            self.partners = partners
            self.championPicks = championPicks
            self.championWinRate = championWinRate.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil }
            self.championTier = championTier
            self.overallTier = overallTier
            self.rarity = rarity
        }
    }

    public let patch: String
    public let rows: [Int: Row]

    private struct Envelope: Decodable {
        let success: Bool
        let statusCode: Int
        let response: Page
    }

    private struct Page: Decodable {
        let patch: String
        let hasMore: Bool
        let nextCursor: String?
        let items: [Item]
    }

    private struct Item: Decodable {
        struct PublishedLabel: Decodable {
            let value: String?

            init(from decoder: Decoder) throws {
                value = try? decoder.singleValueContainer().decode(String.self)
            }
        }

        struct Champion: Decodable {
            let championKey: String
            let isSelected: Bool
        }

        let augmentId: Int
        let name: String
        let mode: String
        let games: Int?
        let winRate: Double?
        let championTier: PublishedLabel?
        let tier: PublishedLabel?
        let rarity: PublishedLabel?
        let bestChampions: [Champion]
        let bestAugments: [Card]
    }

    public static func fetch(championID: String, loadPage: (URL) async throws -> Data) async throws -> Self {
        guard championID.range(of: #"\A[A-Za-z0-9]{1,100}\z"#, options: .regularExpression) != nil else {
            throw URLError(.badURL)
        }
        var cursor: String?
        var cursors = Set<String>()
        var seenIDs = Set<Int>()
        var rows = [Int: Row]()
        var patch: String?
        var confirmedChampion = false
        for _ in 0..<8 {
            try Task.checkCancellation()
            var address = URLComponents(string: "\(PublicOrigins.pairings)/kr/api/augment-guides/aram-mayhem")!
            var query = [URLQueryItem(name: "lang", value: "en"), URLQueryItem(name: "limit", value: "50"),
                         URLQueryItem(name: "mode", value: "Aram"), URLQueryItem(name: "championKey", value: championID)]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            address.queryItems = query
            guard let url = address.url else { throw URLError(.badURL) }
            let data: Data
            do {
                data = try await loadPage(url)
            } catch let error as URLError where error.code == .timedOut || error.code == .networkConnectionLost {
                try Task.checkCancellation()
                data = try await loadPage(url)
            }
            try Task.checkCancellation()
            guard data.count <= 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            let page = envelope.response
            guard envelope.success, envelope.statusCode == 200, page.items.count <= 50,
                  page.patch.range(of: #"\A[0-9]{1,3}\.[0-9]{1,3}(?:\.[0-9]{1,3})?\z"#, options: .regularExpression) != nil,
                  patch == nil || patch == page.patch else { throw URLError(.cannotParseResponse) }
            patch = page.patch
            for item in page.items {
                let card = Card(id: item.augmentId, name: item.name)
                guard item.mode == "Aram", seenIDs.insert(card.id).inserted else { throw URLError(.cannotParseResponse) }
                for selected in item.bestChampions where selected.isSelected {
                    guard selected.championKey == championID else { throw URLError(.cannotParseResponse) }
                    confirmedChampion = true
                }
                guard card.isValid else { continue }
                let partners = Array(item.bestAugments.prefix(10))
                // The public guide renders an absent or zero games field as a dash.
                let count = item.games.flatMap { $0 > 0 ? $0 : nil }
                let grade = item.championTier?.value.flatMap { Self.championGrades.contains($0) ? $0 : nil }
                let overall = item.tier?.value.flatMap { Self.championGrades.contains($0) ? $0 : nil }
                let rarity = item.rarity?.value.flatMap { Self.rarities.contains($0) ? $0 : nil }
                guard partners.allSatisfy({ $0.isValid && $0.id != card.id }),
                      Set(partners.map(\.id)).count == partners.count,
                      !partners.isEmpty || count != nil || grade != nil || overall != nil else { continue }
                rows[card.id] = Row(card: card, partners: partners, championPicks: count,
                                    championTier: grade, overallTier: overall, rarity: rarity, championWinRate: item.winRate)
            }
            if !page.hasMore {
                // A champion outside a card's displayed top champions may have
                // no selected marker on that row. A full guide confirms the
                // selector elsewhere and rejects an accidental global response.
                guard confirmedChampion, !rows.isEmpty else { throw URLError(.cannotParseResponse) }
                return Self(patch: page.patch, rows: rows)
            }
            guard !page.items.isEmpty, let next = page.nextCursor,
                  next.range(of: #"\A[0-9]{1,12}\z"#, options: .regularExpression) != nil,
                  cursors.insert(next).inserted else { throw URLError(.cannotParseResponse) }
            cursor = next
        }
        throw URLError(.dataLengthExceedsMaximum)
    }
}
