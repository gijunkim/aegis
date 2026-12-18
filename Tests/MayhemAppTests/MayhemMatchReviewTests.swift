import Foundation
import MayhemLiveCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemMatchReviewTests {
    private let catalog = MayhemCatalog(
        items: [3075: .init(id: 3075, name: "Thornmail"), 3078: .init(id: 3078, name: "Trinity Force")],
        augments: [10: .init(id: 10, name: "Goliath"), 11: .init(id: 11, name: "Tank Engine"),
                   12: .init(id: 12, name: "Big Shot")],
        champions: ["gnar": .init(key: "gnar", name: "Gnar", tags: [.fighter])])

    private func fixture(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func replay(empowered: Int = 0) throws -> Data {
        let champions = ["Gnar", "Ashe", "Jinx", "Vex", "Talon", "Ali", "Nami", "Soraka", "Ivern", "Karma"]
        let rows = champions.enumerated().map { i, champion in
            var row = ["TEAM": i < 5 ? "100" : "200", "SKIN": champion, "WIN": i < 5 ? "Win" : "Fail",
             "PLAYER_AUGMENT_1": "10", "PLAYER_AUGMENT_2": "12", "CHAMPIONS_KILLED": "4",
             "NUM_DEATHS": "2", "ASSISTS": "10", "TOTAL_DAMAGE_DEALT_TO_CHAMPIONS": "1000",
             "MAGIC_DAMAGE_DEALT_TO_CHAMPIONS": "540", "PHYSICAL_DAMAGE_DEALT_TO_CHAMPIONS": "400",
             "TRUE_DAMAGE_DEALT_TO_CHAMPIONS": "60", "TOTAL_HEAL": "5000",
             "ITEM0": i == 0 ? "3075" : "3916", "ITEM6": "220013",
             "RIOT_ID_GAME_NAME": "DO_NOT_DISPLAY"]
            if i < empowered {
                row["PLAYER_AUGMENT_3"] = String(3170 + i % 4)
                row["PLAYER_AUGMENT_4"] = "3176"
            }
            return row
        }
        let inner = try JSONSerialization.data(withJSONObject: rows)
        let payload = try JSONSerialization.data(withJSONObject: ["statsJson": String(decoding: inner, as: UTF8.self),
                                                                 "gameLength": 985_123] as [String: Any])
        let version = Data("16.24.846.9498".utf8)
        var bytes = Data([82, 73, 79, 84, 2, 0]) + Data(repeating: 0, count: 8)
        bytes.append(UInt8(version.count))
        bytes.append(version)
        bytes.append(Data(repeating: 13, count: 1200))
        bytes.append(payload)
        withUnsafeBytes(of: UInt32(payload.count).littleEndian) { bytes.append(contentsOf: $0) }
        return bytes
    }

    private let log = """
    {"event":"match_start","ts":"2026-12-11T06:13:11.238Z","catalogPatch":"16.24.1","champion":"gnar","allies":["vex","ashe","jinx"],"enemies":["soraka","ali","karma","ivern","nami"]}
    {"event":"build_changed","gameTime":1.1,"plannedItemIDs":[3078,3075]}
    {"event":"offer_scored","gameTime":9,"hasFreshCompleteOffer":true,"bestCardID":10,"cards":[{"id":10,"score":75},{"id":13,"score":55},{"id":14,"score":45}]}
    {"event":"offer_scored","gameTime":12,"hasFreshCompleteOffer":true,"bestCardID":11,"rerollEV":4.625,"cards":[{"id":10,"score":48},{"id":11,"score":60},{"id":14,"score":45}]}
    {"event":"offer_scored","gameTime":14,"hasFreshCompleteOffer":false,"bestCardID":10,"cards":[{"id":10,"score":99},{"id":11,"score":70},{"id":15,"score":45}]}
    {"event":"held_changed","gameTime":19,"heldIDs":[10]}
    {"event":"build_changed","gameTime":125,"plannedItemIDs":[3075]}
    {"event":"match_end","lastGameTime":127}
    invalid tail
    """

    private func read(_ directory: URL) -> MayhemMatchReviewReader.Report {
        MayhemMatchReviewReader.load(catalog: catalog, replays: directory, logs: directory)
    }

    @Test func bandSpellMarkersAreNotMissedAugmentsOnlyWhenAllTenAgree() throws {
        try fixture { directory in
            let file = directory.appendingPathComponent("game.rofl")
            try Data(log.utf8).write(to: directory.appendingPathComponent("session-test.jsonl"))
            for players in [10, 9, 1, 0] {
                try replay(empowered: players).write(to: file)
                let game = try #require(read(directory).matches.first)
                #expect(game.audit.count == (players == 10 || players == 0 ? 2 : 4))
                #expect(game.audit.prefix(2).map(\.pick) == ["Goliath", "Big Shot"])
            }
        }
    }

    @Test func reviewCanReadBothArchivesWithoutMutatingEither() throws {
        try fixture { root in
            let archive = root.appendingPathComponent("archive")
            let current = root.appendingPathComponent("current")
            for folder in [archive, current] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            try replay().write(to: root.appendingPathComponent("game.rofl"))
            let file = archive.appendingPathComponent("session-old.jsonl")
            try Data(log.utf8).write(to: file)
            let report = MayhemMatchReviewReader.load(catalog: catalog, replays: root, logs: current, additionalLogs: archive)
            #expect(report.matches.count == 1)
            #expect(try Data(contentsOf: file) == Data(log.utf8))
            #expect(try FileManager.default.contentsOfDirectory(atPath: current.path).isEmpty)
            #expect(MayhemSessionLogger.liveDirectory.lastPathComponent == "Aegis-v2")
        }
    }

    @Test func joinsFragmentedFormsWithoutIdentitiesOrPayloadAccess() throws {
        try fixture { directory in
            let rofl = directory.appendingPathComponent("game.rofl")
            let jsonl = directory.appendingPathComponent("session-main.jsonl")
            let bytes = try replay()
            try bytes.write(to: rofl)
            try Data(log.utf8).write(to: jsonl)
            let continued = """
            {"event":"match_start","ts":"2026-12-11T06:15:20Z","champion":"gnarbig","allies":["vex","ashe","jinx","talon"],"enemies":["soraka","ali","karma","ivern","nami"]}
            {"event":"held_changed","gameTime":415,"heldIDs":[17]}
            """
            try Data(continued.utf8).write(to: directory.appendingPathComponent("session-form.jsonl"))
            let report = read(directory)
            #expect(report.matches.count == 1 && report.sessionCount == 2)
            let game = try #require(report.matches.first)
            #expect(game.champion == "Gnar" && game.role == "Fighter")
            #expect(game.won && game.seconds == 985)
            #expect(game.damage == 1000 && game.kda == 7 && game.participation == 0.7 && game.share == 0.2)
            #expect(game.incoming.shares == [54, 40, 6])
            #expect(game.healing == 25_000 && game.proactive == 4 && game.reactive == 1)
            #expect(game.opening == ["Trinity Force", "Thornmail"] && game.inventory == ["Thornmail"])
            #expect(game.audit.map(\.pick) == ["Goliath", "Big Shot"])
            #expect(game.audit.first?.best == "Tank Engine" && game.audit.first?.delta == -12)
            #expect(game.audit.first?.rerollGain == 4.625 && game.audit.last?.delta == nil)
            #expect(game.audit.map(\.captured) == [true, false] && game.extraHolds == 1)
            #expect(MayhemMatchReview.Summary(matches: [game]).agreement == 1.0 / 3)
            #expect(!String(reflecting: game).contains("DO_NOT_DISPLAY"))
            #expect(try Data(contentsOf: rofl) == bytes)
            #expect(try Data(contentsOf: jsonl) == Data(log.utf8))
        }
    }

    @Test func emptyMissingMalformedSymlinkedAndAmbiguousGamesAreExcluded() throws {
        try fixture { directory in
            #expect(read(directory).matches.isEmpty)
            #expect(read(directory.appendingPathComponent("missing")).unavailable)
            let rofl = directory.appendingPathComponent("game.rofl")
            let jsonl = directory.appendingPathComponent("session-main.jsonl")
            let bytes = try replay()
            try Data(log.utf8).write(to: jsonl)
            for data in [Data(), Data(bytes.prefix(40)), Data(bytes.dropLast(4)) + Data(repeating: 255, count: 4)] {
                try data.write(to: rofl)
                #expect(read(directory).matches.isEmpty)
            }
            try bytes.write(to: rofl)
            try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("link.rofl"),
                                                       withDestinationURL: rofl)
            #expect(read(directory).replayCount == 1)
            for wrong in [log.replacingOccurrences(of: "nami", with: "jinx"),
                          log.replacingOccurrences(of: "16.24.1", with: "16.23.1"),
                          log.replacingOccurrences(of: "127}", with: "2000}")] {
                try Data(wrong.utf8).write(to: jsonl)
                #expect(read(directory).matches.isEmpty)
            }
            try Data(log.utf8).write(to: jsonl)
            try bytes.write(to: directory.appendingPathComponent("other.rofl"))
            #expect(read(directory).matches.isEmpty)
        }
    }

    @Test func neverCreditsAnOldThreeCardRecommendationInMaestro() throws {
        try fixture { directory in
            try replay().write(to: directory.appendingPathComponent("game.rofl"))
            let maestro = log + "\n" + """
            {"event":"offer_scored","gameTime":415,"hasFreshCompleteOffer":true,"fallbackCardID":12,"cards":[{"id":21,"score":50},{"id":22,"score":63},{"id":12,"score":82},{"id":24,"score":62}]}
            """
            try Data(maestro.utf8).write(to: directory.appendingPathComponent("session-match.jsonl"))
            let game = try #require(read(directory).matches.first)
            #expect(game.audit.first?.delta == nil)
            #expect(game.audit.last?.delta == 0 && game.audit.last?.comparison == "Keep · Big Shot")
        }
    }

    @Test func legacyNumericLeadsAndTiesDoNotInventEndorsements() throws {
        try fixture { directory in
            try replay().write(to: directory.appendingPathComponent("game.rofl"))
            let file = directory.appendingPathComponent("session-game.jsonl")
            let noStar = log.replacingOccurrences(of: #""bestCardID":11"#, with: #""bestCardID":null"#)
            try Data(noStar.utf8).write(to: file)
            let match = try #require(read(directory).matches.first)
            #expect(match.audit.first?.comparison == "Score · Tank Engine")
            #expect(match.audit.first?.delta == -12)
            #expect(MayhemMatchReview.Summary(matches: [match, match]).leaks.isEmpty)

            let tie = noStar.replacingOccurrences(of: #""score":48"#, with: #""score":60"#)
            try Data(tie.utf8).write(to: file)
            let row = try #require(read(directory).matches.first?.audit.first)
            #expect(row.comparison == "Tied high" && row.delta == 0 && row.best == nil)

            let conflict = noStar.replacingOccurrences(of: #""id":14"#, with: #""id":12"#)
            try Data(conflict.utf8).write(to: file)
            let ambiguous = try #require(read(directory).matches.first)
            #expect(ambiguous.audit.allSatisfy { $0.delta == nil })
        }
    }

    @Test func splitAndMissingRatesHaveHonestDenominators() {
        #expect(MayhemMatchReview.Split(magic: 0, physical: 0, pure: 0).shares.isEmpty)
        #expect(MayhemMatchReview.Split(magic: 1, physical: 1, pure: 1).shares == [34, 33, 33])
        let empty = MayhemMatchReview.Summary(matches: [])
        #expect(empty.agreement == nil && empty.winRate == nil && empty.mean(\.share) == nil)
    }

    @MainActor @Test func replayTrendsAreSeparateFromMatchedShopObservations() throws {
        let sample = MayhemReviewPreview.sample
        let summary = MayhemMatchReview.Summary(matches: sample.matches)
        let matched = summary.trendGames(local: sample.personal, useLocal: false)
        #expect(matched.games.count == 12)
        #expect(summary.trendGames(local: .init(), useLocal: true) == matched)
        let full = summary.trendGames(local: sample.personal, useLocal: true)
        #expect(full.games.count == 18 && full.deathGap != nil)
        #expect(summary.resets.count == 1 && summary.returnGold == 135)
        for width in [610, 751, 952] {
            let view = MayhemMatchReviewView(catalog: catalog, preview: true, panel: .trends, showReplayTrends: true)
                .frame(width: CGFloat(width)).environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == width * 2)
            #expect(image.height > 1200 && image.height <= (width == 610 ? 1900 : 1520))
        }
    }

    @MainActor @Test func sessionInsightsAndNativeDashboardFitBothWindowWidths() throws {
        let matches = MayhemReviewPreview.sample.matches
        let summary = MayhemMatchReview.Summary(matches: matches)
        #expect(MayhemMatchReviewView.lastSession(matches).count == 6)
        let recent = MayhemMatchReview.Summary(matches: Array(matches.prefix(9)))
        #expect(recent.wins == 6 && recent.agreement == 33.0 / 36)
        #expect(recent.leaders(by: \.role).first?.games == 3)
        #expect(summary.wins == 8 && summary.agreement == 45.0 / 48)
        #expect(summary.deathCorrelation.map { $0 < 0 } == true)
        #expect(summary.leaders(by: \.champion).first?.key == "Kayle")
        #expect(summary.leaders(by: \.role).first?.games == 4)
        #expect(summary.leaks.map { $0.1 } == [3, 2])
        for (width, maxHeight) in [(610, 920), (751, 740), (952, 730)] {
            for section in MayhemMatchReviewView.Panel.allCases {
                let view = MayhemMatchReviewView(catalog: catalog, preview: true, panel: section)
                    .frame(width: CGFloat(width)).environment(\.colorScheme, .dark)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                #expect(image.width == width * 2)
                #expect(image.height > 1200 && image.height <= maxHeight * 2)
            }
        }
    }
}
