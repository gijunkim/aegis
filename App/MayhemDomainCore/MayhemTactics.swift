import Foundation
import MayhemLiveCore
import RiftCore

/// No player identities or raw events survive the live client boundary.
public struct MayhemBridgeState: Equatable, Sendable {
    public init(firstWaveSpawnTime: Double? = nil, enemyTurretsDown: Int = 0, allyTurretsDown: Int = 0,
                enemyInhibDown: Bool = false, allyInhibDown: Bool = false, momentum: MayhemMomentum? = nil) {
        self.firstWaveSpawnTime = firstWaveSpawnTime
        self.enemyTurretsDown = enemyTurretsDown
        self.allyTurretsDown = allyTurretsDown
        self.enemyInhibDown = enemyInhibDown
        self.allyInhibDown = allyInhibDown
        self.momentum = momentum
    }

    public var firstWaveSpawnTime: Double?
    public internal(set) var enemyTurretsDown = 0
    public internal(set) var allyTurretsDown = 0
    public internal(set) var enemyInhibDown = false
    public internal(set) var allyInhibDown = false
    public var momentum: MayhemMomentum?

    public static func read(events: [LiveGameEvent], activeTeam: String?, gameTime: Double) -> Self? {
        guard let team = activeTeam?.uppercased(), ["ORDER", "CHAOS"].contains(team),
              gameTime.isFinite, gameTime >= 0 else { return nil }
        func owner(_ structure: String?) -> String? {
            guard let structure else { return nil }
            let components = structure.uppercased().split { !$0.isLetter && !$0.isNumber }
            let order = components.contains("T1") || components.contains("ORDER") || structure.uppercased().hasPrefix("ORDERTURRET")
            let chaos = components.contains("T2") || components.contains("CHAOS") || structure.uppercased().hasPrefix("CHAOSTURRET")
            guard order != chaos else { return nil }
            return order ? "ORDER" : "CHAOS"
        }
        var result = Self()
        var turrets = Set<String>()
        var inhibs: [String: (time: Double, down: Bool)] = [:]
        for event in events where event.time >= 0 && event.time <= gameTime + 1 {
            switch event.name {
            case "MinionsSpawning" where event.time > 0:
                result.firstWaveSpawnTime = min(result.firstWaveSpawnTime ?? event.time, event.time)
            case "TurretKilled":
                guard let key = event.turretKilled, let side = owner(key),
                      turrets.insert(key.uppercased()).inserted else { continue }
                if side == team { result.allyTurretsDown += 1 } else { result.enemyTurretsDown += 1 }
            case "InhibKilled", "InhibRespawned":
                let key = event.name == "InhibRespawned" ? event.inhibRespawned ?? event.inhibKilled : event.inhibKilled
                guard let side = owner(key), event.time >= (inhibs[side]?.time ?? 0) else { continue }
                inhibs[side] = (event.time, event.name == "InhibKilled")
            default: break
            }
        }
        result.allyInhibDown = inhibs[team]?.down == true
        result.enemyInhibDown = inhibs[team == "ORDER" ? "CHAOS" : "ORDER"]?.down == true
        return result
    }
}

/// Each projection starts at the server anchor, so skipped polls never accumulate error.
/// Two consistent game-clock observations per cell. Partial OCR never shifts
/// a countdown to another pad or clears a previously confirmed deadline.
public struct MayhemRelicClock {
    public init() {}

    private var pending: [Int: (time: Double, deadline: Double)] = [:]
    public private(set) var deadlines: [Int: Double] = [:]

    public mutating func observe(_ scan: HealthRelicScan, at now: Double) {
        guard (0...86_400).contains(now) else { return }
        deadlines = deadlines.filter { $0.value > now }
        guard scan.scoreboardVisible else { pending.removeAll(); return }
        let centers = [0.469, 0.499, 0.529, 0.559]
        var readings: [Int: [Int]] = [:]
        for reading in scan.readings where (1...120).contains(reading.remaining) {
            guard let index = centers.firstIndex(where: { abs($0 - reading.x) < 0.014 }) else { continue }
            readings[index + 1, default: []].append(reading.remaining)
        }
        var next: [Int: (time: Double, deadline: Double)] = [:]
        for (slot, values) in readings where values.count == 1 {
            let deadline = now + Double(values[0])
            if let old = pending[slot], (0.3...3).contains(now - old.time), abs(old.deadline - deadline) <= 1.2 {
                deadlines[slot] = deadline
            }
            next[slot] = (now, deadline)
        }
        pending = next
    }
}

