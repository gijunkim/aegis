import Foundation
import Testing
import MayhemLiveCore
import RiftCore
@testable import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

@MainActor
struct MayhemReviewPrivacyTests {
    @Test func allDecisionsStripPlayerLabelsPathsAndImportedMetadata() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store, scenario: .death)
        var sample = try #require(store.context)
        var baseline = try #require(store.analysis)
        sample.championName = "LocalCanary#TEST"
        sample.keystone = "LocalCanary"
        sample.summonerSpells = ["LocalCanary", "Mark"]
        sample.patch = "LocalCanary"
        sample.spellRanks = ["Q": 3, "LocalCanary": 2]
        sample.allies[0].name = "LocalCanary"
        sample.allies[0].keystone = "LocalCanary"
        sample.allies[0].summonerSpells = ["LocalCanary"]
        sample.enemies[0].name = "/Users/LocalCanary"
        sample.momentum?.hotEnemyChampionKey = "LocalCanary"
        sample.momentum?.lastAceTeam = "LocalCanary"
        store.data.catalog.source = "/private/tmp/LocalCanary"
        baseline.summary = "LocalCanary"
        baseline.warnings = ["LocalCanary"]
        for index in baseline.augmentAdvice.indices {
            baseline.augmentAdvice[index].reasons = ["LocalCanary"]
        }
        let review = try store.reviewInput(for: sample, analysis: baseline)
        let payload = try SubscriptionReviewCodec.request(review, model: "fixture")
        let live = try #require(SubscriptionLiveCoachInput.snapshot(sample, catalog: store.data.catalog,
            trigger: .death, confirmed: [1054], future: [3115], threats: ["LocalCanary"], spike: "LocalCanary",
            clock: store.fightClock, bridge: nil))
        let coach = try SubscriptionLiveCoachCodec.request(live, model: "fixture")
        for data in [payload, coach] {
            let text = String(decoding: data, as: UTF8.self)
            #expect(text.contains("Kayle") && text.contains("Mark"))
            #expect(!text.contains("LocalCanary") && !text.contains("PUUID"))
            #expect(!text.contains("Users") && !text.contains("file:"))
            #expect(!text.contains(PublicOrigins.report))
        }
        #expect(!review.baseAnalysisJSON.contains("reasons"))
        struct Scenario: Decodable { let context: MayhemContext }
        let projected = try JSONDecoder().decode(Scenario.self, from: Data(review.scenarioJSON.utf8)).context
        #expect(projected.capturedAt == Date(timeIntervalSinceReferenceDate: 0))
        #expect(projected.spellRanks == ["Q": 3])
        sample.enemies[1].championKey = "LocalCanary"
        sample.championKey = "LocalCanary"
        let redacted = MayhemReviewPrivacy.project(sample, catalog: store.data.catalog)
        #expect(redacted.championKey == "Player" && redacted.enemies[1].name == "Enemy2")
        #expect(!MayhemReviewPrivacy.recognized("LocalCanary", catalog: store.data.catalog))
        #expect(SubscriptionLiveCoachInput.snapshot(sample, catalog: store.data.catalog, trigger: .death,
            confirmed: [], future: [], threats: [], spike: nil, clock: nil, bridge: nil) == nil)
    }

    @Test func publicResourcesSeparateOriginsFromManifestIdentity() {
        let origins = [PublicOrigins.augments, PublicOrigins.builds, PublicOrigins.report, PublicOrigins.pairings, PublicOrigins.pairingPage]
        #expect(Set(origins).count == origins.count)
        for origin in origins {
            #expect(origin.hasPrefix("https://") && !origin.hasSuffix(".invalid"))
            #expect(URLComponents(string: origin)?.path == "")
        }
        #expect(PublicOrigins.acceptsReport(PublicOrigins.report))
        #expect(PublicOrigins.acceptsReport(PublicOrigins.reportID))
        #expect(!PublicOrigins.acceptsReport(PublicOrigins.report + ".invalid"))
        #expect(!PublicOrigins.acceptsReport(PublicOrigins.pairingPage))
    }
}
