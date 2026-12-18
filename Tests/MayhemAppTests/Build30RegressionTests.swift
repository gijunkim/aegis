import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct Build30RegressionTests {
    private let guide = MayhemAugmentItemGuide.bundled
    private let priors = MayhemMetaPriors.bundled

    private func catalog() throws -> MayhemCatalog {
        var data = try OfflineDecisionAuditTests.catalog()
        for (id, entry) in guide.entries where data.augments[id] == nil {
            data.augments[id] = .init(id: id, name: entry.name)
        }
        return data
    }

    private func plans(_ c: MayhemContext, _ data: MayhemCatalog) -> [[Int]] {
        let builds = priors.empiricalBuilds(for: c.championKey)
        return MayhemCoachEngine.analyze(context: c, catalog: data, routeCandidates: builds.map(\.items),
            routeSampleCounts: Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max),
            empiricalItemPickRates: priors.empiricalItemPickRates(for: c.championKey),
            curatedSynergyItems: guide.plannerSynergyMap(catalog: data),
            chooseOneAugmentIDs: guide.chooseOneAugmentIDs(catalog: data), now: c.capturedAt).itemRoutes.map(\.itemIDs)
    }

    // Public champion and shop facts only. No outcome, wall time or player identifiers.
    private func team(_ rows: [(String, Int, Int, [Int])]) -> [MayhemPlayer] {
        rows.map { .init(championKey: $0.0, name: $0.0, level: $0.1, items: $0.3, kills: $0.2) }
    }

    @Test func recordedShoppingDecisions() throws {
        let data = try catalog()
        func check(_ c: MayhemContext, _ expected: Int? = nil, forbidden: Set<Int> = []) {
            let paths = plans(c, data)
            let first = paths.first ?? []
            #expect(!first.isEmpty && forbidden.isDisjoint(with: paths.joined()), "\(c.championKey) \(c.gameTime) \(paths)")
            if let expected { #expect(first.first == expected, "\(c.championKey) \(c.gameTime) \(paths)") }
            for path in paths {
                #expect(MayhemCoachEngine.validateRoute(itemIDs: path, context: c, catalog: data, now: c.capturedAt))
            }
        }
        var c235 = MayhemContext(championKey: "trundle", championName: "Trundle", gold: 253, level: 6, gameTime: 235,
            allies: team([
                ("hwei", 6, 2, [3802, 2031]),
                ("taliyah", 6, 1, [6655, 2031]),
                ("lux", 6, 2, [6655, 2031, 1001, 1052]),
                ("nami", 6, 0, [4005, 3070])]),
            enemies: team([
                ("ashe", 5, 1, [3006, 3051, 1043]),
                ("malphite", 6, 3, [6655]),
                ("sona", 6, 1, [4642, 3070]),
                ("braum", 6, 0, [3111, 1011, 1006]),
                ("swain", 6, 1, [3084])]),
            ownedItemIDs: [3051, 2031, 3057, 1001, 1028], heldAugmentIDs: [3085], heldSelectionConfirmed: true)
        c235.momentum = .init(hotEnemyChampionKey: "malphite", hotEnemyRecentKills: 3)
        check(c235, 3078)
        let c487 = MayhemContext(championKey: "trundle", championName: "Trundle", gold: 291, level: 9, gameTime: 487,
            allies: team([
                ("hwei", 10, 7, [2503, 2031, 3158, 6653]),
                ("taliyah", 10, 4, [6655, 3145, 3020]),
                ("lux", 10, 4, [6655, 2031, 3020, 3145, 1052]),
                ("nami", 10, 1, [4005, 3070, 3158, 2022])]),
            enemies: team([
                ("ashe", 10, 3, [3006, 6672, 3086, 3144]),
                ("malphite", 9, 6, [6655, 3020, 4646]),
                ("sona", 10, 2, [6617, 2530, 3158]),
                ("braum", 10, 1, [3111, 3084, 1057]),
                ("swain", 10, 4, [3084, 6657, 1028, 1006])]),
            ownedItemIDs: [3078, 2031, 1043, 1001, 1053, 1037], heldAugmentIDs: [3085, 3048], heldSelectionConfirmed: true)
        check(c487, 3153)
        var c975 = MayhemContext(championKey: "trundle", championName: "Trundle", gold: 1560, level: 17, gameTime: 975,
            allies: team([
                ("hwei", 17, 10, [2503, 3916, 3158, 6653, 8010, 1058]),
                ("taliyah", 16, 10, [6655, 4645, 4646, 3135, 1058, 3020]),
                ("lux", 17, 8, [6655, 3089, 3020, 4646, 4645, 3070]),
                ("nami", 16, 4, [4005, 2530, 3158, 6617, 6621, 3118])]),
            enemies: team([
                ("ashe", 17, 11, [3006, 6672, 3085, 3153, 3033]),
                ("malphite", 16, 11, [6655, 3020, 4646, 4645, 3089]),
                ("sona", 16, 4, [1058, 6620, 3504, 6617, 2530, 3158]),
                ("braum", 17, 2, [3111, 3084, 2504, 6665, 1057, 1028]),
                ("swain", 17, 7, [3084, 6657, 3065, 4633, 1011, 1052])]),
            ownedItemIDs: [3143, 3153, 3111, 3156, 3078], heldAugmentIDs: [3085, 3048, 1181, 1087], heldSelectionConfirmed: true)
        check(c975, 3033)
        c975.allies[0].items.removeAll { $0 == 3916 }
        check(c975, 3033)
        let c0 = MayhemContext(championKey: "volibear", championName: "Volibear", gold: 0, level: 1, gameTime: 0,
            allies: team([
                ("missfortune", 1, 0, []),
                ("twitch", 1, 0, []),
                ("mel", 1, 0, []),
                ("gragas", 1, 0, [])]),
            enemies: team([
                ("nasus", 1, 0, []),
                ("pantheon", 1, 0, []),
                ("ivern", 1, 0, []),
                ("teemo", 1, 0, []),
                ("masteryi", 1, 0, [])]),
            ownedItemIDs: [], heldAugmentIDs: [], heldSelectionConfirmed: false)
        check(c0, forbidden: [3087, 4645, 3036])
        var c610 = MayhemContext(championKey: "volibear", championName: "Volibear", gold: 436, level: 12, gameTime: 610,
            allies: team([
                ("missfortune", 11, 4, [3032, 3508, 1037, 1018]),
                ("twitch", 11, 4, [6676, 1036, 3031, 1036]),
                ("mel", 12, 6, [6655, 3020, 4645, 3070]),
                ("gragas", 11, 4, [3084, 3068, 3070, 3076, 1029])]),
            enemies: team([
                ("nasus", 12, 4, [6662, 3084, 3070, 3076]),
                ("pantheon", 11, 6, [6676, 1001, 1036, 3031]),
                ("ivern", 12, 3, [6617, 2530, 3158, 3504, 1004]),
                ("teemo", 12, 3, [3118, 2031, 3158, 3147, 2508]),
                ("masteryi", 11, 5, [1042, 3153, 6672, 3006])]),
            ownedItemIDs: [3084, 1001, 2502, 3082, 1028], heldAugmentIDs: [1136, 3129, 3049], heldSelectionConfirmed: true)
        check(c610, 3143)
        c610.ownedItemIDs.append(1029)
        check(c610, 3143)
        let c1335 = MayhemContext(championKey: "volibear", championName: "Volibear", gold: 2686, level: 18, gameTime: 1335,
            allies: team([
                ("missfortune", 18, 15, [3032, 3508, 3031, 3036, 3006, 3072]),
                ("twitch", 18, 13, [6676, 3036, 3031, 3153, 3072, 6672]),
                ("mel", 18, 14, [6655, 3020, 4645, 3042, 3089, 6653]),
                ("gragas", 18, 5, [3084, 3068, 3121, 3075, 3110, 4401])]),
            enemies: team([
                ("nasus", 18, 7, [6662, 3084, 3121, 3075, 3083, 1011]),
                ("pantheon", 18, 17, [6676, 3111, 6692, 3031, 6673, 6610]),
                ("ivern", 18, 5, [6617, 3107, 3158, 3504, 4005, 2530]),
                ("teemo", 18, 10, [3118, 4645, 3158, 6653, 3116, 3089]),
                ("masteryi", 18, 13, [3302, 6333, 3124, 3153, 6672, 3006])]),
            ownedItemIDs: [3143, 2502, 3084, 6665, 3075], heldAugmentIDs: [1136, 3129, 3049, 1001], heldSelectionConfirmed: true)
        check(c1335, forbidden: [3087, 4645, 3036])
        let impact = try #require(guide.recommend(for: 3049, context: c1335, catalog: data))
        #expect(impact.items.allSatisfy { ![3033, 3036].contains($0.id) })
        #expect(impact.tip?.contains("LDR") != true)
        var c636 = MayhemContext(championKey: "fiora", championName: "Fiora", gold: 1151, level: 13, gameTime: 636,
            allies: team([
                ("vayne", 14, 6, [3006, 2031, 3153, 3124, 1043, 3051]),
                ("sylas", 14, 9, [6657, 4629, 3111, 4633]),
                ("garen", 12, 4, [3077, 1042, 3044, 3065, 3084, 3111]),
                ("annie", 11, 6, [3118, 228002, 1052, 1028])]),
            enemies: team([
                ("olaf", 12, 13, [3073, 6333, 3047, 3155, 3133]),
                ("missfortune", 13, 7, [3070, 2503, 3020, 6653, 3145]),
                ("anivia", 12, 1, [6657, 3020, 3118, 3070, 2031, 2508]),
                ("darius", 13, 8, [3078, 3111, 3053, 3133, 2019]),
                ("sejuani", 12, 5, [3084, 2031, 3111, 3121, 3075])]),
            ownedItemIDs: [3074, 3110, 3111, 3044, 3024], heldAugmentIDs: [3129, 1019], heldSelectionConfirmed: true)
        check(c636, 3078)
        var packed = c636
        packed.gameTime = 536
        packed.gold = 1079
        packed.ownedItemIDs = [2031, 3074, 3110, 1033, 1001, 3024]
        check(packed, 3111)
        packed.ownedItemIDs = [2031, 3074, 3044, 3057, 1001, 1033]
        check(packed, 3078)
        for inventory in [[2031, 3074, 3110, 3111, 3044, 3024], [3057, 3074, 3110, 3111, 3044, 3024]] {
            c636.ownedItemIDs = inventory
            check(c636, 3078)
        }
    }

    @Test(arguments: [325, 330])
    func sonaShopsAfterPickingDuringDeath(returnTime: Int) throws {
        let data = try catalog()
        var tracker = MayhemResetTracker()
        var audit = MayhemReviewEvidence()
        for t in 310...returnTime {
            let timer = t == 310 ? 0 : returnTime - t
            let c = MayhemContext(championKey: "sona", championName: "Sona", gold: t == returnTime ? 2940 : 2779,
                level: 8, gameTime: Double(t), ownedItemIDs: [4642, 1028],
                heldAugmentIDs: t >= 319 ? [1129, 1005] : [1129],
                offeredAugmentIDs: (312..<319).contains(t) ? [1005, 1041, 1048] : [], heldSelectionConfirmed: true)
            let clock = MayhemFightClock.project(selfTimer: Double(timer), team: timer > 0 ? [Double(timer)] : [], enemies: [], wave: .init(gameTime: Double(t)))
            if let fields = tracker.observe(c, clock: clock, next: 6617, catalog: data) {
                audit.polls.append(try #require(.init(fields.compactMapValues { $0 }, second: t)))
            }
        }
        #expect(audit.tempo.contains { $0.event == .affordableCoreMissedGold })
        audit.builds = [.init(second: 331, owned: [6617], plan: [], uncovered: false, gold: 2049),
                        .init(second: 336, owned: [6617, 1026, 3114, 3114], plan: [], uncovered: false, gold: 46)]
        #expect(audit.resets.first?.finished == true)
        #expect(audit.resets.first?.back.second == returnTime)
        #expect(!audit.tempo.contains { $0.event == .affordableCoreMissedGold })
        audit.builds = [.init(second: returnTime + 13, owned: [6617], plan: [], uncovered: false, gold: 2049)]
        #expect(audit.resets.first?.finished == false)
        audit.builds = [.init(second: returnTime + 12, owned: [6617], plan: [], uncovered: false, gold: 2941)]
        #expect(audit.resets.first?.finished == false)
        audit.builds[0].gold = 2049
        #expect(audit.resets.first?.finished == true)
        audit.polls.append(try #require(.init(["phase": "death", "gold": 3000, "ownedItemIDs": [4642, 1028]],
                                             second: returnTime + 9)))
        #expect(audit.resets.first?.finished == false)
    }
}

