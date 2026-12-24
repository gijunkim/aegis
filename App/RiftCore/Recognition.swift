import Foundation

public struct LiveRosterPlayer: Decodable, Sendable {
    public let riotId: String?
    public let summonerName: String?
    public let rawChampionName: String?
    public let championName: String
    public let level: Int
    public let team: String?
    public let items: [LivePlayerItem]?
    public let scores: LiveRosterScores?
    public var isDead: Bool? = nil
    public var respawnTimer: Double? = nil
    public var summonerSpells: LiveSummonerSpells? = nil
    public var runes: ActivePlayer.Runes? = nil
    public var riotIdGameName: String? = nil
}

/// Output values always come from a closed vocabulary, including when the
/// client sends localized display strings or omits the numeric rune ID.
public enum MayhemLoadout {
    private static let byID: [Int: String] = [
        8005: "Press the Attack", 8008: "Lethal Tempo", 8021: "Fleet Footwork", 8010: "Conqueror",
        8112: "Electrocute", 8128: "Dark Harvest", 9923: "Hail of Blades",
        8214: "Summon Aery", 8229: "Arcane Comet", 8230: "Stormraider's Surge", 8992: "Deathfire Touch",
        8437: "Grasp of the Undying", 8439: "Aftershock", 8465: "Guardian",
        8351: "Glacial Augment", 8360: "Unsealed Spellbook", 8369: "First Strike"
    ]
    // The 26.9 replacement reused the old Phase Rush identifier.
    public static let keystones = Set(byID.values).union(["Phase Rush"])
    public static let summonerSpells: Set<String> = [
        "Flash", "Mark", "Ghost", "Heal", "Barrier", "Exhaust", "Ignite", "Cleanse", "Clarity"
    ]
    private static let byKey = Dictionary(uniqueKeysWithValues: keystones.map {
        ($0.lowercased().filter(\.isLetter), $0)
    })

    public static func keystone(_ rune: ActivePlayer.Runes.Rune?) -> String? {
        guard let rune else { return nil }
        if rune.displayName?.lowercased() == "phase rush" { return "Phase Rush" }
        if rune.displayName?.lowercased() == "stormraider's surge" { return "Stormraider's Surge" }
        if let id = rune.id, let name = byID[id] { return name }
        let prefix = "perk_displayname_"
        if let raw = rune.rawDisplayName?.lowercased(), raw.hasPrefix(prefix) {
            let key = String(raw.dropFirst(prefix.count))
            if let id = Int(key), let name = byID[id] { return name }
            if let name = byKey[key] { return name }
        }
        return keystones.first { $0.caseInsensitiveCompare(rune.displayName ?? "") == .orderedSame }
    }
}

public struct LiveSummonerSpells: Decodable, Sendable {
    public struct Spell: Decodable, Sendable {
        public let rawDisplayName: String?
        public let displayName: String?

        fileprivate var recognizedName: String? {
            let keys = ["summonerflash": "Flash", "summonersnowball": "Mark", "summonerhaste": "Ghost",
                        "summonerheal": "Heal", "summonerbarrier": "Barrier", "summonerexhaust": "Exhaust",
                        "summonerdot": "Ignite", "summonerboost": "Cleanse", "summonermana": "Clarity",
                        "summonersnowballfollowup": "Mark", "snowballfollowup": "Mark"]
            if let raw = rawDisplayName?.lowercased() {
                if raw.hasPrefix("generatedtip_summonerspell_"), raw.hasSuffix("_displayname") {
                    let key = String(raw.dropFirst("generatedtip_summonerspell_".count).dropLast("_displayname".count))
                    if let name = keys[key] { return name }
                }
                if raw.contains("snowball") || raw.contains("porothrow") || raw.contains("pororecall") { return "Mark" }
            }
            if let display = displayName?.lowercased(), display == "dash" || display.contains("snowball") { return "Mark" }
            return MayhemLoadout.summonerSpells.first { $0.caseInsensitiveCompare(displayName ?? "") == .orderedSame }
        }
    }
    public let summonerSpellOne: Spell?
    public let summonerSpellTwo: Spell?
    public var recognizedSpells: [String] {
        [summonerSpellOne, summonerSpellTwo].compactMap { $0?.recognizedName }
    }
    public var recognizedLoadout: [String]? {
        let pair = recognizedSpells
        return pair.count == 2 ? pair : nil
    }
}

