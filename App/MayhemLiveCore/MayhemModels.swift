import Foundation

public enum MechanicEvidence: String, Codable, Sendable { case source, curated, inferred, unknown }

public enum MechanicTag: String, Codable, CaseIterable, Sendable {
    case attack, spell, onHit, criticalStrike, attackSpeed, attackDamage, abilityPower
    case armor, magicResist, health, mana, haste, healing, shielding, lifesteal, regeneration
    case antiHeal, armorPenetration, magicPenetration, movementSpeed, tenacity
    case physicalDamage, magicDamage, trueDamage, crowdControl, frontline, burst
    case mage, marksman, tank, support, fighter, assassin
    case convertsADToAP, convertsAPToAD
}

public struct MayhemPlayer: Codable, Equatable, Sendable {
    public var championKey: String
    /// Champion display name only; never a summoner name or Riot ID.
    public var name: String
    public var level: Int
    public var items: [Int]
    public var kills: Int?
    public var deaths: Int?
    public var assists: Int?
    public var augments: [Int]
    public var keystone: String?
    public var summonerSpells: [String]
    /// Transient roster observations stay out of saved matches, remote
    /// review inputs and route fingerprints. An absent alive flag is unknown.
    public var isDead: Bool? = nil
    public var killStreak: Int? = nil
    private enum CodingKeys: String, CodingKey {
        case championKey, name, level, items, kills, deaths, assists, augments, keystone, summonerSpells
    }
    public init(championKey: String, name: String, level: Int = 1, items: [Int] = [],
                kills: Int? = nil, deaths: Int? = nil, assists: Int? = nil,
                augments: [Int] = [], keystone: String? = nil, summonerSpells: [String] = [],
                isDead: Bool? = nil, killStreak: Int? = nil) {
        self.isDead = isDead; self.killStreak = killStreak
        self.championKey = championKey; self.name = name; self.level = level; self.items = items
        self.kills = kills; self.deaths = deaths; self.assists = assists
        self.augments = augments; self.keystone = keystone; self.summonerSpells = summonerSpells
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(championKey: c.decode(String.self, forKey: .championKey),
                      name: c.decode(String.self, forKey: .name),
                      level: c.decode(Int.self, forKey: .level), items: c.decode([Int].self, forKey: .items),
                      kills: c.decodeIfPresent(Int.self, forKey: .kills),
                      deaths: c.decodeIfPresent(Int.self, forKey: .deaths),
                      assists: c.decodeIfPresent(Int.self, forKey: .assists),
                      augments: c.decodeIfPresent([Int].self, forKey: .augments) ?? [],
                      keystone: c.decodeIfPresent(String.self, forKey: .keystone),
                      summonerSpells: c.decodeIfPresent([String].self, forKey: .summonerSpells) ?? [])
    }
}

public enum MayhemHeldAugmentCoverage: String, Codable, Sendable {
    case unknown, partial, complete
}

// Older snapshots predate the declaration. Preserve synthesis for all
// optional live facts and reject malformed enum values.
private extension KeyedDecodingContainer {
    func decode(_ type: MayhemBuildIntent.Type, forKey key: Key) throws -> MayhemBuildIntent {
        try decodeIfPresent(type, forKey: key) ?? .auto
    }
}

// Preserve the original Auto payload, including AI reviews and cache keys.
private extension KeyedEncodingContainer {
    mutating func encode(_ value: MayhemBuildIntent, forKey key: Key) throws {
        if value != .auto { try encode(value.rawValue, forKey: key) }
    }
}

