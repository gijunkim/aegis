import Foundation
import Testing
import RiftCore
import MayhemLiveCore
@testable import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

private let versionsURL = "https://ddragon.leagueoflegends.com/api/versions.json"

private actor CatalogFetchFixture {
    private var data: [String: Data]
    private var requests: [String] = []
    private var holdFirstVersions: Bool
    private var heldVersions: CheckedContinuation<Data, Error>?
    private var heldWaiter: CheckedContinuation<Void, Never>?

    init(_ data: [String: Data], holdFirstVersions: Bool = false) {
        self.data = data; self.holdFirstVersions = holdFirstVersions
    }
    func fetch(_ url: String) async throws -> Data {
        requests.append(url)
        if url == versionsURL, holdFirstVersions {
            holdFirstVersions = false
            return try await withCheckedThrowingContinuation { continuation in
                heldVersions = continuation
                heldWaiter?.resume(); heldWaiter = nil
            }
        }
        guard let value = data[url] else { throw URLError(.fileDoesNotExist) }
        return value
    }
    func replace(_ data: [String: Data]) { self.data = data }
    func holdNextVersions() { holdFirstVersions = true }
    func requested() -> [String] { requests }
    func waitForHeldRequest() async {
        if heldVersions != nil { return }
        await withCheckedContinuation { heldWaiter = $0 }
    }
    func releaseVersions(_ data: Data) { heldVersions?.resume(returning: data); heldVersions = nil }
}

