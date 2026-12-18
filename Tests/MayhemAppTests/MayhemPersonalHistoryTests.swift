import Foundation
import Testing
import MayhemLiveCore
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemPersonalHistoryTests {
    @Test func offlineCorpusAgreement() throws {
        guard getenv("AEGIS_LOCAL_AUDIT") != nil else { return }
        let catalog = try OfflineDecisionAuditTests.catalog()
        let report = MayhemMatchReviewReader.load(catalog: catalog, includePersonalHistory: true)
        let games = report.personal.games
        let keys = Set(games.map(\.key))
        let signals = keys.compactMap(report.personal.signal(for:))
        let corr = MayhemPersonalHistory.correlation(games.map { ($0.deathsPerTen, $0.won) })
        if let gap = report.personal.deathGap {
            print("DEATH AUDIT", gap.games, gap.champions, gap.lossMinusWin,
                  report.personal.meanDeaths(won: true) ?? 0, report.personal.meanDeaths(won: false) ?? 0)
        }
        print("HISTORY AUDIT", report.replayCount, report.sessionCount, report.matches.count, games.count,
              games.filter(\.won).count, keys.count, signals.count, signals.filter(\.watchDeaths).count, corr ?? 0)
        let matched = MayhemMatchReview.Summary(matches: report.matches)
        print("MATCH AUDIT", matched.wins, matched.agreement ?? 0, matched.deathCorrelation ?? 0,
              matched.matches.flatMap(\.audit).compactMap(\.score).count)
        let calls = report.matches.flatMap(\.purchases)
        let recaps = report.matches.compactMap(\.debrief)
        let swings = recaps.flatMap { $0.options[0] }
        print("REVIEW AUDIT", "rollGains", swings.filter { $0.event == .rerollGainPoints }.count,
              "rollLosses", swings.filter { $0.event == .rerollLossPoints }.count,
              "starGaps", swings.filter { $0.event == .pickGapPoints }.count)
        print("PURCHASE AUDIT", calls.count, calls.filter { $0.subject == $0.alternative }.count,
              report.matches.filter { !$0.purchases.isEmpty }.count, matched.resets.count,
              "DEBRIEFS", recaps.count, "confirmed sections", (0...2).map { i in
                  recaps.filter { $0.options[i].first?.event.missing == false }.count
              })
        #expect(recaps.allSatisfy { $0.valid && $0.lines(catalog: catalog).count == 3 })
        #expect(!signals.isEmpty && signals.allSatisfy { abs($0.points) <= 0.25 })
        #expect(games.count >= report.matches.count)
    }

    private func game(_ key: String, won: Bool, deaths: Int = 5) -> MayhemPersonalHistory.Game {
        .init(key: key, role: "Mage", won: won, deaths: deaths, seconds: 600)
    }

    @Test func sameChampionDeathGapUsesBalancedComparisonsAndShowsTheActualSample() throws {
        var history = MayhemPersonalHistory(games: [
            game("lux", won: true, deaths: 4), game("lux", won: false, deaths: 6),
            game("sona", won: true, deaths: 3), game("sona", won: false, deaths: 3),
            game("sona", won: false, deaths: 5), game("sona", won: false, deaths: 7),
            game("jinx", won: true, deaths: 9), game("jinx", won: true, deaths: 5),
            game("jinx", won: false, deaths: 6),
            game("vayne", won: true, deaths: 1),
            .init(key: "vayne", role: "Marksman", won: false, deaths: 1, seconds: 290)
        ])
        #expect(history.deathGap == nil)
        history.games.append(.init(key: "jinx", role: "Marksman", won: false, deaths: 3, seconds: 300))
        let gap = try #require(history.deathGap)
        #expect(gap.games == 10 && gap.champions == 3)
        // Differences of +2, +2 and -1 with weights 1/2, 3/4 and 1.
        #expect(abs(gap.lossMinusWin - 1.5 / 2.25) < 0.000001)
        let skewed = MayhemPersonalHistory(games: Array(repeating: game("lux", won: true), count: 50))
        #expect(skewed.deathGap == nil && skewed.meanDeaths(won: false) == nil)
        #expect(skewed.meanDeaths(won: true) == 5)
    }

    @Test func shrinkageUsesOtherChampionsAndRequiresRepeatedExposure() throws {
        var history = MayhemPersonalHistory(games: (0..<10).map { game("ahri", won: $0 < 5) })
        history.games.append(game("lux", won: true))
        #expect(history.signal(for: "lux") == nil)
        history.games.append(game("lux", won: true))
        let signal = try #require(history.signal(for: "lux"))
        #expect(signal.record == "You 2–0" && abs(signal.posterior - 10.0 / 18) < 0.000001)
        #expect(!signal.watchDeaths && signal.points > 0 && signal.points < 0.25)
        history.games.append(contentsOf: Array(repeating: game("lux", won: false, deaths: 10), count: 15))
        let risk = try #require(history.signal(for: "lux"))
        #expect(risk.points == -0.25 && risk.watchDeaths)
    }

    @Test func associationWithWinsHasHonestMissingValues() throws {
        let split = (0..<12).map { (Double($0 < 6 ? 2 : 6), $0 < 6) }
        #expect(MayhemPersonalHistory.correlation(Array(split.prefix(9))) == nil)
        #expect(MayhemPersonalHistory.correlation(split.map { (3, $0.1) }) == nil)
        #expect(MayhemPersonalHistory.correlation(split.map { ($0.0, true) }) == nil)
        let r = try #require(MayhemPersonalHistory.correlation(split))
        #expect(abs(r + 1) < 0.000001)
    }
}