public struct MayhemContext: Codable, Equatable, Sendable {
    public var championKey: String
    public var championName: String
    public var buildIntent: MayhemBuildIntent = .auto
    public var gold: Double
    public var level: Int
    public var gameTime: Double
    public var allies: [MayhemPlayer]
    public var enemies: [MayhemPlayer]
    public var ownedItemIDs: [Int]
    public var heldAugmentIDs: [Int]
    public var offeredAugmentIDs: [Int]
    public var heldSelectionConfirmed: Bool
    /// Only a complete observation establishes that unlisted augments are absent.
    /// Historical snapshots can lack this field even when individual IDs were confirmed.
    public var heldAugmentCoverage: MayhemHeldAugmentCoverage?
    public var patch: String?
    public var capturedAt: Date
    /// Snapshot-observed counts only. Missing is unknown, never inferred from KDA.
    public var observedAugmentStacks: [Int: Int]? = nil
    /// The active player's visible R rank. Zero means unlearned; nil means unavailable.
    public var ultimateRank: Int? = nil
    /// Observed ranks for the active player's Q, W, E and R. Missing slots are unknown.
    public var spellRanks: [String: Int]? = nil
    /// Two recognized spells from the player's visible loadout. Missing is unknown.
    public var summonerSpells: [String]? = nil
    public var keystone: String?
    public var liveStats: MayhemLivePlayerStats?
    public var momentum: MayhemMomentum?
    public var isMayhem: Bool? = nil
    public init(championKey: String, championName: String, gold: Double = 0, level: Int = 1,
                gameTime: Double = 0, allies: [MayhemPlayer] = [], enemies: [MayhemPlayer] = [],
                ownedItemIDs: [Int] = [], heldAugmentIDs: [Int] = [], offeredAugmentIDs: [Int] = [],
                heldSelectionConfirmed: Bool = false, patch: String? = nil, capturedAt: Date = Date(),
                keystone: String? = nil, summonerSpells: [String]? = nil,
                liveStats: MayhemLivePlayerStats? = nil, momentum: MayhemMomentum? = nil,
                buildIntent: MayhemBuildIntent = .auto) {
        self.buildIntent = buildIntent
        self.championKey = championKey; self.championName = championName; self.gold = gold
        self.level = level; self.gameTime = gameTime; self.allies = allies; self.enemies = enemies
        self.ownedItemIDs = ownedItemIDs; self.heldAugmentIDs = heldAugmentIDs
        self.offeredAugmentIDs = offeredAugmentIDs; self.heldSelectionConfirmed = heldSelectionConfirmed
        self.patch = patch; self.capturedAt = capturedAt
        self.keystone = keystone; self.summonerSpells = summonerSpells
        self.liveStats = liveStats; self.momentum = momentum
    }
}

public enum MayhemScalingStat: String, Codable, Sendable { case abilityPower, baseAD, bonusAD, totalAD }

public struct MayhemItem: Codable, Equatable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var effect: String
    public var tags: [MechanicTag]
    public var evidence: MechanicEvidence
    public var totalCost: Int
    public var componentIDs: [Int]
    public var exclusiveGroup: String?
    public var exclusiveGroups: [String]
    public var isMayhemShopVerified: Bool
    public var minimumLevel: Int
    public var purchasable: Bool
    public var maps: [Int]
    public var isFinished: Bool
    public var occupiesBuildSlot: Bool
    public var occupiesInventorySlot: Bool
    public var requiredChampion: String?
    public enum AttackForm: String, Codable, Sendable { case melee = "Melee", ranged = "Ranged" }
    public var requiredAttackForm: AttackForm? = nil
    public var stats: [String: Double]
    /// Shop purchase that evolves into this item, verified against the KIWI catalog.
    public var purchaseFormID: Int? = nil
    /// Direct positive stat terms found in this item's client tooltip formulas.
    /// Other effects and nested formulas can have additional conditions.
    public var passiveScalingStats: [MayhemScalingStat]? = nil
    public var sourceCooldownSeconds: Double? = nil
    public init(id: Int, name: String, effect: String = "", tags: [MechanicTag] = [],
                evidence: MechanicEvidence = .unknown, totalCost: Int = 0, componentIDs: [Int] = [],
                exclusiveGroup: String? = nil, purchasable: Bool = true, maps: [Int] = [12],
                isFinished: Bool = true, requiredChampion: String? = nil, stats: [String: Double] = [:],
                exclusiveGroups: [String] = [], isMayhemShopVerified: Bool = false, minimumLevel: Int = 0,
                occupiesBuildSlot: Bool = true, occupiesInventorySlot: Bool = true) {
        self.id = id; self.name = name; self.effect = effect; self.tags = tags; self.evidence = evidence
        self.totalCost = totalCost; self.componentIDs = componentIDs; self.exclusiveGroup = exclusiveGroup
        self.purchasable = purchasable; self.maps = maps; self.isFinished = isFinished
        self.requiredChampion = requiredChampion; self.stats = stats
        self.exclusiveGroups = exclusiveGroups; self.isMayhemShopVerified = isMayhemShopVerified; self.minimumLevel = minimumLevel
        self.occupiesBuildSlot = occupiesBuildSlot
        self.occupiesInventorySlot = occupiesInventorySlot
    }
    public func empiricalPickRate(in rates: [Int: Double]) -> Double {
        max(rates[id] ?? 0, purchaseFormID.flatMap { rates[$0] } ?? 0)
    }

    public var allExclusiveGroups: Set<String> { Set(exclusiveGroups + (exclusiveGroup.map { [$0] } ?? [])) }
}

