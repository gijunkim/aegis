import Foundation
import MayhemLiveCore
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemSessionLoggerTests {
    @Test func releaseMatchesBundleAndSessionMetadata() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let script = try String(contentsOf: root.appendingPathComponent("script/package_aegis.sh"), encoding: .utf8)
        let help = try String(contentsOf: root.appendingPathComponent("docs/MAYHEM-README.txt"), encoding: .utf8)
        #expect(AegisRelease.version == "2.8.2" && AegisRelease.build == 39)
        #expect(help.hasPrefix("AEGIS \(AegisRelease.version) (\(AegisRelease.build))"))
        #expect(script.contains("<key>CFBundleShortVersionString</key><string>\(AegisRelease.version)</string>"))
        #expect(script.contains("<key>CFBundleVersion</key><string>\(AegisRelease.build)</string>"))
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func files(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("session-") && $0.pathExtension == "jsonl" }
    }

    private func records(_ url: URL) throws -> [[String: Any]] {
        let data = try Data(contentsOf: url)
        #expect(data.last == 0x0a)
        return try data.dropLast().split(separator: 0x0a, omittingEmptySubsequences: false).map { line in
            let json = try JSONSerialization.jsonObject(with: Data(line))
            return try #require(json as? [String: Any])
        }
    }

    @Test func lazyFileAndFlushPreserveOrderAndExactObservationTime() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        await logger.flush()
        #expect(try files(in: directory).isEmpty)
        let date = Date(timeIntervalSince1970: 1.348)
        for i in 0..<12 {
            logger.log("ocr_scan", at: date, fields: ["sequence": i, "note": "한글\nsecond line"])
        }
        await logger.flush()
        let file = try #require(try files(in: directory).first)
        let rows = try records(file)
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
        #expect(rows.compactMap { $0["sequence"] as? Int } == Array(0..<12))
        #expect(rows.allSatisfy { $0["ts"] as? String == "1970-01-01T00:00:01.348Z" })
        #expect(rows.allSatisfy { $0["event"] as? String == "ocr_scan" && $0["note"] as? String == "한글\nsecond line" })
        let first = try #require(try String(contentsOf: file, encoding: .utf8).split(separator: "\n").first)
        #expect(first.hasPrefix(#"{"event":"ocr_scan","note":"#))
        logger.endSession()
        logger.log("next")
        await logger.flush()
        #expect(try files(in: directory).count == 2)
        #expect(try records(file).count == 12)
    }

    @MainActor @Test func possessionDoesNotRotateMatchFiles() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let store = MayhemLiveStore(sessionLogger: logger)
        for (index, key) in ["viego", "smolder", "viego", "kennen", "viego"].enumerated() {
            var sample = MayhemContext(championKey: key, championName: key, gameTime: 600 + Double(index))
            #expect(store.registerGamePoll(&sample, pid: 71) == (index == 0))
            store.context = sample
        }
        store.enterStandby(status: "Ended")
        await logger.flush()
        let logs = try files(in: directory)
        #expect(logs.count == 1)
        let events = try records(#require(logs.first))
        let boundaries = events.filter { ["match_start", "match_end"].contains($0["event"] as? String ?? "") }
        #expect(boundaries.compactMap { $0["champion"] as? String } == ["viego", "viego"])
    }

    @MainActor @Test func scoreboardDiagnosticsOnlyIncludeAggregateMetrics() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let store = MayhemLiveStore(sessionLogger: logger)
        let now = Date()
        store.context = MayhemContext(championKey: "ashe", championName: "Ashe",
            enemies: [.init(championKey: "jinx", name: "FixturePlayer#TAG")], capturedAt: now)
        let frame = ScannedHints(cards: [], skillAnchors: [:], summary: "FixturePlayer#TAG", capturedAt: now,
            relicScan: .init(scoreboardVisible: true, readings: [.init(remaining: 32, x: 0.42)]),
            scoreboardAugments: ["jinx": [3049, 3051]],
            scoreboardDiagnostics: .init(locatedRows: 10, candidateIslands: 34, bestScore: 0.9265,
                secondScore: 0.894, topGroupSize: 2, rejectedSharedArt: 3, rejectedMargin: 2, rejectedDuplicate: 1,
                phase: .confirmed, templateCount: 182, scoreRows: 9, candidateHits: 4), scoreboardMs: 13.75)
        store.observeScoreboard(frame)
        store.enterStandby(status: "Ended")
        await logger.flush()
        let file = try #require(try files(in: directory).first)
        let rows = try records(file)
        let row = try #require(rows.first { $0["event"] as? String == "scoreboard_scan" })
        #expect(Set(row.keys) == ["ts", "event", "visible", "matchedChampions", "matchedAugments", "relicTimers", "scanMs",
                                  "locatedRows", "candidateIslands", "bestScore", "phase", "scoreRows", "templateCount", "candidateHits",
                                  "topScore", "secondScore", "topMargin", "topGroupSize", "rejectedSharedArt", "rejectedMargin",
                                  "rejectedDuplicate", "rejectedLocation", "rejectedOverflow", "rejectedScore"])
        #expect(row["topScore"] as? Double == 0.927 && row["secondScore"] as? Double == 0.894)
        #expect(row["topGroupSize"] as? Int == 2 && row["rejectedSharedArt"] as? Int == 3)
        #expect(row["rejectedMargin"] as? Int == 2 && row["rejectedDuplicate"] as? Int == 1)
        #expect(row["phase"] as? String == "confirmed" && row["templateCount"] as? Int == 182)
        #expect(row["scoreRows"] as? Int == 9 && row["candidateHits"] as? Int == 4)
        #expect(row["locatedRows"] as? Int == 10 && row["candidateIslands"] as? Int == 34)
        #expect(row["bestScore"] as? Double == 0.93)
        #expect(row["matchedChampions"] as? Int == 1 && row["matchedAugments"] as? Int == 2)
        #expect(row["relicTimers"] as? Int == 1 && row["scanMs"] as? Double == 13.75)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("FixturePlayer"))
    }

    @Test func rotationKeepsNewestSessionsAndLeavesOtherFilesAlone() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = FileManager.default
        for index in 1...5 {
            let file = directory.appendingPathComponent("session-previous-\(index).jsonl")
            try Data().write(to: file)
            try manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index))], ofItemAtPath: file.path)
        }
        let unrelated = directory.appendingPathComponent("settings.jsonl")
        try Data().write(to: unrelated)
        let logger = MayhemSessionLogger(directory: directory, maxFiles: 3)
        logger.beginSession(label: "../champ/select")
        await logger.flush()
        let names = try files(in: directory).map(\.lastPathComponent)
        #expect(names.count == 3)
        #expect(names.contains("session-previous-4.jsonl") && names.contains("session-previous-5.jsonl"))
        #expect(names.contains { $0.hasSuffix("champ-select.jsonl") })
        #expect(manager.fileExists(atPath: unrelated.path))
        for i in 1...6 {
            logger.beginSession(label: "kayle")
            logger.log("match_start", fields: ["index": i])
        }
        await logger.flush()
        let kept = try files(in: directory)
        #expect(kept.count == 3)
        #expect(try kept.flatMap(records).compactMap { $0["index"] as? Int }.sorted() == [4, 5, 6])
    }

    @Test func defaultRetentionKeeps120Sessions() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        for _ in 0..<121 { logger.beginSession(label: "champ-select") }
        await logger.flush()
        #expect(try files(in: directory).count == 120)
    }

    @MainActor @Test func globalClickBetweenScansHonorsRerollsAndRecordsItsLocation() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let offer = zip([1, 2, 3], [0.26, 0.50, 0.74]).map { RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
        for (y, replace, expected) in [(0.295, false, []), (0.42, false, [2]), (0.42, true, [])] {
            let store = store(logger)
            store.context = sample
            let start = Date()
            func frame(_ cards: [RecognizedCard], _ time: Double) {
                store.observeOfferedCards(cards, choiceVisible: !cards.isEmpty, exactTriple: !cards.isEmpty,
                    leftMouseDown: false, now: start.addingTimeInterval(time))
            }
            frame(offer, 0)
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.5, y: y), now: start.addingTimeInterval(0.05))
            if replace {
                // Reintroducing the original ID must not resurrect the stale click.
                frame([offer[0], RecognizedCard(id: 4, anchor: offer[1].anchor), offer[2]], 0.1)
                frame(offer, 0.15)
            }
            frame([], 0.2)
            frame([], 0.9)
            #expect(store.heldIDs == expected)
        }
        await logger.flush()
        let clicks = try files(in: directory).flatMap(records).filter { $0["event"] as? String == "card_click" }
        #expect(clicks.count == 3)
        #expect(clicks.contains { $0["y"] as? Double == 0.295 && $0["ignoredReason"] as? String == "reroll_band" })
        #expect(clicks.filter { $0["x"] as? Double == 0.5 && $0["matchedCardID"] as? Int == 2 &&
            $0["matchedCardName"] as? String == "Card 2" }.count == 2)
    }

    @MainActor @Test func pickSurvivesClosingAnimationAndShopClicksButPickerControlsCancelIt() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let offer = zip([1, 2, 3], [0.26, 0.50, 0.74]).map { RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
        let cases: [(followUp: CGPoint?, reason: String?, expected: [Int])] = [
            (nil, nil, [2]), (.init(x: 0.608, y: 0.021), "outside_card", [2]),
            (.init(x: 0.1, y: 0.15), "outside_card", [2]),
            (.init(x: 0.5, y: 0.295), "reroll_band", []), (.init(x: 0.5, y: 0.310), "reroll_band", []),
            (.init(x: 0.5, y: 0.15), "hide_button", [])
        ]
        for scenario in cases {
            let store = store(logger)
            store.context = sample
            let start = Date()
            store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.50, y: 0.42), now: start)
            if let point = scenario.followUp {
                store.observePointerClick(normalizedPoint: point, now: start.addingTimeInterval(0.8))
            }
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(3.2))
            #expect(store.heldIDs.isEmpty)
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(3.851))
            #expect(store.heldIDs == scenario.expected)
        }
        await logger.flush()
        let clicks = try files(in: directory).flatMap(records).filter { $0["event"] as? String == "card_click" }
        for scenario in cases {
            guard let point = scenario.followUp else { continue }
            #expect(clicks.contains { $0["x"] as? Double == point.x && $0["y"] as? Double == point.y &&
                $0["ignoredReason"] as? String == scenario.reason })
        }
    }

    @MainActor @Test func appKitClickAndScreenCaptureUseTheSameBottomLeftCoordinates() throws {
        let primaryTop = 1080.0
        let frame = CGRect(x: -940, y: 230, width: 800, height: 500)
        let screenCaptureFrame = CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
        let mouse = CGPoint(x: -540, y: 440)
        let cgPoint = CGPoint(x: mouse.x, y: primaryTop - mouse.y)
        let expected = CGPoint(x: (cgPoint.x - screenCaptureFrame.minX) / frame.width,
                               y: 1 - (cgPoint.y - screenCaptureFrame.minY) / frame.height)
        let actual = try #require(MayhemLiveStore.normalizedPointer(mouse, in: frame))
        #expect(actual.x == 0.5 && abs(actual.y - 0.42) < 0.000001)
        #expect(actual.x == expected.x && abs(actual.y - expected.y) < 0.000001)
        #expect(MayhemLiveStore.normalizedPointer(.zero, in: frame) == nil)
    }

    @Test func disabledWriterClosesAndBusyScansLeaveSpaceForTheFinalReview() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let finished = AsyncStream<Bool> { continuation in
            MayhemSessionLogger.disabled.endSession { file in continuation.yield(file == nil) }
            continuation.finish()
        }
        #expect(await finished.first(where: { _ in true }) == true)
        let logger = MayhemSessionLogger(directory: directory, maxBytesPerFile: 4096)
        logger.beginSession(label: "game")
        logger.log("match_start")
        for i in 0..<120 {
            logger.log(i.isMultiple(of: 2) ? "ocr_scan" : "scoreboard_scan", fields: ["index": i])
        }
        logger.log("game_poll", fields: ["phase": "return"])
        logger.log("match_end")
        let stream = AsyncStream<URL> { continuation in
            logger.endSession { url in
                if let url { continuation.yield(url) }
                continuation.finish()
            }
        }
        let file = try #require(await stream.first(where: { _ in true }))
        let data = try records(file)
        #expect(data.suffix(2).compactMap { $0["event"] as? String } == ["game_poll", "match_end"])
        #expect(data.last?["skippedScans"] as? Int == 120 - (data.count - 3))
        #expect(try Data(contentsOf: file).count <= 4096)
        logger.beginSession(label: "next")
        logger.log("match_end")
        await logger.flush()
        let next = try #require(try files(in: directory).first { $0 != file })
        #expect(try records(next).first?["skippedScans"] == nil)
    }

    @Test func exceedingCapKeepsWholeRecordsAndStopsUntilNextSession() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory, maxBytesPerFile: 150)
        logger.log("first")
        logger.log("oversized", fields: ["name": String(repeating: "A", count: 200)])
        logger.log("after_cap")
        await logger.flush()
        let file = try #require(try files(in: directory).first)
        #expect(try records(file).compactMap { $0["event"] as? String } == ["first"])
        #expect(try Data(contentsOf: file).count <= 150)
        logger.beginSession(label: "new")
        logger.log("resumed")
        await logger.flush()
        let next = try #require(try files(in: directory).first { $0 != file })
        #expect(try records(next).first?["event"] as? String == "resumed")
    }

    @MainActor private func store(_ logger: MayhemSessionLogger, preview: Bool = false) -> MayhemLiveStore {
        let store = MayhemLiveStore(metaPriors: .empty, sessionLogger: logger)
        store.isPreview = preview
        let items = (10...13).map {
            MayhemItem(id: $0, name: "Item \($0)", effect: "Gain ability power.", tags: [.abilityPower],
                       evidence: .source, totalCost: 2500, isMayhemShopVerified: true)
        }
        let augments = (1...4).map {
            MayhemAugment(id: $0, name: "Card \($0)", effect: "Gain ability power.", tags: [.abilityPower], evidence: .source)
        }
        store.data.catalog = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }),
            augments: Dictionary(uniqueKeysWithValues: augments.map { ($0.id, $0) }),
            champions: ["kayle": MayhemChampion(key: "kayle", name: "Kayle", tags: [.mage])],
            patch: "fixture")
        store.data.loaded = true
        return store
    }

    private var sample: MayhemContext {
        MayhemContext(championKey: "kayle", championName: "PrivateSelf#123", gold: 2200, level: 11, gameTime: 720,
                      allies: [.init(championKey: "ashe", name: "PrivateAlly#456", level: 10)],
                      enemies: [.init(championKey: "lux", name: "PrivateEnemy#789", level: 11)])
    }

    @MainActor @Test func interruptedMatchNeedsOnePrivateClockLineupAndInventoryMatchAndYieldsToHUD() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let live = store(logger)
        let allies = ["ashe", "garen", "vi", "lux"], enemies = ["jinx", "jhin", "ezreal", "zed", "sett"]
        for key in allies + enemies { live.data.catalog.champions[key] = MayhemChampion(key: key, name: key) }
        var c = MayhemContext(championKey: "kayle", championName: "Kayle", level: 14, gameTime: 1057.94,
            allies: allies.map { .init(championKey: $0, name: $0) }, enemies: enemies.map { .init(championKey: $0, name: $0) },
            ownedItemIDs: [10, 11, 11])
        c.isMayhem = true
        let names = ["Card 1", "Card 3"]
        let old = c.capturedAt.addingTimeInterval(-31.34)
        logger.beginSession(label: "previous")
        logger.log("match_start", at: old.addingTimeInterval(-1000), fields: [
            "champion": "kayle", "catalogPatch": "fixture", "allies": allies, "enemies": enemies])
        logger.log("offer_scored", at: old.addingTimeInterval(-300), fields: [
            "hasFreshCompleteOffer": true, "cards": (1...4).map { ["id": $0] }])
        logger.log("held_changed", at: old.addingTimeInterval(-100), fields: [
            "heldIDs": [1, 3], "heldNames": names, "coverage": "partial", "gameTime": 926.59])
        logger.log("build_changed", at: old, fields: [
            "gameTime": 1026.59, "ownedItemIDs": [11, 10, 11], "heldNames": names])
        logger.endSession()
        await logger.flush()
        let file = try #require(try files(in: directory).first)
        func read(_ input: MayhemContext) -> MayhemMatchReviewReader.InterruptedSelection? {
            MayhemMatchReviewReader.interruptedSelection(in: directory, sample: input, catalog: live.data.catalog)
        }
        #expect(read(c) == .init(ids: [1, 3], fourLanes: true))
        for mutate: (inout MayhemContext) -> Void in [
            { $0.gameTime += 6 }, { $0.gameTime = 0 }, { $0.capturedAt.addTimeInterval(100) },
            { $0.ownedItemIDs = [10, 11] }, { $0.enemies.swapAt(1, 2); $0.enemies[0] = $0.allies[0] },
            { $0.patch = "other" }, { $0.isMayhem = nil }
        ] {
            var other = c
            mutate(&other)
            #expect(read(other) == nil)
        }
        let manager = FileManager.default
        let duplicate = directory.appendingPathComponent("session-other.jsonl")
        try manager.copyItem(at: file, to: duplicate)
        #expect(read(c) == nil)
        try manager.removeItem(at: duplicate)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(read(c) == nil)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        live.data.catalog.augments[1]?.name = "Other card"
        #expect(read(c) == nil)
        live.data.catalog.augments[1]?.name = names[0]
        // The preceding I/O and negative cases precede the first live poll.
        // Advance both clocks together to keep the 31s restart and its
        // observed drift valid even under a heavy parallel replay workload.
        let poll = Date()
        c.gameTime += poll.timeIntervalSince(c.capturedAt)
        c.capturedAt = poll
        live.context = c
        await live.recoverInterruptedSelection()
        #expect(live.heldIDs == [1, 3] && live.matchLaneCount == 4)
        #expect(live.context?.heldAugmentCoverage == .partial)
        #expect(live.heldDetectionStatus.contains("Recovered"))
        live.removeHeld(3)
        await live.recoverInterruptedSelection()
        #expect(live.heldIDs == [1])
        let slots = (0..<5).map { slot in
            MayhemHeldSlotEvidence(slot: slot, candidateIDs: slot == 0 ? [2] : [], confidence: 0.99,
                                   margin: 0.2, isEmpty: slot > 0)
        }
        let now = Date()
        for offset in [-0.8, -0.4, 0] {
            live.observeHeldPanel(.init(epoch: live.heldRecognitionEpoch, capturedAt: now.addingTimeInterval(offset),
                                        selfPanelLocated: true, slots: slots))
        }
        #expect(live.heldIDs == [2] && live.context?.heldAugmentCoverage == .complete)
        live.resetSelections()
        #expect(live.matchLaneCount == 3 && live.heldIDs.isEmpty)
        logger.endSession()
        await logger.flush()
        let original = try Data(contentsOf: file)
        for suffix in ["{\"event\":\"match_end\"}\n", "{broken\n", "{\"event\":\"match_start\"}\n"] {
            try (original + Data(suffix.utf8)).write(to: file)
            #expect(read(c) == nil)
        }
    }

    @MainActor @Test func liveTransitionsFollowTheDisplayedOfferAndPurchasePlan() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let store = store(logger)
        store.context = sample
        store.reanalyze()
        let now = Date()
        func scan(_ ids: [Int], time: Double = 0, click: Bool = false, fallback: Bool = false, ocr: Double = 36.75) {
            let xs = [0.26, 0.50, 0.74]
            let cards = zip(ids, xs).map { RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
            store.observeOfferedCards(cards, choiceVisible: !cards.isEmpty, exactTriple: cards.count == 3,
                pointer: click ? CGPoint(x: 0.50049, y: 0.5499) : nil, leftMouseDown: click,
                now: now.addingTimeInterval(time), captureMs: 8.25, ocrMs: ocr, fallbackUsed: fallback, laneCount: 3)
        }
        for _ in 0..<8 { scan([], fallback: true) }
        scan([], ocr: 80)
        scan([1, 2, 3])
        scan([1, 2, 3])
        scan([4, 2, 3], time: 0.1, click: true)
        scan([4, 2, 3], time: 0.2, fallback: true)
        scan([], time: 0.3)
        scan([], time: 1.0)
        #expect(store.heldIDs == [2])
        store.context?.ownedItemIDs = [10]
        store.context?.enemies[0].items = [3089]
        store.context?.allies[0].items = [3123]
        store.reanalyze()
        let planned = try #require(store.analysis?.itemRoutes.first?.itemIDs)
        store.reanalyze()
        store.enterStandby(status: "Waiting")
        store.enterStandby(status: "Waiting")
        await logger.flush()
        let files = try files(in: directory)
        #expect(files.count == 1)
        let file = try #require(files.first)
        #expect(file.lastPathComponent.contains("-kayle"))
        let rows = try records(file)
        func events(_ type: String) -> [[String: Any]] { rows.filter { $0["event"] as? String == type } }
        #expect(events("match_start").count == 1 && events("match_end").count == 1)
        #expect(events("match_start").first?["engineBuild"] as? Int == AegisRelease.build)
        #expect(events("match_start").first?["engineVersion"] as? String == AegisRelease.version)
        #expect(rows.first?["champion"] as? String == "kayle" && rows.last?["lastGameTime"] as? Double == 720)
        #expect(rows.first?["allies"] as? [String] == ["ashe"] && rows.first?["enemies"] as? [String] == ["lux"])
        #expect(rows.first?["hasMetaPriors"] as? Bool == false && rows.first?["hasMatchStats"] as? Bool == false)
        let scans = events("ocr_scan")
        #expect(scans.count == 5)
        #expect(scans.first?["ocrMs"] as? Double == 80)
        let click = try #require(scans.first { $0["leftMouseDown"] as? Bool == true })
        #expect(click["observedIDs"] as? [Int] == [4, 2, 3])
        #expect(click["confirmedNames"] as? [String] == ["Card 4", "Card 2", "Card 3"])
        #expect(click["confirmedX"] as? [Double] == [0.26, 0.5, 0.74])
        #expect(click["captureMs"] as? Double == 8.25 && click["ocrMs"] as? Double == 36.75)
        #expect(click["pointerX"] as? Double == 0.5 && click["pointerY"] as? Double == 0.55)
        #expect(scans.last?["choiceVisible"] as? Bool == false)
        #expect(events("picker_clear").count == 1)
        #expect(events("picker_clear").allSatisfy { Set($0.keys) == ["event", "ts"] })
        let decisions = events("offer_scored")
        #expect(decisions.count == 2)
        let offer = try #require(decisions.last)
        #expect(offer["hasFreshCompleteOffer"] as? Bool == true)
        #expect(Set(["bestCardID", "bestCardName", "shouldConsiderReroll", "rerollHeadline", "rerollCardID"]).isSubset(of: Set(offer.keys)))
        let cards = try #require(offer["cards"] as? [[String: Any]])
        #expect(cards.compactMap { $0["id"] as? Int } == [4, 2, 3])
        #expect(offer["spentLanes"] as? [Int] == [0])
        #expect(offer.keys.contains("rerollEV") && offer.keys.contains("fallbackCardID"))
        #expect(cards.allSatisfy { Set(["rarity", "rerollEV", "drawPoolSize", "cue", "rerollReason", "pivot"]).isSubset(of: Set($0.keys)) })
        #expect(events("selection_inference").last?["reason"] as? String == "committed")
        #expect(events("card_click").first?["evidence"] as? String == "sampled")
        #expect(cards.allSatisfy { Set(["name", "tier", "score", "confidence", "recommendedItems"]).isSubset(of: Set($0.keys)) })
        let held = try #require(events("held_changed").first)
        #expect(held["source"] as? String == "inferred_click" && held["coverage"] as? String == "partial")
        #expect(held["inferredIDs"] as? [Int] == [2])
        #expect(held["heldIDs"] as? [Int] == [2])
        let purchases = events("build_changed").filter { $0["ownedItemIDs"] as? [Int] == [10] }
        #expect(purchases.count == 1)
        #expect(purchases.first?["ownedItemNames"] as? [String] == ["Item 10"])
        #expect(purchases.first?["plannedItemIDs"] as? [Int] == planned)
        let enemies = try #require(purchases.first?["enemies"] as? [[String: Any]])
        let allies = try #require(purchases.first?["allies"] as? [[String: Any]])
        #expect(enemies.first?["itemIDs"] as? [Int] == [3089])
        #expect(enemies.first?["champion"] as? String == "lux")
        #expect(allies.first?["itemIDs"] as? [Int] == [3123])
        #expect(purchases.first?["nextCoreItemID"] as? Int == planned.first)
        #expect(purchases.first?["buildSource"] as? String == "LOCAL")
        #expect(purchases.first?["alliedWounds"] as? Int == 1)
        let pressure = try #require(purchases.first?["pressure"] as? [String: Any])
        #expect(pressure["alliedWounds"] as? Int == 1 && pressure["reactiveAllies"] as? Int == 0)
        #expect(pressure["heavyMagic"] as? Bool == false)
        #expect(purchases.first?.keys.contains("hudReason") == true && purchases.first?["hudThreats"] as? [String] == [])
        #expect(rows.last?["heldNames"] as? [String] == ["Card 2"])
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("Private"))
    }

    @MainActor @Test func pressureAndInferenceChangesAreAuditableWithoutPurchases() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let store = store(logger)
        store.context = sample
        store.reanalyze()
        let planned = store.overlayBuildItemIDs
        store.context?.enemies = ["taric", "volibear"].map { .init(championKey: $0, name: $0) }
        store.reanalyze()
        #expect(store.overlayBuildItemIDs == planned && store.overlayThreats == ["Cut healing"])
        let reason = store.overlayBuildReason
        store.context?.allies[0].items = [3916]
        store.reanalyze()
        #expect(store.overlayThreats.isEmpty)
        let start = Date()
        let cards = zip(1...3, [0.309, 0.5, 0.691]).map { RecognizedCard(id: $0, anchor: .init(x: $1, y: 0.55)) }
        store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, now: start)
        store.observePointerClick(normalizedPoint: .init(x: 0.392, y: 0.39), now: start)
        for delay in [6.17, 7] {
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, pointer: .init(x: 0.69, y: 0.36),
                                      now: start.addingTimeInterval(delay))
        }
        await logger.flush()
        let rows = try records(try #require(files(in: directory).first))
        let calls = rows.filter { $0["event"] as? String == "build_changed" }
        let first = try #require(calls.first { $0["hudThreats"] as? [String] == ["Cut healing"] })
        #expect(first["hudReason"] as? String == reason)
        #expect(calls.last?["hudThreats"] as? [String] == [] && calls.last?["alliedWounds"] as? Int == 1)
        let inference = try #require(rows.last { $0["event"] as? String == "selection_inference" })
        #expect(inference["cardID"] as? Int == 1 && inference["reason"] as? String == "click_expired")
        #expect(inference["evidence"] as? String == "down" && inference["dismissalX"] as? Double == 0.69)
        #expect(store.heldIDs.isEmpty)
    }

    @MainActor @Test func reopeningTheSameOfferRecordsTheInferredPickRollback() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let store = store(logger)
        store.context = sample
        let now = Date()
        let cards = zip(1...3, [0.26, 0.50, 0.74]).map { RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
        store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true,
                                  pointer: CGPoint(x: 0.5, y: 0.55), leftMouseDown: true, now: now)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: now.addingTimeInterval(0.1))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: now.addingTimeInterval(0.9))
        store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, now: now.addingTimeInterval(1))
        await logger.flush()
        let file = try #require(try files(in: directory).first)
        let held = try records(file).filter { $0["event"] as? String == "held_changed" }
        #expect(held.compactMap { $0["source"] as? String } == ["inferred_click", "inferred_rollback"])
        #expect(held.last?["heldIDs"] as? [Int] == [])
        #expect(held.last?["coverage"] as? String == "unknown")
    }

    @MainActor @Test func lobbyCountdownReconnectAndPreviewRespectSessionBoundaries() async throws {
        for preview in [true, false] {
            let directory = try temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let logger = MayhemSessionLogger(directory: directory)
            let store = store(logger, preview: preview)
            for seconds in [20, 19, 18] {
                store.champSelectSession = .init(localChampionID: 10, allyChampionIDs: [], benchChampionIDs: [],
                                                 timeLeftSeconds: seconds, queueLabel: "ARAM")
                store.recomputeChampSelectAdvice()
            }
            store.champSelectSession = nil
            store.context = sample
            store.reanalyze()
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, ocrMs: 90)
            store.setHeld(1)
            store.enterStandby(status: "Reconnecting", matchEnded: false)
            store.context = sample
            store.removeHeld(1)
            store.observeHeldPanel(.init(epoch: store.heldRecognitionEpoch, capturedAt: Date(), status: "Checking HUD"))
            store.resetSelections()
            store.enterStandby(status: "Waiting")
            await logger.flush()
            let files = try files(in: directory)
            if preview {
                #expect(files.isEmpty)
            } else {
                #expect(files.count == 2)
                let lobby = try #require(files.first { $0.lastPathComponent.contains("champ-select") })
                #expect(try records(lobby).compactMap { $0["event"] as? String } == ["champ_select"])
                let match = try #require(files.first { $0 != lobby })
                let rows = try records(match)
                #expect(rows.filter { $0["event"] as? String == "match_start" }.count == 1)
                #expect(rows.filter { $0["event"] as? String == "match_end" }.count == 1)
                #expect(rows.compactMap { $0["source"] as? String } == ["manual", "manual", "hud_panel", "reset"])
            }
        }
    }
}

extension MayhemSessionLoggerTests {
    @MainActor @Test func missedKeyCountsOnlyOncePerMatch() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = MayhemSessionLogger(directory: directory)
        let live = store(logger)
        live.context = sample
        var diag = MayhemHUDKeyDiagnostics()
        diag.w = 1600
        diag.h = 900
        diag.examined = 23
        for t in [-0.1, 0.0, 0.1] {
            var observation = MayhemHeldPanelObservation(epoch: live.heldRecognitionEpoch,
                capturedAt: Date().addingTimeInterval(t), status: "HUD not located")
            observation.hudKeyDiag = diag
            live.observeHeldPanel(observation)
        }
        live.enterStandby(status: "Ended")
        await logger.flush()
        let url = try #require(try files(in: directory).first)
        let rows = try records(url).compactMap { $0["hudKeyDiag"] as? [String: Int] }
        #expect(rows == [["w": 1600, "h": 900, "examined": 23, "lit": 0, "q": 0, "wKey": 0, "e": 0, "r": 0, "ocr": 0]])
    }
}