public struct MayhemWaveClock: Equatable, Sendable {
    public enum Mode { case howlingAbyss, kiwi }
    static let waveInterval = 25
    static let spawnStreamDuration = 4
    static let midArrivalSeconds = 16
    static let turretArrivalSeconds = 21
    let waveNumber: Int
    let secondsToNextSpawn: Int
    let secondsSinceLastSpawn: Int?
    let secondsToMid: Int
    let isSpawningNow: Bool
    var spawnCountdown: Int {
        isSpawningNow ? max(0, Self.spawnStreamDuration - (secondsSinceLastSpawn ?? 0)) : secondsToNextSpawn
    }
    let nextIsCannon: Bool
    let relicAlert: String?
    public let relicSeconds: [Int: Int]
    var nextRelic: String? {
        guard let next = relicSeconds.min(by: { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }) else { return nil }
        return "RELIC \(next.key) · \(next.value)s"
    }
    let estimated: Bool
    // Clear the last minion, then wait for the following wave to reach the tower.
    public var waveDenialSeconds: Int { Self.waveInterval - Self.spawnStreamDuration + Self.turretArrivalSeconds }
    public var badge: String {
        let text = isSpawningNow ? "SPAWNING NOW" : "\(nextIsCannon ? "CANNON" : "WAVE") \(secondsToNextSpawn)s"
        return estimated ? "≈" + text : text
    }

    public init(gameTime: Double, firstWaveSpawnTime: Double? = nil, mode: Mode = .howlingAbyss, relicDeadlines: [Int: Double] = [:]) {
        let now = gameTime.isFinite ? min(1_000_000, max(0, gameTime)) : 0
        let anchor = firstWaveSpawnTime.flatMap { (0...1_000_000).contains($0) ? $0 : nil }
        estimated = anchor == nil
        let first = anchor ?? 45
        let interval = Double(Self.waveInterval)
        waveNumber = now < first ? 0 : Int((now - first) / interval) + 1
        let next = first + Double(waveNumber) * interval
        let since = now - (first + Double(waveNumber - 1) * interval)
        secondsToNextSpawn = Int(ceil(next - now))
        secondsToMid = waveNumber > 0 && since <= Double(Self.midArrivalSeconds)
            ? Int(ceil(Double(Self.midArrivalSeconds) - since)) : secondsToNextSpawn + Self.midArrivalSeconds
        secondsSinceLastSpawn = waveNumber == 0 ? nil : Int(max(0, since))
        isSpawningNow = waveNumber > 0 && since <= Double(Self.spawnStreamDuration)
        switch mode {
        case .howlingAbyss:
            nextIsCannon = waveNumber >= 2 && waveNumber.isMultiple(of: 2)
        case .kiwi:
            // Each timed rotation starts with its first array element.
            let transition: Double = abs(first - 50) < 1 ? 645 : 850
            let startIndex = max(0, Int(ceil((transition - first) / interval)))
            if next >= 1500 { nextIsCannon = true }
            else if next >= transition { nextIsCannon = (waveNumber - startIndex) % 2 == 1 }
            else { nextIsCannon = (waveNumber + 1).isMultiple(of: 3) }
        }
        relicSeconds = relicDeadlines.filter { (1...4).contains($0.key) && $0.value > now && $0.value <= now + 121 }
            .mapValues { Int(ceil($0 - now)) }
        relicAlert = relicSeconds.isEmpty && (110...120).contains(now)
            ? (now == 120 ? "Relic up · contest with cover" : "Relic in \(Int(ceil(120 - now)))s · step up 3s early") : nil
    }
}

