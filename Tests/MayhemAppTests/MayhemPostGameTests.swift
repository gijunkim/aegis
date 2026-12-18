import Foundation
import Testing
import MayhemLiveCore
import MayhemSubscriptionAI
import SwiftUI
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemPostGameTests {
    private var catalog: MayhemCatalog {
        .init(items: [3031: .init(id: 3031, name: "Infinity Edge", totalCost: 3400, isMayhemShopVerified: true),
                      3036: .init(id: 3036, name: "Lord Dominik’s Regards", totalCost: 3100, isMayhemShopVerified: true),
                      3033: .init(id: 3033, name: "Mortal Reminder", totalCost: 3000, isMayhemShopVerified: true),
                      1036: .init(id: 1036, name: "Long Sword", totalCost: 350, isFinished: false)],
              augments: [1115: .init(id: 1115, name: "Scopiest Weapons"), 1129: .init(id: 1129, name: "Marksmage")],
              champions: ["jinx": .init(key: "jinx", name: "Jinx", tags: [.marksman])])
    }

    private func folder() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        return directory
    }

    private actor Probe {
        var requests: [SubscriptionDebriefInput] = []
        func respond(_ input: SubscriptionDebriefInput, success: Bool) throws -> SubscriptionDebrief {
            requests.append(input)
            guard success else { throw SubscriptionAIError(.invalidResponse) }
            return .init(choices: input.sections.map { .init(index: 0, team: !$0[0].event.missing) })
        }
    }

    @MainActor @Test(arguments: ["offline", "connected", "error", "disabled"])
    func matchEndSavesExactlyOnceEvenWithoutAReplay(mode: String) async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("review")
        let archive = MayhemDebriefArchive(directory: directory)
        let logger = MayhemSessionLogger(directory: root)
        let probe = Probe()
        let store = MayhemLiveStore(sessionLogger: logger, debriefArchive: archive, postRequest: { input, _ in
            try await probe.respond(input, success: mode == "connected")
        })
        store.data.catalog = catalog
        store.data.loaded = true
        store.automaticDebrief = mode != "disabled"
        if mode != "offline" {
            let json = #"{"id":"fixture","displayName":"private-alias","email":"private@example.invalid","planUsageEnabled":true}"#
            store.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(json.utf8))
            store.models = [.init(id: "test", displayName: "Test")]
            store.selectedModel = "test"
        }
        let sample = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 800, level: 11, gameTime: 511)
        store.context = sample
        let cards: [[String: Int]] = [["id": 1115, "score": 50], ["id": 1129, "score": 75], ["id": 1, "score": 38]]
        logger.log("offer_scored", fields: ["gameTime": 500, "hasFreshCompleteOffer": true,
                                            "bestCardID": 1129, "cards": cards])
        logger.log("held_changed", fields: ["gameTime": 508, "heldIDs": [1115],
                                           "inferredIDs": [1115], "coverage": "partial"])
        logger.log("build_changed", fields: ["gameTime": 510, "ownedItemIDs": [3031], "plannedItemIDs": [3033]])
        logger.log("build_changed", fields: ["gameTime": 590, "ownedItemIDs": [3031, 3036], "plannedItemIDs": [3033]])
        store.enterStandby(status: "Poll lost", matchEnded: false)
        await logger.flush()
        #expect(await archive.load().isEmpty && store.debriefTask == nil)
        store.context = sample
        store.enterStandby(status: "Finished")
        store.enterStandby(status: "Still idle")
        await store.debriefTask?.value
        await logger.flush()
        #expect(!store.debriefSaveFailed)
        let loaded = await MayhemDebriefArchive(directory: directory).load()
        #expect(loaded.count == 1)
        let record = try #require(loaded.first)
        let lines = record.lines(catalog: catalog)
        #expect((record.selection != nil) == (mode == "connected"))
        #expect(lines.count == 3 && lines[0].contains("25 pts") && lines[0].contains("Marksmage"))
        #expect(lines[0].contains("Inferred pick") && record.inferredPicks == [1115])
        var verified = record
        verified.inferredPicks = nil
        verified.selection = nil
        let reconciled = verified.restoringSelection(from: loaded)
        #expect(reconciled.selection == record.selection)
        #expect(!reconciled.lines(catalog: catalog)[0].contains("Inferred pick"))
        let disagrees = MayhemPostGame(id: record.id, champion: record.champion, moments: [])
        #expect(disagrees.restoringSelection(from: loaded).selection == nil)
        #expect(lines[1].contains("penetration") && lines[2].contains("No paired"))
        let sent = await probe.requests
        #expect(sent.count == (["connected", "error"].contains(mode) ? 1 : 0))
        let payload = String(decoding: try JSONEncoder().encode(sent), as: UTF8.self)
        for forbidden in ["private", "fixture", "Jinx", "jinx", "1115", "1129", "3031", root.path] {
            #expect(!payload.contains(forbidden))
        }
        let file = directory.appendingPathComponent("debriefs-v1.json")
        let modeBits = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(modeBits?.intValue == 0o600)
        #expect(store.liveTip == nil && !store.showsLiveTipInHUD)
    }

    @Test func resetPairNeedsBothTransitionsAndAnAffordableUnpurchasedCore() throws {
        var tracker = MayhemResetTracker()
        func poll(_ t: Double, _ dead: Double, _ gold: Double, items: [Int] = []) -> MayhemReviewEvidence.Poll? {
            let c = MayhemContext(championKey: "jinx", championName: "Jinx", gold: gold, level: 12, gameTime: t, ownedItemIDs: items)
            let clock = MayhemFightClock.project(selfTimer: dead, team: dead > 0 ? [dead] : [], enemies: [], wave: .init(gameTime: t))
            guard let fields = tracker.observe(c, clock: clock, next: 3031, catalog: catalog) else { return nil }
            return .init(fields.compactMapValues { $0 }, second: Int(t))
        }
        #expect(poll(300, 2, 3600) == nil)
        #expect(poll(302, 0, 3700) == nil)
        let died = try #require(poll(303, 6, 3750))
        #expect(died.core == 3031)
        #expect(poll(306, 3, 3760) == nil)
        let missed = try #require(poll(309, 0, 3770))
        let diedAgain = try #require(poll(312, 5, 3800))
        #expect(poll(315, 2, 410) == nil)
        let bought = try #require(poll(317, 0, 425, items: [3031]))
        let audit = MayhemReviewEvidence(polls: [died, missed, diedAgain, bought])
        #expect(audit.resets.map(\.finished) == [false, true])
        #expect(audit.tempo.map(\.event) == [.affordableCoreMissedGold, .spentBeforeReturnGold])
        #expect(audit.resets.last?.netSpend == 3375)
        #expect(poll(330, 5, 3200) == nil)
        #expect(poll(335, 0, 3300) == nil)
    }

    @Test func evidencePreservesRepeatedComponentsAndSeparatesFactsFromActions() throws {
        for second in [Int.min, -1, 86_401, Int.max] {
            #expect(MayhemReviewEvidence.Poll(["phase": "return", "gold": 300,
                "deathSecond": 1, "ownedItemIDs": [1036]], second: second) == nil)
        }
        let death = try #require(MayhemReviewEvidence.Poll(["phase": "death", "gold": 900,
            "affordableCore": 3031, "ownedItemIDs": [1036]], second: 400))
        let back = try #require(MayhemReviewEvidence.Poll(["phase": "return", "gold": 775,
            "deathSecond": 400, "ownedItemIDs": [1036, 1036]], second: 420))
        #expect(MayhemReviewEvidence(polls: [death, back]).tempo.isEmpty)
        let record = MayhemPostGame(id: Date(), champion: "kayle", moments: [
            .init(event: .pickGapPoints, second: 494, magnitude: 12, subject: 1115, alternative: 1129)])
        let sample = MayhemCatalog(augments: [1129: .init(id: 1129, name: "Marksmage")])
        let answer = try #require(record.takeaways(catalog: sample).first)
        #expect(answer.time == "8:14" && answer.observation.contains("Marksmage by 12 pts"))
        #expect(answer.play.contains("physical damage"))
        #expect(!record.takeaways(catalog: .init())[0].play.contains("physical damage"))
    }

    @Test func observedRedrawRequiresOneSpentLaneAStableComparisonAndAnUnambiguousPick() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("test.jsonl")
        func review(_ old: Int, _ new: Int, spent: [Int]? = [0], shift: Int = 0, age: Int = 2,
                    picks: [Int] = [1129], width: Int = 3, repeatFrame: Bool = false) throws -> [MayhemPostGame.Moment] {
            func row(_ id: Int, _ value: Int, _ time: Int, _ spent: [Int]?, _ change: Int) -> [String: Any] {
                let cards = [(id, value), (1234, 55 + change), (1235, 39), (1236, 44)].prefix(width)
                var result: [String: Any] = ["event": "offer_scored", "gameTime": time, "hasFreshCompleteOffer": true,
                    "cards": cards.map { ["id": $0.0, "score": $0.1] }, "bestCardID": value > 55 ? id : 1234]
                if let spent { result["spentLanes"] = spent }
                return result
            }
            let start: [String: Any] = ["event": "match_start", "ts": "2026-12-02T00:00:00Z", "champion": "jinx",
                                         "allies": [], "enemies": []]
            var rows = [start, row(1115, old, 500, [], 0), row(1129, new, 500 + age, spent, shift)]
            if repeatFrame { rows.append(row(1129, new, 501 + age, spent, shift)) }
            rows.append(["event": "held_changed", "gameTime": 502 + age, "heldIDs": picks])
            var data = Data()
            for entry in rows { data.append(try JSONSerialization.data(withJSONObject: entry)); data.append(10) }
            try data.write(to: file)
            let record = try #require(MayhemMatchReviewReader.postGame(file: file, catalog: catalog))
            #expect(record.valid && record.lines(catalog: catalog).count == 3)
            return record.options[0].filter { [.rerollGainPoints, .rerollLossPoints].contains($0.event) }
        }
        let better = try #require(try review(33, 75, width: 4, repeatFrame: true).first)
        #expect(better.event == .rerollGainPoints && better.magnitude == 20 && better.second == 502)
        let missed = try #require(try review(89, 64).first)
        #expect(missed.event == .rerollLossPoints && missed.magnitude == 25 && missed.alternative == 1115)
        for invalid: [Int]? in [nil, [], [1], [0, 1], [0, 0], [9]] {
            #expect(try review(89, 64, spent: invalid).isEmpty)
        }
        #expect(try review(89, 64, shift: 1).isEmpty)
        #expect(try review(89, 64, age: 60).isEmpty)
        #expect(try review(89, 64, picks: [1129, 1234]).isEmpty)
        #expect(try review(89, 64, picks: [1115, 1129]).isEmpty)
    }

    @Test func noInferredPurchaseFromFinalSlotsOrAmbiguousMultiBuys() {
        typealias B = MayhemReviewEvidence.Build
        let initial = B(second: 410, owned: [3031], plan: [3033], uncovered: true)
        func points(_ time: Int, _ items: [Int]) -> [MayhemPostGame.Moment] {
            MayhemReviewEvidence(builds: [initial, .init(second: time, owned: items, plan: [], uncovered: true)]).purchases(catalog: catalog)
        }
        #expect(points(411, [3031, 1036]).isEmpty)
        #expect(points(411, [3031, 3033, 3036]).isEmpty)
        #expect(points(411, [3033]).isEmpty)
        #expect(points(700, [3031, 3033]).isEmpty)
        #expect(points(411, [3031, 3033]).first?.event == .woundsBought)
        #expect(points(411, [3031, 3036]).first?.alternative == 3033)
    }

    @Test func archiveRejectsSymlinksCorruptHistoryAndUnsafeDirectory() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("debriefs-v1.json")
        let target = root.appendingPathComponent("sentinel")
        try Data("unchanged".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        let archive = MayhemDebriefArchive(directory: root)
        let record = MayhemPostGame(id: Date(), champion: "jinx", moments: [])
        #expect(await archive.save(record) == false)
        #expect(try String(contentsOf: target, encoding: .utf8) == "unchanged")
        try FileManager.default.removeItem(at: file)
        try Data("{".utf8).write(to: file)
        #expect(await archive.save(record) == false)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        #expect(await archive.save(record) == false)
    }
}