public struct MayhemAugment: Codable, Equatable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var effect: String
    public var tags: [MechanicTag]
    public var evidence: MechanicEvidence
    public var linkedItemIDs: [Int]? = nil
    public var sourceSummary: String? = nil
    /// The tier of the offered card, before any transformation on selection.
    public var rarity: String? = nil
    public var requiresAbilityBinding: Bool? = nil
    public var boundAbilitySlot: String? = nil
    public var statConversion: MayhemStatConversion?
    public var statRules: [MayhemStatRule]? = nil
    /// Additional physical damage on attacks per AP; not AD, DPS or a general
    /// damage-type conversion. Present only for the verified source mechanic.
    public var attackAPRatio: Double? = nil
    public init(id: Int, name: String, effect: String = "", tags: [MechanicTag] = [], evidence: MechanicEvidence = .unknown,
                statConversion: MayhemStatConversion? = nil) {
        self.id = id; self.name = name; self.effect = effect; self.tags = tags; self.evidence = evidence
        self.statConversion = statConversion
    }
}

/// Projects the marginal flat stats from equipment. Champion base AD, damage
/// types, procs and additional multipliers have their own rules.
public struct MayhemStatConversion: Codable, Equatable, Sendable {
    public enum Direction: String, Codable, Sendable { case bonusADToAP, apToBonusAD }
    public let direction: Direction
    public let rate: Double
    public let destinationAmp: Double?
    public init(direction: Direction, rate: Double, destinationAmp: Double?) {
        self.direction = direction
        self.rate = rate
        self.destinationAmp = destinationAmp
    }
    public func project(bonusAD: Double, abilityPower: Double) -> (bonusAD: Double, abilityPower: Double) {
        let multiplier = 1 + (destinationAmp ?? 0)
        switch direction {
        case .bonusADToAP: return (0, (abilityPower + bonusAD * rate) * multiplier)
        case .apToBonusAD: return ((bonusAD + abilityPower * rate) * multiplier, 0)
        }
    }
    public static func active(in context: MayhemContext, catalog: MayhemCatalog) -> Self? {
        guard context.heldSelectionConfirmed else { return nil }
        let conversions = context.heldAugmentIDs.compactMap { catalog.augments[$0] }.filter {
            $0.statConversion != nil || $0.tags.contains(.convertsADToAP) || $0.tags.contains(.convertsAPToAD)
        }
        return conversions.count == 1 ? conversions[0].statConversion : nil
    }
}

/// A direct positive term in one named spell calculation, not total damage,
/// a frequency estimate or a statement about the champion's primary build.
public struct MayhemSpellScaling: Codable, Equatable, Sendable {
    public var ability: String
    public var spellID: String
    public var calculation: String
    public var stat: MayhemScalingStat
    public var coefficient: Double
    public init(ability: String, spellID: String, calculation: String, stat: MayhemScalingStat, coefficient: Double) {
        self.ability = ability; self.spellID = spellID; self.calculation = calculation
        self.stat = stat; self.coefficient = coefficient
    }
}

