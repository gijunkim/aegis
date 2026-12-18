import Foundation
import MayhemLiveCore
import Testing
@testable import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

/// Normal runs use the same three- and four-card regression matrix on all 173 kits.
/// Set AEGIS_CASES to the private output of aegis_backtest.py for historical inputs,
/// and AEGIS_CATALOG to the directory of the frozen 16.23 public game files.
struct OfflineDecisionAuditTests {
    struct Sample: Decodable {
        let champion: String
        let second, level, gold: Int
        let allies, enemies: [MayhemPlayer]
        let owned, held, offered, plan: [Int]
        let build, fresh: Bool
        let rarities: [String]
        var seenEarlier: [Int]? = nil
        var spent: [Int]? = nil
        var replacementLane: Int? = nil

        func context(_ catalog: MayhemCatalog) -> MayhemContext {
            var c = MayhemContext(championKey: champion, championName: catalog.champions[champion]?.name ?? champion,
                gold: Double(gold), level: level, gameTime: Double(second), allies: allies, enemies: enemies,
                ownedItemIDs: owned, heldAugmentIDs: held, offeredAugmentIDs: offered,
                heldSelectionConfirmed: !held.isEmpty)
            c.isMayhem = true
            c.heldAugmentCoverage = held.isEmpty ? .unknown : .partial
            return c
        }
    }

    /// Two successive screenshots can check an estimated gain in rating
    /// points, never what a different card would have done to the result.
    private struct RedrawAudit {
        var sample: Sample?
        var ratings = [Int: MayhemAegisRating]()
        var tier = [Int: String]()
        var decision: MayhemRerollHistory.Decision?
        var checks: [(estimate: Double, observed: Double, recommended: Bool, conditional: Double, conservative: Double)] = []
        var seen = 0, changedTier = 0, rolledFallback = 0

        mutating func observe(_ current: Sample, scores: [Int: MayhemAegisRating], tiers: [Int: String],
                              reroll: MayhemRerollHistory.Decision) {
            defer { sample = current; ratings = scores; tier = tiers; decision = reroll }
            guard let lane = current.replacementLane else { return }
            seen += 1
            guard let previous = sample, let call = decision, previous.champion == current.champion,
                  previous.offered.count == current.offered.count, previous.offered.indices.contains(lane),
                  current.offered.indices.filter({ previous.offered[$0] != current.offered[$0] }) == [lane],
                  current.held == previous.held, current.owned == previous.owned,
                  (0...60).contains(current.second - previous.second) else { return }
            let old = previous.offered[lane], new = current.offered[lane]
            guard tier[old] != nil && tier[old] == tiers[new] else { changedTier += 1; return }
            guard let keep = call.fallback, keep != old else {
                if call.fallback == old { rolledFallback += 1 }
                return
            }
            guard let kept = ratings[keep]?.score, kept == scores[keep]?.score, let draw = scores[new],
                  let value = call.lanes.first(where: { $0.id == old && $0.reason != "spent" }),
                  let gain = value.gain, value.poolSize > 0 else { return }
            let blocked = ["BLOCKED", "CHAMP TRAP", "ORDER BUG", "ANTI-SYNERGY"].contains(draw.bonusTag ?? "")
            let conditional = (value.supportedGain ?? 0) * Double(value.poolSize + value.limitedCount) / Double(value.poolSize)
            checks.append((gain, blocked ? 0 : Double(max(0, draw.score - kept)), call.target == old, conditional, value.supportedGain ?? 0))
        }
    }

    // The test process has one immutable source. Fixtures mutate value
    // copies without decoding the same full shop on the UI thread per test.
    private static let reference = Result { try loadCatalog() }
    static func catalog() throws -> MayhemCatalog { try reference.get() }