/// Separate from planner inputs. A respawn tick must never invalidate a route or an in-flight review.
public struct MayhemFightClock: Equatable, Sendable {
    public enum Order: String, Sendable { case press = "PRESS", stall = "STALL", shop = "SHOP", disengage = "DISENGAGE", even = "EVEN" }
    public struct Step: Equatable, Sendable {
        public let second: Int
        public let us: Int
        public let them: Int
        public var score: String { "\(us)v\(them)" }
    }
    public let order: Order
    public let now: Step
    let steps: [Step]
    public let deadline: Int
    public var wave: MayhemWaveClock? = nil
    public var bridge: MayhemBridgeState? = nil
    public var gold: Double = 0
    public let healthFraction: Double?
    public var gate: Gate = .none
    public private(set) var squadHealth = MayhemSquadHealth()
    public private(set) var enemyBars = MayhemEnemyBarSummary()
    private(set) var lifeMask: Int? = nil

    public var visionRequest: MayhemVisionRequest? {
        guard now.us > 0 else { return nil }
        // While dead, all living friendly pips belong to teammates. The
        // dimmed self portrait beside the minimap has no living slot.
        return .init(selfHPFraction: healthFraction, alliesAlive: order == .shop ? now.us : now.us - 1,
                     enemiesAlive: now.them, lifeMask: lifeMask, selfDead: order == .shop)
    }

    public struct AllyPip: Equatable {
        public let fraction: Double
        public let ready: Bool
    }

    public func allyPip(_ index: Int) -> AllyPip? {
        guard squadHealth.confidence == .confirmed, (0..<now.us).contains(index) else { return nil }
        if order != .shop && index == 0 { return healthFraction.map { AllyPip(fraction: $0, ready: false) } }
        let slot = order == .shop ? index : index - 1
        guard squadHealth.allyHPFractions.indices.contains(slot) else { return nil }
        return .init(fraction: squadHealth.allyHPFractions[slot], ready: squadHealth.ready[slot])
    }

    public mutating func applyVision(_ squad: MayhemSquadHealth? = nil, enemies: MayhemEnemyBarSummary? = nil) {
        // The API is always authoritative for self, even while reusing a
        // recent portrait scan between two polls.
        if let squad, squad.allyHPFractions.count == visionRequest?.alliesAlive {
            squadHealth = .init(selfHPFraction: healthFraction, allyHPFractions: squad.allyHPFractions,
                                ready: squad.ready, confidence: squad.confidence)
        } else {
            squadHealth = .init(selfHPFraction: healthFraction)
        }
        if order != .shop, let enemies, let request = visionRequest, enemies.visibleEnemyBars <= request.enemiesAlive {
            enemyBars = enemies
        } else {
            enemyBars = .init()
        }
    }

    public enum Gate: Equatable, Sendable { case none, hold, ready }
    public var firstAlly: Int? { steps.first { $0.us > now.us }?.second }
    /// Parity describes the next team fight. A deep cut can be punished
    /// by a single earlier return, including a simultaneous allied return.
    public var firstDefender: Int? { steps.first { $0.them > now.them }?.second }
    private var safeSeconds: Int { min(deadline, firstDefender ?? deadline) }

