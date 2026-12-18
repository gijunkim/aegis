import Darwin
import Foundation
import MayhemLiveCore
import RiftCore

/// Only games linked to an observed local lineup can enter the detailed review.
/// Match dates come from telemetry. Inventory order never establishes purchase order.
public struct MayhemMatchReview: Identifiable, Sendable {
    public struct Split: Sendable {
        public let magic, physical, pure: Int

        /// Largest remainder keeps the three displayed shares at exactly 100%.
        public var shares: [Int] {
            let amounts = [magic, physical, pure]
            let total = amounts.reduce(0, +)
            guard total > 0 else { return [] }
            let scaled = amounts.map { 100 * $0 }
            var result = scaled.map { $0 / total }
            let order = scaled.indices.sorted { scaled[$0] % total > scaled[$1] % total }
            for i in order.prefix(100 - result.reduce(0, +)) { result[i] += 1 }
            return result
        }
    }

    public struct Audit: Sendable {
        public let slot: Int
        public let pick: String
        public let best: String?
        public let score, bestScore: Int?
        public let rerollGain: Double?
        public let captured: Bool
        public enum Evidence: Sendable { case suggested, fallback, topScore, tie }
        public internal(set) var evidence: Evidence = .suggested
        public var comparison: String {
            switch evidence {
            case .suggested: return best ?? "—"
            case .fallback: return "Keep · " + (best ?? "—")
            case .topScore: return "Score · " + (best ?? "—")
            case .tie: return "Tied high"
            }
        }

        public var delta: Int? {
            guard let score, let bestScore else { return nil }
            return score - bestScore
        }
    }

    public let id: Date
    public let champion, role: String
    public let won: Bool
    public let seconds, kills, deaths, assists, damage, teamKills, teamDamage: Int
    public let incoming: Split
    public let healing, proactive, reactive: Int
    public let audit: [Audit]
    public let extraHolds: Int
    public let inventory, opening: [String]
    public internal(set) var debrief: MayhemPostGame? = nil
    public internal(set) var purchases: [MayhemPostGame.Moment] = []
    public internal(set) var resets: [MayhemReviewEvidence.Reset] = []
    public var deathsPerTen: Double { Double(deaths) * 600 / Double(max(1, seconds)) }

    public var kda: Double { Double(kills + assists) / Double(max(1, deaths)) }
    public var participation: Double? { teamKills > 0 ? Double(kills + assists) / Double(teamKills) : nil }
    public var share: Double? { teamDamage > 0 ? Double(damage) / Double(teamDamage) : nil }

    public struct Summary {
        public init(matches: [MayhemMatchReview]) { self.matches = matches }

        public let matches: [MayhemMatchReview]

        public var wins: Int { matches.filter(\.won).count }
        public var winRate: Double? { matches.isEmpty ? nil : Double(wins) / Double(matches.count) }
        public var deathCorrelation: Double? { MayhemPersonalHistory.correlation(matches.map { ($0.deathsPerTen, $0.won) }) }
        public var resets: [MayhemReviewEvidence.Reset] { matches.flatMap(\.resets) }
        public var returnGold: Int? {
            let rows = resets
            guard !rows.isEmpty else { return nil }
            return Int((Double(rows.reduce(0) { $0 + $1.back.gold }) / Double(rows.count)).rounded())
        }
        public var completion: (finished: Int, affordable: Int)? {
            let known = resets.compactMap(\.finished)
            return known.isEmpty ? nil : (known.filter { $0 }.count, known.count)
        }

        public func mean(_ metric: (MayhemMatchReview) -> Double?) -> Double? {
            let values = matches.compactMap(metric)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }

        // Jaccard agreement penalizes both missed replay picks and false held IDs.
        public var agreement: Double? {
            let slots = matches.flatMap(\.audit)
            let union = slots.count + matches.map(\.extraHolds).reduce(0, +)
            return union == 0 ? nil : Double(slots.filter(\.captured).count) / Double(union)
        }

        public struct Record {
            public let key: String
            public let wins, games: Int
            public var rank: Double { Double(wins + 1) / Double(games + 2) }
        }

        public func leaders(by field: KeyPath<MayhemMatchReview, String>) -> [Record] {
            Self.records(matches.map { ($0[keyPath: field], $0.won) })
        }

