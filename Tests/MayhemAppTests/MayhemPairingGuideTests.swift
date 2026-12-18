import RiftCore
import Foundation
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemPairingGuideTests {
    private func row(_ id: Int, name: String, selected: String? = nil, count: Int? = nil,
                     partners: [[String: Any]] = []) -> [String: Any] {
        var record: [String: Any] = [
            "augmentId": id, "name": name, "mode": "Aram", "bestAugments": partners,
            "bestChampions": selected.map { [["championKey": $0, "isSelected": true]] } ?? []
        ]
        if let count { record["games"] = count }
        return record
    }

    private func page(_ items: [[String: Any]], patch: String = "16.23", next: String? = nil) throws -> Data {
        var page: [String: Any] = ["items": items, "patch": patch, "hasMore": next != nil]
        if let next { page["nextCursor"] = next }
        return try JSONSerialization.data(withJSONObject: ["success": true, "statusCode": 200, "response": page])
    }

    @Test func readsPastFirstPageAndPreservesDisplayOrderAndIndividualCounts() async throws {
        let partners: [[String: Any]] = [["augmentId": 10, "name": "First"], ["augmentId": 1077, "name": "Soul Siphon"]]
        let initial = try page([row(1, name: "Other", selected: "Draven", count: 5)], next: "314")
        let later = try page([row(1328, name: "Critical Rhythm", count: 817, partners: partners),
                              row(1170, name: "Scoped Weapons", partners: partners),
                              row(3262, name: "Slime Time", count: 0, partners: partners)])
        var requests = [URL]()
        let result = try await MayhemPairingGuide.fetch(championID: "Draven") { url in
            requests.append(url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            #expect(url.scheme == "https" && url.host == URL(string: PublicOrigins.pairings)?.host)
            #expect(Set(query.map(\.name)).subtracting(["lang", "limit", "mode", "championKey", "cursor"]).isEmpty)
            #expect(query.contains(URLQueryItem(name: "championKey", value: "Draven")))
            if query.contains(URLQueryItem(name: "cursor", value: "314")) { return later }
            return initial
        }
        #expect(requests.count == 2)
        #expect(result.patch == "16.23")
        #expect(result.rows[1328]?.partners.map(\.id) == [10, 1077])
        #expect(result.rows[1328]?.championPicks == 817)
        #expect(result.rows[1]?.championPicks == 5)
        #expect(result.rows[1170]?.championPicks == nil)
        #expect(result.rows[3262]?.championPicks == nil)
    }

    @Test(arguments: [URLError.Code.timedOut, .networkConnectionLost])
    func retriesOnlyTheInterruptedPageOnce(code: URLError.Code) async throws {
        let first = try page([row(1, name: "First", selected: "Draven", count: 2)], next: "314")
        let second = try page([row(2, name: "Second", count: 3)])
        var requests = [URL]()
        let result = try await MayhemPairingGuide.fetch(championID: "Draven") { url in
            requests.append(url)
            switch requests.count {
            case 1: return first
            case 2: throw URLError(code)
            default: return second
            }
        }
        try #require(requests.count == 3)
        #expect(requests[0] != requests[1])
        #expect(requests[1] == requests[2])
        #expect(Set(result.rows.keys) == [1, 2])
    }

    @Test(arguments: [URLError.Code.timedOut, .networkConnectionLost, .badServerResponse, .userAuthenticationRequired, .cancelled])
    func persistentTransportAndHardFailuresAreBounded(code: URLError.Code) async {
        var requests = 0
        await #expect(throws: URLError(code)) {
            _ = try await MayhemPairingGuide.fetch(championID: "Draven") { _ in
                requests += 1
                throw URLError(code)
            }
        }
        let retryable = code == .timedOut || code == .networkConnectionLost
        #expect(requests == (retryable ? 2 : 1))
    }

    @Test func cancelledFetchNeverRetriesEvenIfTransportReportsATimeout() async {
        let attempts = await Task {
            var requests = 0
            await #expect(throws: CancellationError.self) {
                _ = try await MayhemPairingGuide.fetch(championID: "Draven") { _ in
                    requests += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw URLError(.timedOut)
                }
            }
            return requests
        }.value
        #expect(attempts == 1)
    }

    @Test func mixedOrIncompleteResponsesCannotPublishAPartialGuide() async throws {
        let first = try page([row(1, name: "First card", selected: "Draven", count: 17)], next: "100")
        let invalid = [
            try page([row(2, name: "Second card", count: 10)], patch: "16.24"),
            try page([row(2, name: "Second card", selected: "TwistedFate", count: 5)]),
            try page([row(2, name: "Second card", count: 10)], next: "100"),
            try page([row(1, name: "Repeated card", count: 10)])
        ]
        for second in invalid {
            var pageIndex = 0
            await #expect(throws: URLError.self) {
                _ = try await MayhemPairingGuide.fetch(championID: "Draven") { _ in
                    pageIndex += 1
                    return pageIndex == 1 ? first : second
                }
            }
            #expect(pageIndex == 2)
        }
        let generic = try page([row(1, name: "Unfiltered result", count: 100)])
        await #expect(throws: URLError.self) {
            _ = try await MayhemPairingGuide.fetch(championID: "Draven") { _ in generic }
        }
        await #expect(throws: URLError.self) {
            _ = try await MayhemPairingGuide.fetch(championID: "private#NA1") { _ in
                Issue.record("Invalid champion selector must not be sent")
                return generic
            }
        }
    }

    @Test func onlyPublishedRarityLabelsSupportComparingChampionPickCounts() async throws {
        let labels: [Any] = ["Silver", "Gold", "Prismatic", "Legendary", NSNull(), 4]
        let rows = labels.enumerated().map { index, label in
            var card = row(index + 1, name: "Card \(index)", selected: "Senna", count: 50)
            card["rarity"] = label
            return card
        }
        let json = try page(rows)
        let guide = try await MayhemPairingGuide.fetch(championID: "Senna") { _ in json }
        #expect((1...6).map { guide.rows[$0]?.rarity } == ["Silver", "Gold", "Prismatic", nil, nil, nil])
    }

    @Test func championWinRateKeepsValidPercentagesAndIgnoresInvalidOrMissingValues() async throws {
        let rates: [Double?] = [76.7, 0, 100, -0.1, 100.1, nil]
        let response = try page(rates.enumerated().map { index, rate in
            var item = row(index + 1, name: "Card \(index)", selected: "Kayle", count: 60)
            item["winRate"] = rate
            return item
        })
        let guide = try await MayhemPairingGuide.fetch(championID: "Kayle") { _ in response }
        #expect(guide.rows.count == rates.count)
        #expect((1...6).map { guide.rows[$0]?.championWinRate } == [76.7, 0, 100, nil, nil, nil])
    }

    @Test func onlyPublishedChampionGradesAreUsed() async throws {
        let grades = ["OP", "S", "A", "B", "C", "D", "F"]
        var items = grades.enumerated().map { index, grade in
            var item = row(index + 1, name: "Graded \(index)", selected: "Draven")
            item["championTier"] = grade
            item["tier"] = "S"
            return item
        }
        let missingOrUnrecognized: [Any?] = [nil, NSNull(), "None", "", "SS", 95, ["grade": "A"]]
        for (index, value) in missingOrUnrecognized.enumerated() {
            var item = row(20 + index, name: "Ungraded \(index)", count: 9)
            item["championTier"] = value
            item["tier"] = "OP"
            item["score"] = 95
            item["winRate"] = 0.71
            items.append(item)
        }
        let response = try page(items)
        let guide = try await MayhemPairingGuide.fetch(championID: "Draven") { _ in response }
        for (index, grade) in grades.enumerated() {
            #expect(guide.rows[index + 1]?.championTier == grade)
        }
        for index in missingOrUnrecognized.indices {
            #expect(guide.rows[20 + index]?.championPicks == 9)
            #expect(guide.rows[20 + index]?.championTier == nil)
        }
    }
}