    // Count living players, never assumed arrivals. A brief even count before
    // an opposing return is not a green light to take a blind gate.
    public var returnStep: Step? {
        guard order == .shop else { return nil }
        return steps.first { $0.second == deadline }
    }
    var regroupStep: Step? {
        guard let back = returnStep else { return nil }
        func outnumbered(before next: Step) -> Bool {
            steps.contains { $0.second >= next.second && $0.second <= next.second + 4 && $0.us < $0.them }
        }
        guard outnumbered(before: back) else { return nil }
        return steps.first { $0.second > deadline && $0.us >= $0.them && !outnumbered(before: $0) }
    }
    /// Show the count behind the call, even if several opponents return
    /// before the player. Keep four columns at the narrow HUD width.
    public var timeline: [Step] {
        guard let back = returnStep else { return [now] + steps.prefix(3) }
        var points = [back]
        if let regroup = regroupStep {
            points.append(regroup)
            if let dip = steps.first(where: { $0.second > deadline && $0.second < regroup.second && $0.us < $0.them }) {
                points.append(dip)
            }
        }
        for step in steps where points.count < 3 && !points.contains(step) { points.append(step) }
        return [now] + points.sorted { $0.second < $1.second }
    }
    private var protectBase: Bool {
        bridge?.allyInhibDown == true && (order == .press || order == .even)
    }
    public var waveBadge: String? {
        guard let wave else { return nil }
        guard bridge?.allyInhibDown == true || bridge?.enemyInhibDown == true else { return wave.badge }
        let side = bridge?.allyInhibDown == true ? "DEF" : "PUSH"
        let timing = wave.isSpawningNow ? "NOW" : "\(wave.secondsToNextSpawn)s"
        return (wave.estimated ? "≈" : "") + "\(side) · SUPER \(timing)"
    }
    private var aceCall: String? {
        // A missing Ace event must not turn an exposed enemy base into a
        // reset call. Timers prove the opening, never the minion position.
        if order == .press, !protectBase, bridge?.enemyInhibDown == true, now.them == 0, safeSeconds >= 12 {
            return "ESCORT WAVE · CHECK NEXUS"
        }
        guard let momentum = bridge?.momentum, let age = momentum.secondsSinceLastAce,
              (0...45).contains(age) else { return nil }
        // Respect actual returns. An Ace from the previous fight should not
        // encourage a push once opponents have caught up in numbers.
        switch momentum.lastAceTeam {
        case "ally" where order == .press && !protectBase && safeSeconds >= 8:
            return "ACE · ESCORT WAVE & CUT NEXT"
        case "enemy" where now.us < now.them: return "ACE AGAINST · STALL & CLEAR"
        default: return nil
        }
    }
    public var isResetWindow: Bool {
        guard order == .press, !protectBase, aceCall == nil, let wave, wave.waveNumber > 0 else { return false }
        let lowHealthReset = gold >= 1100 && (healthFraction ?? 1) <= 0.40
        return gold >= 1800 || lowHealthReset
    }
    var canCut: Bool {
        guard isResetWindow, let wave else { return false }
        if wave.isSpawningNow { return safeSeconds >= MayhemWaveClock.spawnStreamDuration }
        return (1...9).contains(wave.secondsToNextSpawn) &&
            wave.secondsToNextSpawn + MayhemWaveClock.spawnStreamDuration < safeSeconds
    }
    public var macro: String? {
        if let healthSignal, !canCut || healthSignal.kind != .lowHP { return healthSignal.stamp }
        if let back = returnStep {
            if bridge?.allyInhibDown == true { return "BUY · CLEAR SUPERS AT BASE" }
            if let aceCall { return aceCall }
            if let regroup = regroupStep {
                return "HOLD GATE · \(regroup.score) IN \(regroup.second)s"
            }
            return "BUY · \(back.score) ON RESPAWN"
        }
        if let aceCall { return aceCall }
        guard let wave else { return nil }
        if protectBase { return "CLEAR SUPER MINIONS FIRST" }
        if isResetWindow {
            if wave.isSpawningNow && canCut { return "CLEAR WAVE + RESET NOW" }
            if canCut {
                return "HOLD \(wave.secondsToNextSpawn)s → CUT WAVE & RESET"
            }
            return "SHOVE & RESET"
        }
        switch order {
        case .shop: return "BUY NOW · REGROUP AT HEXGATE"
        case .stall: return "SAFE WAVE-CLEAR · WAIT FOR TANK"
        case .disengage: return "BREAK OFF · CLEAR FROM RANGE"
        case .press:
            if safeSeconds <= 7 { return "DEFENDER IN \(safeSeconds)s · STEP BACK" }
            return (bridge?.enemyTurretsDown ?? 0) > 0 ? "CATCH FIRST CARRY OR CUT WAVE" : "ESCORT WAVE · PRESS TOWER"
        case .even: return wave.relicAlert
        }
    }
    public var guidance: String? {
        if let detail = healthSignal?.detail { return detail }
        if let back = returnStep {
            if bridge?.allyInhibDown == true { return "On respawn, clear supers before taking Hexgate." }
            if let regroup = regroupStep {
                return "\(back.score) at respawn. Wait for \(regroup.score) alive, then regroup before taking Hexgate."
            }
            return "Finish shopping. Check the exit and go with your frontline."
        }
        if aceCall != nil {
            if order == .shop { return "Buy now. Clear the push from safety as teammates return." }
            if order == .press, bridge?.enemyInhibDown == true, now.them == 0, safeSeconds >= 12 {
                return "Check for a wave and an open Nexus. First defender in \(safeSeconds)s."
            }
            return order == .press ? "Escort minions, then clear the next wave before enemy returns."
                : "Protect the tower from range. Wait for teammates to return."
        }
        guard let wave else { return nil }
        if protectBase { return "Clear incoming supers before leaving base. Keep one wave-clear spell ready." }
        if isResetWindow {
            if wave.isSpawningNow && canCut { return "Wipe the spawn now to deny ~\(wave.waveDenialSeconds)s of push." }
            if canCut {
                return "Ease off \(wave.secondsToNextSpawn)s. Clear the spawn on reset to deny ~\(wave.waveDenialSeconds)s."
            }
            if safeSeconds <= 7 { return "Defender in \(safeSeconds)s. Skip the deep cut and spend on the next safe reset." }
            return "Clear the bridge wave and reset only after your team can cover the push."
        }
        switch order {
        case .shop: return "Buy before you return. Let your frontline take the gate first."
        case .stall, .disengage: return "Clear from safety. Carries wait for the tank before taking Hexgate."
        case .press:
            if safeSeconds <= 7 { return "First defender in \(safeSeconds)s. Clear from range and leave the gate." }
            if (bridge?.enemyTurretsDown ?? 0) > 0 { return "Cover Hexgate or take their inner relic and clear the next wave." }
            return "Escort minions to strip tower protection. Save wave-clear for the next spawn."
        case .even: return macro
        }
    }
    public var caption: String {
        switch order {
        case .even: return "Even numbers"
        case .shop:
            if let back = returnStep, aceCall != nil { return "Respawn \(deadline)s · \(back.score)" }
            return "You respawn in \(deadline)s"
        case .press, .stall:
            if let turn = steps.first(where: { $0.second == deadline }), turn.us != turn.them {
                return "\(turn.score) in \(deadline)s"
            }
            return "Even in \(deadline)s"
        case .disengage: return "Edge ends in \(deadline)s"
        }
    }

