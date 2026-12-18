import Foundation

public struct MayhemDefenseStats: Codable, Equatable, Sendable {
    public let armor, armorGrowth, mr, mrGrowth: Double
    public let health, healthGrowth: Double?

    static func estimate(_ champion: MayhemChampion?) -> Self {
        if let stats = champion?.defenseStats { return stats }
        let tags = Set(champion?.tags ?? [])
        let melee = !tags.isDisjoint(with: [.tank, .fighter, .assassin])
        return .init(armor: melee ? 35 : 26, armorGrowth: melee ? 5 : 4.5, mr: melee ? 32 : 30,
                     mrGrowth: melee ? 2.05 : 1.3, health: nil, healthGrowth: nil)
    }

    static func growth(at level: Int) -> Double {
        let n = Double(min(30, max(1, level)) - 1)
        return n * (0.7025 + 0.0175 * n)
    }

    func totals(level: Int, itemArmor: Double, itemMR: Double, itemHP: Double,
                augments: Set<Int>) -> (armor: Double, mr: Double, bonusHP: Double) {
        let growth = Self.growth(at: level)
        // Only permanent grants. Do not infer Tank Engine stacks, dash buffs,
        // proximity or low-health states from kills or the presence of a card.
        let bonusArmor = augments.contains(MayhemAugmentID.fortified) ? (itemArmor + 20) * 1.25 : itemArmor
        let bonusMR = augments.contains(MayhemAugmentID.mysticGuard) ? (itemMR + 20) * 1.25 : itemMR
        let multiplier = augments.contains(MayhemAugmentID.steadfasterPresence) ? 1.16 : 1
        let baseHP = (health ?? 620) + growth * (healthGrowth ?? 105)
        let flatHP = itemHP + (augments.contains(MayhemAugmentID.celestialBody) ? 1500 : 0)
        let hp = flatHP + (augments.contains(MayhemAugmentID.goliath) ? (baseHP + flatHP) * 0.35 : 0)
        return ((armor + growth * armorGrowth + bonusArmor) * multiplier,
                (mr + growth * mrGrowth + bonusMR) * multiplier, hp)
    }
}

/// Per-champion signals. Multiple augments of one kind strengthen the same
/// opponent without inflating the number of attackers or sustain sources.
struct MayhemEnemyAugmentReaction {
    typealias Kind = MayhemAugmentSemantics.Reaction

    var ids = Set<Int>()
    var signals = Set<Kind>()
    var alert: (priority: Int, name: String)?

    init(_ player: MayhemPlayer, catalog: MayhemCatalog) {
        for id in player.augments.sorted() {
            guard let (name, kinds) = MayhemAugmentSemantics.reaction(id: id, name: catalog.augments[id]?.name) else {
                continue
            }
            ids.insert(id)
            signals.formUnion(kinds)
            if let priority = kinds.first?.rawValue, priority < (alert?.priority ?? Int.max) {
                alert = (priority, name)
            }
        }
    }
}

/// Strong, observed purchase or confirmed augment signals. Separately
/// tracked from class priors so a roster alone cannot imply a finished build.
public struct MayhemEnemySpikes: Equatable, Sendable {
    var health = 0, armor = 0, mr = 0, attacks = 0, crits = 0
    var shields = 0, sustain = 0, magicBurst = 0, physicalBurst = 0, engage = 0
    var burst: Int { magicBurst + physicalBurst }

    /// One adjustment per offer. Percent-health damage, resistance reduction
    /// and protection are distinct payoffs even when their tags overlap.
    public func counter(_ card: MayhemAugment) -> (points: Int, label: String, reason: String)? {
        let text = card.effect.lowercased().replacingOccurrences(of: "’", with: "'")
        let tags = Set(card.tags)
        let effect = MayhemAugmentSemantics.resolve(name: card.name, matching: .exact)
        let shred = MayhemAugmentSemantics.hasTrait(.penetration, name: card.name, matching: .caseInsensitive)
        let reduction = MayhemAugmentSemantics.resistanceReduction(text)
        let armorPen = shred || tags.contains(.armorPenetration) || text.contains("armor penetration") || reduction.armor
        let magicPen = shred || tags.contains(.magicPenetration) || text.contains("magic penetration") || reduction.magic
        let targetHP = text.contains("target's max") || text.contains("enemy's max") ||
            text.contains("more maximum health than you") || effect == .magicMissile
        if health > 0 && targetHP { return (4, "VS HP", "Punish enemy health stacking.") }
        if armor > 0 && armorPen { return (3, "VS ARMOR", "Cut through stacked armor.") }
        if mr > 0 && magicPen { return (3, "VS MR", "Cut through stacked magic resist.") }
        if health > 0 && (armorPen || magicPen) { return (2, "VS HP", "Penetration helps in extended frontline fights.") }
        if sustain > 0 && (tags.contains(.antiHeal) || text.contains("grievous wounds")) {
            return (3, "VS HEAL", "Cut sustain from enemy items or augments.")
        }
        if shields > 0 && MayhemAugmentSemantics.breaksShields(text) {
            return (4, "VS SHIELDS", "Break their shields before committing burst.")
        }
        let armorGrant = !armorPen && card.id != MayhemAugmentID.armoredImpact && (tags.contains(.armor) || text.contains("gain armor") ||
            effect == .fortified)
        let mrGrant = !magicPen && (tags.contains(.magicResist) || text.contains("gain magic resist") || effect == .mysticGuard)
        let protection = tags.contains(.shielding) || text.contains("stasis") || text.contains("invulnerable") ||
            text.contains("damage reduction") || MayhemAugmentSemantics.hasTrait(.defense, name: card.name)
        let durability = !targetHP && (tags.contains(.frontline) || tags.contains(.health) || effect == .goliath)
        if magicBurst > 0 && (mrGrant || protection) { return (3, "VS BURST", "Survive their magic burst.") }
        if physicalBurst > 0 && (armorGrant || protection) { return (3, "VS BURST", "Survive their physical burst.") }
        if (attacks > 0 || crits > 0) && (armorGrant || durability || text.contains("damage from critical strikes")) {
            return (armorGrant ? 3 : 2, "VS ATTACKS", "Weather repeated attacks and crits.")
        }
        if engage > 0 && card.id != MayhemAugmentID.drawYourSword &&
            (protection || tags.contains(.tenacity) || tags.contains(.movementSpeed) || text.contains("attack range")) {
            return (3, "VS DIVE", "Keep space against enemy engage.")
        }
        return nil
    }
}