public struct MayhemBasicAbility: Codable, Equatable, Sendable {
    public let name: String
    public let description: String
    public let baseCooldownSecondsByRank: [Double]?
}

public struct MayhemChampion: Codable, Equatable, Sendable {
    public var key: String
    public var name: String
    public var effect: String
    public var tags: [MechanicTag]
    public var evidence: MechanicEvidence
    public var defenseStats: MayhemDefenseStats? = nil
    public var baseAttackSpeed: Double? = nil
    public var baseAttackRange: Double? = nil
    public var attackSpeedRatio: Double? = nil
    public var spellScalings: [MayhemSpellScaling]? = nil
    /// Damage types and reducible control explicitly marked in the patch's spell tooltips.
    public var spellDamageTypes: [MechanicTag]? = nil
    public var hasReducibleSpellCC: Bool? = nil
    public var basicAbilities: [String: MayhemBasicAbility]? = nil
    /// Data Dragon partype from the same patch as the champion kit.
    public var resourceType: String? = nil
    public var ultimateBaseCooldownSecondsByRank: [Double]? = nil
    /// Versioned source description of the ordered R spell only. Never inferred
    /// from champion class, name, another ability or a whole-kit text summary.
    public var ultimateDescription: String? = nil
    public init(key: String, name: String, effect: String = "", tags: [MechanicTag] = [], evidence: MechanicEvidence = .unknown) {
        self.key = key; self.name = name; self.effect = effect; self.tags = tags; self.evidence = evidence
    }
}

public struct MayhemCatalog: Codable, Equatable, Sendable {
    public var items: [Int: MayhemItem]
    public var augments: [Int: MayhemAugment]
    public var champions: [String: MayhemChampion]
    public var patch: String?
    public var source: String
    public init(items: [Int: MayhemItem] = [:], augments: [Int: MayhemAugment] = [:],
                champions: [String: MayhemChampion] = [:], patch: String? = nil, source: String = "Unverified source") {
        self.items = items; self.augments = augments; self.champions = champions; self.patch = patch; self.source = source
    }
}

struct MayhemOfferAssessment {
    var assessed: Bool
    var score: Int
    var label: String
    var reasons: [String]
    var tradeoffs: [String]
    var triggerBlocked = false
}

public struct MayhemAugmentAdvice: Codable, Equatable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var fitLabel: String
    public var reasons: [String]
    public var tradeoffs: [String]
    public var eligible: Bool
    public var confidence: String
    public var score: Int
    public var mechanicsAssessed: Bool? = nil
    public var triggerBlocked: Bool? = nil
    /// Portion of the local score already attributed to explicit item matches.
    public var ownedItemFitScore: Int? = nil
    /// Generic matches replaced when a specific pair or team assessment exists.
    public var heldFitScore: Int? = nil
    public var compositionFitScore: Int? = nil
    public var intentFitScore: Int? = nil

    public var isLocallyAssessed: Bool {
        // Older saved analyses only carry the original fit labels.
        eligible && (mechanicsAssessed ?? ["Contextual fit", "Possible fit", "No clear preference"].contains(fitLabel))
    }
}

public struct MayhemItemRoute: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var itemIDs: [Int]
    public var title: String
    public var reasons: [String]
    public var tradeoffs: [String]
    public var nextPurchase: String
    public var score: Int
    public var buildConcept: String? = nil
    public var hudReason: String? = nil
    public var nextCoreReason: String? = nil
}

public struct MayhemAnalysis: Codable, Equatable, Sendable {
    public var summary: String
    public var warnings: [String]
    public var augmentAdvice: [MayhemAugmentAdvice]
    public var itemRoutes: [MayhemItemRoute]
    public var confidence: String
}