extension Build30RegressionTests {
    @Test func rosterAndFullTankInventoryRejectCarryLeaks() throws {
        let data = try catalog()
        #expect(data.champions.count == 173)
        let frontliners: Set<String> = ["volibear", "udyr", "shyvana", "skarner", "mordekaiser", "jax",
                                        "warwick", "nasus", "poppy", "trundle", "xinzhao"]
        let forbidden: Set<Int> = [3087, 3085, 4645, 3146, 3036, 3031, 6676]
        for key in data.champions.keys.sorted() {
            var state = MayhemContext(championKey: key, championName: key)
            let opening = plans(state, data)
            #expect(!opening.isEmpty, "\(key)")
            if frontliners.contains(key) {
                #expect(forbidden.isDisjoint(with: opening.joined()), "\(key) \(opening)")
                for id in forbidden {
                    #expect(!MayhemCoachEngine.validateRoute(itemIDs: [id], context: state, catalog: data),
                            "\(key) \(id)")
                }
            }
            guard let kit = data.champions[key], kit.tags.contains(.tank) || kit.tags.contains(.fighter),
                  !kit.tags.contains(.marksman) else { continue }
            state.ownedItemIDs = [3143, 2502, 3084, 6665, 3075]
            state.level = 18
            state.gameTime = 1335
            state.heldAugmentIDs = [3049]
            state.heldSelectionConfirmed = true
            let tank = plans(state, data)
            #expect(forbidden.isDisjoint(with: tank.joined()), "\(key) \(tank)")
        }
        var pivot = MayhemContext(championKey: "volibear", championName: "Volibear", level: 13,
                                  ownedItemIDs: [3115, 4633])
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [4645], context: pivot, catalog: data))
        pivot.ownedItemIDs = [3031, 6676]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3036], context: pivot, catalog: data))
    }

    @Test func commitmentKeepsWoundsCueAndRespectsConflicts() throws {
        let data = try catalog()
        var c = MayhemContext(championKey: "fiora", championName: "Fiora", gold: 800, level: 12, gameTime: 580,
            allies: ["lux", "nami", "hwei", "ashe"].map { .init(championKey: $0, name: $0) },
            enemies: ["swain", "sona", "jax", "ziggs", "braum"].map { .init(championKey: $0, name: $0) },
            ownedItemIDs: [3074, 3044, 3057, 1001])
        let first = try #require(plans(c, data).first)
        #expect(first.first == 3078)
        let cue = try #require(MayhemBuyPoint.make(context: c, future: first, catalog: data, shopping: true))
        #expect(cue.state == .counter && cue.cost == 800)
        c.gold = 1500
        #expect(MayhemBuyPoint.make(context: c, future: first, catalog: data, shopping: true)?.state == .ready)
        c.ownedItemIDs = [3074, 3053, 3155, 3133]
        #expect(!plans(c, data).joined().contains(3156))
    }

    @Test func observedCountersShiftRecommendationsWithoutStackingSampleCredit() throws {
        var data = try catalog()
        let rows: [(MayhemAugment, [Int], [Int])] = [
            (.init(id: 9001, name: "Break", effect: "Deal damage based on the target's maximum health.",
                   tags: [.trueDamage], evidence: .source), [3084], [1041, 1353, 1152]),
            (.init(id: 9002, name: "Pierce", effect: "Gain armor penetration.",
                   tags: [.armorPenetration], evidence: .source), [3143], [3265]),
            (.init(id: 9003, name: "Breach", effect: "Gain magic penetration.",
                   tags: [.magicPenetration], evidence: .source), [2504], [3264]),
            (.init(id: 9004, name: "Plate", effect: "Gain armor.", tags: [.armor], evidence: .source),
             [3031, 6676, 3006], [1225, 1087]),
            (.init(id: 9005, name: "Ward", effect: "Gain magic resist.", tags: [.magicResist], evidence: .source),
             [3089, 4645], [1048]),
            (.init(id: 9006, name: "Wounds", effect: "Apply Grievous Wounds.", tags: [.antiHeal], evidence: .source),
             [3072], [1005, 1324, 3129]),
            (.init(id: 9007, name: "Shield break", effect: "Destroy shields on hit.", tags: [.attack], evidence: .source),
             [3190], [3051])
        ]
        for (card, items, augments) in rows {
            data.augments[card.id] = card
            let c = MayhemContext(championKey: "jax", championName: "Jax", level: 14,
                enemies: ["lux", "ashe", "ziggs"].map { .init(championKey: $0, name: $0, level: 14) },
                offeredAugmentIDs: [card.id])
            func score(_ state: MayhemContext, count: Int = 600) throws -> (Int, MayhemAegisRating) {
                let fit = MayhemCompAugmentFit.evaluate(augment: card, context: state, catalog: data)
                let advice = try #require(MayhemCoachEngine.analyze(context: state, catalog: data,
                    now: state.capturedAt).augmentAdvice.first)
                let rating = try #require(MayhemAegisRating.evaluate(.init(advice: advice,
                    mayhemChampionDelta: (count, 0), compFit: fit)))
                return (advice.score, rating)
            }
            let base = try score(c)
            for signal in [0] + augments {
                var matchup = c
                matchup.enemies[0].items = signal == 0 ? items : []
                matchup.enemies[0].augments = signal == 0 ? [] : [signal]
                let (local, rating) = try score(matchup)
                #expect(local > base.0 && rating.score > base.1.score, "\(card.name) \(signal) \(rating.summary)")
                #expect(rating.summary != base.1.summary)
                let sparse = try score(matchup, count: 25).1
                #expect(sparse.confidence == .low && sparse.score <= 71 && sparse.liveBonus <= 2)
            }
        }
    }

    @Test func physicalBurstAndDiveRewardProtectionWithoutRewardingLostRange() throws {
        let data = try catalog()
        var state = MayhemContext(championKey: "ashe", championName: "Ashe",
            enemies: [.init(championKey: "zed", name: "Zed", items: [6692, 3142])])
        let armor = MayhemAugment(id: 3265, name: "Fortified", tags: [.armor])
        let mr = MayhemAugment(id: 3264, name: "Mystic Guard", tags: [.magicResist])
        let scope = MayhemAugment(id: 1071, name: "Scoped Weapons", effect: "Gain attack range.")
        let melee = MayhemAugment(id: 1134, name: "Draw Your Sword", effect: "Lose attack range.")
        func fit(_ card: MayhemAugment) -> MayhemCompAugmentFit {
            MayhemCompAugmentFit.evaluate(augment: card, context: state, catalog: data)
        }
        #expect(fit(armor).badgeTag == "VS BURST" && fit(mr) == .neutral)
        state.enemies[0].items = []
        state.enemies[0].augments = [1211]
        #expect(fit(armor).badgeTag == "VS BURST" && fit(mr) == .neutral)
        state.enemies[0].augments = [1019]
        #expect(fit(scope).badgeTag == "VS DIVE" && fit(melee).badgeTag != "VS DIVE")
        state.enemies = ["leona", "nautilus", "morgana"].map { .init(championKey: $0, name: $0) }
        #expect(fit(scope).delta > 0)
        #expect(fit(.init(id: 9008, name: "Resist", tags: [.tenacity])).delta > 0)
    }

    @Test func itemAndAugmentCountersWinTheSameShopChoice() throws {
        let shop = try catalog()
        func check(_ key: String, _ gear: [Int], _ alternatives: [Int], _ enemyItems: [Int],
                   _ signals: [Int], _ expected: Int, opponents: Int = 1) throws {
            var data = shop
            for id in shop.items.keys where !alternatives.contains(id) { data.items[id]?.purchasable = false }
            func next(items: [Int], augments: [Int]) throws -> Int {
                let c = MayhemContext(championKey: key, championName: key, level: 15, gameTime: 930,
                    enemies: ["lux", "ashe", "ziggs"].prefix(opponents).map {
                        .init(championKey: $0, name: $0, level: 15, items: items, augments: augments)
                    }, ownedItemIDs: gear)
                let guide = key == "zed" ? [[6694]] : []
                return try #require(MayhemCoachEngine.analyze(context: c, catalog: data,
                    routeCandidates: guide).itemRoutes.first?.itemIDs.first)
            }
            #expect(try next(items: [], augments: []) != expected, "Baseline \(key) \(expected)")
            #expect(try next(items: enemyItems, augments: []) == expected, "Items \(key) \(expected)")
            for id in signals {
                #expect(try next(items: [], augments: [id]) == expected, "Augment \(key) \(id) \(expected)")
            }
        }
        try check("zed", [6692, 3158, 3142], [6695, 6694], [3190], [3051], 6695, opponents: 2)
        try check("caitlyn", [3031, 3006, 6676], [3036, 3033], [3072], [1005, 1324, 3129], 3033, opponents: 2)
        try check("ornn", [3084, 3111, 3065], [3110, 4401], [3153, 3006], [1087, 1225], 3110, opponents: 2)
        try check("ahri", [6655, 3020, 3089], [6653, 4645], [3084], [1041, 1353, 1152], 6653)
        try check("ahri", [6655, 3020, 3089], [3157, 4645], [4645, 3089], [1048], 3157)
    }
}

