import Foundation
import Testing
import RiftCore
import MayhemSubscriptionAI
@testable import MayhemLiveCore
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemAdaptivePressureTests {
    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        return try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
    }

    @Test func levelCurveItemsPermanentBonusesAndUnobservedStacks() throws {
        let source = Data(#"""
        {"data":{"Malphite":{"name":"Malphite","tags":["Tank"],"stats":{
          "armor":37,"armorperlevel":4.95,"spellblock":32,"spellblockperlevel":2.05,
          "hp":640,"hpperlevel":104,"attackspeed":0.73,"attackspeedratio":0.638
        }},"Ashe":{"name":"Ashe","tags":["Marksman"]}}}
        """#.utf8)
        let champions = try MayhemCatalogDecoder.champions(from: source)
        #expect(champions["malphite"]?.baseAttackSpeed == 0.73)
        #expect(champions["malphite"]?.attackSpeedRatio == 0.638)
        let data = MayhemCatalog(items: [
            3047: .init(id: 3047, name: "Plated Steelcaps", stats: ["FlatArmorMod": 25]),
            3065: .init(id: 3065, name: "Spirit Visage", stats: ["FlatSpellBlockMod": 50, "FlatHPPoolMod": 400])
        ], champions: champions)
        var sample = MayhemContext(championKey: "kayle", championName: "Kayle", enemies: [
            .init(championKey: "malphite", name: "Invalid", level: 2, items: [3047, 3065],
                  augments: [3265, 3264, 1041, 1013]),
            .init(championKey: "ashe", name: "Invalid", level: 1)
        ])
        let p = MayhemBuildPlanner.pressure(sample, data)
        let armor = 37 + 4.95 * 0.72 + (25 + 20) * 1.25
        let mr = 32 + 2.05 * 0.72 + (50 + 20) * 1.25
        #expect(p.enemyArmorTotals == [armor, 26])
        #expect(p.enemyMRTotals == [mr, 30])
        #expect(p.averageEnemyArmor == (armor + 26) / 2 && p.frontlineEnemyArmor == armor)
        #expect(p.averageEnemyMR == (mr + 30) / 2 && p.frontlineEnemyMR == mr)
        #expect(abs(p.itemHealth[0] - (1900 + (640 + 104 * 0.72 + 1900) * 0.35)) < 0.001)
        sample.enemies[0].augments = [3049, 1353]
        sample.enemies[0].level = 18
        let high = MayhemBuildPlanner.pressure(sample, data)
        #expect(high.frontlineEnemyArmor == 37 + 17 * 4.95 + 25)
        #expect(high.itemHealth[0] == 400)
        #expect(high.armorAugments == 1 && high.healthAugments == 1)
        #expect(high.callouts.first == "Malphite · Armored Impact")
    }

    @Test func counterPurchasesReactToEnemyAugments() throws {
        let shop = try catalog()
        func first(_ key: String, _ gear: [Int], _ options: [Int], _ id: Int) throws -> Int {
            var data = shop
            data.items = data.items.filter { gear.contains($0.key) || options.contains($0.key) }
            let state = MayhemContext(championKey: key, championName: key, level: 14, gameTime: 960,
                enemies: [.init(championKey: "ashe", name: "Fixture", level: 14, augments: [id])], ownedItemIDs: gear)
            let plans = MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes
            return try #require(plans.first?.itemIDs.first)
        }
        #expect(try first("zed", [6692, 3158, 3142], [6695, 6694], 3051) == 6695)
        #expect(try first("riven", [6692, 3158, 6610], [3071, 6333], 3049) == 3071)
        #expect(try first("caitlyn", [3031, 3006, 6676], [3036, 3033], 1015) == 3033)
        #expect(try first("ornn", [3084, 3111, 3065], [3110, 3143, 4401], 1225) == 3110)
        #expect(try first("ornn", [3084, 3111, 3065], [3110, 3143, 4401], 1048) == 3143)
        #expect(try first("ahri", [6655, 3020, 3089], [3157, 4645], 1006) == 3157)
    }

    @Test func loadoutsWorkBeforePurchasesAndDetectionsDoNotInflateCounts() throws {
        let data = try catalog()
        var sample = MayhemContext(championKey: "zed", championName: "Zed", allies: [
            .init(championKey: "lux", name: "Fixture", summonerSpells: ["Exhaust"])
        ], enemies: [
            .init(championKey: "ashe", name: "Fixture", augments: [1225, 1022], keystone: "Lethal Tempo", summonerSpells: ["Exhaust", "Mark"]),
            .init(championKey: "jinx", name: "Fixture", keystone: "Hail of Blades", summonerSpells: ["Mark", "Barrier"]),
            .init(championKey: "vayne", name: "Fixture", keystone: "Press the Attack", summonerSpells: ["Exhaust", "Mark"]),
            .init(championKey: "malphite", name: "Fixture", keystone: "Guardian", summonerSpells: ["Heal"]),
            .init(championKey: "xerath", name: "Fixture", augments: [1015, 1037], keystone: "Fleet Footwork")
        ])
        sample.summonerSpells = ["Exhaust", "Flash"]
        sample.momentum = .init(hotEnemyChampionKey: "jinx", hotEnemyRecentKills: 3)
        let p = MayhemBuildPlanner.pressure(sample, data)
        #expect(p.attackBuilds.count == 3 && p.attackAugments == 1 && p.attacks > 3)
        #expect(p.enemySnowballCount == 3 && p.diveThreat)
        #expect(p.enemyExhaustCount == 2 && p.allyExhaustCount == 2 && p.enemyBarrierHealCount == 2)
        #expect(p.shieldThreat >= 1 && p.healingThreat == 2 && p.needsWounds)
        #expect(p.callouts == ["Hot Jinx", "Xerath · Circle of Death"])
        #expect(p.augmentWarnings.count == 2)
        sample.enemies[1].augments = [3051]
        #expect(MayhemBuildPlanner.pressure(sample, data).callouts.first == "Hot Jinx · Blue Barrier")
        sample.enemies[1].augments = [2144, 3264]
        let shielded = MayhemBuildPlanner.pressure(sample, data)
        #expect(shielded.shieldThreat > p.shieldThreat && shielded.armorAugments == 0 && shielded.magicResistAugments == 1)
        #expect(p.summonerSignals == ["3 Marks", "2 Exhaust", "2 Barrier/Heal"])
    }

    @Test func projectedPurchasesAccountForConsumedComponentsAndCaps() throws {
        let data = MayhemCatalog(items: [
            1: .init(id: 1, name: "Component", stats: ["FlatCritChanceMod": 0.15, "PercentAttackSpeedMod": 0.10]),
            2: .init(id: 2, name: "Finished", stats: ["FlatCritChanceMod": 0.25, "PercentAttackSpeedMod": 0.30])
        ])
        var state = MayhemContext(championKey: "jinx", championName: "Jinx", ownedItemIDs: [1])
        state.liveStats = .init(attackSpeed: 1.5, critChance: 0.75)
        let projected = try #require(MayhemBuildPlanner.projectedStats(state, inventory: [2], catalog: data))
        #expect(abs((projected.critChance ?? 0) - 0.85) < 0.0001)
        #expect(projected.attackSpeed == 1.625)
        state.liveStats = .init(attackSpeed: 2.48, critChance: 0.95)
        let capped = try #require(MayhemBuildPlanner.projectedStats(state, inventory: [2], catalog: data))
        #expect(capped.attackSpeed == 2.5 && capped.critChance == 1)
    }

    @Test func capAndPenetrationBreakpointsChangeThePurchase() throws {
        let data = try catalog()
        var state = MayhemContext(championKey: "jinx", championName: "Jinx", level: 16, gameTime: 925,
                                  ownedItemIDs: [3031, 3006, 6672])
        func next(_ choices: [Int]) throws -> Int {
            var subset = data
            subset.items = data.items.filter { choices.contains($0.key) || state.ownedItemIDs.contains($0.key) }
            return try #require(MayhemCoachEngine.analyze(context: state, catalog: subset,
                routeCandidates: [choices]).itemRoutes.first?.itemIDs.first)
        }
        state.liveStats = .init(attackSpeed: 1.1, critChance: 0.25)
        #expect(try next([6676, 3072]) == 6676)
        state.liveStats?.critChance = 1
        #expect(try next([6676, 3072]) == 3072)
        state.liveStats = .init(attackSpeed: 1.1, critChance: 0.25)
        #expect(try next([3153, 3072]) == 3153)
        state.liveStats?.attackSpeed = 2.5
        #expect(try next([3153, 3072]) == 3072)
        state.liveStats = nil
        state.enemies = [.init(championKey: "ashe", name: "Fixture", level: 1)]
        let low = MayhemBuildPlanner.pressure(state, data)
        #expect(low.penetrationAdvantage(fraction: 0.30, magic: false) < 0)
        #expect(low.penetrationAdvantage(fraction: 0.40, magic: true) < 0)
        state.enemies[0].level = 18
        state.enemies[0].items = [3110, 3143, 4401, 3065]
        let high = MayhemBuildPlanner.pressure(state, data)
        #expect(high.penetrationAdvantage(fraction: 0.30, magic: false) > 0.15)
        #expect(high.penetrationAdvantage(fraction: 0.40, magic: true) > 0.15)
        #expect(try next([3036, 3072]) == 3036)
        state.championKey = "ahri"
        state.championName = "Ahri"
        state.ownedItemIDs = [6655, 3020, 3089]
        let mage = MayhemBuildPlanner.profile(context: state, catalog: data, guide: [])
        let staff = try #require(data.items[3135])
        #expect(!low.needsCounter(staff, for: mage, empiricalItemPickRates: [:]))
        #expect(high.needsCounter(staff, for: mage, empiricalItemPickRates: [:]))
        #expect(try next([3135, 4645]) == 3135)
    }

    @MainActor @Test func deathSnapshotRejectsUntrustedLabelsAndKeepsCombatFacts() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store, scenario: .death)
        var sample = try #require(store.context)
        sample.allies[0].augments = [3049]
        sample.allies[0].keystone = "HiddenAlias"
        sample.enemies[0].name = "HiddenAlias"
        sample.enemies[0].summonerSpells = ["HiddenAlias", "Mark"]
        let input = try #require(SubscriptionLiveCoachInput.snapshot(sample, catalog: store.data.catalog,
            trigger: .death, confirmed: [1054], future: [3115], threats: store.overlayThreats + ["HiddenAlias"],
            spike: "HiddenAlias", clock: store.fightClock, bridge: nil))
        let encoded = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        for label in ["Blue Barrier", "Armored Impact", "Electrocute", "Mark", "attackSpeed", "critDamage",
                      "averageEnemyArmor", "frontlineEnemyArmor", "averageEnemyMR", "frontlineEnemyMR",
                      "hotEnemyChampion", "Kassadin", "recentTeamKillDelta", "secondsSinceLastAce", "ACE AGAINST"] {
            #expect(encoded.contains(label), "\(label)")
        }
        #expect(!encoded.contains("HiddenAlias"))
        #expect(encoded.components(separatedBy: "Armored Impact").count >= 3)
        let before = MayhemDecisionTracker.decisionSignature(sample)
        sample.liveStats?.currentHealth = 150
        sample.liveStats?.resourceValue = 341
        sample.momentum?.secondsSinceLastAce = 9
        #expect(MayhemDecisionTracker.decisionSignature(sample) == before)
        sample.liveStats?.critChance = 1
        #expect(MayhemDecisionTracker.decisionSignature(sample) != before)
    }

    @MainActor @Test func quickTagsMergeCorrectAndExpireWithTheMatch() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store)
        let sample = try #require(store.context)
        let key = sample.enemies[0].championKey
        let ally = sample.allies[0].championKey
        var frame = ScannedHints(cards: [], skillAnchors: [:], summary: "", capturedAt: sample.capturedAt,
            relicScan: .init(scoreboardVisible: true, readings: []), scoreboardAugments: [key: [3049], "unknown": [3051]])
        frame.anvilVisible = true
        store.observeScoreboard(frame)
        #expect(store.context?.enemies[0].augments == [])
        frame.anvilVisible = false
        store.observeScoreboard(frame)
        store.toggleTeamAugment(3051, championKey: key, enemy: true)
        store.toggleTeamAugment(3049, championKey: ally, enemy: false)
        #expect(store.context?.enemies[0].augments == [3049, 3051])
        store.toggleTeamAugment(3049, championKey: key, enemy: true)
        store.observeScoreboard(frame)
        var fresh = sample
        store.applyTeamAugments(to: &fresh)
        #expect(fresh.enemies[0].augments == [3051] && fresh.allies[0].augments == [3049])
        store.resetSelections(newMatch: false)
        #expect(store.context?.enemies[0].augments == [] && store.context?.allies[0].augments == [])
        store.toggleTeamAugment(3051, championKey: key, enemy: true)
        store.enterStandby(status: "Ended")
        var next = sample
        store.applyTeamAugments(to: &next)
        #expect(next.enemies[0].augments.isEmpty)
    }

    @Test func timerOCRAcceptsInitialTwoMinutesOnlyOnTab() {
        let timer = RecognizedLine(text: "2:00 2:01 1:59", x: 0.5, y: 0.98, width: 0.20, height: 0.02, confidence: 0.9)
        #expect(HealthRelicRecognition.scan(lines: [timer]).readings.isEmpty)
        let roster = (0..<10).map { index in
            RecognizedLine(text: "Fixture", x: index.isMultiple(of: 2) ? 0.3 : 0.7,
                           y: 0.20 + Double(index) * 0.055, width: 0.15, height: 0.02, confidence: 0.8)
        }
        let scan = HealthRelicRecognition.scan(lines: roster + [timer])
        #expect(scan.readings.map(\.remaining) == [120, 119])
    }

    @Test func relicCellsRequireTwoConsistentObservationsAndExpireInGameTime() {
        var sync = MayhemRelicClock()
        func observe(_ time: Double, _ seconds: Int, x: Double = 0.529) {
            sync.observe(.init(scoreboardVisible: true, readings: [.init(remaining: seconds, x: x)]), at: time)
        }
        observe(200, 34)
        observe(201, 18)
        #expect(sync.deadlines.isEmpty)
        observe(202, 17)
        observe(203, 7, x: 0.559)
        observe(204, 6, x: 0.559)
        observe(205, 30, x: 0.42)
        let wave = MayhemWaveClock(gameTime: 205, mode: .kiwi, relicDeadlines: sync.deadlines)
        #expect(wave.relicSeconds == [3: 14, 4: 5] && wave.nextRelic == "RELIC 4 · 5s")
        #expect(MayhemWaveClock(gameTime: 220, mode: .kiwi, relicDeadlines: sync.deadlines).relicSeconds.isEmpty)
    }
}
