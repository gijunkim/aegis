/// Flat values retain their in-game units. Rates are fractions of 1 and
/// critical damage is a multiplier. Unknown measurements stay nil.
public struct MayhemLivePlayerStats: Codable, Equatable, Sendable {
    public var abilityHaste: Double?
    public var abilityPower: Double?
    public var armor: Double?
    public var armorPenetrationFlat: Double?
    public var armorPenetrationPercent: Double?
    public var attackDamage: Double?
    public var attackSpeed: Double?
    public var bonusArmorPenetrationPercent: Double?
    public var bonusMagicPenetrationPercent: Double?
    public var critChance: Double?
    public var critDamage: Double?
    public var currentHealth: Double?
    public var healShieldPower: Double?
    public var lifeSteal: Double?
    public var magicLethality: Double?
    public var magicPenetrationFlat: Double?
    public var magicPenetrationPercent: Double?
    public var magicResist: Double?
    public var maxHealth: Double?
    public var moveSpeed: Double?
    public var omnivamp: Double?
    public var physicalLethality: Double?
    public var resourceMax: Double?
    public var resourceValue: Double?
    public var tenacity: Double?

    public init(
        abilityHaste: Double? = nil, abilityPower: Double? = nil, armor: Double? = nil,
        armorPenetrationFlat: Double? = nil, armorPenetrationPercent: Double? = nil, attackDamage: Double? = nil,
        attackSpeed: Double? = nil, bonusArmorPenetrationPercent: Double? = nil, bonusMagicPenetrationPercent: Double? = nil,
        critChance: Double? = nil, critDamage: Double? = nil, currentHealth: Double? = nil,
        healShieldPower: Double? = nil, lifeSteal: Double? = nil, magicLethality: Double? = nil,
        magicPenetrationFlat: Double? = nil, magicPenetrationPercent: Double? = nil, magicResist: Double? = nil,
        maxHealth: Double? = nil, moveSpeed: Double? = nil, omnivamp: Double? = nil,
        physicalLethality: Double? = nil, resourceMax: Double? = nil, resourceValue: Double? = nil,
        tenacity: Double? = nil
    ) {
        func value(_ raw: Double?, minimum: Double = 0, maximum: Double = 1_000_000) -> Double? {
            guard let raw, raw.isFinite, (minimum...maximum).contains(raw) else { return nil }
            return raw
        }
        func rate(_ raw: Double?, fractionalLimit: Double = 1, maximum: Double = 1) -> Double? {
            guard let raw = value(raw, maximum: max(200, 100 * maximum)) else { return nil }
            return min(maximum, raw > fractionalLimit ? raw / 100 : raw)
        }
        self.abilityHaste = value(abilityHaste, minimum: -100)
        self.abilityPower = value(abilityPower)
        self.armor = value(armor, minimum: -10_000)
        self.armorPenetrationFlat = value(armorPenetrationFlat)
        self.armorPenetrationPercent = rate(armorPenetrationPercent)
        self.attackDamage = value(attackDamage)
        self.attackSpeed = value(attackSpeed, minimum: 0.01, maximum: 100)
        self.bonusArmorPenetrationPercent = rate(bonusArmorPenetrationPercent)
        self.bonusMagicPenetrationPercent = rate(bonusMagicPenetrationPercent)
        self.critChance = rate(critChance, fractionalLimit: 2)
        self.critDamage = rate(critDamage, fractionalLimit: 10, maximum: 10).flatMap { $0 >= 1 ? $0 : nil }
        self.currentHealth = value(currentHealth)
        self.healShieldPower = rate(healShieldPower, maximum: 10)
        self.lifeSteal = rate(lifeSteal, maximum: 10)
        self.magicLethality = value(magicLethality)
        self.magicPenetrationFlat = value(magicPenetrationFlat)
        self.magicPenetrationPercent = rate(magicPenetrationPercent)
        self.magicResist = value(magicResist, minimum: -10_000)
        self.maxHealth = value(maxHealth, minimum: 1)
        self.moveSpeed = value(moveSpeed, maximum: 100_000)
        self.omnivamp = rate(omnivamp, maximum: 10)
        self.physicalLethality = value(physicalLethality)
        self.resourceMax = value(resourceMax)
        self.resourceValue = value(resourceValue)
        self.tenacity = rate(tenacity)
    }
}

/// Derived entirely from the last 90 seconds of local events.
public struct MayhemMomentum: Codable, Equatable, Sendable {
    public var hotEnemyChampionKey: String?
    public var hotEnemyRecentKills: Int
    public var lastAceTeam: String?
    public var secondsSinceLastAce: Int?
    public var recentTeamKillDelta: Int

    public init(hotEnemyChampionKey: String? = nil, hotEnemyRecentKills: Int = 0,
                lastAceTeam: String? = nil, secondsSinceLastAce: Int? = nil, recentTeamKillDelta: Int = 0) {
        self.hotEnemyChampionKey = hotEnemyChampionKey
        self.hotEnemyRecentKills = hotEnemyRecentKills
        self.lastAceTeam = lastAceTeam
        self.secondsSinceLastAce = secondsSinceLastAce
        self.recentTeamKillDelta = recentTeamKillDelta
    }
}