public struct LiveRosterScores: Decodable, Sendable {
    public let kills: Int?
    public let deaths: Int?
    public let assists: Int?
}

public struct LivePlayerItem: Decodable, Sendable {
    public let itemID: Int
    public let count: Int?
    public var slot: Int? = nil
}

public enum ChampionRecognition {
    private static let aliases = [
        "monkeyking": "wukong", "gnarbig": "gnar", "elisespider": "elise",
        "nidaleecougar": "nidalee", "shyvanadragon": "shyvana", "jaycehammer": "jayce",
        "kaynassassin": "kayn", "kaynslayer": "kayn", "kledrider": "kled",
        "kledskaarl": "kled", "quinnvalor": "quinn"
    ]

    public static func canonicalKey(rawChampionName: String?) -> String? {
        // Validate before case folding so non-ASCII characters like K cannot become ASCII.
        guard let rawChampionName, rawChampionName.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let raw = rawChampionName.lowercased()
        let displayPrefix = "game_character_displayname_"
        let characterPrefix = "character_"
        let nameSuffix = "_name"
        let name: Substring
        if raw.hasPrefix(displayPrefix) {
            name = raw.dropFirst(displayPrefix.count)
        } else if raw.hasPrefix(characterPrefix), raw.hasSuffix(nameSuffix) {
            name = raw.dropFirst(characterPrefix.count).dropLast(nameSuffix.count)
        } else {
            return nil
        }
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        let key = String(name)
        return aliases[key] ?? key
    }

    public static func key(active: ActivePlayer, roster: [LiveRosterPlayer]) -> String? {
        canonicalKey(rawChampionName: ownPlayer(active: active, roster: roster)?.rawChampionName)
    }

    public static func ownedItemIDs(active: ActivePlayer, roster: [LiveRosterPlayer]) -> [Int] {
        guard let items = ownPlayer(active: active, roster: roster)?.items else { return [] }
        return items.flatMap { item in Array(repeating: item.itemID, count: max(1, item.count ?? 1)) }
    }

    public static func team(active: ActivePlayer, roster: [LiveRosterPlayer]) -> String? {
        ownPlayer(active: active, roster: roster)?.team
    }

    private static func ownPlayer(active: ActivePlayer, roster: [LiveRosterPlayer]) -> LiveRosterPlayer? {
        if let riotID = active.riotId, !riotID.isEmpty {
            return roster.first { $0.riotId == riotID }
        } else if let name = active.summonerName, !name.isEmpty {
            return roster.first { $0.summonerName == name }
        }
        return nil
    }
}

/// Coordinates are normalized to the captured game window; Vision's origin is bottom-left.
public struct RecognizedLine: Sendable {
    public let text: String
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let confidence: Float
    public init(text: String, x: Double, y: Double, width: Double, height: Double, confidence: Float) {
        self.text = text; self.x = x; self.y = y; self.width = width; self.height = height; self.confidence = confidence
    }
}

public enum AugmentRecognition {
    public static func normalized(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased().filter { $0.isLetter || $0.isNumber }
    }
    private static func aliases(_ item: AugmentRating) -> Set<String> {
        Set(([item.name, item.englishName ?? "", item.key.replacingOccurrences(of: "ARAM_", with: "")] + item.alternateNames)
            .map(normalized).filter { $0.count >= 2 })
    }
    public struct TitleIndex: Sendable {
        private var exact: [String: Set<Int>] = [:]
        private var byLength: [Int: [String]] = [:]

        public init(catalog: [AugmentRating]) {
            for item in catalog {
                for alias in aliases(item) { exact[alias, default: []].insert(item.id) }
            }
            for alias in exact.keys where alias.allSatisfy(\.isASCII) {
                byLength[alias.count, default: []].append(alias)
            }
        }