        public static func records(_ outcomes: [(key: String, won: Bool)]) -> [Record] {
            let groups = Dictionary(grouping: outcomes, by: \.key)
            return groups.compactMap { name, group -> Record? in
                guard !name.isEmpty else { return nil }
                return Record(key: name, wins: group.filter(\.won).count, games: group.count)
            }.sorted {
                if $0.rank != $1.rank { return $0.rank > $1.rank }
                if $0.games != $1.games { return $0.games > $1.games }
                return $0.key < $1.key
            }
        }

        /// Only the role and death statistics can use games without telemetry.
        /// Purchases, resets and comparisons always retain the matched scope.
        public func trendGames(local: MayhemPersonalHistory, useLocal: Bool) -> MayhemPersonalHistory {
            if useLocal && !local.games.isEmpty { return local }
            return .init(games: matches.map {
                .init(key: $0.champion, role: $0.role, won: $0.won, deaths: $0.deaths, seconds: $0.seconds)
            })
        }

        /// Only flag repeated, observable opportunities. No counterfactual win claims.
        public var leaks: [(String, Int)] {
            let gaps = matches.filter { $0.audit.contains { $0.evidence == .suggested && ($0.delta ?? 0) <= -8 } }
            let wounds = matches.filter {
                $0.healing >= 40_000 && $0.healing * 2 >= $0.teamDamage &&
                    $0.proactive == 0 && $0.reactive == 0
            }
            return [("Passed a pick by 8+ pts", gaps.count), ("High heals, no team GW", wounds.count)]
                .filter { $0.1 >= 2 }.sorted { $0.1 > $1.1 }
        }
    }
}

public enum MayhemMatchReviewReader {
    // The original session archive is immutable. Retention and new game
    // telemetry are confined to a separate directory from version 2 onward.
    public static var liveDirectory: URL { AegisLocalConfig.current.liveLogsDirectory }

    private typealias Row = [String: Any]
    private static let maxBytes = 2 * 1_024 * 1_024

    public struct Report: Sendable {
        public internal(set) var matches: [MayhemMatchReview] = []
        public internal(set) var replayCount = 0
        public internal(set) var sessionCount = 0
        public internal(set) var unavailable = false
        public internal(set) var personal = MayhemPersonalHistory()
    }