    public static func read(active: ActivePlayer, roster: [LiveRosterPlayer], wave: MayhemWaveClock? = nil,
                     bridge: MayhemBridgeState? = nil) -> Self? {
        guard let team = ChampionRecognition.team(active: active, roster: roster), roster.count == 10,
              Set(roster.compactMap(\.team)).count == 2, roster.allSatisfy({ $0.team != nil && $0.isDead != nil })
        else { return nil }
        func isSelf(_ p: LiveRosterPlayer) -> Bool {
            if let id = active.riotId, !id.isEmpty { return id == p.riotId }
            return active.summonerName != nil && active.summonerName == p.summonerName
        }
        let allies = roster.filter { $0.team == team }
        guard allies.count == 5, let me = allies.first(where: isSelf) else { return nil }
        // The forecast rounds hostile returns down for safety. The live
        // roster still owns the current pip and portrait until isDead flips.
        let opposingTimers = roster.filter { $0.team != team && $0.isDead == true }.map { player -> Double in
            guard let timer = player.respawnTimer, timer > 0 else { return -1 }
            return max(1, timer)
        }
        var result = project(selfTimer: me.isDead == true ? me.respawnTimer : 0,
                       team: allies.filter { $0.isDead == true }.map { $0.respawnTimer ?? -1 },
                       enemies: opposingTimers,
                       wave: wave, bridge: bridge, gold: active.currentGold, healthFraction: active.healthFraction)
        result?.lifeMask = roster.reduce(0) { ($0 << 1) | ($1.isDead == true ? 1 : 0) }
        return result
    }

