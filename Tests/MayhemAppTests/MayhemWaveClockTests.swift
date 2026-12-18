import Foundation
import Testing
@testable import MayhemLiveCore
import RiftCore
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemWaveClockTests {
    @Test func firstReturnOverridesParityAndAnOldAce() throws {
        let wave = MayhemWaveClock(gameTime: 548, firstWaveSpawnTime: 55)
        let ace = MayhemBridgeState(momentum: .init(lastAceTeam: "ally", secondsSinceLastAce: 22))
        for first in [3.7, 6.9, 11.0] {
            let clock = try #require(MayhemFightClock.project(selfTimer: 0, team: [3], enemies: [first, 19, 31],
                                                               wave: wave, gold: 2400))
            #expect(clock.deadline == 31 && clock.firstDefender == Int(first))
            #expect(!clock.canCut && clock.macro == "SHOVE & RESET")
        }
        let late = try #require(MayhemFightClock.project(selfTimer: 0, team: [], enemies: [3.9, 19, 31],
                                                          wave: wave, bridge: ace, gold: 900))
        #expect(!late.isResetWindow && late.macro == "DEFENDER IN 3s · STEP BACK")
        let noShop = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [8], wave: wave, gold: 10)
        #expect(noShop?.isResetWindow == false)
    }

    @Test func baseExposureOutranksRelicsAndGreedyResets() throws {
        let wave = MayhemWaveClock(gameTime: 118)
        var bridge = MayhemBridgeState(enemyInhibDown: true, momentum: .init(lastAceTeam: "ally", secondsSinceLastAce: 3))
        let empty = [13.2, 18, 20, 22, 25]
        let end = try #require(MayhemFightClock.project(selfTimer: 0, team: [], enemies: empty,
                                                         wave: wave, bridge: bridge, gold: 3500))
        #expect(!end.isResetWindow && end.macro?.contains("NEXUS") == true)
        #expect(end.guidance?.contains("13s") == true)
        bridge.momentum = nil
        for seconds in [11.9, 12, 13] {
            let clock = try #require(MayhemFightClock.project(selfTimer: 0, team: [], enemies: [seconds, 14, 21, 25, 44],
                wave: wave, bridge: bridge, gold: 3500))
            #expect(clock.isResetWindow == (seconds < 12))
            #expect((clock.macro?.contains("NEXUS") == true) == (seconds >= 12))
        }
        bridge.momentum = .init(lastAceTeam: "ally", secondsSinceLastAce: 3)
        bridge.allyInhibDown = true
        for enemies in [empty, []] {
            let clock = try #require(MayhemFightClock.project(selfTimer: 0, team: [], enemies: enemies,
                                                               wave: wave, bridge: bridge, gold: 3500))
            #expect(!clock.canCut && clock.macro == "CLEAR SUPER MINIONS FIRST")
            #expect(clock.waveBadge?.contains("DEF · SUPER") == true)
        }
    }

    @MainActor @Test func anAffordableCoreAloneCannotTellYouToResetOrStayDead() {
        let core = MayhemBuyPoint(state: .ready, title: "RESET READY", detail: "Core", cost: 2200, gap: 0)
        #expect(MayhemBuyBanner(buy: core).heading == "CAN AFFORD")
        #expect(MayhemBuyBanner(buy: core, resetWindow: true).heading == "RESET READY")
        #expect(MayhemBuyBanner(buy: core, shopping: true).heading == "BUY NOW")
        let near = MayhemBuyPoint(state: .hold, title: "HOLD", detail: "Core", cost: 2200, gap: 200)
        #expect(MayhemBuyBanner(buy: near, shopping: true).heading == "NEXT CORE")
    }
    @Test func activeHealthDecodesAndClampsWithoutInventingMissingStats() throws {
        func player(_ stats: String) throws -> ActivePlayer {
            let json = #"{"level":12,"currentGold":1100,"championStats":\#(stats)}"#
            return try JSONDecoder().decode(ActivePlayer.self, from: Data(json.utf8))
        }
        let active = try player(#"{"currentHealth":800,"maxHealth":2000}"#)
        #expect(active.championStats?.currentHealth == 800 && active.championStats?.maxHealth == 2000)
        #expect(active.healthFraction == 0.4)
        #expect(try player(#"{"critChance":1}"#).healthFraction == nil)
        #expect(try player(#"{"currentHealth":20,"maxHealth":0}"#).healthFraction == nil)
        #expect(try player(#"{"currentHealth":-1,"maxHealth":100}"#).healthFraction == 0)
        #expect(try player(#"{"currentHealth":120,"maxHealth":100}"#).healthFraction == 1)
    }

    @MainActor @Test func lowHealthSurvivorCanCutWithEnoughGoldAndTime() throws {
        let active = try JSONDecoder().decode(ActivePlayer.self, from: Data(
            #"{"summonerName":"self","level":12,"currentGold":1100,"championStats":{"currentHealth":800,"maxHealth":2000}}"#.utf8))
        let rows: [[String: Any]] = (0..<10).map { index in
            ["summonerName": index == 0 ? "self" : "fixture\(index)", "championName": "Champion", "level": 12,
             "team": index < 5 ? "A" : "B", "isDead": index == 9, "respawnTimer": 24]
        }
        let roster = try JSONDecoder().decode([LiveRosterPlayer].self, from: JSONSerialization.data(withJSONObject: rows))
        let wave = MayhemWaveClock(gameTime: 548, firstWaveSpawnTime: 55)
        let clock = try #require(MayhemFightClock.read(active: active, roster: roster, wave: wave))
        #expect(clock.order == .press && clock.healthFraction == 0.4 && clock.canCut)
        let store = MayhemLiveStore()
        var sample = MayhemContext(championKey: "kayle", championName: "Kayle", gold: 1100, gameTime: 548)
        store.observeTactics(sample, clock: clock, crit: nil)
        #expect(store.fightClock?.macro == "HOLD 7s → CUT WAVE & RESET")
        sample.gold = 1099
        store.observeTactics(sample, clock: clock, crit: nil)
        #expect(store.fightClock?.isResetWindow == false)
        for hp: Double? in [nil, 0.401, 1] {
            let push = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [24], wave: wave, gold: 1100, healthFraction: hp)
            #expect(push?.isResetWindow == false)
        }
        let stall = MayhemFightClock.project(selfTimer: 0, team: [24], enemies: [], wave: wave, gold: 1100, healthFraction: 0.2)
        #expect(stall?.isResetWindow == false)
    }

    @Test func anchorAndSpawnStreamHaveNoCumulativeRounding() {
        let initial = MayhemWaveClock(gameTime: 12)
        #expect(initial.waveNumber == 0 && initial.secondsSinceLastSpawn == nil)
        #expect(initial.secondsToNextSpawn == 33 && initial.estimated && !initial.isSpawningNow)
        for (time, spawning) in [(49.99, false), (50.0, true), (54.0, true), (54.01, false), (75, true)] {
            #expect(MayhemWaveClock(gameTime: time, firstWaveSpawnTime: 50).isSpawningNow == spawning)
        }
        let late = MayhemWaveClock(gameTime: 50.25 + 25 * 117 + 18, firstWaveSpawnTime: 50.25)
        #expect(late.waveNumber == 118 && late.secondsSinceLastSpawn == 18)
        #expect(late.secondsToNextSpawn == 7 && !late.estimated)
        #expect(late.waveDenialSeconds == 42)
        #expect(MayhemWaveClock(gameTime: 548).isSpawningNow)
        #expect(MayhemWaveClock(gameTime: 548, firstWaveSpawnTime: 50).secondsToNextSpawn == 2)
        #expect(MayhemWaveClock(gameTime: .nan, firstWaveSpawnTime: .infinity).secondsToNextSpawn == 45)
    }

    @Test func cannonRotationsAndRelicWindows() {
        let flags = [44.0, 45, 70, 95, 120].map { MayhemWaveClock(gameTime: $0).nextIsCannon }
        #expect(flags == [false, false, true, false, true])
        func cannon(_ time: Double, _ first: Double = 50) -> Bool {
            MayhemWaveClock(gameTime: time, firstWaveSpawnTime: first, mode: .kiwi).nextIsCannon
        }
        #expect(cannon(75) && !cannon(100) && !cannon(125) && cannon(150))
        #expect(!cannon(625) && cannon(650) && !cannon(675))
        #expect(!cannon(845, 45) && cannon(870, 45))
        #expect(cannon(1475) && cannon(1500) && cannon(1525))
        #expect(MayhemWaveClock(gameTime: 109.99).relicAlert == nil)
        #expect(MayhemWaveClock(gameTime: 117).relicAlert == "Relic in 3s · step up 3s early")
        #expect(MayhemWaveClock(gameTime: 120).relicAlert != nil)
        #expect(MayhemWaveClock(gameTime: 121).relicAlert == nil)
    }

    @Test func onlyStructureIDsAndServerTimeInfluenceBridgeState() throws {
        let raw = #"""
        {"Events":[
            {"EventID":1,"EventName":"MinionsSpawning","EventTime":50.25,"KillerName":"Private#123"},
            {"EventID":2,"EventName":"TurretKilled","EventTime":198,"TurretKilled":"Turret_T1_C_05_A"},
            {"EventID":3,"EventName":"TurretKilled","EventTime":215,"TurretKilled":"Turret_T1_C_05_A"},
            {"EventID":4,"EventName":"TurretKilled","EventTime":219,"TurretKilled":"Turret_T2_C_05_A"},
            {"EventID":5,"EventName":"TurretKilled","EventTime":221,"TurretKilled":"Chaos_Turret_C_04"},
            {"EventID":6,"EventName":"InhibKilled","EventTime":258,"InhibKilled":"Barracks_T2_C1"},
            {"EventID":7,"EventName":"InhibKilled","EventTime":269,"InhibKilled":"Order_Inhibitor"},
            {"EventID":8,"EventName":"InhibRespawned","EventTime":489,"InhibKilled":"Order_Inhibitor"},
            {"EventID":9,"EventName":"TurretKilled","EventTime":319,"TurretKilled":"Turret_T12_C"},
            {"EventID":10,"EventName":"TurretKilled","EventTime":519,"TurretKilled":"Turret_T1_C_04_A"},
            {"EventID":11,"EventName":"MinionsSpawning","EventTime":75.25}
        ]}
        """#
        let events = try JSONDecoder().decode(LiveEventData.self, from: Data(raw.utf8)).events
        let order = try #require(MayhemBridgeState.read(events: events, activeTeam: "ORDER", gameTime: 500))
        #expect(order.firstWaveSpawnTime == 50.25 && order.allyTurretsDown == 1 && order.enemyTurretsDown == 2)
        #expect(order.enemyInhibDown && !order.allyInhibDown)
        let restored = events + [LiveGameEvent(id: 12, name: "InhibRespawned", time: 491, inhibRespawned: "Barracks_T2_C1")]
        #expect(MayhemBridgeState.read(events: restored, activeTeam: "ORDER", gameTime: 500)?.enemyInhibDown == false)
        let chaos = try #require(MayhemBridgeState.read(events: events.reversed(), activeTeam: "CHAOS", gameTime: 500))
        #expect(chaos.allyTurretsDown == 2 && chaos.enemyTurretsDown == 1 && chaos.allyInhibDown && !chaos.enemyInhibDown)
        #expect(MayhemBridgeState.read(events: events, activeTeam: nil, gameTime: 500) == nil)
        #expect(!String(describing: order).contains("Private"))
    }

    @Test func sevenSecondHoldAndNoSuicidalWaitWhenOutnumbered() throws {
        let hold = try #require(MayhemFightClockCanvas.scenario(548))
        #expect(hold.wave?.secondsToNextSpawn == 7 && hold.macro == "HOLD 7s → CUT WAVE & RESET")
        #expect(hold.guidance?.contains("~42s") == true)
        let cut = try #require(MayhemFightClockCanvas.scenario(556))
        #expect(cut.wave?.isSpawningNow == true && cut.macro == "CLEAR WAVE + RESET NOW")
        #expect(MayhemFightClockCanvas.scenario(560)?.macro == "SHOVE & RESET")
        let stall = try #require(MayhemFightClockCanvas.scenario(548, defending: true))
        #expect(stall.order == .stall && stall.guidance?.contains("Hexgate") == true && stall.macro?.contains("WAVE-CLEAR") == true)
        let fading = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [3], wave: hold.wave, gold: 3200)
        #expect(fading?.order == .disengage && fading?.isResetWindow == false)
        let tooLate = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [5], wave: hold.wave, gold: 2300)
        #expect(tooLate?.canCut == false && tooLate?.macro == "SHOVE & RESET")
        let push = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [24], wave: hold.wave)
        #expect(push?.macro?.contains("ESCORT") == true)
        let shop = MayhemFightClock.project(selfTimer: 7, team: [7], enemies: [20, 22], wave: hold.wave, gold: 2300)
        #expect(shop?.order == .shop && shop?.macro?.contains("BUY") == true)
    }

    @MainActor @Test func missingEventPollKeepsAnchorUntilMatchEnds() throws {
        let store = MayhemLiveStore()
        let c = MayhemContext(championKey: "kayle", championName: "Kayle", gold: 2300, gameTime: 548)
        let base = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [], wave: .init(gameTime: c.gameTime))
        store.observeTactics(c, clock: base, crit: nil, bridge: .init(firstWaveSpawnTime: 50))
        store.observeTactics(c, clock: base, crit: nil)
        #expect(store.fightClock?.wave?.secondsToNextSpawn == 2)
        store.enterStandby(status: "Offline")
        store.observeTactics(c, clock: base, crit: nil)
        #expect(store.fightClock?.wave?.estimated == true)
    }
}

extension MayhemWaveClockTests {
    @Test func shortParityAtRespawnDoesNotSendThePlayerIntoATrap() throws {
        let wave = MayhemWaveClock(gameTime: 600)
        let blocked = try #require(MayhemFightClock.project(selfTimer: 7.1, team: [7.1, 15.4, 20],
                            enemies: [8.8, 10.4, 18], wave: wave))
        #expect(blocked.returnStep?.score == "3v3" && blocked.deadline == 8)
        #expect(blocked.regroupStep?.score == "5v5" && blocked.regroupStep?.second == 20)
        #expect(blocked.macro == "HOLD GATE · 5v5 IN 20s")
        let safe = try #require(MayhemFightClock.project(selfTimer: 5.2, team: [5.2], enemies: [6.5], wave: wave))
        #expect(safe.macro == "BUY · 5v5 ON RESPAWN" && safe.regroupStep == nil)
        let base = try #require(MayhemFightClock.project(selfTimer: 5, team: [5, 10], enemies: [],
                        wave: wave, bridge: .init(allyInhibDown: true)))
        #expect(base.macro == "BUY · CLEAR SUPERS AT BASE")
        #expect(base.guidance?.contains("clear") == true && !base.canCut && !base.isResetWindow)
    }

    @Test func projectionMatchesSecondBySecondEnumeration() throws {
        var tested = 0
        for mine in [0.2, 6.0, 16.9, 36.4] {
            for friend in [1.4, 5, 7, 9, 15.1, 21, 35, 40.5] {
                for foe in [1.2, 4.9, 9, 12.5, 17, 27, 50] {
                    for extra in 0...4 {
                        let team = [mine] + (0..<extra).map { friend + Double($0 * 3) }
                        let enemies = (0...extra).map { foe + Double($0 * 2) }
                        let clock = try #require(MayhemFightClock.project(selfTimer: mine, team: team, enemies: enemies))
                        let start = Int(ceil(mine))
                        func safe(_ second: Int) -> Bool {
                            for t in second...(second + 4) {
                                let us = 5 - team.filter { $0 > Double(t) }.count
                                let them = 5 - enemies.filter { $0 >= Double(t + 1) }.count
                                if us < them { return false }
                            }
                            return true
                        }
                        let first = (start...70).first(where: safe)
                        #expect(clock.regroupStep?.second == (first == start ? nil : first))
                        tested += 1
                    }
                }
            }
        }
        #expect(tested == 1120)
    }
}
