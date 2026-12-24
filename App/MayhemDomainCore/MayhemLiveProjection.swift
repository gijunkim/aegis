import Foundation
import MayhemLiveCore
import RiftCore

/// Convert an in-memory roster and event stream to anonymous match facts.
/// Identity matching is transient and only disambiguates players within one frame.
public enum MayhemLiveProjection {
    public static func sanitizedMayhemContext(game stats: GameStats, roster players: [LiveRosterPlayer], active player: ActivePlayer,
                                       events: [LiveGameEvent]? = nil) throws -> MayhemContext {
        guard stats.gameMode == "KIWI", stats.gameTime.isFinite, player.currentGold.isFinite,
              let key = ChampionRecognition.key(active: player, roster: players),
              let team = ChampionRecognition.team(active: player, roster: players),
              (1...30).contains(player.level), players.count <= 10 else { throw URLError(.dataNotAllowed) }
        func mapped(_ entry: LiveRosterPlayer) -> MayhemPlayer? {
            guard let id = ChampionRecognition.canonicalKey(rawChampionName: entry.rawChampionName) else { return nil }
            func visibleCount(_ count: Int?) -> Int? { count.flatMap { (0...1000).contains($0) ? $0 : nil } }
            // Live Client reports one row per slot; count is the stack in that
            // slot. Separate component copies have distinct rows. Slot 6 is the trinket.
            let equipment = (entry.items ?? []).prefix(8).filter { row in
                row.itemID > 0 && (row.slot.map { (0..<6).contains($0) } ?? true)
            }.map(\.itemID)
            return MayhemPlayer(championKey: id, name: id, level: entry.level, items: equipment,
                                kills: visibleCount(entry.scores?.kills), deaths: visibleCount(entry.scores?.deaths),
                                assists: visibleCount(entry.scores?.assists),
                                keystone: MayhemLoadout.keystone(entry.runes?.keystone),
                                summonerSpells: entry.summonerSpells?.recognizedSpells ?? [], isDead: entry.isDead)
        }
        func isSelf(_ entry: LiveRosterPlayer) -> Bool {
            if let id = player.riotId, !id.isEmpty { return entry.riotId == id }
            return player.summonerName != nil && entry.summonerName == player.summonerName
        }
        let own = players.first(where: isSelf)
        var context = MayhemContext(championKey: key, championName: key, gold: max(0, player.currentGold), level: player.level,
            gameTime: max(0, stats.gameTime),
            allies: players.filter { $0.team == team && !isSelf($0) }.compactMap(mapped),
            enemies: players.filter { $0.team != nil && $0.team != team }.compactMap(mapped),
            ownedItemIDs: own.flatMap(mapped)?.items ?? [])
        let ranks = player.skillRanks.filter { ["Q", "W", "E", "R"].contains($0.key) && (0...6).contains($0.value) }
        context.spellRanks = ranks.isEmpty ? nil : ranks
        context.ultimateRank = ranks["R"]
        context.summonerSpells = own?.summonerSpells?.recognizedLoadout
        context.keystone = MayhemLoadout.keystone(own?.runes?.keystone) ?? MayhemLoadout.keystone(player.fullRunes?.keystone)
        context.liveStats = player.championStats?.mayhemStats
        context.isMayhem = true
        if let events, let combat = combatEvents(events: events, roster: players, activeTeam: team, gameTime: stats.gameTime) {
            context.momentum = combat.momentum
            for index in context.enemies.indices {
                let key = context.enemies[index].championKey
                context.enemies[index].killStreak = combat.unanswered[key]
            }
        }
        return context
    }

    /// Only unambiguous roster aliases can credit a kill. In particular two
    /// players may have the same game name and different tags.
    public static func momentum(events: [LiveGameEvent], roster: [LiveRosterPlayer], activeTeam: String,
                         gameTime: Double) -> MayhemMomentum? {
        combatEvents(events: events, roster: roster, activeTeam: activeTeam, gameTime: gameTime)?.momentum
    }