    public static func load(catalog: MayhemCatalog,
                     replays: URL = AegisLocalConfig.current.replaysDirectory,
                     logs: URL? = nil, additionalLogs: URL? = nil,
                     includePersonalHistory: Bool = false) -> Report {
        let folders = logs.map { [$0] } ?? AegisLocalConfig.current.allLogDirectories
        let archives = Set(folders + [additionalLogs].compactMap { $0 }).compactMap {
            files(in: $0, suffix: "jsonl", prefix: "session-")
        }
        guard let replayFiles = files(in: replays, suffix: "rofl"), !archives.isEmpty else {
            return Report(unavailable: true)
        }
        let logFiles = archives.flatMap { $0 }
        var report = Report(replayCount: replayFiles.count)
        var sessions: [Session] = []
        for file in logFiles where !Task.isCancelled {
            if let session = autoreleasepool(invoking: { readSession(file) }) {
                sessions.append(session)
            }
        }
        report.sessionCount = sessions.count
        guard !sessions.isEmpty else { return report }

        let grouped = Dictionary(grouping: sessions, by: \.champion)
        typealias Link = (match: MayhemMatchReview, anchor: String?, exact: Bool)
        var candidates: [Link] = []
        var localGames: [String: [String: MayhemPersonalHistory.Game]] = [:]
        for file in replayFiles where !Task.isCancelled {
            guard let game = autoreleasepool(invoking: { readReplay(file, personal: includePersonalHistory) }) else { continue }
            if includePersonalHistory, game.isMayhem {
                // Deduplicate copies without using filenames, dates or match IDs.
                let signature = "\(game.patch)/\(game.durationMS)/" + game.players.map(\.champion).sorted().joined(separator: ",")
                for player in game.players where !player.picks.isEmpty {
                    guard let key = player.localKey, let champ = catalog.champions[player.champion] else { continue }
                    localGames[key, default: [:]][signature] = .init(key: player.champion,
                        role: MayhemPersonalHistory.role(champ), won: player.won, deaths: player.deaths, seconds: game.seconds)
                }
            }
            // A match must identify exactly one local participant. Never use a player's
            // account, nickname, file date or a champion-only guess to resolve a tie.
            let links = game.players.compactMap { player -> Link? in
                guard let records = grouped[player.champion], !player.picks.isEmpty else { return nil }
                let team = game.players.filter { $0.team == player.team }
                let allies = Set(team.map(\.champion)).subtracting([player.champion])
                let enemies = game.players.filter { $0.team != player.team }
                let lineup = enemies.map(\.champion).sorted()
                let hits = records.filter {
                    $0.enemies == lineup && $0.allies.isSubset(of: allies) &&
                        ($0.patch == nil || $0.patch == game.patch) && $0.end <= Double(game.seconds + 20)
                }.sorted { $0.start < $1.start }
                guard let first = hits.first, let last = hits.last,
                      last.start.timeIntervalSince(first.start) <= Double(game.seconds + 180),
                      zip(hits, hits.dropFirst()).allSatisfy({ $1.begin + 5 >= $0.end }) else { return nil }
                let match = review(player, team: team, enemies: enemies, sessions: hits, start: first.start,
                                   seconds: game.seconds, catalog: catalog)
                return (match, game.isMayhem && hits.contains(where: { $0.patch == game.patch }) ? player.localKey : nil,
                        hits.contains(where: { $0.patch == game.patch && $0.allies == allies && allies.count == 4 }))
            }
            if links.count == 1 { candidates.append(links[0]) }
        }
        // Ambiguous rematches cannot contribute multiple outcomes for one session.
        let unique = Dictionary(grouping: candidates, by: { $0.match.id }).values.compactMap { $0.count == 1 ? $0.first : nil }
        report.matches = unique.map(\.match).sorted { $0.id > $1.id }
        // Require agreement from at least two independently linked games.
        // Never guess a primary account on a shared or ambiguous computer.
        let anchors = unique.compactMap(\.anchor)
        if includePersonalHistory, unique.filter({ $0.exact && $0.anchor != nil }).count >= 2,
           Set(anchors).count == 1, let key = anchors.first,
           let history = localGames[key] {
            report.personal.games = history.keys.sorted().compactMap { history[$0] }
        }
        return report
    }

