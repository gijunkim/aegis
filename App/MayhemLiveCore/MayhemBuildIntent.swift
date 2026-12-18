import Foundation

/// Stable wire values. The declaration belongs to a single draft/match.
public enum MayhemBuildIntent: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case auto, tank, bruiser, onHit = "on_hit", apBurn = "ap_burn", apBurst = "ap_burst"
    case crit, lethality, enchanter, drain

    public var title: String {
        switch self {
        case .onHit: return "On-Hit"
        case .apBurn: return "AP Burn"
        case .apBurst: return "AP Burst"
        default: return rawValue.capitalized
        }
    }

    public static func availableIntents(for champion: String, catalog: MayhemCatalog, routes: [[Int]] = []) -> [Self] {
        let key = MayhemCatalogDecoder.normalizeChampionKey(champion)
        if let options = MayhemChampionTraits[key].intents { return [.auto] + options }
        guard let kit = catalog.champions[key] else { return [.auto] }
        let tags = kit.tags
        let ratios = kit.spellScalings ?? []
        let ap = Set(ratios.filter { $0.stat == .abilityPower }.map(\.ability)).count >= 2
        let ad = ratios.contains { $0.stat == .bonusAD || $0.stat == .totalAD }
        // Require a coherent pair in one opening. A situational sixth slot or
        // a single hybrid item cannot establish another role.
        let openings = routes.prefix(50).map { Set($0.prefix(3)) }
        func backed(_ ids: Set<Int>) -> Bool { openings.contains { $0.intersection(ids).count >= 2 } }
        let procs = backed(MayhemItemTaxonomy.onHitCore.ids)
        let options: [Self]
        if MayhemChampionTraits[key].has(.critSkirmisher) {
            options = [.crit, .bruiser, .drain]
        } else if MayhemChampionTraits[key].has(.onHitSkirmisher) {
            options = [.onHit, .bruiser, .drain]
        } else if tags.first == .marksman {
            let attacks = procs || MayhemChampionTraits[key].has(.onHitMarksman)
            options = attacks ? [.crit, .onHit] : [.crit, .lethality]
        } else if tags.first == .tank {
            options = tags.contains(.fighter) ? [.tank, .bruiser] : [.tank, .apBurst]
        } else if tags.first == .support {
            options = [.enchanter, .apBurst]
        } else if tags.contains(.mage) && tags.contains(.fighter) {
            options = [.apBurn, .drain, .tank]
        } else if tags.contains(.mage) || (ap && !ad && !tags.contains(.tank)) {
            if procs && ap { options = [.apBurst, .apBurn, .onHit] }
            else { options = backed(MayhemItemTaxonomy.apBurn.ids) ? [.apBurn, .apBurst] : [.apBurst, .apBurn] }
        } else if tags.contains(.tank) {
            options = [.bruiser, .tank]
        } else if tags.contains(.assassin) {
            options = tags.first == .assassin ? [.lethality, .bruiser] : [.bruiser, .lethality]
        } else {
            options = procs ? [.bruiser, .onHit] : [.bruiser, .drain]
        }
        return [.auto] + options
    }

    /// Ordered preferences, never a purchase allowlist. Each step still goes
    /// through the same inventory simulation, conflicts and shop checks.
    func opening(for key: String, mana: Bool) -> [Int] {
        switch self {
        case .auto: return []
        case .tank: return MayhemChampionTraits[key].has(.armorScaling) ? MayhemItemTaxonomy.Opening.armorTank : MayhemItemTaxonomy.Opening.tank
        case .bruiser: return MayhemItemTaxonomy.Opening.bruiser
        case .onHit:
            if MayhemChampionTraits[key].has(.magicOnHit) {
                return MayhemItemTaxonomy.Opening.magicOnHit
            }
            return MayhemItemTaxonomy.Opening.physicalOnHit
        case .apBurn:
            let frontline = MayhemChampionTraits[key].has(.frontlineBurn)
            return (mana && !frontline ? [MayhemItemID.blackfireTorch] : []) + MayhemItemTaxonomy.Opening.burn
        case .apBurst:
            let start = mana ? [MayhemChampionTraits[key].has(.armorScaling) ? MayhemItemID.malignance : MayhemItemID.ludensEcho] : [MayhemItemID.stormsurge]
            return start + MayhemItemTaxonomy.Opening.burst
        case .crit: return MayhemItemTaxonomy.Opening.crit
        case .lethality: return MayhemItemTaxonomy.Opening.lethality
        case .enchanter: return MayhemItemTaxonomy.Opening.enchanter
        case .drain: return MayhemChampionTraits[key].has(.magicDrain) ? MayhemItemTaxonomy.Opening.magicDrain : MayhemItemTaxonomy.Opening.physicalDrain
        }
    }

    /// Keep the declaration for display and logging. Defer to confirmed
    /// conversions and actual investment for all local decisions.
    public func effective(in context: MayhemContext, catalog: MayhemCatalog) -> Self {
        guard self != .auto else { return .auto }
        if context.heldSelectionConfirmed, context.heldAugmentIDs.contains(where: { id in
            guard let card = catalog.augments[id] else { return false }
            return card.statConversion != nil || card.tags.contains(.convertsADToAP) || card.tags.contains(.convertsAPToAD)
                || MayhemAugmentSemantics.hasTrait(.overridesIntent, name: card.name, matching: .caseInsensitive)
        }) { return .auto }
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let cores = context.ownedItemIDs.compactMap { catalog.items[$0] }.filter(\.establishesRole)
        guard cores.count >= 2 else { return self }
        let mismatches = cores.filter { item in
            let ap = MayhemBuildPlanner.stat(item, "FlatMagicDamageMod") > 0
            let ad = MayhemBuildPlanner.stat(item, "FlatPhysicalDamageMod") > 0
            let defense = MayhemItemTaxonomy.defensiveItem(item)
            let support = MayhemItemTaxonomy.isEnchanterSupportItem(item)
            switch self {
            case .tank: return ap || ad
            case .apBurn: return ad || defense || support || MayhemItemTaxonomy.apBurst.contains(item.id)
            case .apBurst: return ad || defense || support || MayhemItemTaxonomy.apBurn.contains(item.id)
            case .enchanter: return !support && (ad || ap || defense)
            case .bruiser: return ap || defense || support || MayhemItemTaxonomy.bruiserConflicts.contains(item.id)
            case .crit: return ap || defense || support || MayhemItemTaxonomy.critConflicts.contains(item.id)
            case .lethality: return ap || defense || support || MayhemItemTaxonomy.lethalityConflicts.contains(item.id)
            case .onHit:
                if MayhemItemTaxonomy.onHitInvestment.contains(item.purchaseFormID ?? item.id) { return false }
                return defense || support || (!item.tags.contains(.onHit) && !MayhemItemTaxonomy.onHitHybrid.contains(item.id)
                && MayhemBuildPlanner.stat(item, "PercentAttackSpeedMod") == 0)
            case .drain: return support || (defense && item.id != MayhemItemID.spiritVisage) || (MayhemChampionTraits[key].has(.magicDrain) ? ad : ap)
            case .auto: return false
            }
        }
        return mismatches.count >= 2 ? .auto : self
    }
}