extension MayhemPersonalHistoryTests {
    @Test func comfortCanBreakATieButCannotManufactureStrengthOrSwaps() throws {
        let other = (0..<12).map { game("syndra", won: $0.isMultiple(of: 2)) }
        let history = MayhemPersonalHistory(games: other + Array(repeating: game("lux", won: true), count: 6))
        let keys = [1: "ahri", 2: "lux"]
        let catalog = MayhemCatalog(champions: keys.values.reduce(into: [:]) { result, key in
            result[key] = .init(key: key, name: key.capitalized, tags: [.mage])
        }, patch: "16.23.1")
        func result(_ rate: Double, local: Int = 0, enabled: Bool = true, mayhem: Bool = true,
                    estimates: Bool = true) -> MayhemChampSelectRecommendation {
            let priors = MayhemMetaPriors(version: 1, patch: "16.23", classCurves: [:], championWR: [
                "ahri": .init(wr: 50, games: 1200, primaryClass: "Mage"),
                "lux": .init(wr: rate, games: 1200, primaryClass: "Mage")
            ], slotTiming: [:], empiricalPairs: [:])
            let lobby = MayhemChampSelectSession(localChampionID: local, allyChampionIDs: [],
                benchChampionIDs: [2], personalCardIDs: [1], timeLeftSeconds: 15, queueLabel: "Mayhem", isMayhemQueue: mayhem)
            return MayhemChampSelectAdvisor.analyze(session: lobby, catalog: catalog, championKeyByID: { keys[$0] },
                canonicalIDForKey: { $0.capitalized }, matchStats: nil, priors: priors, blendChampionPriors: estimates,
                personal: enabled ? history : .init())
        }
        #expect(result(50, enabled: false).bestPick?.championKey == "ahri")
        let close = try #require(result(50).bestPick)
        #expect(close.championKey == "lux" && close.comfortPoints == 0.25 && close.winRate == 50)
        #expect(result(43).bestPick?.championKey == "ahri")
        #expect(result(51.3, local: 1).shouldSwap == false)
        #expect(result(51.5, local: 1).shouldSwap == true)
        #expect(result(50, mayhem: false).candidates.allSatisfy { $0.personal == nil })
        #expect(result(50, estimates: false).candidates.allSatisfy { $0.compositeScore == nil && $0.comfortPoints == 0 })
    }

    @MainActor @Test func localDraftDefaultsOffAndNeverStartsAnAccountSession() throws {
        let name = "test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = MayhemLiveStore(defaults: defaults)
        #expect(!store.personalDraftEnabled && store.personalHistory.games.isEmpty)
        store.personalDraftEnabled = true
        #expect(MayhemLiveStore(defaults: defaults).personalDraftEnabled)
        store.personalDraftEnabled = false
        #expect(store.personalHistory.games.isEmpty && !MayhemLiveStore(defaults: defaults).personalDraftEnabled)
    }
}