    private static func loadCatalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var result = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        if let raw = getenv("AEGIS_CATALOG") {
            let folder = URL(fileURLWithPath: String(cString: raw), isDirectory: true)
            func load(_ name: String) throws -> Data { try Data(contentsOf: folder.appendingPathComponent(name + ".json")) }
            result.augments = try MayhemCatalogDecoder.kiwiAugments(gameData: load("kiwi_16.23"), strings: load("st_en_16.23"))
                .filter { !$0.value.name.isEmpty }
            result.items = try MayhemCatalogDecoder.applyingKiwiShop(
                items: MayhemCatalogDecoder.items(from: load("items_en_16.23.1")),
                mapData: load("map12_16.23"), itemData: load("items_cdtb_16.23"))
        }
        return result
    }

    @Test func allKitsRejectIncompletePicksAndPreserveLegalPermutations() throws {
        let catalog = try Self.catalog()
        #expect(catalog.champions.count == 173)
        let first = [1028, 1037, 1180]
        for key in catalog.champions.keys.sorted() {
            let c = MayhemContext(championKey: key, championName: key, level: 13, gameTime: 610)
            let extended = first + [2018]
            let sets = [first, Array(first.reversed()), extended, Array(extended.reversed()), [1028, 1037], [1028, 1028, 1180]]
            let scored = MayhemCoachEngine.analyzeOfferSets(context: c, catalog: catalog,
                offerSets: sets, reusedRoutes: [], now: c.capturedAt)
            for index in [0, 2] {
                #expect(scored[index].augmentAdvice == scored[index + 1].augmentAdvice)
                #expect(scored[index].augmentAdvice.count == sets[index].count)
            }
            for i in [4, 5] {
                #expect(MayhemCoachEngine.preferredLocalAugmentID(offeredIDs: sets[i], advice: scored[i].augmentAdvice) == nil)
            }
        }
    }

    /// Exercise the same cold-start guard using only the first observed inventory
    /// and the earlier, unfinished log. Neither final cards nor results are inputs.
    @Test func localRestartAudit() throws {
        guard getenv("AEGIS_LOCAL_AUDIT") != nil, getenv("AEGIS_CATALOG") != nil else { return }
        var catalog = try Self.catalog()
        let folder = MayhemSessionLogger.liveDirectory
        guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { return }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let priors = MayhemMetaPriors.bundled
        var starts = 0, resumptions = 0, picks = 0, tested = 0, repaired = 0
        for file in files where file.lastPathComponent.hasPrefix("session-") && file.pathExtension == "jsonl" {
            guard let handle = MayhemMatchReviewReader.reader(file) else { continue }
            defer { try? handle.close() }
            guard let bytes = try? handle.read(upToCount: 2_097_153), bytes.count <= 2_097_152 else { continue }
            typealias Row = [String: Any]
            let rows = bytes.split(separator: 10).compactMap { try? JSONSerialization.jsonObject(with: $0) as? Row }
            guard let start = rows.first, start["event"] as? String == "match_start",
                  let key = start["champion"] as? String, let champ = catalog.champions[key],
                  let allies = start["allies"] as? [String], let enemies = start["enemies"] as? [String],
                  let patch = start["catalogPatch"] as? String,
                  let buy = rows.first(where: { $0["event"] as? String == "build_changed" }),
                  let time = buy["gameTime"] as? Double, let items = buy["ownedItemIDs"] as? [Int],
                  let ts = buy["ts"] as? String, let wall = formatter.date(from: ts) else { continue }
            starts += 1
            catalog.patch = patch
            func player(_ key: String) -> MayhemPlayer { MayhemPlayer(championKey: key, name: key) }
            var c = MayhemContext(championKey: key, championName: champ.name, level: buy["level"] as? Int ?? 1,
                gameTime: time, allies: allies.map(player), enemies: enemies.map(player), ownedItemIDs: items, capturedAt: wall)
            c.isMayhem = true
            guard let hit = MayhemMatchReviewReader.interruptedSelection(in: folder, sample: c, catalog: catalog) else { continue }
            resumptions += 1
            picks += hit.ids.count
            for row in rows where row["event"] as? String == "build_changed" {
                guard let seconds = row["gameTime"] as? Double, seconds - time <= 60,
                      row["ownedItemIDs"] as? [Int] == items, (row["heldNames"] as? [String])?.isEmpty == true else { break }
                c.gold = row["gold"] as? Double ?? 0
                c.gameTime = seconds
                func plan(_ state: MayhemContext) -> [Int] {
                    let guides = priors.empiricalBuilds(for: key)
                    return MayhemCoachEngine.analyze(context: state, catalog: catalog, routeCandidates: guides.map(\.items),
                        routeSampleCounts: Dictionary(guides.map { ($0.items, $0.games) }, uniquingKeysWith: max),
                        empiricalItemPickRates: priors.empiricalItemPickRates(for: key),
                        curatedSynergyItems: MayhemAugmentItemGuide.bundled.plannerSynergyMap(catalog: catalog),
                        chooseOneAugmentIDs: MayhemAugmentItemGuide.bundled.chooseOneAugmentIDs(catalog: catalog),
                        now: wall).itemRoutes.first?.itemIDs ?? []
                }
                var after = c
                after.heldAugmentIDs = hit.ids
                after.heldSelectionConfirmed = true
                after.heldAugmentCoverage = .partial
                let before = plan(c), route = plan(after)
                tested += 1
                if !route.isEmpty {
                    #expect(MayhemCoachEngine.validateRoute(itemIDs: route, context: after, catalog: catalog, now: wall))
                    if before.isEmpty { repaired += 1 }
                }
            }
        }
        print("RESTART AUDIT", starts, resumptions, picks, tested, repaired)
    }

    @MainActor @Test func replayDecisionStates() async throws {
        let catalog = try Self.catalog()
        let samples: [Sample]
        if let file = getenv("AEGIS_CASES") {
            let url = URL(fileURLWithPath: String(cString: file))
            samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: url))
            #expect(!samples.isEmpty)
        } else {
            samples = [Sample(champion: "poppy", second: 515, level: 12, gold: 1400,
                allies: [], enemies: [.init(championKey: "vayne", name: "Vayne", items: [3153])],
                owned: [3084, 3047], held: [], offered: [1028, 1037, 1180, 2018], plan: [],
                build: false, fresh: true, rarities: [])]
        }
        let priors = MayhemMetaPriors.bundled
        let hints = MayhemAugmentItemGuide.bundled
        let mapping = hints.plannerSynergyMap(catalog: catalog)
        let chooseOne = hints.chooseOneAugmentIDs(catalog: catalog)
        let store = MayhemLiveStore(tierReports: ARAMTierReports(fileURL: URL(fileURLWithPath: "/dev/null")))
        store.isPreview = true
        store.data.catalog = catalog
        store.data.loaded = true
        var counts: [String: Int] = [:]
        var elapsed = [Double]()
        var redraw = RedrawAudit()
        var missing = [Int: Int]()
        var rejections = [String: Int]()
        var gaps = [String: Int]()
        for sample in samples {
            // This opt-in replay can contain thousands of states. Yield before
            // timing each one so other UI tests can process fresh frames.
            if samples.count > 1 { await Task.yield() }
            let c = sample.context(catalog)
            let guides = priors.empiricalBuilds(for: c.championKey)
            let start = ProcessInfo.processInfo.systemUptime
            let analysis = MayhemCoachEngine.analyze(context: c, catalog: catalog, routeCandidates: guides.map(\.items),
                routeSampleCounts: Dictionary(guides.map { ($0.items, $0.games) }, uniquingKeysWith: max),
                empiricalItemPickRates: priors.empiricalItemPickRates(for: c.championKey), curatedSynergyItems: mapping,
                chooseOneAugmentIDs: chooseOne, now: c.capturedAt)
            let route = analysis.itemRoutes.first?.itemIDs ?? []
            if sample.build {
                counts["builds", default: 0] += 1
                if !route.isEmpty { counts["planned", default: 0] += 1 }
                if route.first == sample.plan.first && !route.isEmpty { counts["sameFirst", default: 0] += 1 }
                if !sample.plan.isEmpty && !MayhemCoachEngine.validateRoute(itemIDs: sample.plan, context: c, catalog: catalog, now: c.capturedAt) {
                    counts["archivedPlanRejected", default: 0] += 1
                    let prefix = (1...sample.plan.count).first {
                        !MayhemCoachEngine.validateRoute(itemIDs: Array(sample.plan.prefix($0)), context: c,
                                                         catalog: catalog, now: c.capturedAt)
                    } ?? sample.plan.count
                    let id = sample.plan[prefix - 1]
                    let policy = MayhemPurchasePolicy(context: c, catalog: catalog)
                    let kind: String
                    if catalog.items[id] == nil { kind = "absent" }
                    else if !policy.permits(id, inventory: c.ownedItemIDs, completedCores: 0) { kind = "policy" }
                    else if !MayhemCoachEngine.allowedItemIDs(context: c, catalog: catalog).contains(id) { kind = "ineligible" }
                    else if !MayhemCoachEngine.validateRoute(itemIDs: [id], context: c, catalog: catalog, now: c.capturedAt) {
                        kind = "standalone"
                    } else { kind = "sequence" }
                    rejections["\(kind)-\(id)", default: 0] += 1
                }
                if route.isEmpty {
                    let slots = MayhemCoachEngine.buildSlotItemIDs(owned: c.ownedItemIDs, catalog: catalog)
                    let options = MayhemCoachEngine.allowedItemIDs(context: c, catalog: catalog).filter {
                        MayhemCoachEngine.validateRoute(itemIDs: [$0], context: c, catalog: catalog, now: c.capturedAt)
                    }
                    gaps["slots\(slots.count)-\(options.isEmpty ? "blocked" : "possible")", default: 0] += 1
                    if !options.isEmpty, getenv("AEGIS_ROUTE_DIAGNOSTICS") != nil {
                        print("ROUTE AUDIT", c.ownedItemIDs, "held", c.heldAugmentIDs, "alternatives", options)
                    }
                }
                if !route.isEmpty && !MayhemCoachEngine.validateRoute(itemIDs: route, context: c, catalog: catalog, now: c.capturedAt) {
                    counts["invalid", default: 0] += 1
                    if counts["invalid"]! <= 5 { print("INVALID", sample.champion, sample.second, c.ownedItemIDs, c.heldAugmentIDs, route) }
                }
                if sample.second >= 900 && route.contains(where: { [3084, 6657, 126697, 6697].contains($0) }) {
                    counts["lateStack", default: 0] += 1
                }
                if let point = MayhemBuyPoint.make(context: c, future: route, catalog: catalog) {
                    counts[point.title, default: 0] += 1
                    if MayhemBuyPoint.make(context: c, future: route, catalog: catalog, shopping: true)?.state == .counter {
                        counts["shopCounterIfDead", default: 0] += 1
                        #expect(point.state != .ready)
                    }
                }
            } else {
                counts["offers", default: 0] += 1
                store.context = c
                store.heldIDs = sample.held
                store.heldConfirmed = !sample.held.isEmpty
                store.offeredIDs = sample.offered
                store.analysis = analysis
                let snapshot = store.cachedOfferSnapshot
                guard sample.fresh else { continue }
                counts["complete", default: 0] += 1
                if snapshot.ratings.count == sample.offered.count { counts["fullyRated", default: 0] += 1 }
                for card in sample.offered where snapshot.ratings[card] == nil { missing[card, default: 0] += 1 }
                if snapshot.reroll.gain != nil { counts["numericEV", default: 0] += 1 }
                if snapshot.reroll.target != nil { counts["reroll", default: 0] += 1 }
                let history = MayhemRerollHistory(row: sample.offered, spent: sample.spent ?? [], seenEarlier: sample.seenEarlier ?? [])
                let replay = store.rerollDecision(ratings: snapshot.ratings, rarities: snapshot.rarities,
                                                  fresh: store.hasFreshCompleteOffer, history: history)
                redraw.observe(sample, scores: snapshot.ratings, tiers: snapshot.rarities, reroll: replay)
                if !history.replaced.isEmpty { counts["withSpent", default: 0] += 1 }
                if replay.lanes.contains(where: { $0.gain != nil }) { counts["anyPool", default: 0] += 1 }
                if let id = replay.target {
                    counts["rerollWithHistory", default: 0] += 1
                    #expect(replay.fallback != id && replay.fallback != nil)
                    #expect(!history.replaced.contains(sample.offered.firstIndex(of: id) ?? -1))
                }
                for (index, rarity) in sample.rarities.enumerated() where !rarity.isEmpty && sample.offered.indices.contains(index) {
                    let tier = catalog.augments[sample.offered[index]]?.rarity
                    counts[tier == rarity ? "confirmedTier" : "tierMismatch", default: 0] += 1
                }
                let stars = snapshot.presentations.filter { $0.value.suggested }.map(\.key)
                if !stars.isEmpty { counts["star", default: 0] += 1 }
                let bad = stars.contains { id in
                    !analysis.augmentAdvice.contains { $0.id == id && $0.eligible && $0.triggerBlocked != true }
                }
                if bad || stars.count > 1 || (!stars.isEmpty && snapshot.reroll.target != nil) { counts["unsafe", default: 0] += 1 }
                if let target = snapshot.reroll.target, target == snapshot.reroll.fallback { counts["unsafe", default: 0] += 1 }
            }
            elapsed.append(1000 * (ProcessInfo.processInfo.systemUptime - start))
        }
        if samples.count > 1 {
            elapsed.sort()
            print("DECISION AUDIT", counts.keys.sorted().map { "\($0)=\(counts[$0]!)" }.joined(separator: " "),
                  "engine ms p50/p95", elapsed[elapsed.count / 2], elapsed[elapsed.count * 95 / 100])
            print("REDRAW AUDIT", redraw.seen, "changedTier", redraw.changedTier, "rolledFallback", redraw.rolledFallback)
            print("MISSING AUDIT", missing.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }.joined(separator: " "))
            for (key, values) in [("archive", rejections), ("noRoute", gaps)] {
                print("BUILD AUDIT", key, values.keys.sorted().map { "\($0)=\(values[$0]!)" }.joined(separator: " "))
            }
            for (label, checks) in [("all", redraw.checks), ("recommended", redraw.checks.filter(\.recommended))] where !checks.isEmpty {
                let n = Double(checks.count)
                print("REDRAW AUDIT", label, checks.count,
                      "meanEV", checks.reduce(0.0) { $0 + $1.estimate } / n,
                      "meanGain", checks.reduce(0.0) { $0 + $1.observed } / n,
                      "positive", checks.filter { $0.observed > 0 }.count,
                      "mae", checks.reduce(0.0) { $0 + abs($1.observed - $1.estimate) } / n,
                      "rmse", sqrt(checks.reduce(0.0) { $0 + pow($1.observed - $1.estimate, 2) } / n),
                      "conservativeRMSE", sqrt(checks.reduce(0.0) { $0 + pow($1.observed - $1.conservative, 2) } / n),
                      "conditionalRMSE", sqrt(checks.reduce(0.0) { $0 + pow($1.observed - $1.conditional, 2) } / n))
            }
        }
        #expect(counts["unsafe", default: 0] == 0)
        #expect(counts["invalid", default: 0] == 0)
        #expect(counts["lateStack", default: 0] == 0)
    }

    @MainActor @Test func realCatalogSupportsAnonymousOfflineRequestEncoding() async throws {
        let catalog = try Self.catalog()
        let store = MayhemLiveStore(tierReports: .init(fileURL: URL(fileURLWithPath: "/dev/null")))
        store.isPreview = true
        store.data.catalog = catalog
        store.data.loaded = true
        var cases: [Sample]
        if let file = getenv("AEGIS_CASES") {
            let inputs = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: URL(fileURLWithPath: String(cString: file))))
            // Pick the largest available hand per champion. Do not make requests.
            cases = Dictionary(grouping: inputs.filter { $0.fresh }, by: \.champion).values.compactMap {
                $0.max { $0.offered.count < $1.offered.count }
            }
        } else {
            cases = [.init(champion: "jinx", second: 400, level: 10, gold: 1250,
                           allies: [], enemies: [], owned: [], held: [], offered: [1028, 1037, 1180],
                           plan: [], build: false, fresh: true, rarities: [])]
        }
        #expect(!cases.isEmpty)
        var largest = 0
        for state in cases {
            if cases.count > 1 { await Task.yield() }
            var c = state.context(catalog)
            c.championName = "Canary#Test"
            c.capturedAt = Date()
            let local = MayhemCoachEngine.analyze(context: c, catalog: catalog)
            let input = try store.reviewInput(for: c, analysis: local)
            let bytes = try SubscriptionReviewCodec.request(input, model: "fixture")
            #expect(!String(decoding: bytes, as: UTF8.self).contains("Canary"))
            largest = max(largest, input.scenarioJSON.utf8.count)
        }
        if cases.count > 1 { print("PAYLOAD AUDIT", cases.count, "max", largest) }
    }
}

