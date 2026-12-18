import Foundation
import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct DraftCoachTests {
    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        data.patch = "16.24.1"
        return data
    }

    private func draft(in data: MayhemCatalog, pick: String?, allies: [String],
                       bench: [String] = [], cards: [String] = [], mayhem: Bool = true,
                       priors: MayhemMetaPriors = .bundled) -> MayhemChampSelectRecommendation {
        let keys = Array(Set([pick].compactMap { $0 } + allies + bench + cards)).sorted()
        func id(_ key: String) -> Int { (keys.firstIndex(of: key) ?? -1) + 1 }
        let session = MayhemChampSelectSession(localChampionID: pick.map(id) ?? 0,
            allyChampionIDs: allies.map(id), benchChampionIDs: bench.map(id), personalCardIDs: cards.map(id),
            timeLeftSeconds: 23, queueLabel: mayhem ? "ARAM Mayhem" : "ARAM", isMayhemQueue: mayhem)
        return MayhemChampSelectAdvisor.analyze(session: session, catalog: data,
            championKeyByID: { keys[$0 - 1] }, canonicalIDForKey: { $0 }, matchStats: nil,
            priors: priors, blendChampionPriors: true)
    }

    @Test func nilahLobbyNeverAwardsTeemoPhysicalCoverage() throws {
        let data = try catalog()
        for allies in [["ziggs", "veigar"], ["gwen", "ziggs", "veigar"]] {
            let advice = draft(in: data, pick: "morgana", allies: allies, bench: ["nilah", "leblanc", "teemo"])
            let teemo = try #require(advice.candidates.first { $0.championKey == "teemo" })
            #expect(teemo.compDelta < 0 && teemo.fitTag == "All-AP")
            #expect(!teemo.reason.contains("Prevents all-AP"))
            #expect(advice.shouldSwap && advice.featuredPick?.championKey == "nilah")
            #expect(advice.featuredPick?.reason.contains("Prevents all-AP") == true)
            #expect(advice.featuredPick?.reason.contains("prior 16.23") == true)
        }
        let final = draft(in: data, pick: "nilah", allies: ["gwen", "veigar", "teemo", "morgana"], bench: ["ziggs"])
        #expect(final.teamSummary.adCount == 1 && final.teamSummary.apCount == 3)
        #expect(final.bestBench?.swapWarning == "Lose AD")
        #expect(final.winCondition == "Chain CC")
    }

    @Test func rosterDamageAuditKeepsOnlyFlexibleKitsAtHalfCredit() throws {
        let data = try catalog()
        #expect(data.champions.count == 173)
        var flexible: Set<String> = []
        for (key, champion) in data.champions {
            let profile = MayhemChampSelectAdvisor.damageProfile(for: key, tags: champion.tags)
            if profile == .hybrid { flexible.insert(key) }
            if ["teemo", "kayle", "udyr", "locke", "azir", "twistedfate"].contains(key) {
                #expect(profile == .ap, "\(key)")
            }
            if ["corki", "ezreal", "varus", "twitch", "jhin", "smolder"].contains(key) {
                #expect(profile == .ad, "\(key)")
            }
        }
        #expect(flexible == ["jax", "kaisa", "kogmaw", "shaco", "shyvana", "volibear", "warwick"])
        let allAP = draft(in: data, pick: "kaisa", allies: ["ahri", "orianna", "leona", "leblanc"],
                          bench: ["twitch"], mayhem: false)
        #expect(allAP.teamSummary.adCount == 0.5 && allAP.teamSummary.apCount == 3.5)
        #expect(allAP.currentPick?.compDelta == 1 && allAP.bestBench?.compDelta == 2)
        #expect(allAP.currentPick?.reason.contains("Can add physical damage") == true)
        let allAD = draft(in: data, pick: "kaisa", allies: ["jinx", "darius", "talon"], bench: ["teemo"], mayhem: false)
        #expect(allAD.currentPick?.compDelta == 1 && allAD.bestBench?.compDelta == 2)
        #expect(allAD.currentPick?.reason.contains("Can add magic damage") == true)
    }

    @Test func eachSwapWarnsOnlyForRolesThatWouldDisappear() throws {
        let data = try catalog()
        let draftOne = draft(in: data, pick: "jinx", allies: ["leona", "braum", "ahri", "orianna"],
                             bench: ["teemo", "jhin", "twistedfate", "vayne", "kayle"])
        func risk(_ key: String) -> String? { draftOne.candidates.first { $0.championKey == key }?.swapWarning }
        #expect(risk("jinx") == nil && risk("vayne") == nil)
        #expect(risk("teemo") == "Lose DPS + AD" && risk("twistedfate") == "Lose DPS + AD")
        #expect(risk("kayle") == "Lose AD")
        #expect(risk("jhin") == "Lose sustained DPS")
        #expect(draftOne.candidates.first { $0.championKey == "jhin" }?.heroDetail == "Prior 16.23 · Lose sustained DPS")
        #expect(draftOne.currentPick?.heroDetail == draftOne.currentPick?.reason)

        let frontline = draft(in: data, pick: "braum", allies: ["jinx", "orianna", "lux", "ashe"],
                              bench: ["leona", "ziggs"])
        #expect(frontline.candidates.first { $0.championKey == "leona" }?.swapWarning == nil)
        #expect(frontline.candidates.first { $0.championKey == "ziggs" }?.swapWarning == "Lose frontline")
        let mage = draft(in: data, pick: "orianna", allies: ["wukong", "darius", "pantheon", "masteryi"], bench: ["leesin"])
        #expect(mage.bestBench?.swapWarning == "Lose waveclear + AP")
        let redundant = draft(in: data, pick: "jinx", allies: ["sivir", "orianna", "leona", "braum"], bench: ["jhin"])
        #expect(redundant.bestBench?.swapWarning == nil)
    }

    @Test func fightPlanUsesTheFeaturedLineupAndSurvivesCountdownTicks() throws {
        let data = try catalog()
        let before = draft(in: data, pick: "singed", allies: ["leona", "braum", "orianna", "lulu"])
        #expect(before.winCondition == "Chain CC")
        let after = draft(in: data, pick: "singed", allies: ["leona", "braum", "orianna", "lulu"], bench: ["jinx"])
        #expect(after.shouldSwap && after.featuredPick?.championKey == "jinx")
        #expect(after.winCondition == "Front to back")
        #expect(after.updatingTimeLeft(8).updatingTimeLeft(23) == after)
        #expect(draft(in: data, pick: "ziggs", allies: ["lux", "velkoz", "xerath", "leona"]).winCondition == "Poke & siege")
        #expect(draft(in: data, pick: "vi", allies: ["diana", "xinzhao", "yasuo", "jhin"]).winCondition == "Dive together")
        #expect(draft(in: data, pick: "lulu", allies: ["vayne", "kassadin", "veigar", "nami"]).winCondition == "Peel for DPS")
    }

    @Test func benchDeltaUsesCompositePointsAndHonorsSmallUpgradeKeep() throws {
        let data = try catalog()
        // In the opening Ahri lobby, a physical Twitch makes Ahri the only AP threat.
        let advice = draft(in: data, pick: "ahri", allies: ["kayn", "twitch", "zaahen", "thresh"],
                           bench: ["nunu", "yuumi", "lux", "quinn", "yone", "braum"])
        let mine = try #require(advice.currentPick)
        let bench = try #require(advice.bestBench)
        #expect(!advice.shouldSwap && advice.featuredPick == mine)
        #expect(bench.championKey == "yuumi")
        #expect(bench.swapDeltaLabel == "-0.8 pts" && bench.swapWarning == "Lose waveclear + AP")
        #expect(mine.swapDelta == nil)
        for candidate in advice.candidates where !candidate.isCurrentPick {
            let currentScore = try #require(mine.compositeScore)
            let score = try #require(candidate.compositeScore)
            #expect(candidate.swapDelta == score - currentScore)
        }
        let viktor = draft(in: data, pick: "viktor", allies: ["warwick", "missfortune", "nasus", "kayle"],
                           bench: ["galio", "veigar", "rammus", "aphelios", "varus", "jarvaniv", "azir", "akali", "yone"])
        #expect(!viktor.shouldSwap && viktor.featuredPick?.championKey == "viktor")
        #expect(viktor.bestBench?.championKey == "galio" && viktor.bestBench?.swapDeltaLabel == "+0.52 pts")
    }

    @Test func displayedPointsPreserveTheSwapThreshold() throws {
        let data = try catalog()
        for (wr, label, swap) in [(51.39, "+1.39 pts", false), (51.40, "+1.4 pts", true), (50, "0.0 pts", false)] {
            let priors = MayhemMetaPriors(version: 1, patch: "16.24", classCurves: [:],
                championWR: ["jinx": .init(wr: 50, games: 500, primaryClass: "Marksman"),
                             "ashe": .init(wr: wr, games: 500, primaryClass: "Marksman")],
                slotTiming: [:], empiricalPairs: [:])
            let advice = draft(in: data, pick: "jinx", allies: [], bench: ["ashe"], priors: priors)
            #expect(advice.shouldSwap == swap && advice.bestBench?.swapDeltaLabel == label)
        }
    }

    @Test func incompleteLobbiesAndMissingStatsDoNotInventComparisons() throws {
        let data = try catalog()
        let partial = draft(in: data, pick: "jinx", allies: ["ziggs", "lux"], bench: ["teemo"])
        #expect(partial.winCondition == nil && partial.bestBench?.swapWarning == nil)
        let unknown = draft(in: data, pick: "jinx", allies: ["ziggs", "lux", "leona", "pending"], bench: ["teemo"])
        #expect(unknown.winCondition == nil && unknown.bestBench?.swapWarning == nil)
        let cards = draft(in: data, pick: nil, allies: [], bench: ["ahri"], cards: ["jinx", "braum"])
        #expect(cards.bestBench == nil && cards.candidates.allSatisfy { $0.swapDelta == nil && $0.swapWarning == nil })
        let classic = draft(in: data, pick: "jinx", allies: ["orianna", "leona", "lulu", "karma"], bench: ["ahri"], mayhem: false)
        #expect(classic.bestBench?.swapDeltaLabel == nil && classic.bestBench?.winRate == nil)
        #expect(classic.bestBench?.heroDetail == "Lose DPS + AD")
        let pending = draft(in: data, pick: "pending", allies: [], bench: ["ahri"])
        #expect(pending.bestBench?.swapDelta == nil && !pending.shouldSwap)
    }
}