/// Complete miniature catalogs through the production loader and decoders.
/// No game polling, capture, account access, or external network requests.
@MainActor struct MayhemCatalogLoadingTests {
    @Test func rerollUpsideUsesOnlyUnseenSameRarityDrawsWithCurrentCatalogEvidence() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        let ids = Array(4001...4021)
        let rows = Dictionary(uniqueKeysWithValues: ids.map { id in
            (id, MayhemPairingGuide.Row(card: .init(id: id, name: "Card \(id)"), partners: [],
                                         rarity: id == 4019 ? "Gold" : "Silver"))
        })
        var samples: [String: [Double]] = [:]
        for id in ids {
            let delta: Double = id == 4001 ? 0 : (id == 4002 ? -4 : (id == 4003 ? -3 : 1))
            samples[String(id)] = [delta, id == 4020 ? 99 : 200, 50 + delta]
            data.catalog.augments[id] = .init(id: id, name: id == 4021 ? "Reassigned" : "Card \(id)")
        }
        let priors = MayhemMetaPriors(version: 1, patch: "16.23", classCurves: [:], championWR: [:],
            slotTiming: [:], empiricalPairs: [:], championAugments: ["kayle": samples])
        let store = MayhemLiveStore(data: data, metaPriors: priors, fetchPairings: { _ in .init(patch: "16.23", rows: rows) })
        store.context = .init(championKey: "kayle", championName: "Kayle")
        let hand = zip(ids.prefix(3), [0.26, 0.5, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55))
        }
        store.observeOfferedCards(hand, choiceVisible: true, exactTriple: true)
        #expect(store.augmentPresentations[4001]?.suggested == true)
        await store.refreshPairing()?.value
        #expect(store.cachedOfferSnapshot.rerollID == 4002)
        let reroll = store.cachedOfferSnapshot.reroll
        #expect(reroll.cue(for: 4001) == "KEEP" && reroll.cue(for: 4002) == "REROLL +6 EV")
        #expect(reroll.lanes[1].poolSize == 15 && store.cachedOfferSnapshot.rarities[4002] == "Silver")
        #expect(store.augmentPresentations.values.allSatisfy { !$0.suggested })
        store.heldIDs = [4004]
        store.heldConfirmed = true
        store.reanalyze()
        #expect(store.cachedOfferSnapshot.rerollID == nil)
        #expect(store.augmentPresentations[4001]?.suggested == true)
    }

    @Test func liveRatingsUseChampionTotalsAndGateEnchanterFallbackByCatalogRole() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try MayhemLocalMatchStatsTests.fixture(at: directory)
        try Data(#"{"Kayle":{"games":2000,"wins":1110}}"#.utf8)
            .write(to: directory.appendingPathComponent("champions_recent7.json"))
        let stats = try MayhemLocalMatchStats.load(from: directory)
        let reports = ARAMTierReports(fileURL: directory.appendingPathComponent("tiers.json"))
        let wind = MayhemPairingGuide.Row(card: .init(id: 1095, name: "Windspeaker's Blessing"),
            partners: [], championPicks: 10, championTier: "OP", overallTier: "OP", championWinRate: 90)
        let pick = MayhemPairingGuide.Row(card: .init(id: 2, name: "Champion pick"),
            partners: [], championPicks: 1854, championTier: "S", championWinRate: 55)
        for row in [wind, pick] { data.catalog.augments[row.card.id] = .init(id: row.card.id, name: row.card.name) }
        let store = MayhemLiveStore(data: data, tierReports: reports, matchStats: stats, metaPriors: .empty,
            fetchPairings: { _ in .init(patch: "16.23", rows: [wind.card.id: wind, pick.card.id: pick]) })
        store.context = .init(championKey: "kayle", championName: "Kayle")
        await store.refreshPairing()?.value
        #expect(store.aegisRating(for: pick.card.id)?.score == 66)
        #expect(store.aegisRating(for: wind.card.id)?.score == 56)
        data.catalog.champions["kayle"]?.tags.append(.support)
        #expect(store.aegisRating(for: wind.card.id)?.score == 77)
    }

    @Test func matchingPublicTierRefreshesTheSameOfferAndRejectsItsEarlierReview() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        await data.enrichChampions(["kayle"], playerKey: "kayle")
        data.catalog.augments[1] = MayhemAugment(id: 1, name: "First")
        data.catalog.augments[2] = MayhemAugment(id: 2, name: "Second")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reports = ARAMTierReports(fileURL: directory.appendingPathComponent("fixture.json"))
        var inputs: [SubscriptionReviewInput] = []
        var replies: [CheckedContinuation<SubscriptionReview, Never>] = []
        let store = MayhemLiveStore(data: data, tierReports: reports, fetchPairings: { _ in
            let row = MayhemPairingGuide.Row(card: .init(id: 23, name: "Augment 23"), partners: [],
                                               championPicks: 51, championTier: "A")
            return MayhemPairingGuide(patch: "16.23", rows: [23: row])
        }, review: { input, _ in
            inputs.append(input)
            return await withCheckedContinuation { replies.append($0) }
        })
        store.isPreview = true
        store.context = MayhemContext(championKey: "kayle", championName: "Kayle")
        store.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"test","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        store.selectedModel = "test"
        store.augmentOnlyAI = true
        store.automaticAI = true
        for id in [1, 2, 23] { store.toggleOffer(id) }
        for _ in 0..<100 where replies.isEmpty { await Task.yield() }
        try #require(replies.count == 1)
        let lookup = try #require(store.refreshPairing())
        await lookup.value
        for _ in 0..<100 where replies.count < 2 { await Task.yield() }
        try #require(replies.count == 2)
        struct Sent: Decodable { let augmentTiers: [MayhemCardTierComparison] }
        let rows = try inputs.map { try JSONDecoder().decode(Sent.self, from: Data($0.scenarioJSON.utf8)).augmentTiers }
        #expect(rows[0].allSatisfy { $0.pairing == nil && $0.aramMayhem == nil })
        let tier = try #require(rows[1].first(where: { $0.augmentID == 23 })?.pairing)
        #expect(tier.scope == .champion && tier.grade == "A" && tier.patch == "16.23")
        let result = try JSONDecoder().decode(SubscriptionReview.self, from: Data(#"{"summary":"tested","alternatives":[],"itemRoutes":[],"uncertainties":[]}"#.utf8))
        replies[0].resume(returning: result)
        await Task.yield()
        #expect(store.aiReview == nil)
        replies[1].resume(returning: result)
        for _ in 0..<100 where store.aiReview == nil { await Task.yield() }
        #expect(store.aiReview == result)
        store.reanalyze()
        #expect(inputs.count == 2)

        // Explicitly supplied test data, independent of the published champion grade.
        try reports.importTable(text: "Augment\tTier\nAugment 23\tC", patch: "16.23", championKey: nil, catalog: data.catalog)
        for _ in 0..<100 where replies.count < 3 { await Task.yield() }
        try #require(inputs.count == 3 && replies.count == 3)
        let afterImport = try JSONDecoder().decode(Sent.self, from: Data(inputs[2].scenarioJSON.utf8))
        let item = try #require(afterImport.augmentTiers.first { $0.augmentID == 23 })
        #expect(item.pairing?.grade == "A" && item.aramMayhem?.grade == "C")
        #expect(item.aramMayhem?.scope == .overall && item.aramMayhem?.origin == "userImport")
        #expect(item.aramMayhem?.asOf == nil)
        #expect(store.aiReview == nil)
        replies[2].resume(returning: result)
        for _ in 0..<100 where store.aiReview == nil { await Task.yield() }
        store.reanalyze()
        #expect(inputs.count == 3)
    }

    private struct ReviewWire: Decodable {
        struct Scenario: Decodable {
            let context: MayhemContext
            let catalog: MayhemCatalog
            let augmentTiers: [MayhemCardTierComparison]
            let localMatchEvidence: MayhemLocalMatchEvidence?
            let localMatchEvidenceCoverage: String
        }
        let scenario: Scenario
    }

    private func transmitted(_ sample: MayhemContext, analysis: MayhemAnalysis, via store: MayhemLiveStore) throws -> ReviewWire.Scenario {
        let input = try store.reviewInput(for: sample, analysis: analysis)
        return try ReviewRequestFixture.decode(ReviewWire.self, input: input, model: "fixture").scenario
    }

    @Test func subscriptionInputCarriesOnlyCurrentLocalEvidenceAndRetainsGradeSemantics() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshotFolder = folder.appendingPathComponent("aram-match-stats")
        let stats = try MayhemLocalMatchStatsTests.fixture(at: snapshotFolder)
        let fixture = CatalogFetchFixture(try sources())
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        let reports = ARAMTierReports(fileURL: folder.appendingPathComponent("user-tiers.json"))
        let store = MayhemLiveStore(data: data, tierReports: reports, matchStats: stats)
        let heldCard = MayhemAugment(id: 1068, name: "Recursion", effect: "Gain Ability Haste.", evidence: .source)
        data.catalog.augments[heldCard.id] = heldCard
        let sample = MayhemContext(championKey: "kayle", championName: "Kayle", ownedItemIDs: [23],
                                   heldAugmentIDs: [heldCard.id], offeredAugmentIDs: [23], heldSelectionConfirmed: false)
        store.isPreview = true
        store.context = sample
        let local = MayhemCoachEngine.analyze(context: sample, catalog: data.catalog)
        let current = try transmitted(sample, analysis: local, via: store)
        let evidence = try #require(current.localMatchEvidence)
        #expect(current.localMatchEvidenceCoverage == "matchedRows" && evidence.augmentItems.first?.selection == .owned)
        #expect(evidence.window == "recent7" && evidence.championKey == "kayle")
        let match = try #require(evidence.championAugments.first)
        #expect(match.augmentID == 23 && match.games == 456 && match.winRatePercent == 54.2)
        #expect(evidence.championAugments.count == 1 && evidence.augmentPairs.isEmpty)
        #expect(current.context.heldAugmentIDs.isEmpty && current.catalog.augments[heldCard.id] == nil)
        #expect(current.augmentTiers.count == 1 && current.augmentTiers.first?.aramMayhem == nil)
        #expect(store.aramMayhemRating(for: 23) == nil)
        #expect(!store.canAskAI && !store.requestAI())

        let gradeReport = """
        {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
         "startDay":"2026-11-18","endDay":"2026-11-24","publishedAt":"2026-11-24T12:55:31Z",
         "entries":{"23":{"name":"Augment 23","grade":"B","rank":92,"sampleCount":1523}}}
        """
        try Data(gradeReport.utf8).write(to: snapshotFolder.appendingPathComponent("overall-tiers.json"))
        reports.refreshPublisherReport()
        let updated = try transmitted(sample, analysis: local, via: store)
        let published = try #require(updated.augmentTiers.first?.aramMayhem)
        #expect(published.scope == .overall && published.grade == "B" && published.sampleCount == 1523)
        #expect(published.region == "KR" && published.origin == "localPublisherReport")
        #expect(published.asOf == "2026-11-24T12:55:31Z" && published.sourceWindow == "recent7")
        #expect(published.windowStart == "2026-11-18" && published.windowEnd == "2026-11-24")
        #expect(published.patchInTable == nil && published.scopeInTable == nil)
        #expect(store.aramMayhemRating(for: 23)?.value == "B")
        #expect(store.aramMayhemRating(for: 23)?.detail.contains("all champions") == true)

        data.catalog.patch = "16.24.1"
        let nextPatch = try transmitted(sample, analysis: local, via: store)
        #expect(nextPatch.localMatchEvidence == nil && nextPatch.augmentTiers.first?.aramMayhem == nil)
        data.catalog.patch = "16.23.1"
        // If match evidence alone trips the limit, preserve the champion row before dropping item evidence.
        // The source label is local-only. Exercise the size limit on actual game mechanics.
        let effect = try #require(data.catalog.augments[23]?.effect)
        let fullBytes = try store.reviewInput(for: sample, analysis: local).scenarioJSON.utf8.count
        data.catalog.augments[23]?.effect += String(repeating: "x", count: SubscriptionReviewInput.maximumScenarioBytes - fullBytes + 1)
        let trimmed = try transmitted(sample, analysis: local, via: store)
        #expect(trimmed.localMatchEvidenceCoverage == "trimmed")
        #expect(trimmed.localMatchEvidence?.championAugments == evidence.championAugments)
        #expect(trimmed.localMatchEvidence?.augmentItems.isEmpty == true)
        data.catalog.augments[23]?.effect = effect
        // When even that row cannot fit, distinguish omission from an unavailable report.
        let plain = MayhemLiveStore(data: data, tierReports: reports)
        let plainBytes = try plain.reviewInput(for: sample, analysis: local).scenarioJSON.utf8.count
        data.catalog.augments[23]?.effect += String(repeating: "x", count: SubscriptionReviewInput.maximumScenarioBytes - plainBytes - 1)
        let tight = try transmitted(sample, analysis: local, via: store)
        #expect(tight.localMatchEvidence == nil && tight.augmentTiers.count == 1)
        #expect(tight.localMatchEvidenceCoverage == "sizeLimit" && nextPatch.localMatchEvidenceCoverage == "unavailable")
        data.catalog.augments[23]?.effect += "oversized essential facts"
        #expect(throws: SubscriptionAIError.self) { try store.reviewInput(for: sample, analysis: local) }
    }

    private func encoded(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value) }
    func sources() throws -> [String: Data] {
        var result = [versionsURL: try encoded(["16.23.1", "16.22.1", "16.21.1"])]
        for (patch, id) in [("16.23.1", 23), ("16.22.1", 22)] {
            let family = patch.split(separator: ".").prefix(2).joined(separator: ".")
            let dd = "https://ddragon.leagueoflegends.com/cdn/\(patch)/data/en_US/"
            let cd = "https://raw.communitydragon.org/\(family)/game/"
            result[dd + "item.json"] = try encoded(["version": patch, "data": [String(id): [
                "name": "Item \(id)", "description": "Gain ability power.", "gold": ["total": 2500, "purchasable": true],
                "maps": ["12": true], "tags": ["SpellDamage"], "stats": ["FlatMagicDamageMod": 80]]]])
            result[dd + "champion.json"] = try encoded(["version": patch, "data": ["Kayle": ["id": "Kayle", "name": "Kayle", "tags": ["Fighter", "Marksman"]]]])
            result[cd + "maps/modespecificdata/kiwi.bin.json"] = try encoded([
                "pool": ["AugmentList": ["augment"]],
                "augment": ["__type": "AugmentData", "AugmentPlatformId": id, "NameTra": "fixture_name",
                    "AugmentTooltipTra": "fixture_effect", "AugmentSmallIconPath": "assets/ux/kiwi/fixture.tex"]])
            result[cd + "en_us/data/menu/en_us/lol.stringtable.json"] = try encoded(["entries": ["fixture_name": "Augment \(id)", "fixture_effect": "Gain ability power."]])
            result[cd + "data/maps/shipping/map12/map12.bin.json"] = try encoded([
                "Maps/Shipping/Map12/Modes/KIWI": ["itemLists": ["list"]],
                "list": ["__type": "GameModeItemList", "mItems": ["Items/\(id)"]]])
            result[cd + "items.cdtb.bin.json"] = try encoded(["Items/\(id)": ["__type": "ItemData", "mItemDataAvailability": ["mInStore": true]]])
        }
        return result
    }

    @Test func liveChampSelectTakesPriorityWithoutPublishingOrLosingTheManualDraft() async throws {
        var source = try sources()
        source["https://ddragon.leagueoflegends.com/cdn/16.23.1/data/en_US/champion.json"] = try encoded([
            "version": "16.23.1", "data": [
                "Kayle": ["id": "Kayle", "key": "10", "name": "Kayle"],
                "Jinx": ["id": "Jinx", "key": "222", "name": "Jinx"]
            ]
        ])
        let fixture = CatalogFetchFixture(source)
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        try #require(data.loaded)
        data.catalog.patch = nil // Keep portrait requests offline.
        let store = MayhemLiveStore(data: data)
        store.setManualDraft(localKey: "kayle", allyKeys: [], benchKeys: ["jinx"])
        #expect(store.manualDraftAdvice?.currentPick?.championKey == "kayle")
        #expect(store.champSelectSession == nil && store.champSelectAdvice == nil)

        store.champSelectSession = .init(localChampionID: 222, allyChampionIDs: [], benchChampionIDs: [10],
                                         timeLeftSeconds: 23, queueLabel: "ARAM Mayhem")
        store.recomputeChampSelectAdvice()
        store.setManualDraft(localKey: "", allyKeys: [], benchKeys: [])
        #expect(store.champSelectAdvice?.currentPick?.championKey == "jinx")
        #expect(store.manualDraftAdvice == nil)

        store.champSelectSession = nil
        store.recomputeChampSelectAdvice()
        #expect(store.champSelectAdvice == nil)
        #expect(store.manualDraftAdvice?.currentPick?.championKey == "kayle")
    }

    @Test func pairingReferenceUsesOnlyTheCurrentOrLastKnownChampionID() async throws {
        var source = try sources()
        source["https://ddragon.leagueoflegends.com/cdn/16.23.1/data/en_US/champion.json"] = try encoded([
            "version": "16.23.1", "data": [
                "Draven": ["id": "Draven", "name": "Draven"],
                "MonkeyKing": ["id": "MonkeyKing", "name": "Wukong"],
                "Kaisa": ["id": "Kaisa", "name": "Kai'Sa"]
            ]
        ])
        let fixture = CatalogFetchFixture(source)
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        #expect(data.loaded)
        let store = MayhemLiveStore(data: data)
        let base = "\(PublicOrigins.pairingPage)/en/kr/mayhem"
        #expect(store.pairingGuideURL.absoluteString == base)
        let requestsBefore = await fixture.requested()
        for (key, id) in [("draven", "Draven"), ("wukong", "MonkeyKing"), ("kaisa", "Kaisa")] {
            store.context = MayhemContext(championKey: key, championName: "Private display name")
            #expect(store.pairingGuideURL.absoluteString == base + "?champion=" + id)
            store.context = nil
            #expect(store.pairingGuideURL.absoluteString == base + "?champion=" + id)
        }
        store.context = MayhemContext(championKey: "unknown", championName: "Private display name")
        #expect(store.pairingGuideURL.absoluteString == base)
        #expect(await fixture.requested() == requestsBefore)
    }

    @Test func allPatch1623LiveChampionKeysRouteToTheirOwnGuideRows() async throws {
        // Case-sensitive file IDs from Data Dragon's 16.23.1 champion.json.
        let ids = """
        Aatrox Ahri Akali Akshan Alistar Ambessa Amumu Anivia Annie Aphelios Ashe AurelionSol Aurora Azir Bard
        Belveth Blitzcrank Brand Braum Briar Caitlyn Camille Cassiopeia Chogath Corki Darius Diana Draven DrMundo
        Ekko Elise Evelynn Ezreal Fiddlesticks Fiora Fizz Galio Gangplank Garen Gnar Gragas Graves Gwen Hecarim
        Heimerdinger Hwei Illaoi Irelia Ivern Janna JarvanIV Jax Jayce Jhin Jinx Kaisa Kalista Karma Karthus
        Kassadin Katarina Kayle Kayn Kennen Khazix Kindred Kled KogMaw KSante Leblanc LeeSin Leona Lillia
        Lissandra Locke Lucian Lulu Lux Malphite Malzahar Maokai MasterYi Mel Milio MissFortune MonkeyKing Mordekaiser
        Morgana Naafiri Nami Nasus Nautilus Neeko Nidalee Nilah Nocturne Nunu Olaf Orianna Ornn Pantheon Poppy
        Pyke Qiyana Quinn Rakan Rammus RekSai Rell Renata Renekton Rengar Riven Rumble Ryze Samira Sejuani
        Senna Seraphine Sett Shaco Shen Shyvana Singed Sion Sivir Skarner Smolder Sona Soraka Swain Sylas
        Syndra TahmKench Taliyah Talon Taric Teemo Thresh Tristana Trundle Tryndamere TwistedFate Twitch Udyr
        Urgot Varus Vayne Veigar Velkoz Vex Vi Viego Viktor Vladimir Volibear Warwick Xayah Xerath XinZhao
        Yasuo Yone Yorick Yunara Yuumi Zaahen Zac Zed Zeri Ziggs Zilean Zoe Zyra
        """.split(whereSeparator: \.isWhitespace).map(String.init)
        let aliases = ["MonkeyKing": "Wukong", "Nunu": "Nunu & Willump", "Renata": "Renata Glasc", "Kaisa": "Kai'Sa"]
        let champions = Dictionary(uniqueKeysWithValues: ids.map { ($0, ["id": $0, "name": aliases[$0] ?? $0]) })
        var source = try sources()
        source["https://ddragon.leagueoflegends.com/cdn/16.23.1/data/en_US/champion.json"] = try encoded(["version": "16.23.1", "data": champions])
        let fixture = CatalogFetchFixture(source)
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        let counts = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset + 1) })
        let store = MayhemLiveStore(data: data, fetchPairings: { id in
            let count = try #require(counts[id])
            let row = MayhemPairingGuide.Row(card: .init(id: 23, name: "Augment 23"), partners: [], championPicks: count, championTier: "A")
            return MayhemPairingGuide(patch: "16.23", rows: [23: row])
        })
        let decoder = JSONDecoder()
        let game = try decoder.decode(GameStats.self, from: encoded(["gameMode": "KIWI", "gameTime": 90]))
        let active = try decoder.decode(ActivePlayer.self, from: encoded(["riotId": "Test#Self", "level": 5, "currentGold": 0]))
        #expect(data.catalog.champions.count == 173)
        for id in ids {
            let roster = try decoder.decode([LiveRosterPlayer].self, from: encoded([[
                "riotId": "Test#Self", "level": 5, "team": "ORDER", "championName": aliases[id] ?? id,
                "rawChampionName": "game_character_displayname_" + id
            ]]))
            store.context = try MayhemLiveProjection.sanitizedMayhemContext(game: game, roster: roster, active: active)
            #expect(store.pairingGuideURL.query == "champion=" + id)
            #expect(store.pairingChampionTier(for: 23) == nil)
            let request = try #require(store.refreshPairing())
            await request.value
            #expect(store.pairingPickCount(for: 23) == counts[id], "Expected guide for \(id)")
            #expect(store.pairingChampionTier(for: 23) == "A")
        }
    }

    @Test func completeCurrentCatalogWinsWithoutFetchingOlderFamily() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        #expect(store.loaded); #expect(store.catalog.patch == "16.23.1")
        #expect(store.fallbackCatalogLabel == nil)
        #expect(Set(store.catalog.items.keys) == [23])
        #expect(store.augmentIcons.map(\.id) == [23])
        #expect(!(await fixture.requested()).contains { $0.contains("16.22") })
    }

    @Test(arguments: ["16.23", "16.23.1"])
    func pairingPartnerLineValidatesBothIDsAndPrioritizesOnlyConfirmedPartners(sourcePatch: String) async throws {
        let fixture = CatalogFetchFixture(try sources())
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        data.catalog.augments[1] = .init(id: 1, name: "First partner")
        data.catalog.augments[2] = .init(id: 2, name: "Held partner")
        let row = MayhemPairingGuide.Row(card: .init(id: 23, name: "Augment 23"), partners: [
            .init(id: 1, name: "First partner"), .init(id: 99, name: "Unknown card"), .init(id: 2, name: "Held partner")
        ], championPicks: 817, championTier: "C")
        let mismatchedID = MayhemPairingGuide.Row(card: .init(id: 23, name: "First partner"), partners: [], championTier: "S")
        let store = MayhemLiveStore(data: data, fetchPairings: { id in
            #expect(id == "Kayle")
            return MayhemPairingGuide(patch: sourcePatch, rows: [23: row, 1: mismatchedID])
        })
        #expect(store.refreshPairing() == nil)
        store.context = .init(championKey: "kayle", championName: "Kayle")
        let now = Date()
        let load = try #require(store.refreshPairing(now: now))
        #expect(store.refreshPairing(now: now) == nil)
        await load.value
        #expect(store.pairingPickCount(for: 23) == 817)
        #expect(store.pairingChampionTier(for: 23) == "C")
        #expect(store.pairingChampionTier(for: 1) == nil)
        store.heldIDs = [2]
        #expect(!store.pairingHasHeldPartner(for: 23))
        #expect(store.pairingPartners(for: 23) == ["First partner", "Held partner"])
        store.heldConfirmed = true
        #expect(store.pairingHasHeldPartner(for: 23))
        #expect(store.pairingPartners(for: 23) == ["Held partner", "First partner"])
        #expect(store.refreshPairing(now: now.addingTimeInterval(90)) == nil)
        data.catalog.augments[2]?.name = "Different source identity"
        #expect(!store.pairingHasHeldPartner(for: 23))
        #expect(store.pairingPartners(for: 23) == ["First partner"])
        data.catalog.augments[23]?.name = "Changed card"
        #expect(store.pairingPickCount(for: 23) == nil)
        #expect(store.pairingChampionTier(for: 23) == nil)
        #expect(store.pairingPartners(for: 23).isEmpty)
        data.catalog.augments[23]?.name = "Augment 23"
        store.context = .init(championKey: "draven", championName: "Draven")
        #expect(store.pairingChampionTier(for: 23) == nil)
        store.context = nil
        #expect(store.pairingChampionTier(for: 23) == nil)
        #expect(store.pairingPartners(for: 23).isEmpty)
    }

    @Test func pairingGuideOnAnotherPatchDoesNotAppearAndRetryIsThrottled() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let data = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await data.load()
        let store = MayhemLiveStore(data: data, fetchPairings: { _ in
            let row = MayhemPairingGuide.Row(card: .init(id: 23, name: "Augment 23"), partners: [], championPicks: 24, championTier: "OP")
            return MayhemPairingGuide(patch: "16.22", rows: [23: row])
        })
        store.context = .init(championKey: "kayle", championName: "Kayle")
        let now = Date()
        await store.refreshPairing(now: now)?.value
        #expect(store.pairingPickCount(for: 23) == nil)
        #expect(store.pairingChampionTier(for: 23) == nil)
        #expect(store.refreshPairing(now: now.addingTimeInterval(60)) == nil)
        let retry = try #require(store.refreshPairing(now: now.addingTimeInterval(301)))
        await retry.value
    }

    @Test func newMatchChecksPatchAndRefreshesTheWholeCatalogOnlyWhenNeeded() async throws {
        let current = try sources()
        var older = current
        older[versionsURL] = try encoded(["16.22.1", "16.21.1"])
        let fixture = CatalogFetchFixture(older)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        #expect(store.catalog.patch == "16.22.1")
        let countBefore = await fixture.requested().count
        await store.refreshForMatch()
        let samePatchRequests = await fixture.requested()
        #expect(Array(samePatchRequests.dropFirst(countBefore)) == [versionsURL])
        await fixture.replace(current)
        await store.refreshForMatch()
        #expect(store.catalog.patch == "16.23.1")
        #expect(Set(store.catalog.items.keys) == [23])
        #expect(store.augmentIcons.map(\.id) == [23])
        #expect(store.fallbackCatalogLabel == nil)
    }

    @Test func offlineMatchPatchCheckLabelsCachedDataAndRecoversOnTheNextCheck() async throws {
        let current = try sources()
        let fixture = CatalogFetchFixture(current)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        await fixture.replace([:])
        await store.refreshForMatch()
        #expect(store.loaded && store.catalog.patch == "16.23.1")
        #expect(store.fallbackCatalogLabel?.contains("patch check unavailable") == true)
        #expect(!store.allowsPatchMatchedStats)
        await fixture.replace(current)
        await store.refreshForMatch()
        #expect(store.fallbackCatalogLabel == nil)
    }

    @Test func advertisedCachedFallbackSurvivesAssetOutageAndRecoversDuringMatch() async throws {
        let current = try sources()
        var older = current
        older[versionsURL] = try encoded(["16.22.1", "16.21.1"])
        let fixture = CatalogFetchFixture(older)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        let coach = MayhemLiveStore(data: store)
        let checkTime = Date().addingTimeInterval(61)
        await fixture.replace([versionsURL: try #require(current[versionsURL])])
        let first = try #require(coach.scheduleCatalogCheck(newMatch: true, now: checkTime))
        await first.value
        #expect(store.loaded && store.catalog.patch == "16.22.1")
        #expect(Set(store.catalog.items.keys) == [22] && store.augmentIcons.map(\.id) == [22])
        #expect(store.fallbackCatalogLabel == "Catalog 16.22 · 16.23 pending")
        #expect(coach.scheduleCatalogCheck(newMatch: false, now: checkTime.addingTimeInterval(59)) == nil)
        await fixture.replace(current)
        let retry = try #require(coach.scheduleCatalogCheck(newMatch: false, now: checkTime.addingTimeInterval(60)))
        await retry.value
        #expect(store.loaded && store.catalog.patch == "16.23.1" && store.fallbackCatalogLabel == nil)
        #expect(store.augmentIcons.map(\.id) == [23] && Set(store.catalog.items.keys) == [23])
    }

    @Test func ineligibleCatalogIsRemovedAndUnavailableMatchRetries() async throws {
        let current = try sources()
        let fixture = CatalogFetchFixture(current)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        let coach = MayhemLiveStore(data: store)
        let checkTime = Date().addingTimeInterval(61)
        await fixture.replace([versionsURL: try encoded(["16.25.1", "16.24.1", "16.23.1"])])
        let check = try #require(coach.scheduleCatalogCheck(newMatch: true, now: checkTime))
        await check.value
        #expect(!store.loaded && store.catalog.patch == nil && store.augmentIcons.isEmpty)
        await fixture.replace(current)
        let retry = try #require(coach.scheduleCatalogCheck(newMatch: false, now: checkTime.addingTimeInterval(60)))
        await retry.value
        #expect(store.catalog.patch == "16.23.1" && store.loaded)
    }

    @Test func slowVersionCheckKeepsOpeningOffersUsableAndInvalidatesThemOnPatchChange() async throws {
        let current = try sources()
        var older = current
        older[versionsURL] = try encoded(["16.22.1", "16.21.1"])
        let fixture = CatalogFetchFixture(older)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        let coach = MayhemLiveStore(data: store)
        coach.context = MayhemContext(championKey: "kayle", championName: "Kayle")
        #expect(coach.scheduleCatalogCheck(newMatch: true) == nil)
        await fixture.replace(current)
        await fixture.holdNextVersions()
        let check = try #require(coach.scheduleCatalogCheck(newMatch: true, now: Date().addingTimeInterval(61)))
        await fixture.waitForHeldRequest()
        #expect(coach.isLive && store.loaded && store.fallbackCatalogLabel?.contains("checking patch") == true)
        coach.toggleOffer(22)
        #expect(coach.analysis?.augmentAdvice.first?.id == 22)
        await fixture.releaseVersions(try #require(current[versionsURL]))
        await check.value
        #expect(store.catalog.patch == "16.23.1" && store.fallbackCatalogLabel == nil)
        #expect(coach.offeredIDs.isEmpty && coach.analysis?.augmentAdvice.isEmpty == true)
    }

    @Test func lateOfflineMatchCheckCannotRelabelANewerFinishedCheck() async throws {
        let current = try sources()
        let fixture = CatalogFetchFixture(current)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        await fixture.holdNextVersions()
        let older = Task { await store.refreshForMatch() }
        await fixture.waitForHeldRequest()
        await store.refreshForMatch()
        await fixture.releaseVersions(Data())
        await older.value
        #expect(store.loaded && store.catalog.patch == "16.23.1" && store.fallbackCatalogLabel == nil)
    }

    @Test func expiredOrMismatchedGuideIsRetriedEvenForTheSameChampion() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        let coach = MayhemLiveStore(data: store)
        coach.guide.championKey = "kayle"
        coach.guide.fetchedAt = Date()
        coach.guide.patch = "16.22"
        #expect(coach.guideRefreshIsDue(for: "kayle", newMatch: false))
        coach.guide.loading = true
        #expect(!coach.guideRefreshIsDue(for: "kayle", newMatch: false))
        coach.guide.loading = false
        coach.guide.patch = "16.23"
        #expect(!coach.guideRefreshIsDue(for: "kayle", newMatch: false))
        #expect(coach.guideRefreshIsDue(for: "kayle", newMatch: true))
        coach.guide.fetchedAt = nil
        #expect(coach.guideRefreshIsDue(for: "kayle", newMatch: false))
    }

    @Test func offersSendThePlayersFourthSpellAndSourceCooldownsToAI() async throws {
        var data = try sources()
        let base = "https://ddragon.leagueoflegends.com/cdn/16.23.1/data/en_US/champion/"
        let spells: [[String: Any]] = [
            ["id": "Q", "name": "Other spell", "description": "Dash toward an enemy."],
            ["id": "W"], ["id": "E"], ["id": "R", "name": "Example R",
             "description": "Protect <b>an ally</b>.", "cooldown": [120, 100, 80]]]
        data[base + "Kayle.json"] = try encoded(["version": "16.23.1", "data": ["Kayle": ["spells": spells]]])
        let fixture = CatalogFetchFixture(data)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        #expect(store.isAwaitingFirstKit("kayle"))
        await store.enrichChampions(["kayle"], playerKey: "kayle")
        #expect(!store.isAwaitingFirstKit("kayle"))
        let champion = try #require(store.catalog.champions["kayle"])
        #expect(champion.ultimateDescription == "Example R: Protect an ally .")
        #expect(champion.ultimateBaseCooldownSecondsByRank == [120, 100, 80])
        let coach = MayhemLiveStore(data: store)
        coach.context = MayhemContext(championKey: "kayle", championName: "Kayle")
        coach.toggleOffer(23)
        let input = try coach.reviewInput(for: #require(coach.context), analysis: #require(coach.analysis))
        struct Payload: Decodable { let catalog: MayhemCatalog }
        let seen = try JSONDecoder().decode(Payload.self, from: Data(input.scenarioJSON.utf8))
        #expect(seen.catalog.champions["kayle"] == champion)
        #expect(input.offeredChoiceIDs == ["23"])
    }

    @Test(arguments: ["missing-kiwi", "missing-strings", "unresolved-name", "empty-effect", "mismatched-items", "missing-shop"])
    func incompleteCurrentFamilyFallsBackAsOneLabeledBundle(_ failure: String) async throws {
        var data = try sources()
        let cd = "https://raw.communitydragon.org/16.23/game/"
        switch failure {
        case "missing-kiwi": data[cd + "maps/modespecificdata/kiwi.bin.json"] = nil
        case "missing-strings": data[cd + "en_us/data/menu/en_us/lol.stringtable.json"] = nil
        case "unresolved-name": data[cd + "en_us/data/menu/en_us/lol.stringtable.json"] = try encoded(["entries": ["fixture_effect": "Gain ability power."]])
        case "empty-effect": data[cd + "en_us/data/menu/en_us/lol.stringtable.json"] = try encoded(["entries": ["fixture_name": "Known name"]])
        case "mismatched-items": data["https://ddragon.leagueoflegends.com/cdn/16.23.1/data/en_US/item.json"] = data["https://ddragon.leagueoflegends.com/cdn/16.22.1/data/en_US/item.json"]
        default: data[cd + "items.cdtb.bin.json"] = nil
        }
        let fixture = CatalogFetchFixture(data)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        #expect(store.loaded); #expect(store.catalog.patch == "16.22.1")
        #expect(store.fallbackCatalogLabel == "Catalog 16.22 · 16.23 pending")
        #expect(Set(store.catalog.items.keys) == [22])
        #expect(Set(store.catalog.augments.keys) == [22])
        #expect(store.augmentIcons.map(\.id) == [22])
        #expect(store.augmentIcons.allSatisfy { $0.url.path.hasPrefix("/16.22/") })
    }

    @Test func failedReloadClearsPriorCatalogRatherThanServingUnlabeledStaleData() async throws {
        let fixture = CatalogFetchFixture(try sources())
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load(); #expect(store.loaded)
        await fixture.replace([versionsURL: try encoded(["16.23.1", "16.22.1", "16.21.1"])])
        await store.load()
        #expect(!store.loaded); #expect(store.catalog.patch == nil)
        #expect(store.catalog.items.isEmpty); #expect(store.catalog.augments.isEmpty)
        #expect(store.augmentIcons.isEmpty); #expect(store.fallbackCatalogLabel == nil)
        #expect(!(await fixture.requested()).contains { $0.contains("16.21") })
    }

    @Test func explicitlyUnnamedSourceRecordIsExcludedWithoutHidingMissingLocalization() async throws {
        var data = try sources()
        let cd = "https://raw.communitydragon.org/16.23/game/"
        data[cd + "maps/modespecificdata/kiwi.bin.json"] = try encoded([
            "pool": ["AugmentList": ["augment", "unnamed"]],
            "augment": ["__type": "AugmentData", "AugmentPlatformId": 23, "NameTra": "fixture_name",
                "AugmentTooltipTra": "fixture_effect", "AugmentSmallIconPath": "assets/ux/kiwi/fixture.tex"],
            "unnamed": ["__type": "AugmentData", "AugmentPlatformId": 99, "NameTra": "unnamed_name",
                "AugmentTooltipTra": "fixture_effect", "AugmentSmallIconPath": "assets/ux/kiwi/unnamed.tex"]])
        data[cd + "en_us/data/menu/en_us/lol.stringtable.json"] = try encoded(["entries": [
            "fixture_name": "Augment 23", "fixture_effect": "Gain ability power.", "unnamed_name": "   "]])
        let fixture = CatalogFetchFixture(data)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        await store.load()
        #expect(store.loaded); #expect(store.catalog.patch == "16.23.1")
        #expect(Set(store.catalog.augments.keys) == [23]); #expect(store.augmentIcons.map(\.id) == [23])
        #expect(store.catalog.source.contains("1 unnamed"))
        #expect(store.status.contains("1 unnamed"))
    }

    @Test func latePriorReloadCannotOverwriteNewerCompletedCatalog() async throws {
        let fixture = CatalogFetchFixture(try sources(), holdFirstVersions: true)
        let store = MayhemDataStore(fetch: { try await fixture.fetch($0) })
        let first = Task { await store.load() }
        await fixture.waitForHeldRequest()
        #expect(!store.loaded); #expect(store.catalog.items.isEmpty)
        await store.load(); #expect(store.catalog.patch == "16.23.1")
        await fixture.releaseVersions(try encoded(["16.22.1", "16.21.1"]))
        await first.value
        #expect(store.catalog.patch == "16.23.1"); #expect(store.loaded)
        #expect(store.fallbackCatalogLabel == nil)
    }

    @Test func candidatePolicySkipsMicroReleasesAndBoundsFallbackToOneFamily() throws {
        #expect(try MayhemDataStore.candidatePatches(["16.23.2", "16.23.1", "16.22.1", "16.21.1"]) == ["16.23.2", "16.22.1"])
        #expect(throws: (any Error).self) { try MayhemDataStore.candidatePatches(["../latest", "16.22.1"]) }
    }
}