extension MayhemBuildIntent {
    public func adjustment(for card: MayhemAugment) -> Int {
        MayhemAugmentSemantics.adjustment(for: card, intent: self)
    }

    func weight(for stat: MayhemShardKind) -> Double {
        switch self {
        case .auto: return 1
        case .tank:
            if [.health, .healthAndSize, .armor, .magicResist].contains(stat) { return 1.55 }
            return [.attackDamage, .abilityPower, .attackSpeed, .crit, .critDamage].contains(stat) ? 0.48 : 1
        case .bruiser: return [.attackDamage, .health, .haste].contains(stat) ? 1.3 : 1
        case .onHit: return [.attackSpeed, .attackDamage, .abilityPower].contains(stat) ? 1.4 : 1
        case .apBurn, .apBurst: return [.abilityPower, .magicPen, .haste].contains(stat) ? 1.45 : 1
        case .crit: return [.crit, .critDamage, .attackDamage].contains(stat) ? 1.45 : 1
        case .lethality: return [.lethality, .armorPen, .attackDamage, .haste].contains(stat) ? 1.35 : 1
        case .enchanter: return [.haste, .abilityPower, .healShield].contains(stat) ? 1.45 : 1
        case .drain: return [.omnivamp, .health, .healShield].contains(stat) ? 1.4 : 1
        }
    }
}
