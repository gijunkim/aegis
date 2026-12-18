import Foundation
import RiftCore
import MayhemLiveCore

public struct LiveCoachFeedEntry: Equatable, Identifiable, Sendable {
    public init(gameTime: Int, tip: MayhemLiveTip) {
        self.gameTime = gameTime
        self.tip = tip
    }

    public let id = UUID()
    public let gameTime: Int
    public let tip: MayhemLiveTip
}

extension MayhemLiveTip {
    // A fight instruction can outlive a purchase. Retire item advice as
    // soon as the player shops, including replies that arrived mid-buy.
    public func dependsOnInventory(catalog: MayhemCatalog) -> Bool {
        if category == .pivot { return true }
        let text = [headline, tip, focus].joined(separator: " ").lowercased()
        if text.range(of: #"\b(buy|sell|purchase|shop|build|finish|complete|rush|invest|spend|save gold|upgrade|boots)\b"#,
                      options: .regularExpression) != nil { return true }
        return catalog.items.values.contains { $0.name.count >= 5 && text.contains($0.name.lowercased()) }
    }

    /// Recheck the decision both on delivery and while displayed. Ignore ordinary countdown ticks.
    public func remainsRelevant(from prior: MayhemFightClock?, to current: MayhemFightClock?) -> Bool {
        if prior?.order == .shop || current?.order == .shop {
            return prior?.order == current?.order
        }
        switch category {
        case .opening, .pivot: return true
        case .tempo, .fight, .reset:
            return prior?.order == current?.order && prior?.isResetWindow == current?.isResetWindow &&
                prior?.canCut == current?.canCut &&
                (prior?.order != .press || prior?.wave?.isSpawningNow == current?.wave?.isSpawningNow)
        }
    }
}

/// Observe every poll, even during cooldown or another request. Never queue a
/// skipped death for later in the same grey screen.
public struct LiveCoachSchedule {
    public init() {}

    public private(set) var automaticCount = 0
    private var wasDead = false
    private var lastRequest: TimeInterval?

    public mutating func trigger(time: Double, isDead: Bool, uptime: TimeInterval,
                          force: Bool = false) -> MayhemLiveCoachInput.Trigger? {
        let died = isDead && !wasDead
        wasDead = isDead
        guard time.isFinite, uptime.isFinite else { return nil }
        if force { return .manual }
        guard died, time >= 20, automaticCount < 12,
              lastRequest.map({ uptime - $0 >= 45 }) ?? true else { return nil }
        return .death
    }

    public mutating func recordDispatch(_ trigger: MayhemLiveCoachInput.Trigger, uptime: TimeInterval) {
        if trigger == .death { automaticCount += 1 }
        lastRequest = uptime
    }
}

