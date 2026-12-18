import AppKit
import Foundation
import MayhemLiveCore
import RiftCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemTacticsTests {
    private func cards(_ ids: [Int], _ xs: [Double]) -> [RecognizedCard] {
        zip(ids, xs).map { RecognizedCard(id: $0, anchor: HintAnchor(x: $1, y: 0.56)) }
    }

    @Test func initialMaestroProbeUsesOuterAndFourthTextEvidence() {
        let ids = [1068,1020,3036]
        for xs in [[0.21,0.405,0.61], [0.39,0.60,0.801], [0.19,0.405,0.81]] {
            #expect(MayhemPicker.columns(cards(ids, xs), lines: [], minimum: 3) == 4)
        }
        let lines = [0.24, 0.41, 0.59, 0.76].map {
            RecognizedLine(text: "unresolved", x: $0, y: 0.52, width: 0.09, height: 0.03, confidence: 0.9)
        }
        let hand = cards(ids, [0.24, 0.41, 0.76])
        #expect(MayhemPicker.columns(hand, lines: lines, minimum: 3) == 4)
        #expect(MayhemPicker.columns(hand, lines: [], minimum: 3) == 4)
        #expect(MayhemPicker.columns(cards(ids, [0.24,0.59,0.76]), lines: [], minimum: 3) == 4)
        #expect(MayhemPicker.columns(cards(ids, [0.24,0.50,0.76]), lines: lines, minimum: 3) == 4)
        let regular = cards(ids, [0.309, 0.50, 0.691])
        #expect(MayhemPicker.columns(regular, lines: Array(lines.dropLast()), minimum: 3) == 3)
        #expect(MayhemPicker.columns(regular, lines: [], minimum: 4) == 4)
        #expect(MayhemPicker.columns([], lines: [], minimum: 4) == 4)
    }

    @MainActor @Test func maestroStaysLockedAcrossRoundsBlankFramesCatalogAndCaptureLoss() {
        let store = MayhemLiveStore()
        let ids = [1402,1018,2134,1310,1019,1413,1006]
        let entries = ids.map { MayhemAugment(id: $0, name: "Card \($0)", effect: "Gain health.", tags: [.health], evidence: .source) }
        store.data.catalog = .init(augments: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) }))
        store.data.loaded = true
        store.context = MayhemContext(championKey: "poppy", championName: "Poppy", level: 12, gameTime: 513)
        let full = cards([1402,1018,2134,1310], [0.19,0.39,0.61,0.81])
        let partial = cards([1019,1018,1310], [0.24,0.41,0.76])
        func read(_ row: [RecognizedCard], _ time: TimeInterval) {
            store.observeOfferedCards(row, choiceVisible: !row.isEmpty, exactTriple: !row.isEmpty, exactCardIDs: Set(row.map(\.id)),
                                      now: Date(timeIntervalSince1970: time), laneCount: 3)
        }
        read(full, 10)
        #expect(store.matchLaneCount == 4 && store.hasFreshCompleteOffer)
        read([], 20)
        store.clearDetectedOffers(reason: "scan_failed")
        store.resetSelections(newMatch: false)
        read(partial, 514)
        #expect(store.cards == partial && store.matchLaneCount == 4)
        #expect(!store.hasFreshCompleteOffer)
        #expect(store.cachedOfferSnapshot.reroll.reason == "incomplete_offer")
        #expect(!store.augmentPresentations.values.contains { $0.suggested })
        read(full, 523)
        #expect(store.hasFreshCompleteOffer && store.cards.count == 4)
        read(Array(full.prefix(3)), 525)
        #expect(!store.hasFreshCompleteOffer)
        read([], 533)
        read(cards([1402,1018,1006], [0.19,0.39,0.81]), 534)
        #expect(store.matchLaneCount == 4 && !store.hasFreshCompleteOffer)
        store.resetSelections()
        read(cards([1402,1018,1006], [0.3,0.5,0.7]), 10)
        #expect(store.matchLaneCount == 3 && store.hasFreshCompleteOffer)
    }

    @MainActor @Test func aTransportOutageIsNotANewMatchButProcessChangesAndClockRewindsAre() {
        let store = MayhemLiveStore()
        let t = Date()
        var c = MayhemContext(championKey: "poppy", championName: "Poppy", gameTime: 400)
        let full = cards([1402,1018,2134,1310], [0.19,0.39,0.61,0.81])
        #expect(store.registerGamePoll(c, now: t, pid: 17))
        store.context = c
        store.observeOfferedCards(full, choiceVisible: true, exactTriple: true)
        store.enterStandby(status: "Interrupted", matchEnded: false)
        c.gameTime = 437
        #expect(!store.registerGamePoll(c, now: t.addingTimeInterval(37), pid: 17))
        #expect(store.matchLaneCount == 4)
        #expect(store.registerGamePoll(c, now: t.addingTimeInterval(38), pid: 18))
        #expect(store.matchLaneCount == 3)
        store.observeOfferedCards(full, choiceVisible: true, exactTriple: true)
        c.gameTime = 8
        #expect(store.registerGamePoll(c, now: t.addingTimeInterval(39), pid: 18))
        #expect(store.matchLaneCount == 3)
    }

    @MainActor @Test func visibleRarityLabelsAreBoundToLanesAndClearedOnDismissal() {
        let titles = cards([1007,1028,1048], [0.31,0.50,0.69])
        func line(_ x: Double, _ text: String) -> RecognizedLine {
            .init(text: text, x: x, y: 0.62, width: 0.06, height: 0.02, confidence: 0.95)
        }
        let lines = [line(0.31,"SILVER"), line(0.5,"Prismatic"), line(0.69,"Gold")]
        let rarity = MayhemPicker.rarities(titles, in: lines, columns: 3)
        #expect(rarity == [1007:"Silver", 1028:"Prismatic", 1048:"Gold"])
        #expect(MayhemPicker.rarities(titles, in: lines + [line(0.5,"Gold")], columns: 3)[1028] == nil)
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.loaded = true
        store.context = .init(championKey: "jinx", championName: "Jinx")
        store.observePicker(.init(cards: titles, skillAnchors: [:], summary: "", exactTriple: true,
                                  choiceVisible: true, visibleRarities: rarity))
        #expect(store.cachedOfferSnapshot.rarities == rarity)
        store.observePicker(.init(cards: [], skillAnchors: [:], summary: ""))
        store.observePicker(.init(cards: titles, skillAnchors: [:], summary: "", exactTriple: true, choiceVisible: true))
        #expect(store.cachedOfferSnapshot.rarities.isEmpty)
    }

    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        return try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
    }

    @Test func recursiveCreditExactGoldHoldBootsAndFullSlots() throws {
        let core = MayhemItem(id: 1, name: "Core", totalCost: 3200, componentIDs: [2,3])
        let mid = MayhemItem(id: 2, name: "Mid", totalCost: 1000, componentIDs: [3,3], isFinished: false)
        let base = MayhemItem(id: 3, name: "Base", totalCost: 300, isFinished: false)
        let boots = MayhemItem(id: 4, name: "Greaves", totalCost: 1100, componentIDs: [3], exclusiveGroup: "Boots")
        let data = MayhemCatalog(items: [1: core, 2: mid, 3: base, 4: boots])
        func price(_ gold: Double, _ owned: [Int] = [2,3]) -> MayhemBuyPoint? {
            let sample = MayhemContext(championKey: "jinx", championName: "Jinx", gold: gold, ownedItemIDs: owned)
            return MayhemBuyPoint.make(context: sample, future: [4,1], catalog: data)
        }
        #expect(price(1449.99)?.state == .saving)
        #expect(price(1450)?.state == .hold)
        #expect(price(1899.99)?.detail == "+1g → Core")
        #expect(price(1900)?.title == "RESET READY")
        #expect(price(1900)?.detail == "Core (1900g)")
        #expect(price(2700)?.cost == 1900)
        #expect(price(3000)?.detail == "Core + Boots (3000g)")
        #expect(price(1800,[3,3,3])?.gap == 500)
        #expect(price(6000,[5,6,7,8,9,10]) == nil)
        #expect(price(6000,[2,5,6,7,8,9])?.detail == "Core (2200g)")
        #expect(price(.nan) == nil && price(-1) == nil)
    }

    @Test func sixCompletedSlotsSwitchToElixirsAnvilOrLegalMobilitySwap() throws {
        var data = try catalog()
        let gear: [String: [Int]] = [
            "jinx": [3031,3033,3085,6672,3153,3006],
            "lux": [3089,6655,3135,4645,3157,3020],
            "ornn": [3084,3083,3065,3075,2502,3111]
        ]
        for (key, name) in [("jinx","Wrath"),("lux","Sorcery"),("ornn","Iron")] {
            var c = MayhemContext(championKey: key, championName: key, gold: 500, level: 18, ownedItemIDs: gear[key]!)
            func point() -> MayhemBuyPoint? { MayhemBuyPoint.make(context: c, future: [], catalog: data) }
            #expect(point()?.detail == "Elixir of \(name) (500g)")
            c.gold = 499
            #expect(point()?.gap == 1)
            c.gold = 750
            #expect(point()?.detail == "Stat Anvil (750g)")
            c.ownedItemIDs[0] = 1037
            #expect(point() == nil)
        }
        var c = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 3000, level: 18, ownedItemIDs: gear["jinx"]!)
        let swift = MayhemItem(id: 9876, name: "Swift", effect: "Attack damage", tags: [.attackDamage,.movementSpeed],
                               evidence: .source, totalCost: 2900, stats: ["FlatPhysicalDamageMod": 90, "PercentMovementSpeedMod": 0.08],
                               isMayhemShopVerified: true)
        data.items[swift.id] = swift
        let swap = MayhemBuyPoint.make(context: c, future: [], catalog: data)
        #expect(swap?.title == "OPTIONAL BOOT SWAP" && swap?.detail == "Swift (2900g)")
        c.ownedItemIDs[5] = 3111
        #expect(MayhemBuyPoint.make(context: c, future: [], catalog: data)?.cost == 750)
    }

    @MainActor @Test func liveGoldMovesIndependentlyOfCachedRouteAndHUDHeight() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store)
        #expect(store.buyPoint?.state == .ready && store.spike == "Kassadin Lv 16 · Save CC")
        #expect(store.overlayThreats == ["Cut healing","Fed Volibear"])
        #expect(store.fightClock?.now.score == "5v3" && store.pivots.hunt.count == 4)
        let panel = CompactAdvice(store: store)
        let renderer = ImageRenderer(content: panel.environment(\.colorScheme, .dark))
        renderer.scale = 2
        let frame = try #require(renderer.cgImage)
        #expect(frame.width == 492 && frame.height == Int(CompactAdvice.preferredHeight(for: store) * 2))
        store.context?.gold = 2899.99
        #expect(store.buyPoint?.state == .hold && store.buyPoint?.gap == 1)
        store.context?.gold = 2900
        #expect(store.buyPoint?.detail == "Nashor's Tooth (2900g)")
        store.enterStandby(status: "Offline")
        #expect(store.spike == nil && store.fightClock == nil && store.pivots.hunt.isEmpty && store.buyPoint == nil)
    }

    @Test func spikeQueueSeedsSilentlyExpiresAndDoesNotRepeatAfterRebuy() throws {
        let data = try catalog()
        let enemies = ["kayle", "velkoz", "jinx", "smolder", "aurelionsol"].map {
            MayhemPlayer(championKey: $0, name: "Untrusted label", level: 15)
        }
        var sample = MayhemContext(championKey: "poppy", championName: "Poppy", level: 15, gameTime: 900, enemies: enemies)
        var tracker = MayhemSpikeTracker()
        sample.enemies[2].items = [3031]
        #expect(tracker.observe(sample, catalog: data) == nil)
        sample.enemies[0].level = 16
        sample.enemies[1].items = [3089]
        #expect(tracker.observe(sample, catalog: data) == "Kayle Lv 16 · Bait R")
        sample.gameTime += 8
        #expect(tracker.observe(sample, catalog: data)?.contains("Deathcap") == true)
        sample.gameTime += 8
        #expect(tracker.observe(sample, catalog: data) == nil)
        sample.enemies[1].items = []
        #expect(tracker.observe(sample, catalog: data) == nil)
        sample.enemies[1].items = [3089]
        #expect(tracker.observe(sample, catalog: data) == nil)
        sample.enemies[3].level = 16
        #expect(tracker.observe(sample, catalog: data)?.hasPrefix("Smolder") == true)
        sample.enemies[4].level = 16
        sample.gameTime += 9
        #expect(tracker.observe(sample, catalog: data)?.hasPrefix("Aurelion Sol") == true)
    }

    @Test func antiHealGapIsSuppressedAsSoonAsATeammateCoversIt() throws {
        let data = try catalog()
        var sample = MayhemContext(championKey: "jinx", championName: "Jinx", level: 12, gameTime: 500)
        sample.enemies = ["taric","volibear","ashe","lux","teemo"].map { .init(championKey: $0, name: $0) }
        sample.allies = ["jhin","sett","braum","kayle"].map { .init(championKey: $0, name: $0) }
        var tracker = MayhemSpikeTracker()
        #expect(tracker.observe(sample, catalog: data) == "2 sustain · 0 team GW")
        sample.allies[1].items = [3123]
        #expect(tracker.observe(sample, catalog: data) == nil)
    }

    @Test func fightClockGroupsRespawnsAndRejectsMissingTimers() throws {
        let clock = try #require(MayhemFightClock.project(selfTimer: 0, team: [3.3], enemies: [4.4,9.9,16.1]))
        #expect(clock.now.score == "4v2" && clock.order == .press && clock.deadline == 16)
        #expect(clock.steps.map(\.score) == ["5v3","5v4","5v5"])
        #expect(clock.steps.map(\.second) == [4,9,16])
        #expect(MayhemFightClock.project(selfTimer: 0, team: [10], enemies: [5,5])?.caption == "4v5 in 5s")
        #expect(MayhemFightClock.project(selfTimer: 0, team: [7.1,10], enemies: [])?.order == .stall)
        #expect(MayhemFightClock.project(selfTimer: 0, team: [], enemies: [4.9])?.order == .disengage)
        #expect(MayhemFightClock.project(selfTimer: 5.5, team: [5.5], enemies: [12,13])?.order == .shop)
        #expect(MayhemFightClock.project(selfTimer: 0, team: [9], enemies: [9]) == nil)
        #expect(MayhemFightClock.project(selfTimer: nil, team: [], enemies: [5]) == nil)
        #expect(MayhemFightClock.project(selfTimer: 0, team: [.nan], enemies: [5]) == nil)
        #expect(MayhemFightClock.project(selfTimer: 0, team: [], enemies: [0.75]) == nil)
    }

    @Test func feedUsesAliveFlagsInsteadOfKDAAndRejectsIncompleteRoster() throws {
        let active = try JSONDecoder().decode(ActivePlayer.self, from: Data(
            #"{"summonerName":"self","level":16,"currentGold":502,"championStats":{"critChance":1}}"#.utf8))
        #expect(active.championStats?.critChance == 1)
        let rows: [[String: Any]] = (0..<10).map { index in
            ["summonerName": index == 0 ? "self" : "fixture\(index)", "championName": "Champion", "level": 16,
             "team": index < 5 ? "A" : "B", "isDead": index > 7, "respawnTimer": index == 8 ? 6.4 : 15.7]
        }
        let players = try JSONDecoder().decode([LiveRosterPlayer].self, from: JSONSerialization.data(withJSONObject: rows))
        let result = try #require(MayhemFightClock.read(active: active, roster: players))
        #expect(result.deadline == 15 && result.now.score == "5v3")
        #expect(MayhemFightClock.read(active: active, roster: Array(players.dropLast())) == nil)
        var incomplete = players
        incomplete[8].respawnTimer = nil
        #expect(MayhemFightClock.read(active: active, roster: incomplete) == nil)
        var almostBack = players
        almostBack[8].respawnTimer = 0.37
        let live = try #require(MayhemFightClock.read(active: active, roster: almostBack))
        #expect(live.now.score == "5v3" && live.visionRequest?.enemiesAlive == 3)
        #expect(live.firstDefender == 1 && live.signal.kind == .back)
        almostBack[8].isDead = false
        let returned = try #require(MayhemFightClock.read(active: active, roster: almostBack))
        #expect(returned.now.score == "5v4" && returned.visionRequest?.enemiesAlive == 4)
        #expect(returned.firstDefender == 15 && returned.signal.kind == .go)
    }

    @MainActor @Test func previewsKeepLiveAdviceOnDeathAndShowTheGateDecision() throws {
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store, scenario: .death)
        #expect(store.showsLiveTipInHUD && store.fightClock?.order == .shop)
        let ace = try #require(store.fightClock)
        #expect(ace.timeline.map(\.second) == [0, 14, 20, 31])
        MayhemSnapshot.prepare(store, scenario: .tactical)
        #expect(!store.showsLiveTipInHUD && store.liveTip == nil)
        let short = try #require(MayhemReturnCanvas.scenario(0))
        #expect(short.timeline.map(\.second) == [0, 8, 9, 20])
        #expect(short.timeline.map(\.score) == ["2v3", "3v3", "3v4", "5v5"])
        #expect(short.macro?.contains("HOLD GATE") == true)
        #expect(MayhemReturnCanvas.scenario(1)?.regroupStep == nil)
        #expect(MayhemReturnCanvas.scenario(2)?.macro == "BUY · CLEAR SUPERS AT BASE")
        #expect(MayhemFightClockCanvas.scenario(548, defending: true)?.waveBadge?.contains("DEF") == true)
    }

    @MainActor @Test func everySnapshotExportsItsOwnRetinaCanvas() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let draft = MayhemSnapshot.draft()
        #expect(draft.candidates.contains { $0.personal?.watchDeaths == true })
        #expect(draft.candidates.contains { $0.personal?.badge == "You 3–0" })
        #expect(draft.winCondition != nil && draft.bestBench?.swapDeltaLabel != nil)
        #expect(draft.candidates.contains { $0.swapWarning != nil })
        try MayhemAppDelegate.renderPreviewSnapshots(to: dir)
        let kinds = (0..<6).compactMap { MayhemSquadCanvas.example($0)?.signal.kind }
        #expect(kinds == [.cleanup, .teamLow, .lowHP, .go, .ults, .push])
        for (name,w,h) in [("combat-hud",970,590),("draft-plans",1140,660), ("squad-tactics",1140,730), ("champ-select",1200,680),("ingame-tactical",1180,890),("astra-coach",1260,1160),("stat-anvils",1100,620),
                           ("match-review",1260,810),("fight-clock",1140,660), ("maestro",1140,620),
                           ("respawn",1140,660), ("review-decisions",1260,810), ("review-trends",1260,810)] {
            let file = dir.appendingPathComponent("aegis-v2-\(name).png")
            let image = try #require(NSBitmapImageRep(data: Data(contentsOf: file)))
            #expect(image.pixelsWide == 2 * w && image.pixelsHigh == 2 * h)
        }
    }
}
