import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct TacticalHealthTests {
    private let evenWave = MayhemWaveClock(gameTime: 538, firstWaveSpawnTime: 55)
    private let hurt = MayhemSquadHealth(allyHPFractions: [0.10, 0.25, 0.349, 0.92],
                                        ready: [true, true, false, false], confidence: .confirmed)
    private let fit = MayhemSquadHealth(allyHPFractions: [0.98, 0.85, 0.63, 0.71],
                                       ready: [true, false, true, true], confidence: .confirmed)
    private let low = MayhemEnemyBarSummary(visibleEnemyBars: 3, lowHealthEnemies: 2, averageEnemyHP: 0.41, confidence: .confirmed)
    private let full = MayhemEnemyBarSummary(visibleEnemyBars: 3, lowHealthEnemies: 0, averageEnemyHP: 0.78, confidence: .confirmed)

    private func clock(_ squad: MayhemSquadHealth? = nil, _ enemies: MayhemEnemyBarSummary? = nil, hp: Double? = 0.91,
                       gold: Double = 200, me: Double = 0, team: [Double] = [], opposing: [Double] = [],
                       bridge: MayhemBridgeState? = nil) throws -> MayhemFightClock {
        try #require(MayhemFightClock.project(selfTimer: me, team: team, enemies: opposing, wave: evenWave,
            bridge: bridge, gold: gold, healthFraction: hp, squad: squad, enemyBars: enemies))
    }

    @Test func evenNumbersAreUnsafeWhenChunked() throws {
        let back = try clock(hurt, full)
        #expect(back.signal.kind == .teamLow && back.signal.urgency == .crimson && back.signal.stamp == "BACK · TEAM LOW")
        #expect(back.squadHealth.allyLowCount == 3 && back.squadHealth.allyUltsReady == 2)
        #expect(back.guidance == back.signal.detail && back.macro == back.signal.stamp)
        let four = MayhemSquadHealth(allyHPFractions: [0.35, 0.35, 0.37], ready: [false, false, true], confidence: .confirmed)
        let fourVsFour = try clock(four, full, hp: 0.40, team: [18], opposing: [20])
        #expect(fourVsFour.signal.kind == .teamLow && fourVsFour.squadHealth.allyLowCount == 0)
        #expect(try clock(hurt, low).signal.kind != .teamLow)
        #expect(try clock(hurt, low).signal.kind != .cleanup)
        #expect(try clock(hurt, nil).signal.kind == .teamLow)
        #expect(try clock(hurt, full, team: [12], opposing: [10]).squadHealth.confidence == .unavailable)
    }

    @Test func exactHPThresholdAndFallback() throws {
        let edge = try clock(hp: 0.40, gold: 1100)
        #expect(edge.signal.kind == .lowHP && edge.signal.urgency == .crimson)
        #expect(edge.squadHealth.selfHPFraction == 0.40 && edge.squadHealth.confidence == .unavailable)
        #expect((0...4).allSatisfy { edge.allyPip($0) == nil })
        #expect(try clock(hp: 0.401, gold: 1100).signal.kind != .lowHP)
        #expect(try clock(hp: 0.40, gold: 1099).signal.kind != .lowHP)
        #expect(try clock(hp: 0.10, gold: 2100, opposing: [18]).signal.kind == .lowHP)
        for unknown: Double? in [nil, -.infinity, .nan, 1.1, -0.1] {
            let c = try clock(fit, low, hp: unknown, gold: 1100)
            #expect(c.healthFraction == nil && c.allyPip(0) == nil)
            #expect(c.signal.kind != .lowHP && c.signal.kind != .cleanup)
        }
        #expect(try clock(nil, nil, opposing: [16, 17]).signal.kind == .go)
        #expect(try clock(nil, nil).signal.kind == .wave)
        #expect(try clock(nil, nil, team: [15, 19]).signal.kind == .back)
    }

    @Test func pipsUseOnlyObservedSlotsAndKeepExactSelf() throws {
        let c = try clock(fit, full, hp: 0.738)
        #expect(c.allyPip(0) == .init(fraction: 0.738, ready: false))
        #expect(c.allyPip(1) == .init(fraction: 0.98, ready: true))
        #expect(c.allyPip(2) == .init(fraction: 0.85, ready: false))
        #expect(c.allyPip(4) == .init(fraction: 0.71, ready: true))
        #expect(c.allyPip(5) == nil && c.allyPip(-1) == nil)
        let unknown = MayhemSquadHealth(allyHPFractions: [0.1, 0.2, 0.1, .nan],
                                        ready: [true, true, true, true], confidence: .confirmed)
        #expect(unknown.allyUltsReady == 0 && unknown.allyHPFractions.isEmpty)
        #expect(MayhemEnemyBarSummary(visibleEnemyBars: 6, lowHealthEnemies: 3, averageEnemyHP: 0.7, confidence: .confirmed).confidence == .unavailable)
        #expect(MayhemEnemyBarSummary(visibleEnemyBars: 2, lowHealthEnemies: 4, averageEnemyHP: 0.2, confidence: .confirmed).confidence == .unavailable)
    }

    @Test func advantageAndCleanupRequirePositiveEvidence() throws {
        let finish = try clock(fit, low)
        #expect(finish.signal.kind == .cleanup && finish.signal.urgency == .emerald && finish.signal.stamp == "CLEANUP · 2 LOW")
        #expect(try clock(fit, low, opposing: [15]).signal.kind == .cleanup)
        #expect(try clock(nil, low).signal.kind != .cleanup)
        #expect(try clock(fit, nil).signal.kind != .cleanup)
        #expect(try clock(fit, full).signal.kind != .ults)
        #expect(try clock(fit, full, opposing: [16, 19]).signal.kind == .ults)
        #expect(try clock(fit, full, bridge: .init(enemyInhibDown: true)).signal.kind == .ults)
        #expect(try clock(fit, full, opposing: [6, 19]).signal.kind == .back)
        #expect(try clock(fit, low, opposing: [2, 19]).signal.kind == .back)
        #expect(try clock(fit, low, bridge: .init(allyInhibDown: true)).signal.kind == .supers)
        #expect(try clock(fit, low, hp: 0.3, gold: 1100).signal.kind == .lowHP)
        let dead = try clock(fit, low, hp: 0, gold: 3100, me: 12, team: [12])
        #expect(dead.signal.kind == .shop && dead.visionRequest?.selfDead == true)
        #expect(dead.enemyBars.confidence == .unavailable && dead.visionRequest?.alliesAlive == 4)
        #expect(dead.allyPip(0) == .init(fraction: 0.98, ready: true))
        #expect(dead.allyPip(3) == .init(fraction: 0.71, ready: true) && dead.allyPip(4) == nil)
        #expect(try clock(me: 12, team: [12, 14, 16, 18, 22]).visionRequest == nil)
    }

    @MainActor @Test func evidenceExpiresAndCannotCrossRosterOrOverrideAPI() throws {
        let store = MayhemLiveStore()
        store.healthVisionEnabled = true
        let sample = MayhemContext(championKey: "ashe", championName: "Ashe", gameTime: 538)
        let initial = try clock()
        store.observeTactics(sample, clock: initial, crit: nil)
        let now = Date(), request = try #require(initial.visionRequest)
        let reading = MayhemVisionReading(capturedAt: now, request: request, squad: fit, enemies: low, scanMs: 1.7)
        store.observeSquadVision(reading, at: now)
        #expect(store.fightClock?.signal.kind == .cleanup)
        store.observeTactics(sample, clock: try clock(hp: 0.61), crit: nil)
        #expect(store.fightClock?.allyPip(0)?.fraction == 0.61)
        #expect(reading.valid(for: request, at: now + 2.8))
        store.observeSquadVision(reading, at: now + 3.01)
        #expect(store.fightClock?.signal.kind == .wave && store.fightClock?.allyPip(1) == nil)
        #expect(!reading.valid(for: request, at: now - 1))
        store.observeSquadVision(reading, at: now)
        store.observeTactics(sample, clock: try clock(opposing: [23]), crit: nil)
        #expect(store.fightClock?.signal.kind == .go && store.fightClock?.allyPip(1) == nil)
        store.observeSquadVision(reading, at: now)
        #expect(store.fightClock?.signal.kind == .go)
        var changed = request
        changed.lifeMask = 0x100
        #expect(!reading.valid(for: changed, at: now))
        store.observeTactics(sample, clock: nil, crit: nil)
        #expect(store.fightClock == nil)
    }

    @MainActor @Test func diagnosticsAreThrottledAggregatesOnly() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let logger = MayhemSessionLogger(directory: dir)
        let store = MayhemLiveStore(sessionLogger: logger)
        store.healthVisionEnabled = true
        let sample = MayhemContext(championKey: "ashe", championName: "Ashe", gameTime: 538)
        store.context = sample
        let initial = try clock(), request = try #require(initial.visionRequest)
        store.observeTactics(sample, clock: initial, crit: nil)
        let now = Date()
        for i in 0...24 {
            let instant = now + Double(i) * 0.25
            store.observeSquadVision(.init(capturedAt: instant, request: request, squad: fit, enemies: low, scanMs: 2.356), at: instant)
        }
        store.observeSquadVision(nil)
        logger.endSession()
        await logger.flush()
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let file = try #require(files.first { $0.pathExtension == "jsonl" })
        let rows = try Data(contentsOf: file).split(separator: 10).compactMap { line in
            try JSONSerialization.jsonObject(with: line) as? [String: Any]
        }.filter { $0["event"] as? String == "squad_vision" }
        #expect(rows.count == 2)
        for row in rows {
            #expect(Set(row.keys) == ["event","ts","allyRows","allyLow","allyUlts","enemyBars","enemyLow","scanMs","confidence"])
            #expect(row["scanMs"] as? Double == 2.36 && row["enemyLow"] as? Int == 2)
            #expect(row["confidence"] as? String == "ally_confirmed enemy_confirmed")
        }
    }
}

