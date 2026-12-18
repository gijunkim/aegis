import Foundation
import CoreFoundation

/// AS and percent movement speed use percentage points (50 means +50%),
/// while ability haste and flat movement speed use their displayed stat units.
public enum MayhemDerivedStat: String, Codable, Sendable {
    case abilityPower, attackSpeedPercent, abilityHaste
    case movementSpeedFlat, movementSpeedPercent, cooldownReductionPercent
}

public struct MayhemStatRule: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case consumeSource, grantFromSource, flatGrant, perObservedStack }
    public var kind: Kind
    public var source: MayhemDerivedStat?
    public var destination: MayhemDerivedStat
    public var rate: Double
    public var sourceKey: String
    public init(kind: Kind, source: MayhemDerivedStat? = nil, destination: MayhemDerivedStat, rate: Double, sourceKey: String) {
        self.kind = kind; self.source = source; self.destination = destination
        self.rate = rate; self.sourceKey = sourceKey
    }
}

public struct MayhemProjectedStats: Codable, Equatable, Sendable {
    public var bonusAD = 0.0
    public var abilityPower = 0.0
    public var attackSpeedPercent = 0.0
    public var abilityHaste = 0.0
    public var movementSpeedFlat = 0.0
    public var movementSpeedPercent = 0.0
    public var cooldownReductionPercent = 0.0
    /// Conditional pre-mitigation damage on an attack, not a granted stat.
    public var attackPhysicalDamageFromAP = 0.0
    public var consumesAttackSpeed = false
    public var appliedAugmentIDs: [Int] = []
    public var unknownStackAugmentIDs: [Int] = []
    public var notes: [String] = []
}

public enum MayhemStatProjection {
    /// Marginal equipment contribution; fixed augment grants and stacks are
    /// excluded here so a six-item route cannot count them six times.
    public static func item(_ item: MayhemItem, context: MayhemContext, catalog: MayhemCatalog) -> MayhemProjectedStats {
        project(items: [item], context: context, catalog: catalog, includeFixed: false)
    }

    /// Known equipment plus fixed/observed augment grants, once. This is not a
    /// replacement for live total stats: champion base and temporary buffs are absent.
    public static func owned(context: MayhemContext, catalog: MayhemCatalog) -> MayhemProjectedStats {
        project(items: context.ownedItemIDs.compactMap { catalog.items[$0] }, context: context, catalog: catalog, includeFixed: true)
    }

    static func activeRules(context: MayhemContext, catalog: MayhemCatalog) -> [(id: Int, name: String, rule: MayhemStatRule)] {
        guard context.heldSelectionConfirmed else { return [] }
        var rules: [(Int, String, MayhemStatRule)] = []
        for id in Set(context.heldAugmentIDs).sorted() {
            guard let augment = catalog.augments[id] else { continue }
            for rule in augment.statRules ?? [] where rule.rate.isFinite && rule.rate > 0 && rule.rate <= 10_000 {
                switch (rule.kind, rule.source, rule.destination) {
                case (.consumeSource, .attackSpeedPercent, .abilityHaste),
                     (.grantFromSource, .abilityPower, .abilityHaste),
                     (.grantFromSource, .abilityHaste, .movementSpeedFlat),
                     (.flatGrant, nil, .cooldownReductionPercent),
                     (.flatGrant, nil, .abilityHaste),
                     (.perObservedStack, nil, .abilityHaste),
                     (.perObservedStack, nil, .movementSpeedPercent): rules.append((id, augment.name, rule))
                default: continue
                }
            }
        }
        return rules
    }