        fileprivate func identify(_ text: String) -> (id: Int, exact: Bool)? {
            let needle = normalized(text)
            if let ids = exact[needle] {
                return ids.count == 1 ? (ids.first!, true) : nil
            }
            let length = needle.count
            guard length >= 8, needle.allSatisfy(\.isASCII) else { return nil }
            var matches = Set<Int>()
            for size in (length - 1)...(length + 1) {
                for alias in byLength[size] ?? [] where withinOneEdit(needle, alias) {
                    matches.formUnion(exact[alias]!)
                    if matches.count > 1 { return nil }
                }
            }
            return matches.first.map { ($0, false) }
        }
    }

    public static func match(_ text: String, catalog: [AugmentRating]) -> Int? {
        TitleIndex(catalog: catalog).identify(text)?.id
    }
    private static let headings = [
        "选择强化", "選擇增幅裝置", "selectanaugment", "chooseanaugment", "chooseyouraugment",
        "증강체선택", "오그먼트를선택", "オーグメントを選択", "optimisationchoisir", "choisissezuneoptimisation",
        "augmentierungauswahlen", "eligeunaumento", "escolhaumaprimoramento", "выберитеусиление",
        "guclendirmesec", "chọnnângcấp"
    ].map(normalized)

    public static func choiceScreenVisible(lines: [RecognizedLine]) -> Bool {
        lines.contains { line in
            guard line.y > 0.25 else { return false }
            let text = normalized(line.text)
            return headings.contains(where: text.contains)
        }
    }
    // Fuzzy matching only accepts ASCII aliases with at most one edit.
    private static func withinOneEdit(_ a: String, _ b: String) -> Bool {
        let left = a.utf8, right = b.utf8
        let delta = left.count - right.count
        var i = left.startIndex, j = right.startIndex, edited = false
        while i != left.endIndex && j != right.endIndex {
            if left[i] == right[j] {
                left.formIndex(after: &i)
                right.formIndex(after: &j)
            } else {
                if edited { return false }
                edited = true
                if delta >= 0 { left.formIndex(after: &i) }
                if delta <= 0 { right.formIndex(after: &j) }
            }
        }
        return !edited || (i == left.endIndex && j == right.endIndex)
    }

    public struct CardRead {
        public let cards: [RecognizedCard]
        public let exactCardIDs: Set<Int>
        public let hasChoiceEvidence: Bool
        fileprivate let fullCards: [RecognizedCard]
        public let isExactTriple: Bool
    }

    public static func read(lines: [RecognizedLine], index: TitleIndex) -> CardRead {
        let heading = choiceScreenVisible(lines: lines)
        var candidates: [(RecognizedLine, Int)] = []
        var exact: [(RecognizedLine, Int)] = []
        for line in lines where line.confidence >= 0.5 && (0.06...0.94).contains(line.x) &&
            (0.18...0.88).contains(line.y) && line.height >= 0.008 {
            guard let match = index.identify(line.text) else { continue }
            if match.exact { exact.append((line, match.id)) }
            if (0.25...0.85).contains(line.y), match.exact || line.confidence >= 0.65 {
                candidates.append((line, match.id))
            }
        }
        let full = row(candidates, minimumCount: 3, separation: 0.13)
        let cards = full.isEmpty ? row(exact, minimumCount: heading ? 1 : 2, separation: 0.12) : full
        let exactIDs = Set(cards.compactMap { card in
            exact.contains { line, id in
                id == card.id && abs(line.x - card.anchor.x) < 0.01 &&
                    abs(min(0.94, line.y + line.height / 2 + 0.025) - card.anchor.y) < 0.01
            } ? card.id : nil
        })
        let evidence = heading || !cards.isEmpty || !row(candidates, minimumCount: 2, separation: 0.12).isEmpty
        return CardRead(cards: cards, exactCardIDs: exactIDs, hasChoiceEvidence: evidence,
                        fullCards: full, isExactTriple: (3...4).contains(full.count) && exactIDs.count == full.count)
    }