    public static func project(selfTimer: Double?, team: [Double], enemies: [Double],
                        wave: MayhemWaveClock? = nil, bridge: MayhemBridgeState? = nil, gold: Double = 0,
                        healthFraction: Double? = nil, squad: MayhemSquadHealth? = nil,
                        enemyBars: MayhemEnemyBarSummary? = nil) -> Self? {
        guard let selfTimer, selfTimer == 0 || team.contains(selfTimer), team.count <= 5, enemies.count <= 5,
              (team + enemies).allSatisfy({ (0...180).contains($0) && $0 > 0 }) else { return nil }
        // Round friendly returns up and hostile returns down. Resolve same-second waves atomically.
        let allies = team.map { Int(ceil($0)) }
        let opponents = enemies.map { Int($0) }
        func step(_ second: Int) -> Step {
            .init(second: second, us: 5 - allies.filter { $0 > second }.count,
                  them: 5 - opponents.filter { $0 > second }.count)
        }
        let now = step(0)
        let steps = Set(allies + opponents).filter { $0 > 0 }.sorted().map(step)
        func clock(_ order: Order, _ deadline: Int) -> Self {
            var result = Self(order: order, now: now, steps: steps, deadline: deadline, wave: wave, bridge: bridge,
                              gold: gold.isFinite ? max(0, gold) : 0,
                              healthFraction: healthFraction.flatMap { (0...1).contains($0) ? $0 : nil })
            result.applyVision(squad, enemies: enemyBars)
            return result
        }
        if selfTimer > 0 {
            return clock(.shop, Int(ceil(selfTimer)))
        }
        if now.us == now.them {
            let even = clock(.even, 0)
            return wave == nil && even.healthSignal == nil ? nil : even
        }
        guard let turn = steps.first(where: { now.us > now.them ? $0.us <= $0.them : $0.us >= $0.them }) else { return nil }
        let order: Order = now.us < now.them ? .stall : turn.second <= 4 ? .disengage : .press
        return clock(order, turn.second)
    }
}

public struct MayhemSpikeTracker {
    public init() {}

    private var seen = Set<String>()
    private var seeded = false
    private var queue: [(key: String, text: String, expires: Double)] = []
    private var showing: (key: String, text: String, until: Double)?

    public mutating func observe(_ c: MayhemContext, catalog: MayhemCatalog) -> String? {
        guard c.gameTime.isFinite, c.enemies.count == 5 else { return nil }
        let time = c.gameTime
        let signals = Self.signals(c, catalog: catalog)
        let active = Set(signals.map(\.0))
        if let showing, !active.contains(showing.key) || time >= showing.until { self.showing = nil }
        queue.removeAll { !active.contains($0.key) || time >= $0.expires }
        for (key, text) in signals where seen.insert(key).inserted {
            if seeded || key == "gw" { queue.append((key, text, time + 24)) }
        }
        seeded = true
        if showing?.key == "gw", queue.contains(where: { $0.key != "gw" }) { showing = nil }
        if showing == nil, !queue.isEmpty {
            let signal = queue.removeFirst()
            showing = (signal.key, signal.text, time + 8)
        }
        return showing?.text
    }

    static func signals(_ c: MayhemContext, catalog: MayhemCatalog) -> [(String, String)] {
        var signals: [(String, String)] = []
        for enemy in c.enemies.sorted(by: { $0.championKey < $1.championKey }) where enemy.isDead != true {
            let key = enemy.championKey
            guard let name = catalog.champions[key]?.name else { continue }
            if enemy.level >= 16, let call = MayhemChampionTraits[key].level16Call {
                signals.append(("\(key)-16", "\(name) Lv 16 · \(call)"))
            }
            for (id, action) in [(MayhemItemID.rabadonsDeathcap, "Deathcap · Dodge poke"), (MayhemItemID.infinityEdge, "IE · Peel carries")] where enemy.items.contains(id) {
                signals.append(("\(key)-\(id)", "\(name) · \(action)"))
            }
        }
        let wounds = MayhemItemTaxonomy.allWounds.ids
        let healers = c.enemies.filter { MayhemBuildPlanner.hasCombatSustain($0, catalog: catalog) }.count
        if c.allies.count == 4 && healers >= 2 && wounds.isDisjoint(with: c.ownedItemIDs + c.allies.flatMap(\.items)) {
            signals.append(("gw", "\(healers) sustain · 0 team GW"))
        }
        return signals
    }
}

