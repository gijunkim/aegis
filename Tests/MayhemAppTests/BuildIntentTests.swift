import Foundation
import MayhemLiveCore
import Testing
import SwiftUI
@testable import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

struct BuildIntentTests {
    private let priors = MayhemMetaPriors.bundled

    private func plans(_ c: MayhemContext, _ catalog: MayhemCatalog) throws -> [Int] {
        let guides = priors.empiricalBuilds(for: c.championKey)
        let analysis = MayhemCoachEngine.analyze(context: c, catalog: catalog, routeCandidates: guides.map(\.items),
            routeSampleCounts: Dictionary(guides.map { ($0.items, $0.games) }, uniquingKeysWith: max),
            empiricalItemPickRates: priors.empiricalItemPickRates(for: c.championKey), now: c.capturedAt)
        let first = try #require(analysis.itemRoutes.first, "\(c.championKey) \(c.buildIntent) \(analysis.warnings)")
        for route in analysis.itemRoutes {
            #expect(MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs, context: c, catalog: catalog, now: c.capturedAt),
                    "\(c.championKey) \(c.buildIntent) \(route.itemIDs)")
        }
        return first.itemIDs
    }

    @Test func rosterOptionsAndLegalOpenings() async throws {
        let data = try OfflineDecisionAuditTests.catalog()
        #expect(data.champions.count == 173)
        let expected: [String: [MayhemBuildIntent]] = [
            "volibear": [.auto, .tank, .bruiser, .onHit], "malphite": [.auto, .tank, .apBurst],
            "sona": [.auto, .enchanter, .apBurst], "kaisa": [.auto, .onHit, .apBurst, .crit],
            "trundle": [.auto, .bruiser, .tank, .drain], "swain": [.auto, .apBurn, .drain, .tank],
            "brand": [.auto, .apBurn, .apBurst], "zyra": [.auto, .apBurn, .apBurst],
            "missfortune": [.auto, .crit, .lethality, .apBurn], "varus": [.auto, .crit, .lethality, .onHit],
            "shyvana": [.auto, .tank, .bruiser, .apBurst], "udyr": [.auto, .tank, .bruiser, .apBurn],
            "jinx": [.auto, .crit, .lethality], "zed": [.auto, .lethality, .bruiser]
        ]
        for key in data.champions.keys.sorted() {
            await Task.yield()
            let guides = priors.empiricalBuilds(for: key).map(\.items)
            let options = MayhemBuildIntent.availableIntents(for: key, catalog: data, routes: guides)
            #expect((3...5).contains(options.count) && Set(options).count == options.count && options.first == .auto, "\(key)")
            if let exact = expected[key] { #expect(options == exact, "\(key)") }
            for intent in options.dropFirst() {
                let c = MayhemContext(championKey: key, championName: key, buildIntent: intent)
                let route = try plans(c, data)
                #expect(route.count >= 3, "\(key) \(intent) \(route)")
            }
        }
        #expect(MayhemBuildIntent.availableIntents(for: "Kai'Sa", catalog: data) == expected["kaisa"])
    }

    @Test func openingDirectionOverridesPriors() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let cases: [(String, MayhemBuildIntent, [Int])] = [
            ("volibear", .tank, [3084, 2502, 3065]), ("volibear", .onHit, [3115, 4633, 3124]),
            ("volibear", .bruiser, [3078, 6610, 3071]), ("malphite", .tank, [3084, 3068, 3110]),
            ("malphite", .apBurst, [3118, 4645, 3089]), ("sona", .enchanter, [6617, 6621, 3504]),
            ("sona", .apBurst, [6655, 4645, 3089]), ("brand", .apBurn, [2503, 6653, 3116]),
            ("brand", .apBurst, [6655, 4645, 3089]), ("swain", .apBurn, [2503, 6653, 3116]),
            ("swain", .apBurst, [6655, 4645, 3089]), ("trundle", .drain, [3074, 6610, 6333])
        ]
        for (key, intent, expected) in cases {
            var state = MayhemContext(championKey: key, championName: key, buildIntent: intent)
            let start = try plans(state, data)
            #expect(start.starts(with: expected), "\(key) \(intent) \(start)")
            state.ownedItemIDs = [expected[0]]
            let second = try plans(state, data)
            #expect(second.starts(with: expected.dropFirst()), "\(key) \(intent) \(second)")
        }
    }

    @Test func conversionCommitmentAndInventoryWin() throws {
        var data = try OfflineDecisionAuditTests.catalog()
        data.augments[1205] = .init(id: 1205, name: "ADAPt", tags: [.convertsADToAP],
            statConversion: .init(direction: .bonusADToAP, rate: 1 / 0.6, destinationAmp: 0.15))
        data.augments[1206] = .init(id: 1206, name: "escAPADe", tags: [.convertsAPToAD],
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        data.augments[1134] = .init(id: 1134, name: "Draw Your Sword")
        var state = MayhemContext(championKey: "volibear", championName: "Volibear", level: 12, gameTime: 490,
            ownedItemIDs: [3057, 3044, 1001, 2031, 1033, 1028], buildIntent: .tank)
        #expect(try plans(state, data).first == 3078)
        state.ownedItemIDs = [3115, 4633]
        #expect(state.buildIntent.effective(in: state, catalog: data) == .auto)
        var auto = state
        auto.buildIntent = .auto
        #expect(try plans(state, data) == plans(auto, data))
        state.ownedItemIDs = []
        state.buildIntent = .onHit
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3085], context: state, catalog: data))
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3115, 4633, 2510], context: state, catalog: data))
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3302, 3036], context: state, catalog: data))
        for id in [1205, 1206, 1134] {
            state.heldSelectionConfirmed = true
            state.heldAugmentIDs = [id]
            let path = try plans(state, data)
            #expect(state.buildIntent.effective(in: state, catalog: data) == .auto)
            if id == 1206 { #expect(!path.contains(4633)) }
        }
        let sword = MayhemContext(championKey: "jinx", championName: "Jinx", heldAugmentIDs: [1134],
                                  heldSelectionConfirmed: true, buildIntent: .crit)
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3085], context: sword, catalog: data))
        state.ownedItemIDs = [3115, 4633, 3124, 3006, 3153, 3091]
        #expect(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.isEmpty)
    }

    @Test func adaptiveSlotsRespondToItemsAndConfirmedAugments() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let cases: [(String, MayhemBuildIntent, [Int], [Int], [Int], Int, Int)] = [
            ("jinx", .crit, [3032, 6676, 3031], [3036, 3033], [3072], 1324, 3033),
            ("zed", .lethality, [126697, 3142, 6696], [6694, 6695], [3190], 3051, 6695),
            ("volibear", .tank, [3084, 2502, 3065], [3110, 4401], [3153, 3006], 1087, 3110),
            ("ahri", .apBurst, [6655, 4645, 3089], [6653, 4646], [3084], 1041, 6653)
        ]
        for (key, intent, owned, slots, items, card, target) in cases {
            var shop = data
            for id in data.items.keys where !slots.contains(id) { shop.items[id]?.purchasable = false }
            func next(_ gear: [Int], _ augments: [Int]) throws -> Int? {
                let c = MayhemContext(championKey: key, championName: key, level: 15, gameTime: 930,
                    enemies: ["lux", "ashe"].map { .init(championKey: $0, name: $0, level: 15, items: gear, augments: augments) },
                    ownedItemIDs: owned, buildIntent: intent)
                return try plans(c, shop).first
            }
            #expect(try next([], []) != target, "\(key) baseline")
            #expect(try next(items, []) == target, "\(key) gear")
            #expect(try next([], [card]) == target, "\(key) card")
        }
    }

    @Test func planBiasIsCountedOnceAndPivotsKeepTheirScore() throws {
        var data = try OfflineDecisionAuditTests.catalog()
        let cases: [(MayhemBuildIntent, [String])] = [
            (.tank, ["Tank Engine", "Steel Your Heart", "Sap Magic"]),
            (.onHit, ["Ethereal Weapon", "Dual Wield", "Marksmage"]),
            (.apBurn, ["Infernal Conduit", "Recursion", "Vulnerability"]),
            (.bruiser, ["Heavy Hitter", "Blade Waltz", "Goredrink"]),
            (.crit, ["Big Shot", "Scoped Weapons", "Tap Dancer"]),
            (.lethality, ["Executioner", "Bread And Butter", "Dashing"]),
            (.apBurst, ["Jeweled Gauntlet", "Ultimate Revolution", "First Strike"]),
            (.enchanter, ["First-Aid Kit", "Blue Barrier", "Wee Woo Wee Woo"]),
            (.drain, ["Perseverance", "Ocean Soul", "Spirit Link"])
        ]
        for (intent, names) in cases {
            let ids = [9901, 9902, 9903, 9904]
            for (id, name) in zip(ids, names + ["Off-plan"]) {
                data.augments[id] = .init(id: id, name: name, tags: [.attackDamage], evidence: .source)
            }
            var c = MayhemContext(championKey: "volibear", championName: "Volibear", offeredAugmentIDs: ids)
            let base = MayhemCoachEngine.analyze(context: c, catalog: data).augmentAdvice
            c.buildIntent = intent
            let rows = MayhemCoachEngine.analyze(context: c, catalog: data).augmentAdvice
            for id in ids.prefix(3) {
                let row = try #require(rows.first { $0.id == id })
                let prior = try #require(base.first { $0.id == id })
                #expect(row.score == prior.score + 6, "\(row.name) \(row)")
                let before = try #require(MayhemAegisRating.evaluate(.init(advice: prior, mayhemChampionDelta: (600, 0))))
                let after = try #require(MayhemAegisRating.evaluate(.init(advice: row, mayhemChampionDelta: (600, 0))))
                #expect(after.score == before.score + 6 && after.bonusTag == "ON PLAN")
                let thin = try #require(MayhemAegisRating.evaluate(.init(advice: row, mayhemChampionDelta: (25, 50))))
                #expect(thin.score <= 71 && thin.confidence == .low)
            }
            guard intent == .tank else { continue }
            let off = try #require(rows.first { $0.id == 9904 })
            #expect(off.intentFitScore == -2)
            let high = try #require(MayhemAegisRating.evaluate(.init(advice: off, mayhemChampionDelta: (600, 8))))
            #expect(high.score >= 95 && high.bonusTag == "PIVOT")
            var ratings = Dictionary(uniqueKeysWithValues: rows.compactMap { row in
                MayhemAegisRating.evaluate(.init(advice: row, mayhemChampionDelta: (600, row.id == 9904 ? 4 : 0))).map { (row.id, $0) }
            })
            MayhemAegisRating.markPivots(&ratings, advice: rows)
            #expect(ratings[9904]?.bonusTag == "PIVOT" && ratings[9904]?.score == ratings.values.map(\.score).max())
        }
    }
}

