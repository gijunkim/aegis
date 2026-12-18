import Foundation
import Testing
import RiftCore
import MayhemLiveCore
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemLiveTelemetryTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func active(_ stats: String = "{}") throws -> ActivePlayer {
        try decode(ActivePlayer.self, #"""
        {"riotId":"Fixture0#00","level":12,"currentGold":500,"championStats":\#(stats),
         "fullRunes":{"keystone":{"id":8112,"displayName":"FixtureRawLabel"}}}
        """#)
    }

    private let championKeys = ["Ashe", "Brand", "Caitlyn", "Nami", "Tristana",
                                "Kassadin", "GnarBig", "Malphite", "Amumu", "Kayle"]
    private let keystones = ["Lethal Tempo", "Press the Attack", "Fleet Footwork", "Summon Aery", "Hail of Blades",
                             "Conqueror", "Grasp of the Undying", "Aftershock", "Guardian", "Dark Harvest"]
    private let spells = ["Heal", "Ignite", "Barrier", "Exhaust", "Cleanse", "Ghost", "Clarity", "Mark", "Mark", "Mark"]

    private func roster() throws -> [LiveRosterPlayer] {
        try championKeys.indices.map { index in
            let raw = keystones[index].replacingOccurrences(of: " ", with: "")
            let side = index < 5 ? "CHAOS" : "ORDER"
            return try decode(LiveRosterPlayer.self, #"""
            {"riotId":"Fixture\#(index)#00","summonerName":"Legacy\#(index)","riotIdGameName":"Fixture\#(index)",
             "level":12,"team":"\#(side)","championName":"FixtureLabel","rawChampionName":"game_character_displayname_\#(championKeys[index])",
             "runes":{"keystone":{"rawDisplayName":"perk_displayname_\#(raw)","displayName":"FixtureRawLabel"},
                      "primaryRuneTree":{"id":8000},"secondaryRuneTree":{"rawDisplayName":"FixtureSecondary"}},
             "summonerSpells":{"summonerSpellOne":{"rawDisplayName":"GeneratedTip_SummonerSpell_SummonerFlash_DisplayName"},
                               "summonerSpellTwo":{"displayName":"\#(spells[index])"}}}
            """#)
        }
    }

    private func game() throws -> GameStats {
        try decode(GameStats.self, #"{"gameTime":500,"gameMode":"KIWI"}"#)
    }

    @Test func allTenLoadoutsIncludeOnlyRecognizedNames() throws {
        let players = try roster()
        #expect(players[1].runes?.primaryRuneTree?.id == 8000)
        #expect(players[2].runes?.secondaryRuneTree?.rawDisplayName == "FixtureSecondary")
        let context = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: active())
        #expect(context.isMayhem == true)
        #expect(context.keystone == keystones[0])
        #expect(context.summonerSpells == ["Flash", spells[0]])
        let others = context.allies + context.enemies
        #expect(others.compactMap(\.keystone) == Array(keystones.dropFirst()))
        #expect(others.map(\.summonerSpells) == spells.dropFirst().map { ["Flash", $0] })
        #expect(others.allSatisfy { $0.augments.isEmpty })
        try assertNoNames(context)
    }

    @Test func partialAndUnknownLoadoutsStayPrivate() throws {
        var players = try roster()
        players[0].runes = nil
        players[2].runes = try decode(ActivePlayer.Runes.self, #"{"keystone":{"rawDisplayName":"perk_displayname_Fixture","displayName":"FixtureRawLabel"}}"#)
        players[7].summonerSpells = try decode(LiveSummonerSpells.self, #"""
        {"summonerSpellOne":{"rawDisplayName":"GeneratedTip_SummonerSpell_SummonerSnowball_DisplayName"},
         "summonerSpellTwo":{"displayName":"FixtureRawLabel"}}
        """#)
        let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: active())
        #expect(sample.keystone == "Electrocute")
        #expect(sample.allies[1].keystone == nil)
        #expect(sample.enemies[2].summonerSpells == ["Mark"])
        for name in ["Electrocute", "Arcane Comet", "First Strike", "Phase Rush", "Glacial Augment", "Unsealed Spellbook"] {
            let runes = try decode(ActivePlayer.Runes.self, #"{"keystone":{"displayName":"\#(name)"}}"#)
            #expect(MayhemLoadout.keystone(runes.keystone) == name)
        }
        let current = try decode(ActivePlayer.Runes.self, #"{"keystone":{"id":8230,"rawDisplayName":"perk_displayname_PhaseRush"}}"#)
        #expect(MayhemLoadout.keystone(current.keystone) == "Stormraider's Surge")
        try assertNoNames(sample)
    }

    private func assertNoNames(_ sample: MayhemContext) throws {
        let encoded = String(decoding: try JSONEncoder().encode(sample), as: UTF8.self)
        for marker in ["Fixture", "Legacy", "#00", "riotId", "summonerName", "Acer", "KillerName", "Assisters", "rawDisplayName"] {
            #expect(!encoded.contains(marker))
        }
    }

    @Test func legacyPlayerDefaultsAndNewPlayerRoundTrip() throws {
        var old = try decode(MayhemPlayer.self, #"{"championKey":"ashe","name":"Ashe","level":10,"items":[]}"#)
        #expect(old.augments.isEmpty && old.summonerSpells.isEmpty && old.keystone == nil)
        old.augments = [3051]
        old.keystone = "Lethal Tempo"
        old.summonerSpells = ["Flash", "Mark"]
        let data = try JSONEncoder().encode(old)
        #expect(try JSONDecoder().decode(MayhemPlayer.self, from: data) == old)
    }

    @Test func liveStatUnitsAndFieldsRoundTripAtBoundary() throws {
        let raw = #"""
        {"abilityHaste":45,"abilityPower":300,"armor":80,"armorPenetrationFlat":5,
         "armorPenetrationPercent":32,"attackDamage":170,"attackSpeed":1.95,
         "bonusArmorPenetrationPercent":10,"bonusMagicPenetrationPercent":15,"critChance":75,
         "critDamage":175,"currentHealth":1400,"healShieldPower":12,"lifeSteal":20,
         "magicLethality":6,"magicPenetrationFlat":18,"magicPenetrationPercent":40,
         "magicResist":95,"maxHealth":2250,"moveSpeed":400,"omnivamp":7,"physicalLethality":15,
         "resourceMax":720,"resourceValue":540,"tenacity":30}
        """#
        let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: active(raw))
        let expected = MayhemLivePlayerStats(abilityHaste: 45, abilityPower: 300, armor: 80,
            armorPenetrationFlat: 5, armorPenetrationPercent: 0.32, attackDamage: 170, attackSpeed: 1.95,
            bonusArmorPenetrationPercent: 0.1, bonusMagicPenetrationPercent: 0.15,
            critChance: 0.75, critDamage: 1.75, currentHealth: 1400, healShieldPower: 0.12, lifeSteal: 0.2,
            magicLethality: 6, magicPenetrationFlat: 18, magicPenetrationPercent: 0.4, magicResist: 95,
            maxHealth: 2250, moveSpeed: 400, omnivamp: 0.07, physicalLethality: 15, resourceMax: 720,
            resourceValue: 540, tenacity: 0.3)
        #expect(sample.liveStats == expected)
        let fractional = String(decoding: try JSONEncoder().encode(expected), as: UTF8.self)
        #expect(try active(fractional).championStats?.mayhemStats == expected)
        #expect(try active().championStats?.mayhemStats == MayhemLivePlayerStats())
    }

    @Test func retainedResistanceAndInvalidValuesAreNotOverstated() throws {
        let input = try active(#"""
        {"armorPenetrationPercent":1,"magicPenetrationPercent":0.625,
         "bonusArmorPenetrationPercent":1,"bonusMagicPenetrationPercent":1,
         "critChance":1.25,"critDamage":0,"maxHealth":-5,"resourceMax":0}
        """#)
        let stats = try #require(input.championStats?.mayhemStats)
        #expect(stats.armorPenetrationPercent == 0)
        #expect(stats.magicPenetrationPercent == 0.375)
        #expect(stats.bonusArmorPenetrationPercent == 0 && stats.bonusMagicPenetrationPercent == 0)
        #expect(stats.critChance == 1 && stats.critDamage == nil)
        #expect(stats.maxHealth == nil && stats.resourceMax == 0)
        let bad = MayhemLivePlayerStats(attackDamage: .infinity, attackSpeed: -1, critChance: .nan, tenacity: -3)
        #expect(bad == MayhemLivePlayerStats())
    }

    @Test func killFeedWindowsDeduplicateAndStripNames() throws {
        let feed = try decode(LiveEventData.self, #"""
        {"Events":[
            {"EventID":1,"EventName":"ChampionKill","EventTime":410,"VictimName":"Fixture0","KillerName":"Fixture6#00","Assisters":["Fixture8"]},
            {"EventID":2,"EventName":"ChampionKill","EventTime":440,"KillerName":"Fixture6"},
            {"EventID":3,"EventName":"ChampionKill","EventTime":456,"KillerName":"Legacy6"},
            {"EventID":3,"EventName":"ChampionKill","EventTime":456,"KillerName":"Legacy6"},
            {"EventID":4,"EventName":"Multikill","EventTime":456,"KillStreak":3,"KillerName":"Fixture6"},
            {"EventID":5,"EventName":"ChampionKill","EventTime":457,"KillerName":"Fixture1"},
            {"EventID":6,"EventName":"Ace","EventTime":490,"Acer":"Fixture1","AcingTeam":"CHAOS"},
            {"EventID":7,"EventName":"Ace","EventTime":455,"AcingTeam":"ORDER"},
            {"EventID":8,"EventName":"ChampionKill","EventTime":409.9,"KillerName":"Fixture6"},
            {"EventID":9,"EventName":"ChampionKill","EventTime":500.1,"KillerName":"Fixture6"},
            {"EventID":10,"EventName":"ChampionKill","EventTime":500,"KillerName":"UnknownFixture"}
        ]}
        """#)
        #expect(feed.events[0].victimName == "Fixture0")
        #expect(feed.events[0].assisters == ["Fixture8"])
        #expect(feed.events[4].killStreak == 3)
        #expect(feed.events[6].acer == "Fixture1")
        let context = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: active(), events: feed.events)
        #expect(context.momentum == MayhemMomentum(hotEnemyChampionKey: "gnar", hotEnemyRecentKills: 3,
            lastAceTeam: "ally", secondsSinceLastAce: 10, recentTeamKillDelta: -1))
        try assertNoNames(context)
    }

    @Test func partialEventsDoNotEraseValidEventsAndIDZeroDeduplicates() throws {
        let feed = try decode(LiveEventData.self, #"""
        {"Events":[{},{"EventName":"Ace","AcingTeam":"ORDER"},
           {"EventID":0,"EventName":"ChampionKill","EventTime":490,"KillerName":"Fixture6","Assisters":false},
           {"EventID":0,"EventName":"ChampionKill","EventTime":490,"KillerName":"Fixture6"},
           {"EventName":"ChampionKill","EventTime":495,"KillerName":"Fixture6"},
           {"EventName":"Multikill","EventTime":495,"KillerName":"Fixture6","KillStreak":3}]}
        """#)
        let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: active(), events: feed.events)
        #expect(sample.momentum?.recentTeamKillDelta == -2)
        #expect(sample.momentum?.hotEnemyRecentKills == 3)
        #expect(sample.momentum?.lastAceTeam == nil)
        try assertNoNames(sample)
    }

    @Test func aliasesFailClosedAndMultikillCanStandAlone() throws {
        var players = try roster()
        players[5].riotIdGameName = "Shared"
        players[6].riotIdGameName = "Shared"
        let events: [LiveGameEvent] = [
            .init(id: 1, name: "Multikill", time: 500, killerName: "Shared", killStreak: 5),
            .init(id: 2, name: "Multikill", time: 490, killerName: "Fixture5#00", killStreak: 3),
            .init(id: 3, name: "Ace", time: 455, acer: "Fixture5"),
            .init(id: 4, name: "ChampionKill", time: 499, killerName: "Fixture1", victimName: "Fixture0")
        ]
        let result = MayhemLiveProjection.momentum(events: events, roster: players, activeTeam: "CHAOS", gameTime: 500)
        #expect(result == MayhemMomentum(hotEnemyChampionKey: "kassadin", hotEnemyRecentKills: 3,
            lastAceTeam: "enemy", secondsSinceLastAce: 45, recentTeamKillDelta: 0))
        let expired = MayhemLiveProjection.momentum(events: events, roster: players, activeTeam: "CHAOS", gameTime: 581)
        #expect(expired == MayhemMomentum())
    }

    @Test func aceCallsRespectCurrentNumbers() throws {
        let wave = MayhemWaveClock(gameTime: 500)
        let push = MayhemBridgeState(momentum: .init(lastAceTeam: "ally", secondsSinceLastAce: 4))
        let defend = MayhemBridgeState(momentum: .init(lastAceTeam: "enemy", secondsSinceLastAce: 8))
        let alive = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [12, 20, 30], wave: wave, bridge: push, gold: 3000)
        #expect(alive?.macro == "ACE · ESCORT WAVE & CUT NEXT")
        #expect(alive?.isResetWindow == false)
        let dead = MayhemFightClock.project(selfTimer: 9, team: [9, 18, 28], enemies: [], wave: wave, bridge: defend)
        #expect(dead?.order == .shop)
        #expect(dead?.macro == "ACE AGAINST · STALL & CLEAR")
        let even = MayhemFightClock.project(selfTimer: 0, team: [], enemies: [], wave: wave, bridge: push)
        #expect(even?.macro == nil)
    }
}