extension DraftCoachTests {
    @Test func warnOnlyWhenLastRangedWaveclearLeaves() throws {
        let data = try catalog()
        let roster = MayhemChampSelectAdvisor.rangedWaveclear
        #expect(roster.isSubset(of: data.champions.keys))
        #expect(roster.isDisjoint(with: ["vayne", "ezreal", "braum", "masteryi", "nasus", "talon", "soraka"]))
        let allies = ["braum", "diana", "vayne", "soraka"]
        for key in ["lux", "seraphine", "ziggs", "anivia", "sivir", "hwei", "jinx", "azir", "viktor",
                    "brand", "caitlyn", "ryze", "orianna", "aurelionsol", "velkoz", "xayah", "smolder",
                    "malzahar", "syndra", "zyra", "taliyah", "corki", "xerath"] {
            let result = draft(in: data, pick: key, allies: allies, bench: ["garen", "veigar"])
            #expect(result.candidates.first { $0.championKey == "garen" }?.swapWarning == "Lose waveclear", "\(key)")
            #expect(result.candidates.first { $0.championKey == "veigar" }?.swapWarning == nil)
        }
        let covered = draft(in: data, pick: "lux", allies: ["viktor", "leona", "vayne", "sona"], bench: ["garen"])
        #expect(covered.bestBench?.swapWarning == nil)
        let incomplete = draft(in: data, pick: "lux", allies: Array(allies.prefix(3)), bench: ["garen"])
        #expect(incomplete.bestBench?.swapWarning == nil)
    }
}
