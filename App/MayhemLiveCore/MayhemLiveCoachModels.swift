import Foundation

/// An allowlist of game facts. No live-client objects, account fields or free-form prompts.
public struct MayhemLiveCoachInput: Encodable, Sendable {
    public enum Trigger: String, Encodable, Sendable { case opening, pivot, tempo, reset, death, manual }
    public struct Champion: Encodable, Sendable {
        public let champion: String
        public let level: Int
        public let items: [String]
        public var augments: [String] = []
        public var keystone: String?
        public var spells: [String] = []
        public init(champion: String, level: Int, items: [String]) {
            self.champion = champion
            self.level = level
            self.items = items
        }
    }
    public struct Combat: Encodable, Sendable {
        public var attackDamage, attackSpeed, abilityPower, abilityHaste: Double?
        public var armor, magicResist, maxHealth, critChance, critDamage: Double?
        public var armorPenetrationPercent, magicPenetrationPercent: Double?
        public var averageEnemyArmor, frontlineEnemyArmor, averageEnemyMR, frontlineEnemyMR: Double?
        public init() {}
    }

    public struct Momentum: Encodable, Sendable {
        public var hotEnemyChampion: String?
        public var hotEnemyRecentKills = 0
        public var lastAceTeam: String?
        public var secondsSinceLastAce: Int?
        public var recentTeamKillDelta = 0
        public init() {}
    }

    public struct Clock: Encodable, Sendable {
        public struct Step: Encodable, Sendable {
            public let seconds: Int
            public let alliesAlive: Int
            public let enemiesAlive: Int
            public init(seconds: Int, alliesAlive: Int, enemiesAlive: Int) {
                self.seconds = seconds
                self.alliesAlive = alliesAlive
                self.enemiesAlive = enemiesAlive
            }
        }
        public var respawns: [Step] = []
        public var action: String?
        public var deadlineSeconds: Int?
        public var nextWaveIn: Int?
        public var spawning: Bool?
        public var cannonNext: Bool?
        public var estimated: Bool?
        public var enemyTurretsDown: Int?
        public var allyTurretsDown: Int?
        public var enemyInhibDown: Bool?
        public var allyInhibDown: Bool?
        public init() {}
    }

    public let trigger: Trigger
    public let player: Champion
    public let gold: Int
    public let gameTime: Int
    public var buildIntent: MayhemBuildIntent?
    public var playerHealthPercent: Int?
    public var allies: [Champion] = []
    public var enemies: [Champion] = []
    public var heldAugments: [String] = []
    public var plannedPurchases: [String] = []
    public var threats: [String] = []
    public var spike: String?
    public var clock = Clock()
    public var combat = Combat()
    public var momentum: Momentum?
    public init(trigger: Trigger, player: Champion, gold: Int, gameTime: Int) {
        self.trigger = trigger
        self.player = player
        self.gold = gold
        self.gameTime = gameTime
    }
}

public struct MayhemLiveTip: Codable, Equatable, Sendable {
    public enum Category: String, Codable, CaseIterable, Sendable { case opening, tempo, pivot, fight, reset }
    public enum Urgency: String, Codable, CaseIterable, Sendable { case info, action, alert }
    public let category: Category
    public let urgency: Urgency
    public let headline: String
    public let tip: String
    public let focus: String
    public init(category: Category, urgency: Urgency, headline: String, tip: String, focus: String) {
        self.category = category
        self.urgency = urgency
        self.headline = headline
        self.tip = tip
        self.focus = focus
    }
}
