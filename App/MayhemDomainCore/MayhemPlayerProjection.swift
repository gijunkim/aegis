import RiftCore
import MayhemLiveCore

public extension ActivePlayer {
    var healthFraction: Double? {
        guard let current = championStats?.currentHealth, current.isFinite,
              let maximum = championStats?.maxHealth, maximum.isFinite, maximum > 0 else { return nil }
        return min(1, max(0, current / maximum))
    }
}

public extension ActivePlayer.ChampionStats {
    var mayhemStats: MayhemLivePlayerStats {
        // Some Live Client builds report *remaining* resistance multipliers
        // (all four read 1 at baseline). Detect the paired bonus defaults
        // before converting. A lone value can also be a direct fraction.
        let retained = bonusArmorPenetrationPercent == 1 && bonusMagicPenetrationPercent == 1 &&
            [armorPenetrationPercent, magicPenetrationPercent].allSatisfy { value in
                value.map { (0...1).contains($0) } == true
            }
        func penetration(_ raw: Double?) -> Double? {
            retained ? raw.map { 1 - $0 } : raw
        }
        return MayhemLivePlayerStats(
            abilityHaste: abilityHaste, abilityPower: abilityPower, armor: armor,
            armorPenetrationFlat: armorPenetrationFlat, armorPenetrationPercent: penetration(armorPenetrationPercent),
            attackDamage: attackDamage, attackSpeed: attackSpeed,
            bonusArmorPenetrationPercent: penetration(bonusArmorPenetrationPercent),
            bonusMagicPenetrationPercent: penetration(bonusMagicPenetrationPercent),
            critChance: critChance, critDamage: critDamage, currentHealth: currentHealth,
            healShieldPower: healShieldPower, lifeSteal: lifeSteal, magicLethality: magicLethality,
            magicPenetrationFlat: magicPenetrationFlat, magicPenetrationPercent: penetration(magicPenetrationPercent),
            magicResist: magicResist, maxHealth: maxHealth, moveSpeed: moveSpeed, omnivamp: omnivamp,
            physicalLethality: physicalLethality, resourceMax: resourceMax, resourceValue: resourceValue, tenacity: tenacity)
    }
}