extension TacticalHealthTests {
    @Test func allShoppingSuperAceAndHealthConflicts() throws {
        // One defender down allows team-low warnings. Five down also tests
        // the open-Nexus signal without relying on a recent Ace event.
        for mask in 0..<64 {
            let dead = mask & 1 != 0, defend = mask & 2 != 0, exposed = mask & 4 != 0
            let ace = mask & 8 != 0, lowHP = mask & 16 != 0, teamLow = mask & 32 != 0
            let bridge = MayhemBridgeState(enemyInhibDown: exposed, allyInhibDown: defend,
                momentum: ace ? .init(lastAceTeam: "ally", secondsSinceLastAce: 4) : nil)
            for wiped in [false, true] {
                let c = try clock(teamLow ? hurt : nil, nil, hp: lowHP ? 0.22 : 0.78, gold: 1250,
                    me: dead ? 8 : 0, team: dead ? [8] : [],
                    opposing: wiped ? [16, 19, 20, 24, 29] : [16], bridge: bridge)
                let expected: MayhemClockSignal.Kind
                if dead {
                    expected = .shop
                    #expect(c.signal.stamp == "BUY NOW")
                    #expect((c.signal.detail?.contains("clear supers") == true) == defend)
                } else if defend {
                    expected = .supers
                } else if ace || (exposed && wiped) {
                    expected = .push
                    #expect(!c.isResetWindow && c.macro?.contains("RESET") != true)
                    #expect(c.guidance?.contains("wave") == true || c.guidance?.contains("minions") == true)
                } else if teamLow && !wiped {
                    expected = .teamLow
                } else {
                    expected = lowHP ? .lowHP : .go
                }
                #expect(c.signal.kind == expected, "mask \(mask), wiped \(wiped)")
            }
        }
        let gate = try clock(me: 6, team: [6, 15, 20], bridge: .init(allyInhibDown: true))
        #expect(gate.signal.stamp == "HOLD GATE" && gate.signal.detail?.contains("respawn") == true)
    }