    private static func project(items: [MayhemItem], context: MayhemContext, catalog: MayhemCatalog, includeFixed: Bool) -> MayhemProjectedStats {
        var result = MayhemProjectedStats()
        func stat(_ item: MayhemItem, _ key: String) -> Double {
            guard let value = item.stats[key], value.isFinite, (0...100_000).contains(value) else { return 0 }
            return value
        }
        for item in items {
            result.bonusAD += stat(item, "FlatPhysicalDamageMod")
            result.abilityPower += stat(item, "FlatMagicDamageMod")
            result.attackSpeedPercent += stat(item, "PercentAttackSpeedMod") * 100
            result.abilityHaste += stat(item, "AbilityHaste")
            result.movementSpeedFlat += stat(item, "FlatMovementSpeedMod")
            result.movementSpeedPercent += stat(item, "PercentMovementSpeedMod") * 100
        }
        if let conversion = MayhemStatConversion.active(in: context, catalog: catalog) {
            let converted = conversion.project(bonusAD: result.bonusAD, abilityPower: result.abilityPower)
            result.bonusAD = converted.bonusAD; result.abilityPower = converted.abilityPower
        }
        let rules = activeRules(context: context, catalog: catalog)
        var applied = Set<Int>(), unknown = Set<Int>()
        // Explicit acyclic dependencies only. No general conversion engine or
        // guessed ordering of competing effects is introduced.
        let consumers = rules.filter { $0.rule.kind == .consumeSource }
        if consumers.count == 1, let consumer = consumers.first {
            result.abilityHaste += result.attackSpeedPercent * consumer.rule.rate
            result.attackSpeedPercent = 0; result.consumesAttackSpeed = true
            applied.insert(consumer.id)
            result.notes.append("\(consumer.name) consumes the listed equipment AS contribution; on-hit effects remain, but attack frequency is not simulated.")
        } else if consumers.count > 1 {
            result.notes.append("Competing AS consumers are unresolved; no combined conversion is projected.")
        }
        if includeFixed {
            for entry in rules {
                switch entry.rule.kind {
                case .flatGrant:
                    if entry.rule.destination == .cooldownReductionPercent && entry.rule.rate <= 100 { result.cooldownReductionPercent += entry.rule.rate; applied.insert(entry.id) }
                    if entry.rule.destination == .abilityHaste { result.abilityHaste += entry.rule.rate; applied.insert(entry.id) }
                case .perObservedStack:
                    guard let count = context.observedAugmentStacks?[entry.id], (0...10_000).contains(count) else {
                        unknown.insert(entry.id); continue
                    }
                    if entry.rule.destination == .abilityHaste { result.abilityHaste += Double(count) * entry.rule.rate }
                    if entry.rule.destination == .movementSpeedPercent { result.movementSpeedPercent += Double(count) * entry.rule.rate }
                    applied.insert(entry.id)
                default: continue
                }
            }
        }
        for entry in rules where entry.rule.kind == .grantFromSource && entry.rule.source == .abilityPower {
            result.abilityHaste += result.abilityPower * entry.rule.rate; applied.insert(entry.id)
        }
        for entry in rules where entry.rule.kind == .grantFromSource && entry.rule.source == .abilityHaste {
            result.movementSpeedFlat += result.abilityHaste * entry.rule.rate; applied.insert(entry.id)
        }
        if context.heldSelectionConfirmed {
            for id in Set(context.heldAugmentIDs) {
                guard let augment = catalog.augments[id], let ratio = augment.attackAPRatio,
                      ratio.isFinite, ratio > 0, ratio <= 10 else { continue }
                result.attackPhysicalDamageFromAP += result.abilityPower * ratio; applied.insert(id)
                result.notes.append("\(augment.name) adds conditional physical damage on attacks from AP; it grants no AD, does not convert spell damage, and crit/on-hit duplication is not assumed.")
            }
        }
        if rules.contains(where: { $0.rule.kind == .grantFromSource }) {
            result.notes.append("Source-based grants retain their source stat; movement speed is a flat grant before movement-speed modifiers and caps.")
        }
        if applied.count > 1 {
            result.notes.append("Combined values follow the stated stat dependencies; live ordering, other buffs and hidden interactions have not been measured.")
        }
        if !unknown.isEmpty { result.notes.append("Unobserved stack counts are excluded; kills, assists and deaths do not establish current augment stacks.") }
        result.appliedAugmentIDs = applied.sorted(); result.unknownStackAugmentIDs = unknown.sorted()
        if !applied.isEmpty || !rules.isEmpty { result.notes.append("Projection covers listed equipment and, for owned totals, observed grants only. Base champion stats, temporary buffs and final movement speed are not modeled.") }
        if context.heldSelectionConfirmed && context.heldAugmentIDs.contains(where: {
            guard let augment = catalog.augments[$0] else { return true }
            return augment.statConversion == nil && (augment.statRules ?? []).isEmpty && augment.attackAPRatio == nil
        }) && (!applied.isEmpty || !rules.isEmpty) {
            result.notes.append("Other held augments have no structured stat rule here; their additional stats or transformations may be omitted from these partial contributions.")
        }
        return result
    }
}