extension OfflineDecisionAuditTests {
    @Test func restrictedItemNeedsProvenShopIdentityOnEveryRoute() throws {
        let source = #"{"data":{"Jinx":{"name":"Jinx","tags":["Marksman"],"stats":{"attackrange":525}},"Nilah":{"name":"Nilah","tags":["Marksman"],"stats":{"attackrange":225}},"Gnar":{"name":"Gnar","stats":{"attackrange":400}}}}"#
        var catalog = try Self.catalog()
        let champions = try MayhemCatalogDecoder.champions(from: Data(source.utf8))
        #expect(champions["jinx"]?.baseAttackRange == 525)
        catalog.champions.merge(champions) { _, new in new }
        catalog.items[3085]?.purchasable = true
        catalog.items[3085]?.requiredAttackForm = .ranged
        let item = try #require(catalog.items[3085])
        #expect(!MayhemPurchasePolicy.permitsForm(item, champion: nil, level: 13))
        for (champion, level, permitted) in [("jinx", 11, true), ("nilah", 11, false), ("gnar", 11, false),
                                             ("kayle", 5, false), ("kayle", 6, true), ("missing", 15, false)] {
            let c = MayhemContext(championKey: champion, championName: champion, level: level)
            #expect(MayhemPurchasePolicy.permitsForm(item, champion: catalog.champions[champion], level: level) == permitted)
            #expect(MayhemCoachEngine.validateRoute(itemIDs: [3085], context: c, catalog: catalog) == permitted)
        }
    }