    public static func hasChoiceEvidence(lines: [RecognizedLine], catalog: [AugmentRating]) -> Bool {
        read(lines: lines, index: TitleIndex(catalog: catalog)).hasChoiceEvidence
    }

    public static func exactCardIDs(lines: [RecognizedLine], catalog: [AugmentRating]) -> Set<Int> {
        read(lines: lines, index: TitleIndex(catalog: catalog)).exactCardIDs
    }

    public static func isExactTriple(_ cards: [RecognizedCard], lines: [RecognizedLine], catalog: [AugmentRating]) -> Bool {
        let result = read(lines: lines, index: TitleIndex(catalog: catalog))
        return result.isExactTriple && result.cards == cards
    }

    public static func cardIDs(lines: [RecognizedLine], catalog: [AugmentRating]) -> [Int] {
        cards(lines: lines, catalog: catalog).map(\.id)
    }

    public static func cards(lines: [RecognizedLine], catalog: [AugmentRating]) -> [RecognizedCard] {
        read(lines: lines, index: TitleIndex(catalog: catalog)).fullCards
    }

    /// A missing catalogue entry must not suppress reliable neighbouring cards.
    /// Partial results require exact names plus a choice heading, or two separate
    /// titles on the same central horizontal row. Never use fuzzy partial matches.
    public static func visibleCards(lines: [RecognizedLine], catalog: [AugmentRating]) -> [RecognizedCard] {
        read(lines: lines, index: TitleIndex(catalog: catalog)).cards
    }

    private static func row(_ candidates: [(RecognizedLine, Int)], minimumCount: Int, separation: Double) -> [RecognizedCard] {
        var groups: [[Int]: [RecognizedCard]] = [:]
        for anchor in candidates {
            let row = candidates.filter { abs($0.0.y - anchor.0.y) < 0.045 }.sorted { $0.0.x < $1.0.x }
            var unique: [(RecognizedLine, Int)] = []
            for item in row where !unique.contains(where: { $0.1 == item.1 }) { unique.append(item) }
            guard (minimumCount...4).contains(unique.count) else { continue }
            let minimumSeparation = unique.count == 4 ? 0.10 : separation
            guard (1..<unique.count).allSatisfy({ unique[$0].0.x - unique[$0 - 1].0.x > minimumSeparation }) else { continue }
            groups[unique.map { $0.1 }] = unique.map {
                RecognizedCard(id: $0.1, anchor: HintAnchor(x: $0.0.x, y: min(0.94, $0.0.y + $0.0.height / 2 + 0.025)))
            }
        }
        return groups.count == 1 ? groups.values.first! : []
    }
}

public struct StableCards {
    private struct Pending {
        var id: Int
        var count: Int
    }

    private var committed: [RecognizedCard?] = Array(repeating: nil, count: 3)
    private var pending: [Pending?] = Array(repeating: nil, count: 3)
    private var hiddenFrames = 0
    public var laneCount: Int { committed.count }
    public init() {}