    private static func combatEvents(events: [LiveGameEvent], roster: [LiveRosterPlayer], activeTeam: String,
                                     gameTime: Double) -> (momentum: MayhemMomentum, unanswered: [String: Int])? {
        let teams: Set<String> = ["ORDER", "CHAOS"]
        guard teams.contains(activeTeam), gameTime.isFinite, gameTime >= 0 else { return nil }
        var aliases: [String: Set<Int>] = [:]
        for (index, player) in roster.enumerated() {
            let gameName = player.riotId?.split(separator: "#", maxSplits: 1).first.map(String.init)
            for alias in [player.riotId, player.riotIdGameName, player.summonerName, gameName].compactMap({ $0 }) {
                guard !alias.isEmpty else { continue }
                aliases[alias.lowercased(), default: []].insert(index)
            }
        }
        func identify(_ name: String?) -> (key: String, team: String)? {
            guard let name, let choices = aliases[name.lowercased()], choices.count == 1, let index = choices.first,
                  let team = roster[index].team, teams.contains(team),
                  let key = ChampionRecognition.canonicalKey(rawChampionName: roster[index].rawChampionName)
            else { return nil }
            return (key, team)
        }
        struct Streak {
            var kills = 0
            var multi = 0
            var latest: Double = 0
            var count: Int { max(kills, multi) }
        }
        var streaks: [String: Streak] = [:]
        var seen = Set<Int>()
        var unanswered = [String: Int]()
        var lastAce: Double?
        var result = MayhemMomentum()
        for event in events where event.time >= 0 && event.time <= gameTime {
            let age = gameTime - event.time
            guard event.id < 0 || seen.insert(event.id).inserted else { continue }
            if event.name == "ChampionKill", let victim = identify(event.victimName) {
                if victim.team != activeTeam {
                    unanswered[victim.key] = 0
                } else if let killer = identify(event.killerName), killer.team != activeTeam {
                    unanswered[killer.key, default: 0] += 1
                }
            }
            guard age <= 90 else { continue }
            switch event.name {
            case "ChampionKill", "Multikill":
                guard let killer = identify(event.killerName) else { continue }
                let enemy = killer.team != activeTeam
                if event.name == "ChampionKill" {
                    guard identify(event.victimName)?.team != killer.team else { continue }
                    if age <= 60 { result.recentTeamKillDelta += enemy ? -1 : 1 }
                    guard enemy else { continue }
                    streaks[killer.key, default: Streak()].kills += 1
                } else {
                    // A multikill corroborates the kill feed, it never adds a second set of kills.
                    guard enemy, let multi = event.killStreak, (3...5).contains(multi) else { continue }
                    let previous = streaks[killer.key]?.multi ?? 0
                    streaks[killer.key, default: Streak()].multi = max(previous, multi)
                }
                let previousTime = streaks[killer.key]?.latest ?? 0
                streaks[killer.key]?.latest = max(previousTime, event.time)
            case "Ace" where age <= 45 && event.time > (lastAce ?? -1):
                let side = event.acingTeam?.uppercased() ?? identify(event.acer)?.team
                guard let side, teams.contains(side) else { continue }
                lastAce = event.time
                result.lastAceTeam = side == activeTeam ? "ally" : "enemy"
                result.secondsSinceLastAce = Int(age)
            default: break
            }
        }
        let hot = streaks.max { lhs, rhs in
            if lhs.value.count != rhs.value.count { return lhs.value.count < rhs.value.count }
            if lhs.value.latest != rhs.value.latest { return lhs.value.latest < rhs.value.latest }
            return lhs.key > rhs.key
        }
        if let hot, hot.value.count >= 3 {
            result.hotEnemyChampionKey = hot.key
            result.hotEnemyRecentKills = hot.value.count
        }
        return (result, unanswered)
    }
}

/// Stabilize per-player summoner spells across transient Live Client Data API
/// dropouts (e.g. Mark turning into an unrecognized follow-up/blank spell while
/// in flight, during Dash, or while dead after dying mid-Dash). Genuine
/// two-spell swaps update immediately; permanent single-slot augment overrides
/// update once the player has been alive without the spell for `aliveGraceSeconds`.
public struct MayhemSummonerStabilizer: Sendable {
    private struct Entry: Sendable {
        var spells: [String]
        var missingSince: Double?
    }

    private let aliveGraceSeconds: Double
    private var entries: [String: Entry] = [:]

    public init(aliveGraceSeconds: Double = 8) {
        self.aliveGraceSeconds = aliveGraceSeconds
    }

    public mutating func reset() { entries.removeAll() }

    public mutating func stabilize(_ context: inout MayhemContext) {
        let now = context.gameTime
        let ownKey = "self:\(context.championKey)"
        let ownResolved = merge(key: ownKey, observed: context.summonerSpells ?? [], isDead: false, gameTime: now)
        context.summonerSpells = ownResolved.count == 2 ? ownResolved : nil
        for index in context.allies.indices {
            let player = context.allies[index]
            context.allies[index].summonerSpells = merge(
                key: "ally:\(player.championKey)", observed: player.summonerSpells,
                isDead: player.isDead == true, gameTime: now)
        }
        for index in context.enemies.indices {
            let player = context.enemies[index]
            context.enemies[index].summonerSpells = merge(
                key: "enemy:\(player.championKey)", observed: player.summonerSpells,
                isDead: player.isDead == true, gameTime: now)
        }
    }

    private mutating func merge(key: String, observed: [String], isDead: Bool, gameTime: Double) -> [String] {
        if observed.count >= 2 {
            entries[key] = Entry(spells: observed, missingSince: nil)
            return observed
        }
        guard var entry = entries[key] else {
            if !observed.isEmpty { entries[key] = Entry(spells: observed, missingSince: nil) }
            return observed
        }
        let isSubset = observed.count < entry.spells.count && observed.allSatisfy(entry.spells.contains)
        guard isSubset else {
            entries[key] = observed.isEmpty ? nil : Entry(spells: observed, missingSince: nil)
            return observed
        }
        if isDead {
            // Dying mid-Dash leaves the slot unrecognized until respawn.
            entry.missingSince = nil
            entries[key] = entry
            return entry.spells
        }
        let start = entry.missingSince ?? gameTime
        if gameTime >= start, gameTime - start < aliveGraceSeconds {
            entry.missingSince = start
            entries[key] = entry
            return entry.spells
        }
        entries[key] = observed.isEmpty ? nil : Entry(spells: observed, missingSince: nil)
        return observed
    }
}