    @Test func lastSlotStasisStillCompletesWhenOffProfileOrBroken() throws {
        var catalog = try Self.catalog()
        let priors = MayhemMetaPriors.bundled
        var c = MayhemContext(championKey: "xinzhao", championName: "Xin Zhao", gold: 1649, level: 18,
                              gameTime: 1000, ownedItemIDs: [2510, 6333, 3111, 3065, 3087, 2420])
        func plan() -> [Int] {
            MayhemCoachEngine.analyze(context: c, catalog: catalog,
                empiricalItemPickRates: priors.empiricalItemPickRates(for: c.championKey),
                now: c.capturedAt).itemRoutes.first?.itemIDs ?? []
        }
        for component in [2420, 2421] {
            c.ownedItemIDs[5] = component
            let ids = plan()
            #expect(ids.first == 3157)
            #expect(MayhemCoachEngine.validateRoute(itemIDs: ids, context: c, catalog: catalog, now: c.capturedAt))
            let buy = try #require(MayhemBuyPoint.make(context: c, future: ids, catalog: catalog))
            #expect(buy.cost == 1650 && buy.gap == 1)
        }
        c.ownedItemIDs.remove(at: 0)
        #expect(plan().first != 3157)
        c.ownedItemIDs.insert(2510, at: 0)
        catalog.items[3157]?.purchasable = false
        #expect(!plan().contains(3157))
    }

