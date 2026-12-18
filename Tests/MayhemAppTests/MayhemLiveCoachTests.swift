import Foundation
import SwiftUI
import Testing
@testable import MayhemSubscriptionAI
import MayhemLiveCore
@testable import Aegis
@testable import MayhemDomainCore

private actor AstraRestoreTransport: SubscriptionHTTPTransport {
    private(set) var attempts = 0
    private(set) var revoked = false
    private var outages: Int
    init(outages: Int = 0) { self.outages = outages }

    func send(_ request: URLRequest) async throws -> SubscriptionHTTPResponse {
        let url = try #require(request.url)
        let data: Data
        switch url.path {
        case "/v1/models":
            attempts += 1
            if attempts <= outages { throw SubscriptionAIError(.unavailable) }
            let models = ["gpt-6.3-astra", "fixture-model"].map { ["slug": $0, "display_name": $0, "visibility": "list"] }
            data = try JSONSerialization.data(withJSONObject: ["models": models])
        case "/.well-known/openid-configuration":
            data = try JSONSerialization.data(withJSONObject: [
                "issuer": SubscriptionEndpoints.issuer, "authorization_endpoint": SubscriptionEndpoints.authorize.absoluteString,
                "token_endpoint": SubscriptionEndpoints.token.absoluteString, "jwks_uri": "https://auth.openai.com/keys",
                "revocation_endpoint": "https://auth.openai.com/revoke"])
        case "/revoke":
            revoked = true
            data = Data()
        default:
            Issue.record("Unexpected request during session restore")
            throw SubscriptionAIError(.invalidResponse)
        }
        return .init(data: data, status: 200, url: url)
    }
}

