import Foundation

/// Simulate only the net inventory delta when a recipe consumes components.
extension MayhemBuildPlanner {
    static func tags(_ item: MayhemItem) -> Set<MechanicTag> {
        Set(item.tags).union(MayhemCatalogDecoder.inferredTags(from: item.effect))
    }
    static func stat(_ item: MayhemItem, _ key: String) -> Double {
        MayhemItemTaxonomy.stat(item, key)
    }
    static func equippedStat(_ ids: [Int], _ name: String, catalog: MayhemCatalog) -> Double {
        ids.reduce(0.0) { sum, id in
            guard let item = catalog.items[id] else { return sum }
            return sum + stat(item, name)
        }
    }

    /// Live stats include the current inventory. When a route prefix replaces
    /// components, only the net change is available to the suffix planner.
    static func projectedStats(_ context: MayhemContext, inventory: [Int], catalog: MayhemCatalog) -> MayhemLivePlayerStats? {
        guard var stats = context.liveStats else { return nil }
        func delta(_ name: String) -> Double {
            equippedStat(inventory, name, catalog: catalog) - equippedStat(context.ownedItemIDs, name, catalog: catalog)
        }
        if let chance = stats.critChance {
            stats.critChance = min(1, max(0, chance + delta("FlatCritChanceMod")))
        }
        if let speed = stats.attackSpeed {
            let held = MayhemAugmentSemantics.heldEffects(context, catalog)
            let converted = held.contains(.bigShot) ? MayhemAugmentSemantics.Marginal.bigShotConvertedSpeed : 0
            let retained = held.contains(.puristCaster) ? 0.0 : 1 - converted
            let ratio = MayhemStatAnvil.attackSpeedRatio(context: context, catalog: catalog)
            let cap = MayhemStatAnvil.attackSpeedCap(context: context, catalog: catalog)
            stats.attackSpeed = min(cap, max(0, speed + delta("PercentAttackSpeedMod") * ratio * retained))
        }
        return stats
    }