extension MayhemLiveCoachInput {
    // Resolve labels exclusively from the game catalog. Never encode player display strings.
    public static func snapshot(_ sample: MayhemContext, catalog: MayhemCatalog, trigger: Trigger, confirmed: Set<Int>,
                         future: [Int], threats: [String], spike: String?, clock: MayhemFightClock?,
                         bridge: MayhemBridgeState?) -> Self? {
        guard (0...1_000_000).contains(sample.gold), (0...86_400).contains(sample.gameTime) else { return nil }
        func items(_ ids: [Int]) -> [String] { ids.map { catalog.items[$0]?.name ?? "Item \($0)" } }
        func champion(_ key: String, _ level: Int, _ ids: [Int], _ keystone: String?,
                      _ spells: [String], _ augments: [Int]) -> Champion? {
            guard let name = catalog.champions[key]?.name else { return nil }
            var entry = Champion(champion: name, level: level, items: items(ids))
            entry.keystone = keystone.flatMap { MayhemLoadout.keystones.contains($0) ? $0 : nil }
            entry.spells = Array(spells.filter(MayhemLoadout.summonerSpells.contains).prefix(2))
            entry.augments = Set(augments).sorted().prefix(5).compactMap { catalog.augments[$0]?.name }
            return entry
        }
        guard let player = champion(sample.championKey, sample.level, sample.ownedItemIDs, sample.keystone,
                                    sample.summonerSpells ?? [], []) else { return nil }
        var input = Self(trigger: trigger, player: player, gold: Int(sample.gold), gameTime: Int(sample.gameTime))
        if sample.buildIntent != .auto { input.buildIntent = sample.buildIntent }
        input.allies = sample.allies.compactMap { champion($0.championKey, $0.level, $0.items, $0.keystone, $0.summonerSpells, $0.augments) }
        input.enemies = sample.enemies.compactMap { champion($0.championKey, $0.level, $0.items, $0.keystone, $0.summonerSpells, $0.augments) }
        guard input.allies.count == sample.allies.count, input.enemies.count == sample.enemies.count else { return nil }
        input.heldAugments = confirmed.sorted().compactMap { catalog.augments[$0]?.name }
        input.plannedPurchases = items(Array(future.prefix(6)))
        let pressure = MayhemBuildPlanner.pressure(sample, catalog)
        input.threats = threats.filter(pressure.callouts.contains)
        if let spike, MayhemSpikeTracker.signals(sample, catalog: catalog).contains(where: { $0.1 == spike }) {
            input.spike = spike
        }
        if !sample.enemies.isEmpty {
            input.combat.averageEnemyArmor = pressure.averageEnemyArmor.rounded()
            input.combat.frontlineEnemyArmor = pressure.frontlineEnemyArmor.rounded()
            input.combat.averageEnemyMR = pressure.averageEnemyMR.rounded()
            input.combat.frontlineEnemyMR = pressure.frontlineEnemyMR.rounded()
        }
        if let stats = sample.liveStats {
            input.combat.attackDamage = stats.attackDamage
            input.combat.attackSpeed = stats.attackSpeed
            input.combat.abilityPower = stats.abilityPower
            input.combat.abilityHaste = stats.abilityHaste
            input.combat.armor = stats.armor
            input.combat.magicResist = stats.magicResist
            input.combat.maxHealth = stats.maxHealth
            input.combat.critChance = stats.critChance
            input.combat.critDamage = stats.critDamage
            input.combat.armorPenetrationPercent = stats.armorPenetrationPercent
            input.combat.magicPenetrationPercent = stats.magicPenetrationPercent
        }
        if let recent = sample.momentum ?? bridge?.momentum {
            var momentum = Momentum()
            if let key = recent.hotEnemyChampionKey, sample.enemies.contains(where: { $0.championKey == key }),
               let name = catalog.champions[key]?.name {
                momentum.hotEnemyChampion = name
                momentum.hotEnemyRecentKills = recent.hotEnemyRecentKills
            }
            if let ace = recent.lastAceTeam, ["ally", "enemy"].contains(ace),
               let age = recent.secondsSinceLastAce, (0...45).contains(age) {
                momentum.lastAceTeam = ace
                momentum.secondsSinceLastAce = age
            }
            momentum.recentTeamKillDelta = recent.recentTeamKillDelta
            input.momentum = momentum
        }
        if let clock {
            input.playerHealthPercent = clock.healthFraction.map { Int(($0 * 100).rounded()) }
            input.clock.respawns = ([clock.now] + clock.steps).map {
                .init(seconds: $0.second, alliesAlive: $0.us, enemiesAlive: $0.them)
            }
            input.clock.action = clock.macro ?? clock.order.rawValue
            input.clock.deadlineSeconds = clock.deadline > 0 ? clock.deadline : nil
        }
        let wave = clock?.wave ?? MayhemWaveClock(gameTime: sample.gameTime, firstWaveSpawnTime: bridge?.firstWaveSpawnTime, mode: .kiwi)
        input.clock.nextWaveIn = wave.secondsToNextSpawn
        input.clock.spawning = wave.isSpawningNow
        input.clock.cannonNext = wave.nextIsCannon
        input.clock.estimated = wave.estimated
        input.clock.enemyTurretsDown = bridge?.enemyTurretsDown
        input.clock.allyTurretsDown = bridge?.allyTurretsDown
        input.clock.enemyInhibDown = bridge?.enemyInhibDown
        input.clock.allyInhibDown = bridge?.allyInhibDown
        return input
    }
}