// Each mock live frame expires after five seconds. Avoid queueing all
// the asynchronous coaching scenarios on the main actor at once.
@Suite(.serialized)
struct MayhemLiveCoachTests {
    @MainActor private func seededDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let account = SubscriptionAccount(id: "fixture", displayName: "ChatGPT account", email: "", planUsageEnabled: true)
        try SubscriptionSession(account: account, subject: "fixture", accessToken: "fixture-access",
                                refreshToken: "fixture-refresh", idToken: "fixture-id",
                                expiresAt: Date().addingTimeInterval(3600)).save(directory)
        return directory
    }

    @MainActor private func waitForConnection(_ store: MayhemLiveStore) async throws {
        for _ in 0..<200 where store.connecting { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(!store.connecting)
    }

    @MainActor @Test func tipsSurviveRestartButLegacyAutomaticReviewsStayOffAndDisconnectRevokes() async throws {
        let suite = "astra-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = try seededDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = AstraRestoreTransport()
        func store() -> MayhemLiveStore {
            MayhemLiveStore(defaults: UserDefaults(suiteName: suite),
                provider: ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport))
        }
        do {
            let first = store()
            first.restoreSubscriptionIfAvailable()
            try await waitForConnection(first)
            #expect(first.selectedModel == "gpt-6.3-astra")
            #expect(!first.liveCoachEnabled && !first.automaticAI)
            first.selectedModel = "fixture-model"
            first.liveCoachEnabled = true
            first.automaticDebrief = false
            first.stop()
        }
        #expect(defaults.bool(forKey: "aegis.astra.liveCoachEnabled.v1"))
        defaults.set(true, forKey: "aegis.astra.automaticAI.v1")
        #expect(defaults.string(forKey: "aegis.astra.selectedModel.v1") == "fixture-model")
        let second = store()
        #expect(!second.automaticAI && !second.automaticDebrief)
        second.restoreSubscriptionIfAvailable()
        #expect(second.aiStatus == "Restoring ChatGPT session…")
        try await waitForConnection(second)
        #expect(second.account?.planUsageEnabled == true)
        #expect(second.models.count == 2 && second.selectedModel == "fixture-model")
        #expect(second.liveCoachEnabled && !second.automaticAI && !second.automaticDebrief)
        #expect(defaults.object(forKey: "aegis.astra.automaticAI.v1") == nil)
        second.disconnect()
        try await waitForConnection(second)
        #expect(await transport.revoked)
        #expect(second.account == nil && second.models.isEmpty && second.selectedModel.isEmpty)
        #expect(!defaults.bool(forKey: "aegis.astra.liveCoachEnabled.v1"))
        #expect(!defaults.bool(forKey: "aegis.astra.automaticAI.v1"))
        #expect(try SubscriptionSession.load(directory) == nil)
        let third = store()
        third.restoreSubscriptionIfAvailable()
        try await waitForConnection(third)
        #expect(third.account == nil && !third.liveCoachEnabled && !third.automaticAI)
        #expect(await transport.attempts == 2)
    }

    @MainActor @Test func offlineBootRetriesOnLivePollAndThrottlesUntilRecovery() async throws {
        let suite = "astra-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "aegis.astra.liveCoachEnabled.v1")
        defaults.set(true, forKey: "aegis.astra.automaticAI.v1")
        defaults.set("gone", forKey: "aegis.astra.selectedModel.v1")
        let directory = try seededDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = AstraRestoreTransport(outages: 2)
        let store = MayhemLiveStore(defaults: defaults, provider:
            ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport))
        store.isPreview = true
        store.restoreSubscriptionIfAvailable()
        #expect(!store.connecting)
        #expect(await transport.attempts == 0)
        store.isPreview = false
        store.restoreSubscriptionIfAvailable()
        try await waitForConnection(store)
        #expect(store.aiStatus == "ChatGPT offline · will retry when a match starts")
        #expect(try SubscriptionSession.load(directory) != nil)
        #expect(defaults.bool(forKey: "aegis.astra.liveCoachEnabled.v1"))
        #expect(!store.automaticAI && !defaults.bool(forKey: "aegis.astra.automaticAI.v1"))
        #expect(defaults.string(forKey: "aegis.astra.selectedModel.v1") == "gone")
        let now = Date()
        let sample = MayhemContext(championKey: "kayle", championName: "Kayle", level: 3, gameTime: 20)
        #expect(store.registerGamePoll(sample, now: now, pid: 17))
        try await waitForConnection(store)
        #expect(await transport.attempts == 2)
        _ = store.registerGamePoll(sample, now: now.addingTimeInterval(29), pid: 17)
        #expect(!store.connecting && store.account == nil)
        _ = store.registerGamePoll(sample, now: now.addingTimeInterval(30), pid: 17)
        try await waitForConnection(store)
        #expect(store.account != nil && store.liveCoachEnabled && !store.automaticAI)
        #expect(store.selectedModel == "gpt-6.3-astra")
        #expect(defaults.string(forKey: "aegis.astra.selectedModel.v1") == store.selectedModel)
        _ = store.registerGamePoll(sample, now: now.addingTimeInterval(70), pid: 18)
        #expect(!store.connecting && !store.waitingForChatGPT)
        #expect(await transport.attempts == 3)
    }

    @MainActor @Test func invalidSessionRequiresReconnectWithoutMatchRetry() async throws {
        let directory = try seededDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("invalid".utf8).write(to: directory.appendingPathComponent("session.json"))
        let transport = AstraRestoreTransport()
        let store = MayhemLiveStore(provider: ChatGPTSubscriptionClient(registrationDirectory: directory, transport: transport))
        store.restoreSubscriptionIfAvailable()
        try await waitForConnection(store)
        #expect(store.aiStatus == "Session expired · Continue with ChatGPT to reconnect")
        #expect(store.account == nil && !store.waitingForChatGPT)
        #expect(await transport.attempts == 0)
    }

    @Test func automaticTipsRequireAFreshDeathAfterTwentySeconds() {
        var schedule = LiveCoachSchedule()
        func poll(_ time: Double, dead: Bool) -> SubscriptionLiveCoachInput.Trigger? {
            schedule.trigger(time: time, isDead: dead, uptime: time)
        }
        #expect(poll(10, dead: false) == nil)
        #expect(poll(19, dead: true) == nil)
        #expect(poll(20, dead: true) == nil)
        #expect(poll(21, dead: false) == nil)
        #expect(poll(22, dead: true) == .death)
        #expect(poll(68, dead: true) == nil)
        for time in [75.0, 360, 660, 900] { #expect(poll(time, dead: false) == nil) }
    }

    @Test func cooldownConsumesSkippedDeathsAndManualBypassesBudget() {
        var schedule = LiveCoachSchedule()
        func die(_ uptime: Double) -> SubscriptionLiveCoachInput.Trigger? {
            _ = schedule.trigger(time: 100 + uptime, isDead: false, uptime: uptime)
            let trigger = schedule.trigger(time: 101 + uptime, isDead: true, uptime: uptime)
            if let trigger { schedule.recordDispatch(trigger, uptime: uptime) }
            return trigger
        }
        #expect(die(0) == .death)
        #expect(die(44.99) == nil)
        #expect(schedule.trigger(time: 146, isDead: true, uptime: 45) == nil)
        for i in 1...11 { #expect(die(Double(i * 45)) == .death) }
        #expect(die(540) == nil)
        #expect(schedule.trigger(time: 642, isDead: false, uptime: 541, force: true) == .manual)
        #expect(schedule.automaticCount == 12)
    }

    @MainActor @Test func payloadOnlyUsesCatalogLabelsAndConfirmedChoices() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store)
        var sample = try #require(store.context)
        sample.championName = "Private#123"
        sample.allies[0].name = "Summoner Alias"
        sample.enemies[0].name = "Private#321"
        sample.enemies[0].items = [3089]
        sample.heldAugmentIDs = [1029, 1054]
        let bridge = MayhemBridgeState(firstWaveSpawnTime: 55, enemyTurretsDown: 2, enemyInhibDown: true)
        let input = try #require(SubscriptionLiveCoachInput.snapshot(sample, catalog: store.data.catalog, trigger: .pivot,
            confirmed: [1054], future: [3115], threats: store.overlayThreats, spike: store.spike, clock: store.fightClock, bridge: bridge))
        let text = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        for excluded in ["Private", "Alias", "summoner", "riotId", "Ethereal Weapon", "offered", "KillerName"] {
            #expect(!text.contains(excluded))
        }
        for expected in ["Kayle", "Leona", "Deathcap", "Master of Duality", "Nashor", "Fed Volibear", "Kassadin Lv 16", "respawns", "nextWaveIn", "enemyTurretsDown"] {
            #expect(text.contains(expected))
        }
        sample.championKey = "uncatalogued"
        let unknown = SubscriptionLiveCoachInput.snapshot(sample, catalog: store.data.catalog, trigger: .manual,
            confirmed: [], future: [], threats: [], spike: nil, clock: nil, bridge: nil)
        #expect(unknown == nil)
    }

    @MainActor private func fixture(logger: MayhemSessionLogger = .disabled, review: MayhemLiveStore.Review? = nil, _ live: @escaping MayhemLiveStore.LiveRequest) throws -> MayhemLiveStore {
        let store = MayhemLiveStore(sessionLogger: logger, liveRequest: live, review: review)
        MayhemSnapshot.prepare(store)
        let sample = try #require(store.context)
        store.resetSelections()
        store.isPreview = false
        store.context = MayhemContext(championKey: "kayle", championName: "Kayle", level: 3, gameTime: 20,
                                      allies: sample.allies, enemies: sample.enemies)
        store.account = try JSONDecoder().decode(SubscriptionAccount.self, from:
            Data(#"{"id":"fixture","displayName":"Fixture","email":"","planUsageEnabled":true}"#.utf8))
        store.models = [.init(id: "fixture", displayName: "Fixture")]
        store.selectedModel = "fixture"
        return store
    }

    @MainActor private func finish(_ store: MayhemLiveStore) async throws {
        for _ in 0..<100 where store.askingLiveTip { try await Task.sleep(nanoseconds: 2_000_000) }
        #expect(!store.askingLiveTip)
    }

    @MainActor private func tick(_ store: MayhemLiveStore, timer: Double, others: [Double] = []) throws {
        let sample = try #require(store.context)
        let team = timer > 0 ? [timer] + others : others
        let clock = MayhemFightClock.project(selfTimer: timer, team: team, enemies: others,
                                            wave: .init(gameTime: sample.gameTime), healthFraction: timer > 0 ? 0 : 0.725)
        store.observeTactics(sample, clock: clock, crit: nil)
    }

    @MainActor private func renderedHeight(_ store: MayhemLiveStore) throws -> CGFloat {
        let renderer = ImageRenderer(content: CompactAdvice(store: store).preferredColorScheme(.dark))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        return CGFloat(image.height) / renderer.scale
    }

    @MainActor @Test func viegoPossessionKeepsMatchAndCoachBudget() async throws {
        let store = try fixture { _, _ in
            .init(category: .fight, urgency: .action, headline: "Hold", tip: "Wait.", focus: "Watch Sett")
        }
        store.data.catalog.champions["viego"] = .init(key: "viego", name: "Viego", tags: [.fighter])
        var sample = try #require(store.context)
        sample.championKey = "viego"
        sample.championName = "Viego"
        sample.gameTime = 400
        #expect(store.registerGamePoll(&sample, pid: 17))
        store.context = sample
        store.setHeld(1054)
        let epoch = store.heldRecognitionEpoch
        store.liveCoachEnabled = true
        try tick(store, timer: 25)
        #expect(store.requestLiveTip())
        try await finish(store)
        for (key, time) in [("smolder", 405.0), ("viego", 411), ("kennen", 409), ("viego", 415)] {
            sample.championKey = key
            sample.gameTime = time
            #expect(!store.registerGamePoll(&sample, pid: 17))
            store.context = sample
            #expect(sample.championKey == "viego")
            #expect(store.heldIDs == [1054] && store.heldRecognitionEpoch == epoch)
            #expect(store.schedule.automaticCount == 1)
            #expect(store.liveTip?.headline == "Hold")
        }
        #expect(store.registerGamePoll(&sample, pid: 18))
        #expect(store.heldIDs.isEmpty && store.schedule.automaticCount == 0)
    }

    @MainActor @Test func deathHUDSurvivesShoppingThenCollapsesOnRespawn() async throws {
        let store = try fixture { input, _ in
            #expect(input.playerHealthPercent == 0)
            return .init(category: .fight, urgency: .action, headline: input.trigger.rawValue, tip: "Protect Ashe.", focus: "Watch Sett")
        }
        // Keep the independent anti-heal alert from expiring during the latency jump.
        store.context?.allies[0].items = [3123]
        try tick(store, timer: 0)
        let aliveHeight = CompactAdvice.preferredHeight(for: store)
        store.liveCoachEnabled = true
        #expect(!store.requestLiveTip())
        try tick(store, timer: 45, others: [8])
        let shopHeight = CompactAdvice.preferredHeight(for: store)
        #expect(store.requestLiveTip())
        #expect(!store.requestLiveTip(force: true))
        store.context?.ownedItemIDs = [3006]
        store.context?.gameTime = 60
        try tick(store, timer: 5)
        try await finish(store)
        #expect(store.liveTip?.headline == "death" && store.showsLiveTipInHUD)
        #expect(CompactAdvice.preferredHeight(for: store) == shopHeight + MayhemLiveTipStrip.height + 6)
        #expect(try renderedHeight(store) == shopHeight + MayhemLiveTipStrip.height + 6)
        #expect(!store.requestLiveTip())
        try tick(store, timer: 0)
        #expect(store.liveTip == nil && !store.showsLiveTipInHUD)
        #expect(store.liveTipHistory.last?.tip.headline == "death")
        #expect(CompactAdvice.preferredHeight(for: store) == aliveHeight)
        #expect(try renderedHeight(store) == aliveHeight)
        store.enterStandby(status: "Match over")
        #expect(store.liveTipHistory.isEmpty && !store.canAskLiveTip)
    }

    @MainActor @Test func optInAndManualHistoryWhileAliveAndPreviewException() async throws {
        let store = try fixture { input, _ in
            #expect(input.playerHealthPercent == 73)
            return .init(category: .pivot, urgency: .action, headline: input.trigger.rawValue, tip: "Protect Ashe.", focus: "Watch Sett")
        }
        try tick(store, timer: 10)
        #expect(!store.requestLiveTip())
        try tick(store, timer: 0)
        let height = CompactAdvice.preferredHeight(for: store)
        #expect(store.requestLiveTip(force: true))
        try await finish(store)
        #expect(store.liveTipHistory.last?.tip.headline == "manual")
        #expect(!store.showsLiveTipInHUD && CompactAdvice.preferredHeight(for: store) == height)
        try tick(store, timer: 10)
        #expect(!store.showsLiveTipInHUD)
        MayhemSnapshot.prepare(store)
        #expect(store.isPreview && store.fightClock?.order != .shop && store.showsLiveTipInHUD)
    }

    @MainActor @Test func replyAfterRespawnIsHistoryOnlyEvenAcrossAnotherDeath() async throws {
        for diedAgain in [false, true] {
            let store = try fixture { _, _ in
                .init(category: .pivot, urgency: .info, headline: "Adapt", tip: "Save R.", focus: "Peel")
            }
            store.liveCoachEnabled = true
            try tick(store, timer: 10)
            #expect(store.requestLiveTip())
            store.context?.gameTime = 45
            try tick(store, timer: 0)
            if diedAgain { try tick(store, timer: 12) }
            try await finish(store)
            #expect(store.liveTip == nil && !store.showsLiveTipInHUD)
            #expect(store.liveTipHistory.last?.tip.headline == "Adapt")
        }
    }

    @MainActor @Test func augmentReviewPreemptsAmbientWorkAndSurvivesWaveTicks() async throws {
        // Hold both operations open until preemption is observed. Snapshot
        // rendering can occupy the main actor longer than any fixed delay.
        let (reviews, closeReviews) = AsyncStream<Void>.makeStream()
        let (tips, closeTips) = AsyncStream<Void>.makeStream()
        defer { closeReviews.finish(); closeTips.finish() }
        let store = try fixture(review: { _, _ in
            for await _ in reviews { break }
            throw CancellationError()
        }) { _, _ in
            for await _ in tips { break }
            return .init(category: .opening, urgency: .info, headline: "Cancelled", tip: "Hold.", focus: "Wait")
        }
        store.liveCoachEnabled = true
        try tick(store, timer: 10)
        #expect(store.requestLiveTip())
        await Task.yield()
        store.context?.offeredAugmentIDs = [1029, 1071, 1087]
        #expect(store.requestAI())
        #expect(!store.askingLiveTip)
        var sample = try #require(store.context)
        let path = store.overlayBuildItemIDs
        for time in 548...558 {
            sample.gameTime = Double(time)
            let wave = MayhemWaveClock(gameTime: sample.gameTime, firstWaveSpawnTime: 55)
            let clock = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [17], wave: wave)
            store.observeTactics(sample, clock: clock, crit: nil)
            #expect(!store.requestLiveTip(force: true))
            #expect(store.overlayBuildItemIDs == path)
        }
        await Task.yield()
        #expect(store.liveTip == nil && store.liveTipHistory.isEmpty && !store.canAskLiveTip)
        store.enterStandby(status: "Match over")
    }

    @MainActor @Test func retireHoldTipsAsSoonAsTheSpawnOrFightChanges() async throws {
        for category in [SubscriptionLiveTip.Category.tempo, .reset] {
            let store = try fixture { _, _ in
                .init(category: category, urgency: .action, headline: "Hold", tip: "Save your clear.", focus: "Wait")
            }
            var sample = try #require(store.context)
            sample.gold = 2200
            func tick(_ time: Double, stall: Bool = false) {
                sample.gameTime = time
                store.context = sample
                let wave = MayhemWaveClock(gameTime: time, firstWaveSpawnTime: 55)
                let clock = MayhemFightClock.project(selfTimer: 0, team: stall ? [9] : [], enemies: stall ? [] : [18], wave: wave)
                store.observeTactics(sample, clock: clock, crit: nil)
            }
            tick(548)
            #expect(store.requestLiveTip(force: true))
            try await finish(store)
            tick(549)
            #expect(store.liveTip != nil)
            tick(555, stall: category == .tempo)
            #expect(store.liveTip == nil && store.liveTipHistory.count == 1)
        }
    }

    @MainActor @Test func diagnosticsContainOnlyDeliveryMetadata() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let store = try fixture(logger: logger) { input, _ in
            if input.gameTime == 70 { throw SubscriptionAIError(.invalidResponse, code: "excluded") }
            return .init(category: .fight, urgency: .action, headline: "Adapt", tip: "Save R.", focus: "Peel")
        }
        store.liveCoachEnabled = true
        try tick(store, timer: 45)
        #expect(store.requestLiveTip())
        try await finish(store)
        // A new poll advances both clocks. Keep the context fresh so this
        // tests game-time expiry even during a concurrent rendering run.
        store.context?.capturedAt = Date()
        #expect(store.requestLiveTip(force: true))
        store.context?.gameTime = 61
        store.context?.capturedAt = Date()
        try await finish(store)
        #expect(store.liveTipHistory.count == 1)
        store.context?.gameTime = 70
        store.context?.capturedAt = Date()
        #expect(store.requestLiveTip(force: true))
        try await finish(store)
        store.context?.capturedAt = Date()
        #expect(store.requestLiveTip(force: true))
        store.enterStandby(status: "Match over")
        await logger.flush()
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let rows = try files.flatMap { try Data(contentsOf: $0).split(separator: 10) }
        let events = try rows.compactMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            .filter { $0["event"] as? String == "live_coach" }
        #expect(events.compactMap { $0["trigger"] as? String } == ["death", "manual", "manual", "manual"])
        #expect(events.compactMap { $0["outcome"] as? String } == ["delivered", "dropped", "error", "dropped"])
        #expect(events.compactMap { $0["reason"] as? String } == ["hud", "expired", "invalidResponse", "cancelled"])
        for event in events {
            #expect(Set(event.keys) == ["event", "ts", "trigger", "outcome", "latencyMs", "reason"])
            #expect((event["latencyMs"] as? Int ?? -1) >= 0)
        }
    }

    @MainActor @Test func usageLimitPausesAndLateTipsCannotCrossMatches() async throws {
        let limited = try fixture { _, _ in throw SubscriptionAIError(.usageLimit) }
        limited.liveCoachEnabled = true
        try tick(limited, timer: 10)
        #expect(limited.requestLiveTip())
        try await finish(limited)
        #expect(!limited.liveCoachEnabled && !limited.automaticAI && !limited.requestLiveTip())
        let store = try fixture { _, _ in
            try? await Task.sleep(nanoseconds: 100_000_000)
            return .init(category: .fight, urgency: .alert, headline: "Stale", tip: "Hold.", focus: "Wait")
        }
        store.liveCoachEnabled = true
        try tick(store, timer: 10)
        #expect(store.requestLiveTip())
        await Task.yield()
        store.resetSelections()
        try await Task.sleep(nanoseconds: 5_000_000)
        #expect(store.liveTip == nil && store.liveTipHistory.isEmpty && !store.askingLiveTip)
        store.selectedModel = "not-listed"
        #expect(!store.requestLiveTip(force: true))
    }
}

