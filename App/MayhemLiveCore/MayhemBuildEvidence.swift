import Foundation

/// One read of what the player has actually bought. Used by the picker and
/// reactive purchases only. Never turn a guess into a three-slot opening,
/// change the selected intent, or count the planner's own suggestions.
public struct MayhemBuildEvidence: Equatable, Sendable {
    private typealias Shop = MayhemItemTaxonomy
    private typealias ID = MayhemItemID

    public let declared: MayhemBuildIntent
    public let observed: MayhemBuildIntent
    public let itemCrit: Double
    let critCores: Int
    public let critPayoff: Bool
    public let conversion: MayhemStatConversion.Direction?
    public let onHitCores: Int
    public let committedOnHit: Bool
    public let abilityPower: Double
    public var intent: MayhemBuildIntent { declared == .auto ? observed : declared }
    var needsCritFoundation: Bool { committedOnHit && onHitCores > 0 && itemCrit == 0 && !critPayoff }
    var readyForEdge: Bool { intent == .crit && critCores >= 2 && itemCrit >= 0.25 }

    public init(context: MayhemContext, catalog: MayhemCatalog) {
        declared = context.buildIntent.effective(in: context, catalog: catalog)
        let active = MayhemStatConversion.active(in: context, catalog: catalog)
        conversion = active?.direction
        let gear = context.ownedItemIDs.compactMap { catalog.items[$0] }.filter { !$0.isBoot && $0.occupiesInventorySlot }
        itemCrit = gear.reduce(0) { $0 + Shop.stat($1, "FlatCritChanceMod") }
        critCores = gear.filter {
            $0.isFinishedCore && (Shop.coreCrit.contains($0.purchaseFormID ?? $0.id) || Shop.stat($0, "FlatCritChanceMod") > 0)
        }.count
        abilityPower = gear.reduce(0) { $0 + MayhemBuildPlanner.stats($1, conversion: active).abilityPower }
        let attackItems = gear.filter(\.isFinishedCore).map { $0.purchaseFormID ?? $0.id }.filter(Shop.onHitInvestment.contains)
        onHitCores = attackItems.count
        critPayoff = context.buildIntent == .crit || itemCrit >= 0.25 || critCores > 0 ||
            MayhemAugmentSemantics.hasCritPayoff(context, catalog: catalog)
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let traits = MayhemChampionTraits[key]
        let attacks = traits.has(.attackFighter) || traits.has(.magicOnHit) ||
            catalog.champions[key]?.tags.contains(.marksman) == true
        observed = Self.infer(gear, attacks: attacks, magicDrain: traits.has(.magicDrain))
        // A single AP proc is evidence for the next card on an attacker.
        // Avoid reserving a shop slot on that evidence alone. The planner's
        // own hypothetical second purchase cannot establish commitment.
        committedOnHit = declared == .onHit || (declared == .auto && observed == .onHit &&
            (onHitCores >= 2 || attackItems.contains { !Shop.sharedSpellProcs.contains($0) }))
    }

    private static func infer(_ gear: [MayhemItem], attacks: Bool, magicDrain: Bool) -> MayhemBuildIntent {
        // A signature purchase (3) or two corroborating parts (2 each)
        // establish a direction. Ambiguous stat sticks never break ties.
        var weights: [MayhemBuildIntent: Int] = [:]
        for item in gear {
            let id = item.purchaseFormID ?? item.id
            let finished = item.isFinishedCore
            guard finished || item.totalCost >= 600 else { continue }
            let points = finished ? 3 : 2
            switch id {
            case Shop.supportInvestment: weights[.enchanter, default: 0] += points
            case Shop.tankComponents, Shop.tankAnchors, ID.warmogsArmor:
                weights[.tank, default: 0] += points
            case Shop.coreCrit: weights[.crit, default: 0] += points
            case Shop.onHitInvestment:
                // A spellcaster can buy one AP proc item for a spell rotation.
                let shared = !attacks && Shop.sharedSpellProcs.contains(id)
                weights[.onHit, default: 0] += shared ? 2 : points
            case ID.recurveBow: weights[.onHit, default: 0] += 2
            case Shop.lethality, ID.seryldasGrudge: weights[.lethality, default: 0] += points
            case Shop.damageOverTime: weights[.apBurn, default: 0] += points
            case Shop.burstInvestment: weights[.apBurst, default: 0] += points
            case Shop.drainInvestment: weights[.drain, default: 0] += points
            case Shop.fighterInvestment: weights[.bruiser, default: 0] += points
            default:
                if Shop.stat(item, "FlatCritChanceMod") > 0 {
                    weights[.crit, default: 0] += Shop.critPenetration.contains(id) ? 1 : points
                } else if !finished && id != ID.lastWhisper && item.tags.contains(.armorPenetration) {
                    weights[.lethality, default: 0] += points
                } else if !finished && Shop.stat(item, "PercentAttackSpeedMod") > 0 {
                    weights[.onHit, default: 0] += 1
                } else if finished && Shop.defensiveItem(item) {
                    weights[.tank, default: 0] += 2
                }
            }
        }
        let ids = Set(gear.map { $0.purchaseFormID ?? $0.id })
        if weights[.drain] != nil, ids.contains(ID.spiritVisage) || magicDrain || ids.contains(ID.sunderedSky) {
            weights[.drain, default: 0] += 2
        }
        // A single defensive answer shouldn't erase an otherwise coherent damage path.
        if weights[.tank] == 3 && weights.contains(where: { $0.key != .tank && $0.value >= 3 }) {
            weights[.tank] = 1
        }
        guard let best = weights.values.max(), best >= 3 else { return .auto }
        let winners = weights.filter { $0.value == best }
        guard winners.count == 1, let winner = winners.first else { return .auto }
        return winner.key
    }
}