    private static func files(in folder: URL, suffix: String, prefix: String = "") -> [URL]? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return nil }
        return try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                           options: .skipsHiddenFiles).filter { file in
            guard file.pathExtension == suffix, file.lastPathComponent.hasPrefix(prefix),
                  let info = try? file.resourceValues(forKeys: keys) else { return false }
            return info.isRegularFile == true && info.isSymbolicLink == false
        }
    }

    static func reader(_ file: URL) -> FileHandle? {
        let fd = Darwin.open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        var status = stat()
        guard fstat(fd, &status) == 0, (status.st_mode & S_IFMT) == S_IFREG else {
            Darwin.close(fd)
            return nil
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    public struct InterruptedSelection: Sendable, Equatable {
        public let ids: [Int]
        public let fourLanes: Bool
    }

    /// A process restart can leave a session without a closing row. Restore
    /// only a uniquely corroborated partial selection, never a prior offer,
    /// spend decision, timer, team tag or account identifier.
    public static func interruptedSelection(in folder: URL, sample: MayhemContext, catalog: MayhemCatalog) -> InterruptedSelection? {
        let allies = sample.allies.map(\.championKey).sorted()
        let enemies = sample.enemies.map(\.championKey).sorted()
        let roster = allies + enemies + [sample.championKey]
        guard sample.isMayhem == true, (90...86_400).contains(sample.gameTime),
              allies.count == 4, enemies.count == 5, Set(roster).count == 10,
              roster.allSatisfy({ catalog.champions[$0] != nil }),
              !sample.ownedItemIDs.isEmpty, sample.ownedItemIDs.count <= 12,
              sample.ownedItemIDs.allSatisfy({ catalog.items[$0] != nil }),
              let patch = catalog.patch, !patch.isEmpty,
              sample.patch == nil || sample.patch == patch,
              let logs = files(in: folder, suffix: "jsonl", prefix: "session-") else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var candidates = 0
        var found: InterruptedSelection?
        for log in logs {
            guard let handle = reader(log) else { continue }
            defer { try? handle.close() }
            var info = stat()
            guard fstat(handle.fileDescriptor, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
                  info.st_mode & 0o077 == 0, (1...maxBytes).contains(Int(info.st_size)),
                  (-2...120).contains(sample.capturedAt.timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec)) else { continue }
            candidates += 1
            guard candidates <= 4 else { return nil }
            guard let bytes = try? handle.read(upToCount: maxBytes + 1), bytes.count <= maxBytes, bytes.last == 10,
                  let hit = interruptedSelection(bytes, sample: sample, catalog: catalog, formatter: formatter,
                                                 allies: allies, enemies: enemies, patch: patch) else { continue }
            guard found == nil else { return nil }
            found = hit
        }
        return found
    }

    private static func interruptedSelection(_ bytes: Data, sample: MayhemContext, catalog: MayhemCatalog,
                                             formatter: ISO8601DateFormatter, allies: [String], enemies: [String],
                                             patch: String) -> InterruptedSelection? {
        var held: Row?, build: Row?
        var four = false
        for (index, line) in bytes.split(separator: 10).enumerated() {
            guard line.count <= 65_536, let row = try? JSONSerialization.jsonObject(with: line) as? Row,
                  let event = row["event"] as? String else { return nil }
            if index == 0 {
                guard event == "match_start", row["champion"] as? String == sample.championKey,
                      row["catalogPatch"] as? String == patch, (row["allies"] as? [String])?.sorted() == allies,
                      (row["enemies"] as? [String])?.sorted() == enemies else { return nil }
                continue
            }
            switch event {
            case "match_start", "match_end": return nil
            case "held_changed": held = row
            case "build_changed": build = row
            case "offer_scored":
                if row["hasFreshCompleteOffer"] as? Bool == true, let cards = row["cards"] as? [Row], cards.count == 4,
                   Set(cards.compactMap { $0["id"] as? Int }).count == 4 { four = true }
            default: break
            }
        }
        guard let held, let build, let seconds = build["gameTime"] as? Double, (0...86_400).contains(seconds),
              let heldAt = held["gameTime"] as? Double, (0...seconds).contains(heldAt),
              let ts = build["ts"] as? String, let date = formatter.date(from: ts),
              (1...90).contains(sample.gameTime - seconds),
              (1...90).contains(sample.capturedAt.timeIntervalSince(date)),
              abs(sample.capturedAt.timeIntervalSince(date) - (sample.gameTime - seconds)) <= 3,
              (build["ownedItemIDs"] as? [Int])?.sorted() == sample.ownedItemIDs.sorted(),
              let coverage = held["coverage"] as? String, ["partial", "complete"].contains(coverage),
              let ids = held["heldIDs"] as? [Int], (1...5).contains(ids.count), Set(ids).count == ids.count,
              let names = held["heldNames"] as? [String], names.count == ids.count,
              build["heldNames"] as? [String] == names,
              ids.compactMap({ catalog.augments[$0]?.name }) == names else { return nil }
        return InterruptedSelection(ids: ids, fourLanes: four)
    }

    private static func champion(_ value: String) -> String? {
        guard value.utf8.count <= 48 else { return nil }
        return ChampionRecognition.canonicalKey(rawChampionName: "game_character_displayname_" + value)
    }

    private struct Scoreboard {
        let localKey: String?
        let champion: String
        let team: Int
        let won: Bool
        let kills, deaths, assists, damage, magic, physical, pure, healing: Int
        var picks: [Int]
        var spellUpgrades = Set<Int>()
        let items: [Int]

        init?(_ row: Row, personal: Bool) {
            func number(_ key: String) -> Int? {
                guard let raw = row[key], let value = Int(String(describing: raw)),
                      (0...10_000_000).contains(value) else { return nil }
                return value
            }
            guard let skin = row["SKIN"] as? String, let key = MayhemMatchReviewReader.champion(skin),
                  let side = number("TEAM"), [100, 200].contains(side),
                  let outcome = row["WIN"] as? String, ["Win", "Fail", "Loss", "LeaverFail"].contains(outcome),
                  let k = number("CHAMPIONS_KILLED"), let d = number("NUM_DEATHS"), let a = number("ASSISTS"),
                  let total = number("TOTAL_DAMAGE_DEALT_TO_CHAMPIONS"),
                  let ap = number("MAGIC_DAMAGE_DEALT_TO_CHAMPIONS"),
                  let ad = number("PHYSICAL_DAMAGE_DEALT_TO_CHAMPIONS"),
                  let td = number("TRUE_DAMAGE_DEALT_TO_CHAMPIONS"), let heal = number("TOTAL_HEAL") else { return nil }
            let token = personal ? row["PUUID"] as? String : nil
            localKey = token.flatMap { (8...160).contains($0.utf8.count) &&
                $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } ? $0 : nil }
            champion = key
            team = side
            won = outcome == "Win"
            kills = k
            deaths = d
            assists = a
            damage = total
            magic = ap
            physical = ad
            pure = td
            healing = heal
            picks = (1...6).compactMap { number("PLAYER_AUGMENT_\($0)") }.filter { $0 > 0 }
            // Slot six is the mode's trinket.
            items = (0..<6).compactMap { number("ITEM\($0)") }.filter { $0 > 0 }
        }
    }

    // ROFL2 has a plaintext, little-endian length-delimited scoreboard. Seek
    // directly to it, without reading or unpacking any gameplay chunks.
    private struct Replay {
        let patch: String
        let durationMS: Int
        let players: [Scoreboard]
        let isMayhem: Bool
        var seconds: Int { durationMS / 1000 }
    }
    private static func readReplay(_ file: URL, personal: Bool) -> Replay? {
        guard let handle = reader(file) else { return nil }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            guard size >= 26 else { return nil }
            try handle.seek(toOffset: 0)
            guard let header = try handle.read(upToCount: 15), header.count == 15,
                  header.prefix(6) == Data([82, 73, 79, 84, 2, 0]), (5...64).contains(header[14]),
                  let raw = try handle.read(upToCount: Int(header[14])),
                  let version = String(data: raw, encoding: .ascii),
                  version.range(of: #"^\d{1,3}\.\d{1,3}\.\d{1,8}\.\d{1,8}$"#, options: .regularExpression) != nil
            else { return nil }
            try handle.seek(toOffset: size - 4)
            guard let tail = try handle.read(upToCount: 4), tail.count == 4 else { return nil }
            let bytes = tail.reversed().reduce(0) { $0 * 256 + Int($1) }
            guard (2...maxBytes).contains(bytes), size >= UInt64(bytes + 19 + raw.count) else { return nil }
            try handle.seek(toOffset: size - UInt64(bytes + 4))
            guard let data = try handle.read(upToCount: bytes), data.count == bytes,
                  let meta = try JSONSerialization.jsonObject(with: data) as? Row,
                  let ms = meta["gameLength"] as? Double, (1_000...86_400_000).contains(ms),
                  let text = meta["statsJson"] as? String,
                  let rows = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Row], rows.count == 10
            else { return nil }
            var players = rows.compactMap { Scoreboard($0, personal: personal) }
            guard players.count == 10, players.filter({ $0.team == 100 }).count == 5,
                  Set(players.map(\.champion)).count == 10, players.filter(\.won).count == 5,
                  Set(players.filter(\.won).map(\.team)).count == 1 else { return nil }
            // Band games occupy two replay positions with spell upgrades.
            // Require the complete ten-player signature before excluding any
            // slot. Four real offer lanes are independent of these markers.
            let upgrades = MayhemAugmentSemantics.reviewUpgrades
            if players.allSatisfy({ player in
                player.picks.contains(MayhemAugmentID.unnamedEmpowerment) && player.picks.filter(upgrades.contains).count == 2 &&
                    Set(player.picks).intersection(upgrades).count == 2
            }) {
                for i in players.indices {
                    players[i].spellUpgrades = Set(players[i].picks).intersection(upgrades)
                    players[i].picks.removeAll(where: upgrades.contains)
                }
            }
            let mayhem = personal && Set(players.compactMap(\.localKey)).count == 10 && rows.contains { row in
                row.contains { key, value in
                    key.localizedCaseInsensitiveContains("kiwi") && (Int(String(describing: value)) ?? 0) > 0
                }
            }
            return Replay(patch: version.split(separator: ".").prefix(2).joined(separator: "."),
                          durationMS: Int(ms), players: players, isMayhem: mayhem)
        } catch { return nil }
    }

    private struct Offer {
        let time: Double
        let best, fallback: Int?
        let scores: [Int: Int]
        let gain: Double?
        let cards: [Int]
        let spent: Set<Int>?
        let target: Int?
        var changes = [Redraw]()

        struct Redraw {
            let second: Int
            let removed: Int
            let added: Int
            let removedScore: Int
            let previousHigh: Int
            let protected: Bool
        }

        /// Compare only one newly spent lane at a time. Other scores must
        /// stay unchanged so a guide refresh cannot masquerade as a roll.
        mutating func follow(_ prior: Offer) {
            guard let before = prior.spent, let after = spent, before.isSubset(of: after),
                  prior.cards.count == cards.count else { return }
            if cards == prior.cards && scores == prior.scores && before == after {
                changes = prior.changes
                return
            }
            let changed = cards.indices.filter { cards[$0] != prior.cards[$0] }
            guard changed.count == 1, let lane = changed.first, after.subtracting(before) == [lane],
                  cards.indices.allSatisfy({ $0 == lane || scores[cards[$0]] == prior.scores[cards[$0]] }),
                  let score = prior.scores[prior.cards[lane]], let high = prior.scores.values.max() else { return }
            let kept = prior.best ?? (prior.target == nil ? nil : prior.fallback)
            changes = prior.changes + [.init(second: Int(time), removed: prior.cards[lane], added: cards[lane],
                                             removedScore: score, previousHigh: high, protected: prior.cards[lane] == kept)]
        }

        /// A withheld endorsement can still have a numeric leader. Preserve the
        /// distinction for close races, blocked cards and reroll-only offers.
        var leader: (id: Int?, score: Int?, evidence: MayhemMatchReview.Audit.Evidence) {
            if let best, let score = scores[best] { return (best, score, .suggested) }
            if let fallback, let score = scores[fallback] { return (fallback, score, .fallback) }
            let high = scores.values.max()
            let winners = scores.keys.filter { scores[$0] == high }
            return winners.count == 1 ? (winners.first, high, .topScore) : (nil, high, .tie)
        }
    }

    private struct Session {
        let start: Date
        let champion: String
        let patch: String?
        let allies: Set<String>
        let enemies: [String]
        var begin: Double = .infinity
        var end: Double = 0
        var opening: [Int] = []
        var held: Set<Int> = []
        var inferred: Set<Int> = []
        var offers: [Offer] = []
        var fourLanes = false
        var evidence = MayhemReviewEvidence()
    }

    private static func readSession(_ file: URL, requireLineup: Bool = true) -> Session? {
        guard let handle = reader(file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes + 1), data.count <= maxBytes else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var record: Session?
        for line in data.split(separator: 10) {
            guard line.count <= 65_536, let row = try? JSONSerialization.jsonObject(with: line) as? Row,
                  let event = row["event"] as? String else { continue }
            if event == "match_start" {
                guard record == nil, let raw = row["champion"] as? String, let key = champion(raw),
                      let ts = row["ts"] as? String, let date = formatter.date(from: ts) ?? ISO8601DateFormatter().date(from: ts),
                      let allies = row["allies"] as? [String], allies.count <= 4,
                      let enemies = row["enemies"] as? [String], enemies.count <= 5,
                      !requireLineup || (allies.count >= 3 && enemies.count == 5) else { return nil }
                let ours = Set(allies.compactMap(champion)), theirs = enemies.compactMap(champion)
                guard ours.count == allies.count, theirs.count == enemies.count else { return nil }
                let patch = (row["catalogPatch"] as? String)?.split(separator: ".").prefix(2).joined(separator: ".")
                record = Session(start: date, champion: key, patch: patch, allies: ours, enemies: theirs.sorted())
                continue
            }
            guard record != nil, let time = (row["gameTime"] ?? row["lastGameTime"]) as? Double,
                  (0...86_400).contains(time) else { continue }
            if let begin = record?.begin, time < begin { record?.begin = time }
            if let end = record?.end, time > end { record?.end = time }
            switch event {
            case "build_changed":
                if record?.opening.isEmpty == true, let items = row["plannedItemIDs"] as? [Int] {
                    record?.opening = items.prefix(6).filter { $0 > 0 }
                }
                if let items = row["plannedItemIDs"] as? [Int], items.count <= 6,
                   let owned = row["ownedItemIDs"] as? [Int], owned.count <= 12 {
                    let p = row["pressure"] as? Row
                    let uncovered = p?["heavySustain"] as? Bool == true && p?["alliedWounds"] as? Int == 0 &&
                        p?["ownProactiveWounds"] as? Bool == false &&
                        (row["allies"] as? [Row])?.count == 4 && (row["enemies"] as? [Row])?.count == 5
                    let gold = (row["gold"] as? Double).flatMap { (0...100_000).contains($0) ? Int($0) : nil }
                    record?.evidence.builds.append(.init(second: Int(time), owned: owned, plan: items,
                                                         uncovered: uncovered, gold: gold))
                }
            case "game_poll":
                if let poll = MayhemReviewEvidence.Poll(row, second: Int(time)) { record?.evidence.polls.append(poll) }
            case "held_changed":
                if let ids = row["heldIDs"] as? [Int], ids.count <= 6 {
                    let held = Set(ids.filter { (1...1_000_000).contains($0) })
                    record?.held = held
                    if let uncertain = row["inferredIDs"] as? [Int], uncertain.count <= 6 {
                        record?.inferred = held.intersection(uncertain)
                    } else {
                        record?.inferred = row["coverage"] as? String == "complete" ? [] : held
                    }
                }
            case "ocr_scan":
                if (row["confirmedIDs"] as? [Int])?.count == 4 { record?.fourLanes = true }
            case "offer_scored":
                guard let cards = row["cards"] as? [Row], (3...4).contains(cards.count) else { continue }
                if cards.count == 4 { record?.fourLanes = true }
                guard row["hasFreshCompleteOffer"] as? Bool == true,
                      (row["pendingIDs"] as? [Int])?.isEmpty != false else { continue }
                var scores = [Int: Int]()
                for card in cards {
                    if let id = card["id"] as? Int, (1...1_000_000).contains(id),
                       let score = card["score"] as? Int, (0...100).contains(score) {
                        scores[id] = score
                    }
                }
                guard scores.count == cards.count else { continue }
                let gain = (row["rerollEV"] as? Double).flatMap { (0...100).contains($0) ? $0 : nil }
                let spent = (row["spentLanes"] as? [Int]).flatMap { values -> Set<Int>? in
                    guard Set(values).count == values.count, values.allSatisfy(cards.indices.contains) else { return nil }
                    return Set(values)
                }
                record?.offers.append(Offer(time: time, best: row["bestCardID"] as? Int,
                                            fallback: row["fallbackCardID"] as? Int, scores: scores, gain: gain,
                                            cards: cards.compactMap { $0["id"] as? Int }, spent: spent,
                                            target: row["rerollCardID"] as? Int))
            default: break
            }
        }
        guard record?.begin.isFinite == true else { return nil }
        return record
    }

    private static func finalOffers(_ sessions: [Session]) -> [Offer] {
        let snapshots = sessions.flatMap(\.offers)
        // Historical logs can call three cards fresh even during a four-lane match.
        // Use the last complete score per offer, never a pre-reroll alternative.
        let lanes = sessions.contains(where: \.fourLanes) ? 4 : 3
        var offers: [Offer] = []
        for var snapshot in snapshots where snapshot.scores.count == lanes {
            if let last = offers.last, (0..<60).contains(snapshot.time - last.time),
               !Set(last.scores.keys).isDisjoint(with: snapshot.scores.keys) {
                snapshot.follow(last)
                offers.removeLast()
            }
            offers.append(snapshot)
        }
        return offers
    }

    private static func pickMoments(_ picks: Set<Int>, offers: [Offer]) -> [MayhemPostGame.Moment] {
        var result: [MayhemPostGame.Moment] = []
        for hand in offers {
            let selected = picks.intersection(hand.scores.keys)
            guard selected.count == 1, let pick = selected.first,
                  offers.filter({ $0.scores[pick] != nil }).count == 1,
                  let score = hand.scores[pick] else { continue }
            for change in hand.changes where !picks.contains(change.removed) {
                if change.protected && change.removedScore > score {
                    result.append(.init(event: .rerollLossPoints, second: change.second,
                        magnitude: change.removedScore - score, subject: pick, alternative: change.removed))
                } else if change.added == pick && score > change.previousHigh {
                    result.append(.init(event: .rerollGainPoints, second: change.second,
                        magnitude: score - change.previousHigh, subject: pick))
                }
            }
            if let best = hand.best, let top = hand.scores[best], top >= score {
                if best == pick || top > score {
                    result.append(.init(event: best == pick ? .keptBest : .pickGapPoints, second: Int(hand.time),
                                        magnitude: top - score, subject: pick, alternative: best))
                }
            } else if let fallback = hand.fallback, hand.scores[fallback] != nil, let upside = hand.gain, upside >= 1 {
                result.append(.init(event: .rerollUpsidePoints, second: Int(hand.time),
                                    magnitude: Int(upside.rounded()), subject: pick, alternative: fallback))
            }
        }
        return result
    }

    /// Available immediately after the writer closes, including games for
    /// which no replay has been saved. Keep inferred picks distinguishable.
    public static func postGame(file: URL, catalog: MayhemCatalog) -> MayhemPostGame? {
        guard let session = readSession(file, requireLineup: false), catalog.champions[session.champion] != nil else { return nil }
        let picks = pickMoments(session.held, offers: finalOffers([session]))
        var record = MayhemPostGame(id: session.start, champion: session.champion,
            moments: picks + session.evidence.purchases(catalog: catalog) + session.evidence.tempo)
        record.inferredPicks = session.inferred.isEmpty ? nil : session.inferred.sorted()
        return record
    }

    private static func review(_ player: Scoreboard, team: [Scoreboard], enemies: [Scoreboard],
                               sessions: [Session], start: Date, seconds: Int, catalog: MayhemCatalog) -> MayhemMatchReview {
        let champ = catalog.champions[player.champion]
        let role = MayhemPersonalHistory.role(champ)
        let held = Set(sessions.flatMap(\.held)).subtracting(player.spellUpgrades)
        let offers = finalOffers(sessions)
        func augment(_ id: Int) -> String { catalog.augments[id]?.name ?? "Augment \(id)" }
        func item(_ id: Int) -> String { catalog.items[id]?.name ?? "Item \(id)" }
        let audit = player.picks.enumerated().map { index, pick -> MayhemMatchReview.Audit in
            // A replay slot alone is not a timestamp. Link by pick identity, with
            // no invented comparison if the same card appeared in separate rounds.
            let hits = offers.filter { $0.scores[pick] != nil }
            let offer = hits.count == 1 && player.picks.filter({ hits.first?.scores[$0] != nil }).count == 1
                ? hits.first : nil
            let leader = offer?.leader
            return .init(slot: index + 1, pick: augment(pick), best: leader?.id.map(augment),
                         score: offer?.scores[pick], bestScore: leader?.score,
                         rerollGain: offer?.gain, captured: held.contains(pick), evidence: leader?.evidence ?? .suggested)
        }
        let thorns: Set<Int> = MayhemItemTaxonomy.reactiveWounds.ids
        let proactive = team.filter { member in
            member.items.contains { id in
                MayhemItemTaxonomy.proactiveWounds.contains(id) ||
                    (!thorns.contains(id) && catalog.items[id]?.tags.contains(.antiHeal) == true)
            }
        }.count
        let reactive = team.filter { !thorns.isDisjoint(with: $0.items) }.count
        func total(_ rows: [Scoreboard], _ field: KeyPath<Scoreboard, Int>) -> Int {
            rows.reduce(0) { $0 + $1[keyPath: field] }
        }
        let purchases = sessions.flatMap { $0.evidence.purchases(catalog: catalog) }
        let moments = pickMoments(Set(player.picks), offers: offers) + purchases + sessions.flatMap { $0.evidence.tempo }
        let debrief = MayhemPostGame(id: start, champion: player.champion, moments: moments)
        return MayhemMatchReview(id: start, champion: champ?.name ?? player.champion.capitalized,
            role: role, won: player.won, seconds: seconds, kills: player.kills, deaths: player.deaths,
            assists: player.assists, damage: player.damage, teamKills: total(team, \.kills),
            teamDamage: total(team, \.damage),
            incoming: .init(magic: total(enemies, \.magic), physical: total(enemies, \.physical), pure: total(enemies, \.pure)),
            healing: total(enemies, \.healing), proactive: proactive, reactive: reactive, audit: audit,
            extraHolds: held.subtracting(player.picks).count, inventory: player.items.map(item),
            opening: sessions.first(where: { !$0.opening.isEmpty })?.opening.map(item) ?? [],
            debrief: debrief, purchases: purchases, resets: sessions.flatMap { $0.evidence.resets })
    }
}