    @Test func lowBudgetCounterRequiresSpareSlotAndNoProactiveCoverage() throws {
        var data = try Self.catalog()
        func team(_ names: [String]) -> [MayhemPlayer] {
            names.map { MayhemPlayer(championKey: $0, name: $0, level: 12) }
        }
        var c = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 800, level: 12, gameTime: 530,
            allies: team(["brand", "swain", "garen", "karma"]), enemies: team(["soraka", "ezreal", "vi", "zed", "lux"]),
            ownedItemIDs: [6672])
        func buy(_ shopping: Bool = true) -> MayhemBuyPoint? {
            MayhemBuyPoint.make(context: c, future: [3031], catalog: data, shopping: shopping)
        }
        #expect(buy()?.state == .counter && buy()?.cost == 800)
        #expect(buy(false)?.state != .counter)
        c.gold = 799
        #expect(buy()?.state != .counter)
        c.gold = 800
        c.allies[1].items = [3916]
        #expect(buy()?.state != .counter)
        c.allies[1].items = [3076]
        #expect(buy()?.state == .counter)
        c.ownedItemIDs = [6672, 1036]
        #expect(buy()?.cost == 450)
        c.ownedItemIDs = [6672, 3916]
        #expect(buy()?.state != .counter)
        c.ownedItemIDs = [6672, 3006, 3032, 3091, 3026]
        #expect(buy()?.state != .counter)
        c.ownedItemIDs = [6672]
        c.gold = 6000
        #expect(buy()?.state == .ready)
        c.gold = 800
        data.items[3123]?.isMayhemShopVerified = false
        #expect(buy()?.state != .counter)
        data.items[3123]?.isMayhemShopVerified = true
        c.allies.removeLast()
        #expect(buy()?.state != .counter)
    }

    @Test func attackScalingCannotSurviveAConfirmedAPDrain() throws {
        var data = try Self.catalog()
        var card = MayhemAugment(id: 1129, name: "Marksmage", effect: "Attacks deal additional physical damage.", evidence: .source)
        card.attackAPRatio = 0.75
        data.augments[1129] = card
        data.augments[1206] = .init(id: 1206, name: "escAPADe", effect: "Convert AP to AD.",
            tags: [.convertsAPToAD], evidence: .source, statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        var c = MayhemContext(championKey: "jinx", championName: "Jinx", level: 13,
            heldAugmentIDs: [1206], offeredAugmentIDs: [1129, 1028, 1037], heldSelectionConfirmed: true)
        func advice() -> MayhemAugmentAdvice? {
            MayhemCoachEngine.analyze(context: c, catalog: data).augmentAdvice.first { $0.id == 1129 }
        }
        #expect(advice()?.triggerBlocked == true)
        #expect(MayhemAegisRating.evaluate(.init(advice: advice()))?.bonusTag == "BLOCKED")
        c.heldSelectionConfirmed = false
        #expect(advice()?.triggerBlocked != true)
        for pair in [(1129, 1205), (1054, 1129), (1058, 1225)] {
            #expect((MayhemAugmentSemantics.pairImpact(offered: pair.0, held: pair.1, inventory: [], patch: nil)?.points ?? 0) > 0)
        }
    }

    @Test func rarityAndBlockedDrawsAreHandledConservatively() throws {
        let fixture = #"{"pool":{"AugmentList":["a","b","c","d"]},"a":{"__type":"AugmentData","AugmentPlatformId":1,"NameTra":"a"},"b":{"__type":"AugmentData","AugmentPlatformId":2,"NameTra":"b","rarity":1},"c":{"__type":"AugmentData","AugmentPlatformId":3,"NameTra":"c","rarity":2},"d":{"__type":"AugmentData","AugmentPlatformId":4,"NameTra":"d","rarity":true}}"#
        let strings = #"{"entries":{"a":"A","b":"B","c":"C","d":"D"}}"#
        let cards = try MayhemCatalogDecoder.kiwiAugments(gameData: Data(fixture.utf8), strings: Data(strings.utf8))
        #expect([1, 2, 3, 4].map { cards[$0]?.rarity } == ["Silver", "Gold", "Prismatic", nil])
        let row = [1, 2, 3, 4]
        var history = MayhemRerollHistory()
        history.observe([1, 2, 3, 8])
        history.observe(row)
        let ratings = [1: 42, 2: 40, 3: 88, 4: 37].mapValues {
            MayhemAegisRating(score: $0, tier: "C", confidence: .medium, hasMixedSignals: false,
                               liveBonus: 0, bonusTag: nil, summary: "")
        }
        let tiers = [1: "Gold", 2: "Gold", 3: "Prismatic", 4: "Gold"]
        let pool: [String: [Double]] = ["Gold": Array(repeating: 30, count: 20),
            "Prismatic": Array(repeating: 52, count: 10) + Array(repeating: 0, count: 10) + [.nan, .infinity]]
        let decision = history.decision(in: row, ratings: ratings, rarities: tiers, pool: pool, unsafe: [3])
        #expect(decision.fallback == 1 && decision.target == 3 && decision.spent == [3])
        #expect(decision.gain == 8)
        #expect(decision.lanes.first { $0.id == 3 }?.poolSize == 20)
        let blocked = history.decision(in: row, ratings: ratings, rarities: tiers, pool: pool, unsafe: Set(row))
        #expect(blocked.fallback == nil && blocked.target == nil)
    }
}
