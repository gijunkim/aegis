import CryptoKit
import Foundation
import MayhemLiveCore
import Testing
@testable import MayhemDomainCore

/// Offline comparison of complete decisions, including ordering, labels, scores and explanations.
/// Aegis v2.8.5 build 42 fixes AP-primary Stat Anvil weighting and excludes Frozen Heart from manaless/non-tank carry counters.
/// Set AEGIS_GOLDEN_OUTPUT to a fresh JSON path to
/// compare individual decision hashes when intentionally revisiting a rule.
/// No live catalog, account, network, player record or wall clock is an input.
struct GoldenEquivalenceTests {
    private let priors = MayhemMetaPriors.bundled
    private let guide = MayhemAugmentItemGuide.bundled
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // Strip module qualification from value types. Keep optionals, enum cases, field names
    // and array order. Only unordered containers are canonicalized.
    private func value(_ object: Any) -> String {
        if let text = object as? String { return String(reflecting: text) }
        let mirror = Mirror(reflecting: object)
        if mirror.displayStyle == .optional {
            return mirror.children.first.map { value($0.value) } ?? "nil"
        }
        if mirror.children.isEmpty { return String(describing: object) }
        var fields = mirror.children.map { ($0.label ?? "") + "=" + value($0.value) }
        if mirror.displayStyle == .set || mirror.displayStyle == .dictionary { fields.sort() }
        return "[" + fields.joined(separator: ",") + "]"
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        try #require(data.patch == "16.23.1" && data.champions.count == 173)
        for (id, card) in guide.entries where data.augments[id] == nil {
            data.augments[id] = .init(id: id, name: card.name)
        }
        for id in 1000...4000 where data.augments[id] == nil {
            if let name = priors.name(for: id) { data.augments[id] = .init(id: id, name: name) }
        }
        data.augments[1205] = .init(id: 1205, name: "ADAPt", tags: [.convertsADToAP],
            statConversion: .init(direction: .bonusADToAP, rate: 1 / 0.6, destinationAmp: 0.15))
        data.augments[1206] = .init(id: 1206, name: "escAPADe", tags: [.convertsAPToAD],
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        data.augments[1129]?.attackAPRatio = 0.75
        return data
    }

    private func rivals(_ names: [String], gear: [Int], cards: [Int]) -> [MayhemPlayer] {
        names.enumerated().map { index, name in
            MayhemPlayer(championKey: name, name: name, level: 14, items: gear,
                         kills: index == 0 ? 13 : 3, augments: [cards[index % cards.count]],
                         isDead: false, killStreak: index == 0 ? 4 : 0)
        }
    }

    private func draft(_ roster: [String], in data: MayhemCatalog) -> MayhemChampSelectRecommendation {
        let session = MayhemChampSelectSession(localChampionID: 1, allyChampionIDs: [2, 3, 4, 5],
            benchChampionIDs: Array(6...roster.count), timeLeftSeconds: 23, queueLabel: "ARAM Mayhem")
        return MayhemChampSelectAdvisor.analyze(session: session, catalog: data,
            championKeyByID: { roster[$0 - 1] }, canonicalIDForKey: { $0 }, matchStats: nil,
            priors: priors, blendChampionPriors: true)
    }

    @Test func frozenDecisions() throws {
        var data = try catalog()
        let hints: MayhemPivots.Hints = (guide.plannerSynergyMap(catalog: data), guide.chooseOneAugmentIDs(catalog: data))
        let teams = [
            rivals(["vladimir", "swain", "soraka", "aatrox", "warwick"], gear: [3065, 3072], cards: [3129, 1353, 1015]),
            rivals(["karma", "lulu", "sona", "janna", "ivern"], gear: [6617, 3190], cards: [3051, 1018, 3163]),
            rivals(["malphite", "rammus", "ornn", "leona", "shen"], gear: [3084, 3075, 3143], cards: [3049, 3265, 1041]),
            rivals(["xerath", "leblanc", "lux", "ziggs", "brand"], gear: [3089, 4645], cards: [1048, 1205, 1129]),
            rivals(["jinx", "vayne", "zed", "ambessa", "xinzhao"], gear: [3031, 3087], cards: [1225, 1206, 1029])
        ]
        let held = [1205, 1206, 1129, 1134, 1225, 3049, 1353, 1029, 1054, 3051, 1041, 3129]
        try #require(held.allSatisfy { data.augments[$0] != nil })
        let shards = MayhemShardKind.allCases.map { MayhemShard(kind: $0, tier: .gold, rolls: [$0: 12]) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var rows: [String: String] = [:]
        func record(_ id: String, _ result: Any) {
            rows[id] = digest(Data(value(result).utf8))
        }
        let roster = data.champions.keys.sorted()
        for (index, key) in roster.enumerated() {
            let kit = try #require(data.champions[key])
            let builds = priors.empiricalBuilds(for: key)
            let routes = builds.map(\.items)
            let counts = Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max)
            let rates = priors.empiricalItemPickRates(for: key)
            func plan(_ c: MayhemContext) throws -> MayhemAnalysis {
                let a = MayhemCoachEngine.analyze(context: c, catalog: data, routeCandidates: routes,
                    routeSampleCounts: counts, empiricalItemPickRates: rates, curatedSynergyItems: hints.map,
                    chooseOneAugmentIDs: hints.chooseOne, now: now)
                try #require(!a.itemRoutes.isEmpty, "Missing route for \(key)")
                return a
            }

            var c = MayhemContext(championKey: key, championName: kit.name, level: 3,
                patch: data.patch, capturedAt: now)
            c.isMayhem = true
            rows["fixture/\(key)"] = digest(try encoder.encode(plan(c)))
            // The bundled fixture predates the 16.24.1 carryover path exercised in DraftCoachTests.
            var carryover = data
            carryover.patch = "16.24.1"
            swap(&data, &carryover)
            defer { swap(&data, &carryover) }
            c.patch = data.patch
            let intents = MayhemBuildIntent.availableIntents(for: key, catalog: data, routes: routes)
            record("intents/\(key)", intents)
            for intent in intents {
                c.buildIntent = intent
                let id = key + "/" + intent.rawValue
                rows["opening/" + id] = digest(try encoder.encode(plan(c)))
                let preview = try #require(MayhemChampSelectAdvisor.gameplan(key: key, intent: intent,
                    catalog: data, icons: [], routes: routes, counts: counts, priors: priors, hints: hints))
                record("preview/" + id, preview)
                var fight = c
                fight.enemies = teams[4]
                record("focus/" + id, MayhemTargetPriority.rank(context: fight, catalog: data))
            }
            c.buildIntent = .auto
            c.allies = Array(teams[(index + 1) % teams.count].prefix(4))
            c.gold = 1450
            c.level = 14
            c.gameTime = 715
            c.heldSelectionConfirmed = true
            c.heldAugmentCoverage = .complete
            for (slot, card) in held.enumerated() {
                c.enemies = teams[slot % teams.count]
                c.heldAugmentIDs = [card]
                c.ownedItemIDs = slot.isMultiple(of: 2) ? [1036, 3133] : [3115, 1001]
                c.offeredAugmentIDs = (1...(3 + slot % 2)).map { held[(slot + $0) % held.count] }
                let a = try plan(c)
                let id = "\(key)/\(card)"
                rows["hand/" + id] = digest(try encoder.encode(a))
                let profile = MayhemCompAugmentFit.profile(context: c, catalog: data)
                for advice in a.augmentAdvice {
                    let augment = try #require(data.augments[advice.id])
                    let fit = MayhemCompAugmentFit.evaluate(augment: augment, context: c, catalog: data, matchProfile: profile)
                    let delta = priors.empiricalAugmentDelta(for: advice.id, championKey: key)
                    let rating = MayhemAegisRating.evaluate(.init(advice: advice, pairingChampionGrade: nil,
                        pairingChampionPicks: nil, pairingOverallGrade: nil,
                        mayhemChampionDelta: delta.map { ($0.games, $0.delta) }, deltaKind: .posterior,
                        mayhemChampionGrade: nil, mayhemOverallGrade: nil, heldSynergyPartner: nil,
                        compFit: fit, slotTiming: priors.slotTimingSignal(for: advice.id, slot: 2), championName: kit.name))
                    record("rating/" + id + "/\(advice.id)", (fit, rating))
                }
                if slot < teams.count {
                    let items = a.itemRoutes[0].itemIDs
                    record("shop/" + id, MayhemBuyPoint.make(context: c, future: items, catalog: data, shopping: true) as Any)
                    record("shards/" + id, MayhemStatAnvil.rank(shards, context: c, catalog: data))
                    record("priority/" + id, MayhemTargetPriority.rank(context: c, catalog: data))
                }
                if slot == index % held.count {
                    let p = MayhemPivots.make(context: c, catalog: data, analysis: a, routes: routes,
                        counts: counts, hints: hints, priors: priors, synergy: { _ in nil }, now: now)
                    record("pivot/" + id, (p.diffs, p.hunt))
                }
            }
        }
        data.patch = "16.24.1"
        let dps = draft(["jinx", "leona", "braum", "ahri", "orianna", "teemo", "jhin", "vayne", "kayle"], in: data)
        let wave = draft(["orianna", "wukong", "darius", "pantheon", "masteryi", "leesin"], in: data)
        try #require(dps.candidates.contains { $0.swapWarning == "Lose sustained DPS" })
        try #require(wave.bestBench?.swapWarning == "Lose waveclear + AP")
        record("draft/dps", dps)
        record("draft/wave", wave)
        for (index, key) in roster.enumerated() {
            let pool = Array((roster.dropFirst(index) + roster.prefix(index)).prefix(12))
            record("draft/" + key, draft(pool, in: data))
        }
        for second in [0, 3, 5, 8, 12, 22, 38] {
            for dead in [false, true] {
                for open in [false, true] {
                    let wave = MayhemWaveClock(gameTime: 600 + Double(second), mode: .kiwi)
                    let hp = Array(repeating: 0.83, count: 4)
                    let clock = try #require(MayhemFightClock.project(selfTimer: dead ? 9 : 0,
                        team: dead ? [9] : [], enemies: second == 0 ? [] : [Double(second), 40],
                        wave: wave, bridge: .init(allyInhibDown: open), gold: 1250, healthFraction: 0.8,
                        squad: .init(allyHPFractions: hp, ready: [true, true, false, true], confidence: .confirmed)))
                    record("clock/\(second)/\(dead)/\(open)",
                           (clock, clock.signal, clock.guidance, (0..<5).map(clock.allyPip)))
                }
            }
        }
        for id in [3033, 3036, 3165, 3075, 6695, 3156, 3089] {
            for delay in [0, 12, 13] {
                let death = try #require(MayhemReviewEvidence.Poll(["phase": "death", "gold": 3200,
                    "ownedItemIDs": [3031], "affordableCore": id, "bankedSeconds": 19, "us": 2, "them": 5], second: 500))
                let back = try #require(MayhemReviewEvidence.Poll(["phase": "return", "gold": 3300,
                    "deathSecond": 500, "ownedItemIDs": [3031]], second: 520))
                let evidence = MayhemReviewEvidence(builds: [
                    .init(second: 490, owned: [3031], plan: [3089], uncovered: true, gold: 3200),
                    .init(second: 520 + delay, owned: [3031, id], plan: [], uncovered: true, gold: 100)
                ], polls: [death, back])
                record("review/\(id)/\(delay)", (evidence.purchases(catalog: data), evidence.tempo, evidence.resets))
            }
        }
        let output = try encoder.encode(rows)
        let hash = digest(output)
        print("Golden decisions", rows.count, "SHA256", hash)
        if let path = getenv("AEGIS_GOLDEN_OUTPUT") {
            try output.write(to: URL(fileURLWithPath: String(cString: path)), options: .withoutOverwriting)
        }
        #expect(rows.count == 14_399)
        #expect(hash == "cbbd715feed1da728e56b09dd39a6fcc6cc7f0307286dc4b70111d2f7beaec54")
    }
}