    static func stats(_ item: MayhemItem, conversion: MayhemStatConversion?) -> (bonusAD: Double, abilityPower: Double) {
        let ad = stat(item, "FlatPhysicalDamageMod"), ap = stat(item, "FlatMagicDamageMod")
        return conversion?.project(bonusAD: ad, abilityPower: ap) ?? (ad, ap)
    }
    static func display(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    /// Per-analysis observations reused by the opening guides and both route intents.
    struct PurchaseMarginals {
        private let catalog: MayhemCatalog
        private let synergy: Synergies
        let relativeSpeedAugment: MayhemAugment?
        let critAttackInvestment: Bool
        let observedCrit: Double?
        private let baseCrit: Double
        private let observedSpeed: Double?
        private let ratio: Double
        private let cap: Double
        private let ownedSpeed: Double

        init(context: MayhemContext, catalog: MayhemCatalog, synergy: Synergies) {
            self.catalog = catalog
            self.synergy = synergy
            self.relativeSpeedAugment = synergy.held.first { augment in
                let effect = augment.effect.lowercased().replacingOccurrences(of: "movement speed", with: "move speed")
                return effect.contains("bonus damage per 10 move speed more you have than the target") ||
                    effect.contains("bonus damage per 10 move speed you have more than the target")
            }
            // A second Marksman class on a mage establishes attack delivery, but
            // no preference for investing in attack crit. An AD guide, owned crit
            // weapon or confirmed crit-attack trigger can establish that direction.
            self.critAttackInvestment = synergy.rewardsCriticalAttacks || context.ownedItemIDs.contains { id in
                guard let item = catalog.items[id], item.isFinished, item.occupiesBuildSlot else { return false }
                return !MayhemItemTaxonomy.isPenetrationFinish(item) && stat(item, "FlatCritChanceMod") > 0 &&
                    (stat(item, "FlatPhysicalDamageMod") > 0 || stat(item, "PercentAttackSpeedMod") > 0)
            }
            // Live stats already include equipped components and prior anvils. Apply
            // only the inventory delta as each simulated recipe consumes components.
            self.observedCrit = context.liveStats?.critChance
            self.baseCrit = observedCrit.map { $0 - equippedStat(context.ownedItemIDs, "FlatCritChanceMod", catalog: catalog) } ?? synergy.criticalChance
            self.observedSpeed = context.liveStats?.attackSpeed
            self.ratio = MayhemStatAnvil.attackSpeedRatio(context: context, catalog: catalog)
            self.cap = MayhemStatAnvil.attackSpeedCap(context: context, catalog: catalog)
            self.ownedSpeed = equippedStat(context.ownedItemIDs, "PercentAttackSpeedMod", catalog: catalog)
        }

        // A bounded relative priority, not an estimate of either champion's combat speed or damage.
        private func speedFit(_ item: MayhemItem) -> Double {
            let projected = synergy.projectedItems[item.id]
            let flat = projected?.movementSpeedFlat ?? stat(item, "FlatMovementSpeedMod")
            let percent = projected?.movementSpeedPercent ?? (100 * stat(item, "PercentMovementSpeedMod"))
            return flat / 10 + percent * 0.3
        }
        func speedGain(_ item: MayhemItem, inventory: [Int]) -> Double {
            guard relativeSpeedAugment != nil else { return 0 }
            let remaining = MayhemCoachEngine.remainingInventory(afterBuilding: item, owned: inventory, catalog: catalog)
            func total(_ ids: [Int]) -> Double { ids.compactMap { catalog.items[$0] }.reduce(0) { $0 + speedFit($1) } }
            return max(-6, min(6, speedFit(item) - (total(inventory) - total(remaining))))
        }

        func favorsAttackCrit(_ profile: Profile) -> Bool {
            profile.attacks && profile.ad > 0.5 && (profile.ad > profile.ap || critAttackInvestment)
        }

        private func equipped(_ ids: [Int], _ statName: String) -> Double {
            equippedStat(ids, statName, catalog: catalog)
        }

        func capPenalty(_ item: MayhemItem, inventory: [Int], remaining: [Int]) -> Double {
            guard observedCrit != nil || observedSpeed != nil else { return 0 }
            var penalty = 0.0
            func added(_ name: String) -> Double {
                max(0, stat(item, name) + equipped(remaining, name) - equipped(inventory, name))
            }
            if observedCrit != nil, stat(item, "FlatCritChanceMod") > 0 {
                let before = baseCrit + equipped(inventory, "FlatCritChanceMod")
                let wasted = max(0, added("FlatCritChanceMod") - max(0, 1 - before))
                // Crit damage and penetration can still justify a capped purchase.
                let valuable = stat(item, "FlatCritDamageMod") > 0 || MayhemItemTaxonomy.critPenetration.contains(item.id)
                penalty += wasted * (valuable ? 36 : 160)
            }
            if let observedSpeed, stat(item, "PercentAttackSpeedMod") > 0,
               synergy.projectedItems[item.id]?.consumesAttackSpeed != true,
               !synergy.held.contains(where: { $0.id == MayhemAugmentID.bigShot }) {
                let before = observedSpeed + (equipped(inventory, "PercentAttackSpeedMod") - ownedSpeed) * ratio
                let room = cap == 2.5 && before >= cap - 0.02 ? 0 : max(0, cap - before) / max(0.1, ratio)
                penalty += min(46, max(0, added("PercentAttackSpeedMod") - room) * 120)
            }
            return penalty
        }
        func critStats(_ ids: [Int]) -> (chance: Double, damage: Double) {
            ids.compactMap { catalog.items[$0] }.reduce(into: (baseCrit, 0.0)) { totals, item in
                totals.0 += stat(item, "FlatCritChanceMod")
                totals.1 += stat(item, "FlatCritDamageMod")
            }
        }
        func criticalFit(_ item: MayhemItem, before: (chance: Double, damage: Double), remaining: [Int]) -> Double {
            let retained = critStats(remaining)
            return MayhemCriticalStrike.fit(chance: before.chance, bonusDamage: before.damage,
                addedChance: retained.chance - before.chance + stat(item, "FlatCritChanceMod"),
                addedDamage: retained.damage - before.damage + stat(item, "FlatCritDamageMod"),
                rewardsCriticalAttacks: synergy.rewardsCriticalAttacks)
        }
    }
}