extension Build30RegressionTests {
    /// Optional offline verification with sanitized cases from aegis_backtest.py.
    /// Only public game facts that were visible by each decision are replayed.
    @Test func replayBuild29Checkpoints() throws {
        guard let raw = getenv("AEGIS_BUILD29_CASES") else { return }
        let url = URL(fileURLWithPath: String(cString: raw))
        let cases = try JSONDecoder().decode([OfflineDecisionAuditTests.Sample].self, from: Data(contentsOf: url))
        let shop = try catalog()
        var checked = Set<String>()
        var previous: [Int] = []
        var fioraChanges = 0
        for sample in cases where sample.build {
            var state = sample.context(shop)
            let key = "\(sample.champion)-\(sample.second)"
            let trundle = sample.champion == "trundle" && sample.enemies.contains { $0.championKey == "swain" }
            if trundle && sample.second == 235 {
                state.momentum = .init(hotEnemyChampionKey: "malphite", hotEnemyRecentKills: 3)
            }
            let route = plans(state, shop).first ?? []
            if !route.isEmpty {
                let valid = MayhemCoachEngine.validateRoute(itemIDs: route, context: state, catalog: shop, now: state.capturedAt)
                #expect(valid, "\(key) \(route)")
            }
            if sample.champion == "fiora" && (438...637).contains(sample.second) && previous != sample.owned {
                previous = sample.owned
                print("FIORA", sample.second, previous, sample.plan, "->", route)
                if previous.contains(3044) { #expect(route.first == 3078) }
                if sample.second == 536 { #expect(route.first == 3111) }
                fioraChanges += 1
            }
            switch key {
            case "trundle-235" where trundle: #expect(route.first == 3078)
            case "trundle-487" where trundle: #expect(route.first == 3153)
            case "trundle-975" where trundle: #expect(route.first == 3033)
            case "volibear-610", "volibear-613": #expect(route.first == 3143)
            case "volibear-0", "volibear-1335": #expect(!route.isEmpty && Set(route).isDisjoint(with: [3087, 4645, 3036]))
            default: continue
            }
            checked.insert(key)
            print("CHECKPOINT", key, sample.plan, "->", route)
        }
        #expect(checked.count == 7 && fioraChanges >= 5)
        if let path = getenv("AEGIS_SONA_LOG") {
            let file = URL(fileURLWithPath: String(cString: path))
            let review = try #require(MayhemMatchReviewReader.postGame(file: file, catalog: shop))
            #expect(review.champion == "sona")
            #expect(!review.options.joined().contains { $0.event == .affordableCoreMissedGold && $0.second == 311 })
        }
    }
}