extension MayhemLiveCoachTests {
    @MainActor @Test func immediateClockDoesNotSpendAnAutomaticRequestOnAShortDeath() async throws {
        let store = try fixture { _, _ in
            .init(category: .fight, urgency: .action, headline: "Peel", tip: "Cover Ashe.", focus: "Sett")
        }
        store.liveCoachEnabled = true
        try tick(store, timer: 5)
        #expect(store.fightClock?.macro == "BUY · 5v5 ON RESPAWN")
        #expect(!store.requestLiveTip() && store.schedule.automaticCount == 0)
        try tick(store, timer: 9)
        #expect(!store.requestLiveTip())
        try tick(store, timer: 0)
        #expect(!store.requestLiveTip() && !store.showsLiveTipInHUD)
        try tick(store, timer: 15)
        #expect(store.requestLiveTip())
        try await finish(store)
        #expect(store.liveTip?.headline == "Peel")
        store.observePicker(.init(cards: [], skillAnchors: [:], summary: "", anvilVisible: true))
        #expect(!store.showsLiveTipInHUD)
        store.observePicker(.init(cards: [], skillAnchors: [:], summary: "", anvilVisible: false))
        #expect(store.showsLiveTipInHUD)
    }

    @MainActor @Test func purchaseAdviceRetiresWhetherShoppingBeforeOrAfterDelivery() async throws {
        for early in [false, true] {
            let store = try fixture { _, _ in
                .init(category: .fight, urgency: .action, headline: "Buy boots", tip: "Dodge the hook.", focus: "Stay back")
            }
            store.liveCoachEnabled = true
            try tick(store, timer: 18)
            #expect(store.requestLiveTip())
            if !early {
                try await finish(store)
                #expect(store.showsLiveTipInHUD)
            }
            store.context?.ownedItemIDs = [3006]
            try tick(store, timer: 12)
            try await finish(store)
            #expect(!store.showsLiveTipInHUD && store.liveTip == nil)
            #expect(store.liveTipHistory.count == 1)
        }
    }
}