    @MainActor @Test func healthVisionDefaultsOnHonorsOptOutAndDropsInFlightReadings() throws {
        let suite = "AegisHealthTest-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MayhemLiveStore(defaults: defaults)
        let sample = MayhemContext(championKey: "lux", championName: "Lux", gameTime: 538)
        let initial = try clock(hp: 0.72)
        store.observeTactics(sample, clock: initial, crit: nil)
        #expect(store.healthVisionEnabled && store.squadVisionRequest != nil)
        let request = try #require(store.squadVisionRequest)
        #expect(MayhemLiveStore(defaults: defaults).healthVisionEnabled)
        let reading = MayhemVisionReading(capturedAt: Date(), request: request, squad: hurt, enemies: full, scanMs: 1)
        store.observeSquadVision(reading)
        #expect(store.fightClock?.signal.kind == .teamLow)
        store.healthVisionEnabled = false
        store.observeSquadVision(reading)
        #expect(store.squadVisionRequest == nil && store.fightClock?.signal.kind == .wave)
        #expect(store.fightClock?.squadHealth.selfHPFraction == 0.72)
        #expect(store.fightClock?.squadHealth.confidence == .unavailable)
        #expect(!MayhemLiveStore(defaults: defaults).healthVisionEnabled)
        store.healthVisionEnabled = true
        #expect(MayhemLiveStore(defaults: defaults).healthVisionEnabled)
        store.healthVisionEnabled = false
        store.isPreview = true
        #expect(store.squadVisionRequest != nil)
    }
}
