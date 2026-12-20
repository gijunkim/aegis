import Foundation

/// A separate namespace from augment identifiers. A shard can never become a held card.
public enum MayhemShardKind: String, CaseIterable, Sendable {
    case attackDamage = "Attack Damage Shard"
    case abilityPower = "Ability Power Shard"
    case haste = "Ability Haste Shard"
    case attackSpeed = "Attack Speed Shard"
    case armor = "Armor Shard"
    case magicResist = "Magic Resist Shard"
    case health = "Health Shard"
    case healthAndSize = "Health and Size Shard"
    case crit = "Critical Shard"
    case critDamage = "Critical Damage Shard"
    case lethality = "Lethality Shard"
    case armorPen = "Armor Penetration Shard"
    case magicPen = "Magic Penetration Shard"
    case moveSpeed = "Move Speed Shard"
    case omnivamp = "Omnivamp Shard"
    case healShield = "Heal & Shield Power Shard"
    case tenacity = "Tenacity Shard"
    case swiftness = "Swiftness Shard"
    case might = "Might Shard"
    case unbreakable = "Unbreakable Shard"
    case twoRandom = "Two Random Shards"
    case fortune = "Fortune Shard"
    case shardholder = "Shardholder Value Shard"

    public var parts: [Self] {
        switch self {
        case .might: return [.attackDamage, .abilityPower]
        case .swiftness: return [.attackSpeed, .haste]
        case .unbreakable: return [.armor, .magicResist]
        default: return [self]
        }
    }

    // Only accept a number adjacent to the right stat. This also separates the
    // two independently rolled stats of a compound shard.
    fileprivate var labels: String {
        switch self {
        case .attackDamage: return "attack damage|ad"
        case .abilityPower: return "ability power|ap"
        case .haste: return "ability haste|ah|haste"
        case .attackSpeed: return "attack speed|as"
        case .armor: return "armor|armour"
        case .magicResist: return "magic resistance|magic resist|mr"
        case .health, .healthAndSize: return "health|hp"
        case .crit: return "critical strike chance|critical chance|crit chance|critical strike|crit"
        case .critDamage: return "critical strike damage|critical damage|crit damage"
        case .magicPen: return "magic penetration|magic pen"
        case .armorPen: return "armor penetration|armour penetration|armor pen|armour pen"
        case .moveSpeed: return "movement speed|move speed|ms"
        case .healShield: return "heal and shield power|heal shield power"
        case .fortune: return "gold|g"
        case .shardholder: return "shard value|stat bonuses"
        default: return rawValue.dropLast(6).lowercased()
        }
    }
}

public enum MayhemShardTier: String, CaseIterable, Sendable {
    case silver = "Silver", gold = "Gold", prismatic = "Prismatic"
}

public struct MayhemShard: Equatable, Sendable {
    public let kind: MayhemShardKind
    public let tier: MayhemShardTier?
    /// In displayed units, e.g. 12.5 for 12.5%. Missing numbers stay unknown.
    public let rolls: [MayhemShardKind: Double]
    /// Some stats, including penetration, can be either flat or percentage rolls.
    public let percentRolls: Set<MayhemShardKind>
    public var name: String { kind.rawValue }
    public init(kind: MayhemShardKind, tier: MayhemShardTier? = nil, rolls: [MayhemShardKind: Double] = [:],
                percentRolls: Set<MayhemShardKind> = []) {
        self.kind = kind
        self.tier = tier
        self.rolls = rolls.filter { kind.parts.contains($0.key) && $0.value.isFinite && $0.value > 0 && $0.value <= 10_000 }
        self.percentRolls = percentRolls.intersection(self.rolls.keys)
    }
}

