import Foundation
import MayhemLiveCore
import RiftCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct TacticalPriorityTests {
    private var opponents: [MayhemPlayer] {
        [
            .init(championKey: "braum", name: "Braum", level: 17, items: [3084, 3065, 3110], kills: 12, augments: [1041, 1353], isDead: false),
            .init(championKey: "jinx", name: "Jinx", level: 15, items: [3031, 6676, 3032, 3006], kills: 11, deaths: 3, assists: 8, isDead: false),
            .init(championKey: "soraka", name: "Soraka", level: 14, items: [6617], assists: 12, isDead: false),
            .init(championKey: "kassadin", name: "Kassadin", level: 16, items: [3089], kills: 9, deaths: 4, augments: [3051], isDead: false),
            .init(championKey: "zed", name: "Zed", level: 14, kills: 2, deaths: 4, isDead: false)
        ]
    }

    @Test func roleChangesAndDeadCarryPromotion() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        var state = MayhemContext(championKey: "volibear", championName: "Volibear", level: 15,
            enemies: opponents, buildIntent: .bruiser)
        func selection() -> MayhemTargetPriority.Selection { MayhemTargetPriority.rank(context: state, catalog: data) }
        #expect(selection().marks.map(\.id) == ["jinx"])
        #expect(selection().marks.first?.target.reason == "3 items")
        state.buildIntent = .tank
        #expect(selection().marks.map(\.call) == [.lock, .focus])
        #expect(selection().marks.map(\.id) == ["kassadin", "jinx"])
        state.championKey = "sona"
        state.buildIntent = .enchanter
        #expect(selection().marks.first?.call == .peel)
        state.championKey = "ashe"
        state.buildIntent = .auto
        #expect(selection().marks.map(\.call) == [.focus, .watch])
        #expect(selection().marks.last?.target.reason == "Blue Barrier")
        let before = selection()
        state.enemies.reverse()
        #expect(selection() == before)
        state.enemies[3].isDead = true
        #expect(selection().ranked.first?.id == before.ranked[1].id)
        #expect(selection().ranked.allSatisfy { $0.id != "jinx" })
        state.enemies[3].isDead = false
        #expect(selection() == before)
    }

    @Test func observedPowerAndAugmentsChangeScoresWithoutInventingBounties() throws {
        var data = try OfflineDecisionAuditTests.catalog()
        let base = MayhemPlayer(championKey: "syndra", name: "ignored", level: 14, isDead: false)
        var state = MayhemContext(championKey: "zed", championName: "Zed", level: 14, enemies: [base])
        func target() throws -> MayhemTargetPriority.Target {
            try #require(MayhemTargetPriority.rank(context: state, catalog: data).ranked.first)
        }
        let start = try target()
        #expect(start.name == "Syndra")
        for id in [1225, 1048, 1129, 1029, 1005] {
            state.enemies[0].augments = [id]
            #expect(try target().score > start.score, "\(id)")
        }
        for id in [1353, 1041] {
            state.enemies[0].augments = [id]
            #expect(try target().score < start.score)
        }
        data.augments[3051] = .init(id: 3051, name: "Different card")
        state.enemies[0].augments = [3051]
        #expect(try target() == start)
        state.enemies[0].killStreak = 4
        #expect(try target().reason == "4 streak")
        state.enemies[0] = base
        state.momentum = .init(hotEnemyChampionKey: "syndra", hotEnemyRecentKills: 4)
        #expect(try target().score > start.score)
    }

    @Test func unknownsDuplicatesAndPartialTeamsNeverCallAnAce() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        var state = MayhemContext(championKey: "ashe", championName: "Ashe", enemies: opponents)
        for i in state.enemies.indices { state.enemies[i].isDead = true }
        func priority() -> MayhemTargetPriority.Selection { MayhemTargetPriority.rank(context: state, catalog: data) }
        #expect(priority().allDown && priority().marks.isEmpty)
        state.enemies[2].isDead = nil
        #expect(!priority().visible)
        state.enemies.remove(at: 2)
        #expect(!priority().visible)
        state.enemies.append(state.enemies[0])
        #expect(!priority().visible)
    }

    @Test func fullRosterEveryAliveMaskAndIntent() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let keys = data.champions.keys.sorted()
        #expect(keys.count == 173)
        var passes = 0, calls = 0
        let start = ProcessInfo.processInfo.systemUptime
        for (index, key) in keys.enumerated() {
            var state = MayhemContext(championKey: key, championName: key, level: 14, enemies: (1...5).map {
                let enemy = keys[(index + $0) % keys.count]
                return .init(championKey: enemy, name: enemy, level: 15, items: [3031, 3006], kills: $0, deaths: 3)
            })
            let choices = MayhemBuildIntent.availableIntents(for: key, catalog: data,
                routes: MayhemMetaPriors.bundled.empiricalBuilds(for: key).map(\.items))
            for intent in (getenv("AEGIS_ALL_INTENTS") == nil ? choices : MayhemBuildIntent.allCases) {
                state.buildIntent = intent
                for mask in 0..<32 {
                    for i in state.enemies.indices { state.enemies[i].isDead = mask & (1 << i) != 0 }
                    let plan = MayhemTargetPriority.rank(context: state, catalog: data)
                    let alive = Set(state.enemies.filter { $0.isDead == false }.map(\.championKey))
                    let selected = Set(plan.marks.map(\.id))
                    if Set(plan.ranked.map(\.id)) != alive || plan.allDown != alive.isEmpty ||
                        selected.count != plan.marks.count || !selected.isSubset(of: alive) ||
                        selected.isEmpty != alive.isEmpty || selected.count > 2 {
                        Issue.record("Invalid priority for \(key), \(intent) mask \(mask)")
                        return
                    }
                    passes += 1
                    calls += selected.count
                }
            }
        }
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        print("AEGIS25 targeting checks=\(passes) marks=\(calls) meanMs=\(elapsed / Double(passes))")
    }

    @Test func oneLocalFrameYieldsOnlyTransientDeathAndKillRun() throws {
        let names = ["Ashe", "Ahri", "Jinx", "Lulu", "Braum", "Zed", "Kassadin", "Sona", "Vayne", "Jax"]
        let players: [[String: Any]] = names.enumerated().map { index, name in
            ["summonerName": "fixture\(index)", "rawChampionName": "Character_\(name)_Name",
             "championName": name, "level": 15, "team": index < 5 ? "ORDER" : "CHAOS",
             "isDead": index == 6, "respawnTimer": 9.5]
        }
        var events: [[String: Any]] = (0..<4).map { index in
            ["EventName": "ChampionKill", "EventID": index, "EventTime": 200 + index,
             "KillerName": "fixture5", "VictimName": "fixture\(index)"]
        }
        events.append(events[0])
        func read(_ eventBlock: [String: Any]? = nil) throws -> LiveClient.GameFrame {
            let json: [String: Any] = ["gameData": ["gameMode": "KIWI", "gameTime": 211],
                "allPlayers": players, "events": eventBlock ?? ["Events": events],
                "activePlayer": ["summonerName": "fixture0", "level": 15, "currentGold": 1200,
                                  "championStats": ["currentHealth": 900, "maxHealth": 2250]]]
            return try JSONDecoder().decode(LiveClient.GameFrame.self, from: JSONSerialization.data(withJSONObject: json))
        }
        func mapped(_ frame: LiveClient.GameFrame) throws -> MayhemContext {
            try MayhemLiveProjection.sanitizedMayhemContext(game: frame.gameData, roster: frame.allPlayers, active: frame.activePlayer,
                                                  events: frame.events?.events)
        }
        let frame = try read()
        let context = try mapped(frame)
        #expect(context.enemies.count == 5)
        #expect(context.enemies.first?.killStreak == 4 && context.enemies.first?.isDead == false)
        #expect(context.enemies[1].isDead == true && frame.activePlayer.healthFraction == 0.4)
        let payload = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
        #expect(!payload.contains("fixture") && !payload.contains("isDead") && !payload.contains("killStreak"))
        events.append(["EventName": "ChampionKill", "EventID": 10, "EventTime": 210,
                       "KillerName": "fixture0", "VictimName": "fixture5"])
        #expect(try mapped(read()).enemies.first?.killStreak == 0)
        let broken = try read(["Events": ["unexpected layout"]])
        #expect(broken.events == nil && broken.activePlayer.healthFraction == 0.40)
        #expect(try mapped(broken).enemies[1].isDead == true)
    }

    @Test func actionWindowsUseFirstDefenderAndDrainAcrossPolls() throws {
        let wave = MayhemWaveClock(gameTime: 548, firstWaveSpawnTime: 55)
        let go = try #require(MayhemFightClock.project(selfTimer: 0, team: [], enemies: [10, 25], wave: wave))
        #expect(go.signal.stamp == "GO 5v3" && go.signal.seconds == 10)
        #expect(go.signal.urgency == .emerald && go.firstDefender == 10)
        let window = try #require(MayhemClockWindow(go.signal, previous: nil, uptime: 100))
        #expect(window.fraction(at: 100) == 1 && window.fraction(at: 105) == 0.5)
        let next = try #require(MayhemClockWindow(.init(.go, .emerald, "GO 5v3", 8), previous: window, uptime: 102))
        #expect(next.fraction(at: 102) == 0.8 && next.fraction(at: 112) == 0)
        #expect(MayhemFightClockCanvas.scenario(548)?.signal.kind == .cutSoon)
        #expect(MayhemFightClockCanvas.scenario(556)?.signal.kind == .cutNow)
        #expect(MayhemReturnCanvas.scenario(0)?.signal.kind == .holdGate)
        let regroup = try #require(MayhemReturnCanvas.scenario(2)?.signal)
        #expect(regroup.kind == .holdGate && regroup.urgency == .amber && regroup.seconds == 20)
        #expect(regroup.detail?.contains("clear supers") == true)
        let back = try #require(MayhemFightClock.project(selfTimer: 0, team: [7, 14], enemies: [], wave: wave))
        #expect(back.signal.stamp == "BACK · 3v5" && back.firstAlly == 7)
    }

    @Test func takeGateRequiresAnActualRecentRespawnAndSafeNumbers() throws {
        let wave = MayhemWaveClock(gameTime: 350)
        var gate = MayhemGateTracker()
        let even = try #require(MayhemFightClock.project(selfTimer: 0, team: [], enemies: [], wave: wave))
        let down = try #require(MayhemFightClock.project(selfTimer: 0, team: [7], enemies: [], wave: wave))
        #expect(gate.update(clock: even, time: 100) == .none)
        #expect(gate.update(clock: MayhemReturnCanvas.scenario(0), time: 101) == .none)
        #expect(gate.update(clock: down, time: 109) == .hold)
        #expect(gate.update(clock: even, time: 116) == .ready)
        #expect(gate.update(clock: even, time: 120) == .none)
    }

    @MainActor @Test func optInPersistsAndOnlyFourTransitionsCanSound() throws {
        let key = "test-clock-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: key))
        defer { preferences.removePersistentDomain(forName: key) }
        let store = MayhemLiveStore(defaults: preferences)
        #expect(!store.fightClockAudioEnabled)
        store.fightClockAudioEnabled = true
        let other = MayhemLiveStore(defaults: preferences)
        #expect(other.fightClockAudioEnabled)
        other.isPreview = true
        other.fightClockAudioEnabled = false
        #expect(store.fightClockAudioEnabled && preferences.bool(forKey: MayhemLiveStore.clockAudioKey))
        var gate = MayhemClockAudioGate()
        #expect(gate.transition(to: .cutNow, uptime: 0, enabled: true, live: true) == nil)
        #expect(gate.transition(to: .reset, uptime: 1, enabled: false, live: true) == nil)
        #expect(gate.transition(to: .teamLow, uptime: 2, enabled: true, live: false) == nil)
        #expect(gate.transition(to: .go, uptime: 3, enabled: true, live: true) == nil)
        #expect(gate.transition(to: .cutNow, uptime: 4, enabled: true, live: true) == "Pop")
        #expect(gate.transition(to: .takeGate, uptime: 23.999, enabled: true, live: true) == nil)
        #expect(gate.transition(to: .reset, uptime: 24, enabled: true, live: true) == "Tink")
        #expect(gate.transition(to: .reset, uptime: 45, enabled: true, live: true) == nil)
        #expect(gate.transition(to: .takeGate, uptime: 46, enabled: true, live: true) == "Glass")
        #expect(gate.transition(to: .teamLow, uptime: 66, enabled: true, live: true) == "Basso")
    }

    @Test func timersDescribeTheActionInsteadOfUnrelatedReturns() throws {
        let base = try #require(MayhemFightClockCanvas.scenario(548, defending: true))
        #expect(base.signal.kind == .supers && base.signal.seconds == 7 && base.firstAlly == 5)
        let wave = MayhemWaveClock(gameTime: 556.4, firstWaveSpawnTime: 55)
        let even = try #require(MayhemFightClock.project(selfTimer: 0, team: [19], enemies: [14], wave: wave))
        #expect(even.signal.stamp == "WAVE NOW" && even.signal.seconds == 3)
        let defended = try #require(MayhemFightClock.project(selfTimer: 0, team: [10], enemies: [],
            bridge: .init(allyInhibDown: true)))
        #expect(defended.signal.kind == .supers && defended.signal.seconds == nil)
    }

    @MainActor @Test func compactCombatAdvancesWithEachDeathAndUsesTheNarrowLayout() throws {
        let stages = MayhemCombatCanvas.samples()
        #expect(stages.count == 3)
        #expect(stages[0].targetPriority?.marks.map(\.id) == ["jinx", "kassadin"])
        #expect(stages[1].targetPriority?.marks.first?.id != "jinx")
        #expect(stages[2].targetPriority?.allDown == true)
        #expect(stages[0].spike?.contains("Kassadin") == true && stages[2].spike == nil)
        for store in stages {
            let priority = try #require(store.targetPriority)
            #expect(!store.canClickBuildPanel && CompactAdvice.preferredWidth(for: store) == 246)
            #expect(!store.compactCallouts(priority).contains(where: { $0.contains("Kassadin") }))
            #expect(priority.ranked.count == store.fightClock?.now.them)
            let renderer = ImageRenderer(content: CompactAdvice(store: store).environment(\.displayScale, 2))
            renderer.scale = 2
            let rendered = try #require(renderer.cgImage)
            #expect(rendered.width == 492 && rendered.height == 2 * Int(CompactAdvice.preferredHeight(for: store)))
        }
    }
}
