import Foundation

/// Roster priorities, never positions or estimates of an individual enemy's HP.
/// Only an explicit alive flag can put a portrait on screen.
public enum MayhemTargetPriority {
    public enum Role: Equatable, Sendable { case dive, backline, tank, enchanter }
    public enum Call: String, Equatable, Sendable {
        case focus = "FOCUS", watch = "WATCH", peel = "PEEL", lock = "LOCK"
    }
    public struct Target: Equatable, Sendable, Identifiable {
        public let championKey: String
        public let name: String
        public let reason: String
        public let score: Int
        public let danger: Int
        public let dives: Bool
        public let hot: Bool
        public var id: String { championKey }
    }
    public struct Mark: Equatable, Sendable, Identifiable {
        public let call: Call
        public let target: Target
        public var id: String { target.id }
    }
    public struct Selection: Equatable, Sendable {
        public let role: Role
        public let ranked: [Target]
        public let marks: [Mark]
        public let allDown: Bool
        public var visible: Bool { allDown || !marks.isEmpty }
    }

    public static func role(for context: MayhemContext, catalog: MayhemCatalog) -> Role {
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let kit = catalog.champions[key]
        let primary = kit?.tags.first
        let ranged = kit?.tags.contains(.marksman) == true || (kit?.baseAttackRange ?? 0) >= 400
        switch context.buildIntent {
        case .tank: return .tank
        case .enchanter: return .enchanter
        case .apBurst, .apBurn, .bruiser, .lethality, .onHit, .crit, .drain:
            // Threatening a dive takes more than burst damage. Handle stance
            // changes and gap closers before using range or source-class fallbacks.
            if MayhemChampionTraits[key].has(.backlineWithDamageIntent) { return .backline }
            if primary == .assassin || MayhemChampionTraits[key].has(.meleeMarksman) ||
                (MayhemChampionTraits[key].has(.diver) && primary != .marksman) { return .dive }
            if ranged { return .backline }
            if let range = kit?.baseAttackRange, (50...250).contains(range) { return .dive }
            if primary == .fighter || primary == .tank { return .dive }
            return .backline
        case .auto: break
        }
        if primary == .tank { return .tank }
        if MayhemChampionTraits[key].has(.backlineByDefault) { return .backline }
        if MayhemChampionTraits[key].has(.protector) { return .enchanter }
        if primary == .assassin || primary == .fighter || (MayhemChampionTraits[key].has(.diver) && primary != .marksman) { return .dive }
        if primary == .support && kit?.tags.contains(.tank) == true { return .tank }
        return .backline
    }

