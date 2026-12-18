/// A stack-preserving reset competes for a slot only after the frontline
/// can survive a fight. The HUD and the planner use the same readiness test.
public struct MayhemStackProtection: Sendable {
    private typealias Shop = MayhemItemTaxonomy
    private typealias ID = MayhemItemID

    public enum Readiness: Sendable {
        case building, active

        var bonus: Double { self == .active ? 62 : 46 }
        var cue: String {
            switch self {
            case .active: return "Reset between fights to protect \(MayhemAugmentEffect.tankEngine.rawValue) stacks."
            case .building: return "Reach 2,000 bonus HP to reset and protect \(MayhemAugmentEffect.tankEngine.rawValue) stacks."
            }
        }
    }

    private let tank: Bool
    private let needsMR: Bool
    private let warmogsHealth: Double
    private let multiplier: Double
    private let baseHealth: Double

    public init?(context: MayhemContext, catalog: MayhemCatalog, profile: MayhemBuildPlanner.Profile,
                 needsMR: Bool) {
        guard context.heldSelectionConfirmed,
              MayhemAugmentSemantics.contains(MayhemAugmentID.tankEngine, in: context.heldAugmentIDs,
                                             catalog: catalog, allowMissing: true) else { return nil }
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let traits = MayhemChampionTraits[key]
        tank = profile.tank || profile.intent == .tank
        guard tank || traits.has(.frontline) || traits.has(.frontlineFighter) else { return nil }
        self.needsMR = needsMR
        warmogsHealth = catalog.items[ID.warmogsArmor].map { Shop.stat($0, "FlatHPPoolMod") } ?? 0
        multiplier = MayhemAugmentSemantics.Marginal.healthMultiplier([.tankEngine], stacks: context.observedAugmentStacks)
        let stats = catalog.champions[key]?.defenseStats
        baseHealth = (stats?.health ?? 0) + (stats?.healthGrowth ?? 0) * MayhemDefenseStats.growth(at: context.level)
    }

    public func readiness(gear: [MayhemItem]) -> Readiness? {
        let cores = gear.filter(\.isFinishedCore)
        guard !cores.isEmpty, !gear.contains(where: { $0.id == ID.tearOfTheGoddess || $0.id == ID.warmogsArmor }),
              !needsMR || cores.contains(where: { Shop.stat($0, "FlatSpellBlockMod") >= 30 }) else { return nil }
        let health = cores.reduce(0.0) { $0 + Shop.stat($1, "FlatHPPoolMod") }
        guard tank || health >= 300 else { return nil }
        // Only permanent, observed stacks. Count each recipe once and omit
        // any uncertain mana conversion, temporary buffs or future kills.
        let itemHealth = (health + warmogsHealth) * Shop.warmogsItemHealthMultiplier
        let bonusHP = itemHealth * multiplier + baseHealth * (multiplier - 1)
        if bonusHP >= Shop.warmogsHeartThreshold { return .active }
        let anchor = cores.contains { item in
            Shop.tankAnchors.contains(item.purchaseFormID ?? item.id) ||
                max(Shop.stat(item, "FlatArmorMod"), Shop.stat(item, "FlatSpellBlockMod")) >= 30
        }
        return anchor ? .building : nil
    }

    /// Preserve an outstanding mana recipe and a minimum layer of resists
    /// even when a generic stacking opener would otherwise take the slot.
    func anchors(inventory: [Int], hasMR: Bool, legal: [MayhemBuildPlanner.Candidate]) -> Set<Int> {
        guard tank, !inventory.contains(ID.warmogsArmor) else { return [] }
        if needsMR && !hasMR {
            let resist = legal.filter { candidate in
                Shop.tankAnchors.contains(candidate.item.id) && Shop.stat(candidate.item, "FlatSpellBlockMod") >= 40
            }
            if !resist.isEmpty { return Set(resist.map { $0.item.id }) }
        }
        if inventory.contains(ID.tearOfTheGoddess), legal.contains(where: { $0.item.id == ID.wintersApproach }) {
            return [ID.wintersApproach]
        }
        return []
    }
}