extension BuildIntentTests {
    @Test func statAnvilsChangeUtilityWithoutChangingMeasuredGain() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let shards = [MayhemShard(kind: .health, rolls: [.health: 240]),
                      MayhemShard(kind: .attackSpeed, rolls: [.attackSpeed: 24]),
                      MayhemShard(kind: .abilityPower, rolls: [.abilityPower: 30])]
        var c = MayhemContext(championKey: "volibear", championName: "Volibear", level: 10)
        func rank(_ intent: MayhemBuildIntent) -> [MayhemShardAdvice] {
            c.buildIntent = intent
            return MayhemStatAnvil.rank(shards, context: c, catalog: data)
        }
        #expect(rank(.tank)[0].best)
        #expect(rank(.onHit)[1].best)
        #expect(rank(.apBurst)[2].best)
        c.liveStats = .init(abilityPower: 120, attackDamage: 95, attackSpeed: 1.0, maxHealth: 2000)
        let tank = rank(.tank), onHit = rank(.onHit), burst = rank(.apBurst)
        #expect(tank[0].best && onHit[1].best && burst[2].best)
        #expect(tank[0].impactLabel == burst[0].impactLabel && tank[0].score > burst[0].score)
        #expect(onHit[1].impactLabel == tank[1].impactLabel && onHit[1].score > tank[1].score)
    }

    @Test func legacyDecodeAndPrivateAstraWire() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        var state = MayhemContext(championKey: "brand", championName: "private#1234", level: 9, gameTime: 301,
            allies: [.init(championKey: "sona", name: "private@example.org")], buildIntent: .apBurn)
        let encoder = JSONEncoder()
        let json = try encoder.encode(state)
        #expect(try JSONDecoder().decode(MayhemContext.self, from: json) == state)
        var legacy = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        legacy.removeValue(forKey: "buildIntent")
        let decoded = try JSONDecoder().decode(MayhemContext.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(decoded.buildIntent == .auto)
        for intent in MayhemBuildIntent.allCases {
            state.buildIntent = intent
            let payload = try #require(SubscriptionLiveCoachInput.snapshot(state, catalog: data, trigger: .death,
                confirmed: [], future: [], threats: [], spike: nil, clock: nil, bridge: nil))
            let wire = try SubscriptionLiveCoachCodec.request(payload, model: "test")
            let text = String(decoding: wire, as: UTF8.self)
            #expect(!text.contains("private") && !text.contains("example.org"))
            let raw = try #require(JSONSerialization.jsonObject(with: encoder.encode(payload)) as? [String: Any])
            #expect(raw["buildIntent"] as? String == (intent == .auto ? nil : intent.rawValue))
            if intent == .apBurn { #expect(text.contains("ap_burn")) }
            if intent == .auto { #expect(!text.contains("buildIntent")) }
        }
    }

    @MainActor @Test func draftSwapAndSingleUseHandoffThroughPolling() throws {
        let store = MayhemLiveStore()
        store.data.catalog = try OfflineDecisionAuditTests.catalog()
        store.data.loaded = true
        store.champSelectSession = .init(localChampionID: 78, allyChampionIDs: [], benchChampionIDs: [], timeLeftSeconds: 21, queueLabel: "Mayhem")
        store.updateDraftChampion("poppy")
        store.selectBuildIntent(.tank, draft: true)
        store.updateDraftChampion("volibear")
        #expect(store.draftIntent == .tank)
        store.updateDraftChampion("sona")
        #expect(store.draftIntent == .auto)
        store.updateDraftChampion("volibear")
        store.cycleBuildIntent()
        store.champSelectSession = nil
        var live = MayhemContext(championKey: "volibear", championName: "Volibear")
        #expect(store.registerGamePoll(&live, pid: 20))
        #expect(live.buildIntent == .tank)
        store.context = live
        store.reanalyze()
        #expect(store.overlayNextCoreItemID == 3084)
        store.cycleBuildIntent()
        #expect(store.overlayNextCoreItemID == 3078 && store.buildIntent == .bruiser)
        store.cycleBuildIntent()
        #expect(store.overlayNextCoreItemID == 3115 && store.buildIntent == .onHit)
        store.enterStandby(status: "Reconnecting", matchEnded: false)
        var poll = MayhemContext(championKey: "volibear", championName: "Volibear", gameTime: 5)
        #expect(!store.registerGamePoll(&poll, pid: 20))
        #expect(poll.buildIntent == .onHit)
        #expect(store.registerGamePoll(&poll, pid: 21))
        #expect(poll.buildIntent == .auto)
        store.updateDraftChampion("sona")
        store.selectBuildIntent(.enchanter, draft: true)
        #expect(store.registerGamePoll(&poll, pid: 22))
        #expect(poll.buildIntent == .auto)
    }

    @MainActor @Test func draftFollowsOnlyTheMatchingGameLaunch() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let later = Date().addingTimeInterval(600)
        for launch: pid_t? in [20, 21, nil] {
            let store = MayhemLiveStore()
            store.data.catalog = data
            store.data.loaded = true
            store.champSelectSession = .init(localChampionID: 106, allyChampionIDs: [], benchChampionIDs: [],
                                             timeLeftSeconds: 1, queueLabel: "Mayhem")
            store.updateDraftChampion("volibear")
            store.selectBuildIntent(.tank, draft: true)
            store.champSelectSession = nil
            if let launch { store.bindDraftToGame(pid: launch) }
            var live = MayhemContext(championKey: "volibear", championName: "Volibear")
            #expect(store.registerGamePoll(&live, now: later, pid: 20))
            #expect(live.buildIntent == (launch == 20 ? .tank : .auto))
        }
    }

    @Test func compRoleTracksDeclaredDamageAndFrontline() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        var c = MayhemContext(championKey: "malphite", championName: "Malphite", buildIntent: .tank)
        let tank = MayhemCompAugmentFit.profile(context: c, catalog: data)
        c.buildIntent = .apBurst
        let burst = MayhemCompAugmentFit.profile(context: c, catalog: data)
        #expect(tank.playerCanFrontline && !burst.playerCanFrontline)
        #expect(burst.allyAP == 1 && burst.allyAP > tank.allyAP)
    }

    @MainActor @Test func clickThroughRequiresOpeningOrCurrentDeath() throws {
        let store = MayhemLiveStore()
        store.data.catalog = try OfflineDecisionAuditTests.catalog()
        store.data.loaded = true
        var c = MayhemContext(championKey: "volibear", championName: "Volibear")
        for time in [0.0, 55, 55.001, 398, 1800] {
            c.gameTime = time
            store.context = c
            for timer in [0.0, 9, 0] {
                let clock = MayhemFightClock.project(selfTimer: timer, team: timer > 0 ? [timer] : [], enemies: [])
                store.observeTactics(c, clock: clock, crit: nil)
                #expect(store.canClickBuildPanel == (time <= 55 || timer > 0))
            }
        }
        store.context?.gameTime = 0
        store.context?.capturedAt = .distantPast
        #expect(!store.canClickBuildPanel)
    }

    @MainActor @Test func sessionEventsIncludeOnlyPublicKeys() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = MayhemSessionLogger(directory: folder)
        let store = MayhemLiveStore(sessionLogger: log)
        store.data.catalog = try OfflineDecisionAuditTests.catalog()
        store.data.loaded = true
        store.champSelectSession = .init(localChampionID: 1, allyChampionIDs: [], benchChampionIDs: [], timeLeftSeconds: 22, queueLabel: "Mayhem")
        store.champSelectAdvice = MayhemSnapshot.draft()
        store.updateDraftChampion("jinx")
        store.selectBuildIntent(.crit, draft: true)
        store.champSelectSession = nil
        var c = MayhemContext(championKey: "jinx", championName: "Jinx")
        _ = store.registerGamePoll(&c, pid: 73)
        store.context = c
        store.offeredIDs = [1028, 1037, 1048]
        store.reanalyze()
        store.selectBuildIntent(.lethality)
        store.selectBuildIntent(.auto)
        store.enterStandby(status: "Done")
        await log.flush()
        var events: [[String: Any]] = []
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "jsonl" {
            for line in try Data(contentsOf: file).split(separator: 10) {
                events.append(try #require(JSONSerialization.jsonObject(with: line) as? [String: Any]))
            }
        }
        func values(_ event: String) -> Set<String> {
            Set(events.filter { $0["event"] as? String == event }.compactMap { $0["buildIntent"] as? String })
        }
        #expect(values("champ_select") == ["crit"])
        #expect(values("build_intent_changed") == ["crit", "lethality", "auto"])
        #expect(values("build_changed") == ["crit", "lethality"])
        #expect(values("offer_scored") == ["crit", "lethality"])
    }
}