    /// A plain OCR miss preserves confirmed neighbours. Comparisons can opt
    /// to retire unseen lanes after a dismissal or evidence of a reroll.
    public mutating func observe(_ cards: [RecognizedCard], choiceVisible: Bool,
                                 exactTriple: Bool = false, discardContradictedSlots: Bool = false,
                                 exactCardIDs: Set<Int> = [], minimumLaneCount: Int = 3) -> [RecognizedCard] {
        guard choiceVisible else {
            hiddenFrames += 1
            if discardContradictedSlots || hiddenFrames >= 12 {
                committed = Array(repeating: nil, count: minimumLaneCount == 4 ? 4 : 3)
                hiddenFrames = 12
            }
            pending = Array(repeating: nil, count: laneCount)
            return []
        }
        hiddenFrames = 0

        let count = Self.inferredLaneCount(for: cards, current: minimumLaneCount == 4 ? 4 : laneCount)
        if count != laneCount {
            committed = Self.slotted(resolved, laneCount: count)
            pending = Array(repeating: nil, count: count)
        }
        let observed = Self.slotted(cards, laneCount: count)
        let visibleIDs = Set(observed.compactMap { $0?.id })

        if exactTriple, visibleIDs.count == count {
            committed = observed
            pending = Array(repeating: nil, count: count)
            return resolved
        }

        let previousSlots = committed
        if discardContradictedSlots {
            let rerolled = committed.enumerated().contains { slot, old in
                guard let old, observed[slot]?.id != old.id else { return false }
                return observed[slot] != nil || visibleIDs.contains(old.id)
            }
            if rerolled {
                // Other unread lanes may have changed in the same reroll.
                for slot in committed.indices where observed[slot]?.id != committed[slot]?.id {
                    committed[slot] = nil
                }
            }
        }
        for slot in observed.indices {
            guard let card = observed[slot] else {
                pending[slot] = nil
                continue
            }
            if committed[slot]?.id == card.id {
                committed[slot] = card
                pending[slot] = nil
                continue
            }
            guard !committed.enumerated().contains(where: { $0.offset != slot && $0.element?.id == card.id }) else {
                pending[slot] = nil
                continue
            }
            if pending[slot]?.id == card.id {
                pending[slot]?.count += 1
            } else {
                pending[slot] = Pending(id: card.id, count: 1)
            }
            let hadOtherSlot = previousSlots.indices.contains { $0 != slot && previousSlots[$0] != nil }
            let immediate = exactCardIDs.contains(card.id) && (visibleIDs.count >= 2 || hadOtherSlot)
            if immediate || pending[slot]?.count ?? 0 >= 2 {
                committed[slot] = card
                pending[slot] = nil
            }
        }
        return resolved
    }

    /// Convenience API retained for non-UI callers and tests.
    public mutating func observe(_ ids: [Int], exactTriple: Bool = false) -> [Int] {
        guard ids.count <= 4, Set(ids).count == ids.count else {
            return observe([], choiceVisible: false).map(\.id)
        }
        let centers = Self.centers(laneCount: ids.count)
        let cards = ids.enumerated().map {
            RecognizedCard(id: $0.element, anchor: HintAnchor(x: centers[$0.offset], y: 0.62))
        }
        return observe(cards, choiceVisible: !ids.isEmpty, exactTriple: exactTriple).map(\.id)
    }

    private var resolved: [RecognizedCard] { committed.compactMap { $0 } }

    private static func centers(laneCount: Int) -> [Double] {
        laneCount == 4 ? [0.19, 0.39, 0.61, 0.81] : [0.26, 0.50, 0.74]
    }

    private static func slotted(_ cards: [RecognizedCard], laneCount: Int) -> [RecognizedCard?] {
        let centers = centers(laneCount: laneCount)
        var slots = Array<RecognizedCard?>(repeating: nil, count: laneCount)
        for card in cards {
            guard let slot = slot(for: card.anchor.x, laneCount: laneCount) else { continue }
            if let existing = slots[slot],
               abs(existing.anchor.x - centers[slot]) <= abs(card.anchor.x - centers[slot]) { continue }
            slots[slot] = card
        }
        return slots
    }

    public static func inferredLaneCount(for cards: [RecognizedCard], current: Int = 3) -> Int {
        if current == 4 || cards.count >= 4 { return 4 }
        let slots = cards.compactMap { slot(for: $0.anchor.x) }
        return Set(slots).count < slots.count ? 4 : 3
    }

    public static func slot(for x: Double, laneCount: Int = 3) -> Int? {
        if laneCount == 4 {
            guard (0.06...0.94).contains(x) else { return nil }
            if x < 0.30 { return 0 }
            if x < 0.50 { return 1 }
            if x < 0.70 { return 2 }
            return 3
        }
        guard (0.10...0.90).contains(x) else { return nil }
        if x < 0.38 { return 0 }
        if x < 0.62 { return 1 }
        return 2
    }
}