/// A stamp and its timing always come from the same decision. Keep full
/// wave, tower, relic and respawn explanations in the expanded timeline.
public struct MayhemClockSignal: Equatable, Sendable {
    public enum Urgency: Equatable, Sendable { case emerald, amber, crimson }
    public enum Kind: Equatable, Sendable {
        case go, push, cutNow, cutSoon, holdGate, takeGate, reset, stall, back, supers, shop, even, wave, relic
        case teamLow, lowHP, cleanup, ults
    }
    public let kind: Kind
    public let urgency: Urgency
    public let stamp: String
    public let seconds: Int?
    public internal(set) var detail: String? = nil

    init(_ kind: Kind, _ urgency: Urgency, _ stamp: String, _ seconds: Int? = nil, detail: String? = nil) {
        self.kind = kind
        self.urgency = urgency
        self.stamp = stamp
        self.seconds = seconds.flatMap { $0 > 0 ? $0 : nil }
        self.detail = detail
    }
}

extension MayhemFightClock {
    /// Safety calls take priority. An advantage from vision requires a
    /// complete, healthy allied sample and a credible window to act in.
    fileprivate var healthSignal: MayhemClockSignal? {
        // Macro, guidance, audio and the stamp must agree about an end window.
        guard (order == .press || order == .even), !protectBase, aceCall == nil else { return nil }
        let observed = squadHealth.confidence == .confirmed
        let low = squadHealth.allyLowCount >= 3 || (squadHealth.average ?? 1) < 0.38
        if observed, now.us >= 4, low, enemyBars.lowHealthEnemies == 0, now.them >= 3 {
            return .init(.teamLow, .crimson, "BACK · TEAM LOW",
                         detail: "Several allies are hurt. Clear from range and wait for healing before engaging.")
        }
        if let hp = healthFraction, hp <= 0.40, gold >= 1100 {
            let detail = "\(Int(hp * 100))% HP with \(Int(min(999_999, gold)))g. Leave the fight and spend when the wave is covered."
            return .init(.lowHP, .crimson, "LOW HP · RESET", detail: detail)
        }
        guard observed, (healthFraction ?? 0) >= 0.50, (squadHealth.average ?? 0) >= 0.60,
              squadHealth.allyLowCount == 0, now.them > 0, !isResetWindow,
              order != .press || safeSeconds > 7 else { return nil }
        let limit = order == .press ? safeSeconds : steps.first?.second
        guard (firstDefender ?? 180) > 4 else { return nil }
        if enemyBars.confidence == .confirmed, enemyBars.lowHealthEnemies >= 2 {
            return .init(.cleanup, .emerald, "CLEANUP · \(enemyBars.lowHealthEnemies) LOW", limit,
                         detail: "At least \(enemyBars.lowHealthEnemies) visible enemies are below 35%. Finish reachable targets together.")
        }
        if squadHealth.allyUltsReady >= 2, order == .press || bridge?.enemyInhibDown == true {
            return .init(.ults, .emerald, "GO · ULTS UP", limit,
                         detail: "\(squadHealth.allyUltsReady) allied ultimates are ready. Follow the frontline and layer crowd control.")
        }
        return nil
    }

