import Foundation
import MayhemLiveCore

/// Deterministic, synthetic examples shared by the review preview and export.
public enum MayhemReviewPreview {
    public static let sampleCatalog = MayhemCatalog(
        items: [MayhemItemID.voidStaff: .init(id: MayhemItemID.voidStaff, name: "Void Staff"), MayhemItemID.rabadonsDeathcap: .init(id: MayhemItemID.rabadonsDeathcap, name: "Rabadon’s Deathcap")],
        augments: [MayhemAugmentID.scopiestWeapons: .init(id: MayhemAugmentID.scopiestWeapons, name: MayhemAugmentEffect.scopiestWeapons.rawValue), MayhemAugmentID.marksmage: .init(id: MayhemAugmentID.marksmage, name: MayhemAugmentEffect.marksmage.rawValue)])

    public static let sample: MayhemMatchReviewReader.Report = {
        let roster = [("Kayle", "Fighter"), ("Jinx", "Marksman"), ("Viktor", "Mage"),
                      ("Kayle", "Fighter"), ("Jinx", "Marksman"), ("Poppy", "Tank"),
                      ("Kayle", "Fighter"), ("Jinx", "Marksman"), ("Viktor", "Mage"),
                      ("Poppy", "Tank"), ("Poppy", "Tank"), ("Kayle", "Fighter")]
        let sampleDay = Date(timeIntervalSince1970: 1_797_098_400)
        var games: [MayhemMatchReview] = []
        for (i, row) in roster.enumerated() {
            let carry = row.0 == "Jinx"
            let tank = row.0 == "Poppy"
            let mage = row.0 == "Viktor"
            let gap = [0, 2, 8].contains(i)
            let plan = carry ? ["Statikk Shiv", "Infinity Edge", "Rapid Firecannon", "Berserker’s Greaves", "Bloodthirster", "Mortal Reminder"] :
                mage ? ["Luden’s Echo", "Sorcerer’s Shoes", "Shadowflame", "Rabadon’s Deathcap", "Stormsurge", "Lich Bane"] :
                tank ? ["Heartsteel", "Mercury’s Treads", "Warmog’s Armor", "Spirit Visage", "Thornmail", "Jak’Sho"] :
                ["Nashor’s Tooth", "Dusk and Dawn", "Berserker’s Greaves", "Rabadon’s Deathcap", "Riftmaker", "Wit’s End"]
            let picks = carry ? [MayhemAugmentEffect.dualWield.rawValue, MayhemAugmentEffect.scopierWeapons.rawValue, MayhemAugmentEffect.deft.rawValue, MayhemAugmentEffect.scopedWeapons.rawValue] :
                mage ? [MayhemAugmentEffect.mindToMatter.rawValue, MayhemAugmentEffect.bigBrain.rawValue, MayhemAugmentEffect.recursion.rawValue, MayhemAugmentEffect.jeweledGauntlet.rawValue] :
                tank ? [MayhemAugmentEffect.tankEngine.rawValue, MayhemAugmentEffect.goliath.rawValue, MayhemAugmentEffect.heavyHitter.rawValue, MayhemAugmentEffect.mountainSoul.rawValue] :
                ["Light ’Em Up!", MayhemAugmentEffect.etherealWeapon.rawValue, MayhemAugmentEffect.scopiestWeapons.rawValue, MayhemAugmentEffect.jeweledGauntlet.rawValue]
            let audit = picks.enumerated().map { offset, name -> MayhemMatchReview.Audit in
                let under = offset == 2 && gap
                let score = [88, 95, under ? 48 : 72, 89][offset]
                return .init(slot: offset + 1, pick: name, best: under ? MayhemAugmentEffect.marksmage.rawValue : name,
                             score: score, bestScore: under ? 60 : score, rerollGain: under ? 5.2 : nil,
                             captured: offset != 3 || !gap)
            }
            let date = sampleDay.addingTimeInterval(-Double(i * 1420 + (i > 5 ? 86_400 : 0)))
            var game = MayhemMatchReview(id: date, champion: row.0, role: row.1, won: ![2, 5, 7, 10].contains(i),
                seconds: 1128 - 15 * i, kills: [19, 24, 7, 15, 27, 5, 18, 10, 13, 8, 5, 13][i],
                deaths: [7, 9, 11, 8, 8, 12, 10, 9, 9, 9, 11, 6][i], assists: [36, 21, 24, 37, 28, 41, 32, 25, 30, 33, 26, 31][i],
                damage: [64_830, 81_023, 39_102, 56_853, 77_941, 30_773, 59_983, 46_467, 51_315, 31_050, 26_821, 50_643][i],
                teamKills: 68 - i, teamDamage: 218_600 - 4245 * i,
                incoming: .init(magic: 56 + i, physical: 37 - i, pure: 7), healing: 127_820 - i * 3860,
                proactive: [2, 8].contains(i) ? 0 : 1, reactive: tank ? 1 : 0, audit: audit, extraHolds: 0,
                inventory: Array(plan.prefix(5)) + [carry ? "Lord Dominik’s Regards" : tank ? "Kaenic Rookern" : "Void Staff"],
                opening: plan)
            if i == 0 {
                let buy = MayhemPostGame.Moment(event: .penetrationBought, second: 1024, subject: MayhemItemID.voidStaff, alternative: MayhemItemID.witsEnd)
                let death = MayhemReviewEvidence.Poll(["phase": "death", "gold": 2365, "ownedItemIDs": [MayhemItemID.nashorsTooth, MayhemItemID.duskAndDawn, MayhemItemID.berserkersGreaves, MayhemItemID.needlesslyLargeRod],
                    "bankedSeconds": 21, "affordableCore": MayhemItemID.rabadonsDeathcap], second: 638)
                let back = MayhemReviewEvidence.Poll(["phase": "return", "gold": 135, "ownedItemIDs": [MayhemItemID.nashorsTooth, MayhemItemID.duskAndDawn, MayhemItemID.berserkersGreaves, MayhemItemID.rabadonsDeathcap],
                    "deathSecond": 638], second: 652)
                if let death, let back { game.resets = [.init(death: death, back: back)] }
                game.purchases = [buy]
                var recap = MayhemPostGame(id: date, champion: "kayle", moments: [
                    .init(event: .pickGapPoints, second: 494, magnitude: 12, subject: MayhemAugmentID.scopiestWeapons, alternative: MayhemAugmentID.marksmage),
                    buy, .init(event: .bankedGold, second: 638, magnitude: 2365, duration: 21)])
                recap.selection = .init(choices: [.init(index: 0, team: false), .init(index: 0, team: true), .init(index: 0, team: false)])
                game.debrief = recap
            } else {
                game.debrief = .init(id: date, champion: row.0.lowercased(), moments: [])
            }
            games.append(game)
        }
        var local = MayhemMatchReview.Summary(matches: games).trendGames(local: .init(), useLocal: false)
        for (index, match) in games.prefix(6).enumerated() {
            local.games.append(.init(key: match.champion, role: match.role, won: !match.won,
                                     deaths: [11, 12, 6, 9, 12, 7][index], seconds: 18 * 60))
        }
        return .init(matches: games, personal: local)
    }()
}