extension BuildIntentTests {
    @MainActor @Test func liveOfferShowsExceptionalOffPlanWinnerAndReactsToSwitching() throws {
        let store = MayhemLiveStore()
        var data = try OfflineDecisionAuditTests.catalog()
        let ids = [1058, 1353, 3265]
        for id in ids {
            data.augments[id] = .init(id: id, name: try #require(priors.name(for: id)),
                                      tags: id == 1058 ? [.attack] : [.health], evidence: .source)
        }
        store.isPreview = true
        store.data.catalog = data
        store.data.loaded = true
        store.context = .init(championKey: "volibear", championName: "Volibear", gameTime: 10)
        store.setPreviewOffers(ids)
        let automatic = store.cachedOfferSnapshot
        store.selectBuildIntent(.tank)
        let tank = store.cachedOfferSnapshot
        #expect(tank.ratings[1058]?.bonusTag == "PIVOT")
        #expect(tank.presentations[1058]?.suggested == true)
        #expect(tank.ratings[1353]?.bonusTag == "ON PLAN")
        #expect((tank.ratings[1353]?.score ?? 0) > (automatic.ratings[1353]?.score ?? 0))
        store.selectBuildIntent(.auto)
        #expect(store.cachedOfferSnapshot == automatic)
    }

    @Test func fullShopUsesFreeSlotsForObservedThreats() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let cases: [(String, MayhemBuildIntent, [Int], [Int], Int)] = [
            ("volibear", .tank, [3031, 6676, 3006], [], 3143),
            ("volibear", .tank, [3089, 4645], [], 2504),
            ("volibear", .bruiser, [3089, 4645], [], 3156),
            ("volibear", .onHit, [], [1324], 3165),
            ("brand", .apBurn, [2504, 3065], [], 3135),
            ("malphite", .apBurst, [], [1324], 3165),
            ("jinx", .crit, [3072], [], 3033),
            ("zed", .lethality, [], [3051], 6695)
        ]
        for (key, intent, gear, augments, counter) in cases {
            var c = MayhemContext(championKey: key, championName: key, buildIntent: intent)
            let opening = try plans(c, data)
            c.ownedItemIDs = Array(opening.prefix(3)) + [3158]
            c.level = 15
            c.gameTime = 850
            c.enemies = ["lux", "ashe", "ziggs"].map {
                MayhemPlayer(championKey: $0, name: $0, level: 15, items: gear, augments: augments)
            }
            let path = try plans(c, data)
            #expect(path.contains(counter), "\(key) \(intent) \(path)")
        }
    }
}

extension BuildIntentTests {
    @MainActor @Test func planRowsFitNativeRetinaBounds() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        var seen = Set<[MayhemBuildIntent]>()
        for key in data.champions.keys.sorted() {
            let options = MayhemBuildIntent.availableIntents(for: key, catalog: data)
            guard seen.insert(options).inserted else { continue }
            let strip = MayhemPlanStrip(options: options, selected: .auto) { _ in }
            let renderer = ImageRenderer(content: strip.fixedSize())
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width <= Int((CompactAdvice.width - 24) * 2) && image.height == 44, "\(key) \(image.width)")
        }
        let draft = MayhemSnapshot.draft()
        let view = MayhemChampSelectOverlayView(advice: draft, patch: nil, plan: MayhemSnapshot.draftPlan)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let height = MayhemChampSelectOverlayView.preferredHeight(candidateCount: draft.candidates.count)
        #expect(image.width == 672 && image.height <= Int(height * 2))
    }
}