    public var signal: MayhemClockSignal {
        let next = steps.first?.second
        if order == .shop {
            let note = bridge?.allyInhibDown == true ? guidance : nil
            if let regroup = regroupStep { return .init(.holdGate, .amber, "HOLD GATE", regroup.second, detail: note) }
            return .init(.shop, .amber, "BUY NOW", deadline, detail: note)
        }
        if bridge?.allyInhibDown == true {
            return .init(.supers, .crimson, "CLEAR SUPERS", wave?.spawnCountdown)
        }
        if gate == .hold, now.us < now.them { return .init(.holdGate, .amber, "HOLD GATE", deadline) }
        if order == .stall {
            if now.them - now.us == 1, deadline <= 5 { return .init(.stall, .amber, "STALL", deadline) }
            return .init(.back, .crimson, "BACK · \(now.score)", deadline)
        }
        if order == .disengage { return .init(.back, .crimson, "BACK · \(now.score)", safeSeconds) }
        if order == .press, aceCall != nil { return .init(.push, .emerald, "PUSH", safeSeconds) }
        if let healthSignal { return healthSignal }
        if canCut, let wave {
            if wave.isSpawningNow {
                let remaining = wave.spawnCountdown
                if remaining > 0 { return .init(.cutNow, .emerald, "CUT WAVE NOW", remaining) }
            } else {
                return .init(.cutSoon, .amber, "CUT IN", wave.secondsToNextSpawn)
            }
        }
        if isResetWindow {
            let amount = String(format: "%.1fk", min(999_999, gold) / 1000)
            return .init(.reset, .amber, "RESET · \(amount)", safeSeconds)
        }
        if order == .press {
            if safeSeconds <= 7 { return .init(.back, .crimson, "BACK · \(now.score)", safeSeconds) }
            return .init(.go, .emerald, "GO \(now.score)", safeSeconds)
        }
        if gate == .ready, now.us == 5, now.them == 5 {
            return .init(.takeGate, .emerald, "TAKE GATE", detail: "Five alive on each side. Check the exit and take the gate with your frontline.")
        }
        if let wave {
            if let relic = wave.relicSeconds.min(by: { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }),
               relic.value <= 10 { return .init(.relic, .amber, "RELIC \(relic.key)", relic.value) }
            if wave.isSpawningNow { return .init(.wave, .amber, "WAVE NOW", wave.spawnCountdown) }
            let label = wave.nextIsCannon ? "CANNON" : "WAVE"
            return .init(.wave, .amber, (wave.estimated ? "≈" : "") + label, wave.secondsToNextSpawn)
        }
        return .init(.even, .amber, "HOLD · \(now.score)", next)
    }
}

/// Carry the observed window length across polls. Reading the monotonic clock
/// only animates a bar. It never projects a death, a respawn or a new action.
public struct MayhemClockWindow: Equatable, Sendable {
    private let kind: MayhemClockSignal.Kind
    private let remaining: Int
    private let duration: Int
    private let observed: TimeInterval
    public init?(_ signal: MayhemClockSignal, previous: Self?, uptime: TimeInterval) {
        guard let seconds = signal.seconds, seconds > 0, uptime.isFinite else { return nil }
        kind = signal.kind
        remaining = seconds
        if let previous, previous.kind == signal.kind, seconds <= previous.remaining,
           uptime >= previous.observed, uptime - previous.observed <= 3 {
            duration = previous.duration
            observed = seconds == previous.remaining ? previous.observed : uptime
        } else {
            duration = seconds
            observed = uptime
        }
    }
    public func fraction(at uptime: TimeInterval) -> Double {
        min(1, max(0, (Double(remaining) - max(0, uptime - observed)) / Double(duration)))
    }
}

public struct MayhemGateTracker {
    public init() {}

    private var respawn: Double?
    private var ready: Double?
    private var died = false

    public mutating func update(clock: MayhemFightClock?, time: Double) -> MayhemFightClock.Gate {
        guard let clock, time.isFinite else { self = .init(); return .none }
        if clock.order == .shop {
            died = true
            respawn = nil
            ready = nil
            return .none
        }
        if died { respawn = time; died = false }
        guard let respawn, (0...12).contains(time - respawn) else { return .none }
        if clock.now.us < clock.now.them { return .hold }
        if clock.now.us == 5 && clock.now.them == 5 {
            if ready == nil { ready = time }
            if let ready, (0..<3).contains(time - ready) { return .ready }
        }
        return .none
    }
}

public struct MayhemClockAudioGate {
    public init() {}

    private var previous: MayhemClockSignal.Kind?
    private var lastPlayed: TimeInterval?
    public mutating func transition(to kind: MayhemClockSignal.Kind?, uptime: TimeInterval,
                             enabled: Bool, live: Bool) -> String? {
        defer { previous = kind }
        guard enabled, live, uptime.isFinite, let kind, let previous, previous != kind,
              lastPlayed.map({ uptime - $0 >= 20 }) ?? true else { return nil }
        let sound: String
        switch kind {
        case .cutNow: sound = "Pop"
        case .takeGate: sound = "Glass"
        case .reset: sound = "Tink"
        case .teamLow: sound = "Basso"
        default: return nil
        }
        lastPlayed = uptime
        return sound
    }
}