public enum MayhemStatAnvil {
    private static func key(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "5hard", with: "shard").replacingOccurrences(of: "sharcl", with: "shard")
            .filter { $0.isLetter || $0.isNumber }
    }

    private static let titles: [String: MayhemShardKind] = {
        var table = Dictionary(uniqueKeysWithValues: MayhemShardKind.allCases.map { (key($0.rawValue), $0) })
        for (alias, kind) in [
            "Magic Resistance Shard": MayhemShardKind.magicResist, "Critical Strike Shard": .crit,
            "Critical Strike Chance Shard": .crit, "Critical Strike Damage Shard": .critDamage,
            "Heal Shield Power Shard": .healShield, "Movement Speed Shard": .moveSpeed,
            "Health Size Shard": .healthAndSize, "2 Random Shards": .twoRandom,
            "Armour Penetration Shard": .armorPen, "Armor Pen Shard": .armorPen
        ] { table[key(alias)] = kind }
        return table
    }()

    private static func title(_ line: String) -> (MayhemShardKind, MayhemShardTier?)? {
        guard line.utf8.count <= 160 else { return nil }
        let lower = line.lowercased()
        guard lower.contains("shar") || lower.contains("5hard") else { return nil }
        let text = key(String(lower.prefix { $0 != "+" }))
        guard text.contains("shard") else { return nil }
        if let kind = titles[text] { return (kind, nil) }
        for tier in MayhemShardTier.allCases {
            let label = tier.rawValue.lowercased()
            if text.hasPrefix(label), let kind = titles[String(text.dropFirst(label.count))] { return (kind, tier) }
            if text.hasSuffix(label), let kind = titles[String(text.dropLast(label.count))] { return (kind, tier) }
        }
        return nil
    }

    public static func isShardTitle(_ line: String) -> Bool { title(line) != nil }

    private static let number = #"([0-9]{1,4}(?:[.,][0-9]{1,2})?)\s*%?"#
    // Require an explicit +, %, or "gain" prefix so stray bare digits (reroll
    // counters, levels, timers) can never parse as or conflict with a roll.
    private static let bare = try! NSRegularExpression(
        pattern: #"^(?:(?:gain\s*\+?\s*|\+\s*)"# + number + #"|([0-9]{1,4}(?:[.,][0-9]{1,2})?)\s*%)[.!]?$"#
    )
    private static let ranges = try! NSRegularExpression(pattern: #"\d+(?:[.,]\d+)?\s*%?\s*(?:[-–—]|to)\s*\+?\d+(?:[.,]\d+)?\s*%?"#)
    private static let amounts: [MayhemShardKind: NSRegularExpression] = {
        Dictionary(uniqueKeysWithValues: MayhemShardKind.allCases.map { kind in
            let stat = "(?:" + kind.labels + #")\b"#
            let first = #"(?<![0-9.,-])"# + number + #"\s*(?:(?:maximum|max|bonus|additional)\s+)*"# + stat
            let last = #"\b"# + stat + #"\s*[:+]+\s*\+?\s*"# + number + #"(?!\d|[.,]\d)"#
            return (kind, try! NSRegularExpression(pattern: first + "|" + last))
        })
    }()

    /// Feed the ordered Vision lines from one lane. A complete shard title is
    /// required, even if the text below an augment discusses stat anvils.
    public static func parse(_ lines: [String]) -> MayhemShard? {
        let rows = lines.prefix(24).flatMap { line -> [String] in
            guard line.utf8.count <= 512 else { return [] }
            return line.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        var found = rows.compactMap(title)
        // Narrow title boxes can wrap the final word to a second line.
        if found.isEmpty {
            found = zip(rows, rows.dropFirst()).compactMap { title($0.0 + " " + $0.1) }
        }
        guard let kind = found.first?.0, found.allSatisfy({ $0.0 == kind }) else { return nil }
        let tierLines = rows.compactMap { row in MayhemShardTier.allCases.first { key(row) == $0.rawValue.lowercased() } }
        let tiers = Set(found.compactMap { $0.1 } + tierLines)
        var rolls: [MayhemShardKind: Double] = [:]
        var percents = Set<MayhemShardKind>()
        if kind != .twoRandom {
            let text = rows.map { row -> String in
                let value = title(row) != nil ? row.drop(while: { $0 != "+" }) : row[...]
                let clean = value.lowercased().replacingOccurrences(of: "&", with: "and")
                return ranges.stringByReplacingMatches(in: clean, range: NSRange(clean.startIndex..., in: clean), withTemplate: "")
            }
            for part in kind.parts {
                let limit: Double = part == .fortune || part == .health ? 5000 : 150
                let expressions = [amounts[part], kind.parts.count == 1 ? bare : nil].compactMap { $0 }
                var conflict = false
                search: for (exprIndex, expression) in expressions.enumerated() {
                    // Only fall back to bare "+N" / "N%" parsing when no labeled stat line matched.
                    if exprIndex > 0, rolls[part] != nil { break }
                    for line in text {
                        guard let match = expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { continue }
                        for i in 1..<match.numberOfRanges {
                            guard let range = Range(match.range(at: i), in: line),
                                  let value = Double(line[range].replacingOccurrences(of: ",", with: ".")),
                                  value > 0, value <= limit else { continue }
                            let percent = line[range.upperBound...].drop(while: \.isWhitespace).first == "%"
                            if part == .fortune {
                                guard !percent, let end = Range(match.range, in: line)?.upperBound else { continue }
                                let tail = line[end...].trimmingCharacters(in: .whitespaces)
                                if ["per ", "each ", "every "].contains(where: { tail.hasPrefix($0) }) { continue }
                            }
                            if let previous = rolls[part], previous != value || percent != percents.contains(part) {
                                conflict = true
                                break search
                            }
                            rolls[part] = value
                            if percent { percents.insert(part) }
                            break
                        }
                    }
                }
                // Overlapping Vision crops sometimes disagree on a digit or
                // unit. Keep the kind but withhold the exact marginal claim.
                if conflict { rolls.removeValue(forKey: part); percents.remove(part) }
            }
        }
        return MayhemShard(kind: kind, tier: tiers.count == 1 ? tiers.first : nil, rolls: rolls, percentRolls: percents)
    }
}