    public static func rank(context: MayhemContext, catalog: MayhemCatalog) -> Selection {
        let role = role(for: context, catalog: catalog)
        let enemies = context.enemies
        let keys = enemies.map { MayhemCatalogDecoder.normalizeChampionKey($0.championKey) }
        guard enemies.count <= 5, Set(keys).count == enemies.count, !keys.contains("") else {
            return .init(role: role, ranked: [], marks: [], allDown: false)
        }
        let allDown = enemies.count == 5 && enemies.allSatisfy { $0.isDead == true }
        let ranked = enemies.indices.compactMap { index -> Target? in
            let player = enemies[index]
            guard player.isDead == false, let kit = catalog.champions[keys[index]] else { return nil }
            return score(player, key: keys[index], kit: kit, role: role, context: context, catalog: catalog)
        }.sorted { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
        guard let first = ranked.first else { return .init(role: role, ranked: [], marks: [], allDown: allDown) }
        let threats = ranked.sorted { $0.danger == $1.danger ? $0.id < $1.id : $0.danger > $1.danger }
        let diver = threats.first(where: \.dives)
        var marks: [Mark] = []
        if role == .tank || role == .enchanter, let diver {
            marks.append(.init(call: role == .tank ? .lock : .peel, target: diver))
            if first.id != diver.id { marks.append(.init(call: .focus, target: first)) }
        } else {
            marks.append(.init(call: .focus, target: first))
            let watch = diver ?? threats.first
            if role != .dive, let watch, watch.id != first.id {
                marks.append(.init(call: .watch, target: watch))
            }
        }
        return .init(role: role, ranked: ranked, marks: marks, allDown: false)
    }

    private static func score(_ player: MayhemPlayer, key: String, kit: MayhemChampion, role: Role,
                              context: MayhemContext, catalog: MayhemCatalog) -> Target {
        let tags = Set(kit.tags)
        let finished = player.items.prefix(6).compactMap { catalog.items[$0] }.filter(\.establishesRole)
        let armor = finished.filter(MayhemItemTaxonomy.defensiveItem).count
        let supportItems = finished.filter(MayhemItemTaxonomy.isEnchanterSupportItem).count
        let offense = max(0, finished.count - armor - supportItems)
        let protector = MayhemChampionTraits[key].has(.protector) || supportItems > 0
        let shields = tags.contains(.shielding) || finished.contains { $0.tags.contains(.shielding) }
        let heals = tags.contains(.healing) || finished.contains { $0.tags.contains(.healing) }
        // A shield specialist's situational heal contributes to team-wide
        // Wounds pressure. It does not make the same protector a second threat.
        let situational = MayhemChampionTraits[key].sustain == .conditional && MayhemChampionTraits[key].has(.allyShields)
        let sustain = situational ? MayhemBuildPlanner.hasCombatHealingItem(player, catalog: catalog) :
            MayhemBuildPlanner.hasCombatSustain(player, catalog: catalog)
        let tank = kit.tags.first == .tank || armor >= 2
        let reaction = MayhemEnemyAugmentReaction(player, catalog: catalog)
        let effects = reaction.signals
        let marksmage = MayhemAugmentSemantics.contains(MayhemAugmentID.marksmage, in: player.augments,
                                                        catalog: catalog, allowMissing: true)
        let dives = MayhemChampionTraits[key].has(.diver) || kit.tags.first == .assassin || effects.contains(.dive)
        let ranged = tags.contains(.marksman) || tags.contains(.mage)
        let hot = context.momentum?.hotEnemyChampionKey == key && (context.momentum?.hotEnemyRecentKills ?? 0) >= 3
        let streak = min(8, max(0, player.killStreak ?? 0))
        let spike = player.level >= 16 && MayhemChampionTraits[key].level16Call != nil
        let kills = min(30, max(0, player.kills ?? 0))
        let deaths = min(30, max(0, player.deaths ?? 0))
        let assists = min(40, max(0, player.assists ?? 0))
        let level = min(30, max(1, player.level)) - min(30, max(1, context.level))

        // Limit correlated evidence. Recent kills, total kills and a possible
        // shutdown should never outweigh a complete defensive build by themselves.
        var threat = min(28, max(0, kills * 2 - deaths + assists / 3))
        threat += max(hot ? 13 : 0, streak >= 3 ? streak * 3 : 0)
        threat += max(-6, min(8, level * 2)) + (spike ? 10 : 0)
        threat += offense * 6 + (offense >= 3 ? 5 : 0)
        threat += MayhemChampionTraits[key].has(.hypercarry) ? 12 : (ranged ? 8 : 0)
        threat += (protector ? 14 : 0) + min(6, supportItems * 3)
        threat += effects.contains(.sustain) ? 8 : (sustain || heals ? 3 : 0)
        threat += effects.contains(.shield) || shields ? 6 : 0
        threat += effects.contains(.attacks) || marksmage ? 10 : 0
        threat += effects.contains(.burst) ? 11 : (effects.contains(.critical) ? 6 : 0)
        let defenses = effects.intersection([.health, .armor, .magicResist]).count
        let durability = (tank ? 24 : 0) + armor * 10 + defenses * 10 + (effects.contains(.shield) ? 5 : 0)
        let danger = threat + (dives ? 26 : 0) + (effects.contains(.dive) ? 9 : 0) - armor * 3
        var priority = threat - durability
        switch role {
        case .dive: priority += (ranged || protector) && !tank ? 22 : 0
        case .backline: priority += dives && !tank ? 7 : 0
        case .tank, .enchanter: break // Dive pressure already determines the separate lock/peel portrait.
        }

        let reason: String
        if let alert = reaction.alert {
            switch MayhemAugmentSemantics.resolve(name: alert.name, matching: .exact) {
            case .weeWooWeeWoo: reason = "Team healing"
            case .courageOfTheColossus: reason = "CC shield"
            case .jeweledGauntlet: reason = "Jeweled"
            case .etherealWeapon: reason = "Ethereal"
            case .windspeakersBlessing: reason = "Windspeaker"
            case .dawnbringersResolve: reason = "Dawnbringer"
            case .steadfasterPresence: reason = "Resist spike"
            case .enchantingButterflies: reason = "Ally shields"
            case .restlessRestoration: reason = "Sustain"
            case .lightningStrikes: reason = "Fast attacks"
            case .warlockJuicebox: reason = "Sustain"
            case .symphonyOfWar: reason = "Attack spike"
            default: reason = String(alert.name.split(separator: " ").prefix(3).joined(separator: " "))
            }
        } else if marksmage { reason = MayhemAugmentEffect.marksmage.rawValue }
        else if spike { reason = "Lv16 spike" }
        else if streak >= 3 { reason = "\(streak) streak" }
        else if hot { reason = "Hot streak" }
        else if finished.count >= 3 { reason = "\(finished.count) items" }
        else if kills >= 5, let d = player.deaths { reason = "\(kills)/\(min(1000, max(0, d)))" }
        else if MayhemChampionTraits[key].has(.allyHeals) { reason = "Healer" }
        else if protector { reason = "Protection" }
        else if dives { reason = "Dive threat" }
        else if tank { reason = "Frontline" }
        else if tags.contains(.marksman) { reason = "Carry" }
        else if tags.contains(.mage) { reason = "Spell damage" }
        else { reason = "Lv \(min(30, max(1, player.level)))" }
        return Target(championKey: key, name: kit.name, reason: reason, score: priority, danger: danger, dives: dives, hot: hot || streak >= 3)
    }
}
