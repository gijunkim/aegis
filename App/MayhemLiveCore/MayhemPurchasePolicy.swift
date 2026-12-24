/// Shared by the local planner, external purchase validation and card item strips.
/// These are explicit purchase constraints. A missing proc or weak interaction
/// alone (e.g. IE with Critical Healing) does not disqualify a normal core item.
public struct MayhemPurchasePolicy {
    private(set) var excluded = Set<Int>()
    private(set) var deferEdge = false
    private var deferCollector = false
    private var freshTearRecipes = Set<Int>()
    private var onHitShop: [Int: MayhemItem]?

    /// A marksman class or bonus range does not prove a ranged shop identity.
    /// Stay conservative for transforming kits and intermediate ranges.
    public static func permitsForm(_ item: MayhemItem, champion: MayhemChampion?, level: Int) -> Bool {
        let required = item.requiredAttackForm ?? ((item.purchaseFormID ?? item.id) == MayhemItemID.runaansHurricane ? .ranged : nil)
        guard let required else { return true }
        guard let champion else { return false }
        switch MayhemChampionTraits[champion.key].attackForm {
        case .stance: return false
        case .rangedAfterSix: return level >= 6 && required == .ranged
        case .melee: return required == .melee
        case .catalog:
            guard let range = champion.baseAttackRange, range.isFinite else { return false }
            return required == .ranged ? range >= 300 : (50...225).contains(range)
        }
    }

    public static func defersInfinityEdge(augmentID: Int, champion: String) -> Bool {
        augmentID == MayhemAugmentID.weaponOfDestiny && MayhemChampionTraits[MayhemCatalogDecoder.normalizeChampionKey(champion)].has(.meleeMarksman)
    }

    public init(context: MayhemContext, catalog: MayhemCatalog, linkedIDs: [Int] = []) {
        self.init(context: context, catalog: catalog, armorTargets: nil, linkedIDs: linkedIDs)
    }

    init(context: MayhemContext, catalog: MayhemCatalog, armorTargets: Int?, linkedIDs: [Int] = [],
         evidence: MayhemBuildEvidence? = nil) {
        // A held Tear may already be charged. Finishing it is different from
        // starting a new stack. Both map-specific and ordinary Hubris are covered.
        freshTearRecipes = MayhemItemTaxonomy.tearFinishes.ids.filter { catalog.items[$0]?.componentIDs.contains(MayhemItemID.tearOfTheGoddess) == true }
        if context.gameTime >= 720 {
            let linked = context.heldSelectionConfirmed ? context.heldAugmentIDs.flatMap { catalog.augments[$0]?.linkedItemIDs ?? [] } : []
            excluded.formUnion(MayhemItemTaxonomy.stackingCore.ids.subtracting(linked + linkedIDs))
            if !context.ownedItemIDs.contains(MayhemItemID.tearOfTheGoddess) { excluded.formUnion(MayhemItemTaxonomy.tearFinishes.ids) }
        }
        if context.gameTime >= 900 { excluded.formUnion(MayhemItemTaxonomy.earlyStacks.ids) }
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        if let resource = catalog.champions[key]?.resourceType, !resource.isEmpty, resource.lowercased() != "mana" {
            excluded.formUnion(MayhemItemTaxonomy.tearFinishes.ids)
        }
        let roles = catalog.champions[key]?.tags ?? []
        // An empirical guide is a proposal, never evidence that the player
        // has already pivoted. Apply this before guide ranking and to external
        // plans. Preserve native melee crit carries and dedicated assassins.
        let cores = context.ownedItemIDs.compactMap { catalog.items[$0] }.filter(\.isFinishedCore)
        let durable = cores.filter(MayhemItemTaxonomy.defensiveItem).count
        let tankBuild = durable >= 2 && durable == cores.count
        let melee = (catalog.champions[key]?.baseAttackRange ?? 175) <= 250 && !roles.contains(.marksman)
        let bruiser = roles.contains(.tank) || (roles.first == .fighter &&
            !MayhemChampionTraits[key].has(.flexFighter))
        let build = evidence ?? MayhemBuildEvidence(context: context, catalog: catalog)
        let intent = build.declared
        if build.needsCritFoundation {
            // Count a real item purchase in the simulated prefix. Live crit
            // can include temporary effects and incidental augment grants.
            onHitShop = catalog.items
        }
        if melee, bruiser || tankBuild, MayhemStatConversion.active(in: context, catalog: catalog) == nil {
            let ap = [.apBurst, .apBurn].contains(intent) || cores.contains { MayhemBuildPlanner.stat($0, "FlatMagicDamageMod") >= 50 }
            let crit = intent == .crit || cores.contains {
                !MayhemItemTaxonomy.isPenetrationFinish($0) && MayhemBuildPlanner.stat($0, "FlatCritChanceMod") > 0
            }
            if !ap && !crit { excluded.insert(MayhemItemID.statikkShiv) }
            if !ap && (tankBuild || !roles.contains(.mage) || MayhemChampionTraits[key].has(.restrictAPCarry)) {
                excluded.formUnion(MayhemItemTaxonomy.apCarry.ids)
            }
            if !crit {
                excluded.formUnion(MayhemItemTaxonomy.critItems.ids)
                if intent == .lethality {
                    excluded.remove(MayhemItemID.theCollector)
                } else if !roles.contains(.assassin) || tankBuild {
                    excluded.formUnion(MayhemItemTaxonomy.lethality.ids)
                }
                // A defensive proc alone does not turn armor into a crit core.
                // Actual AD fighters may still use the penetration/Wounds slot.
                if tankBuild || !cores.contains(where: {
                    MayhemBuildPlanner.stat($0, "FlatPhysicalDamageMod") >= 25
                }) {
                    excluded.formUnion(MayhemItemTaxonomy.critPenetration.ids)
                }
            }
        }
        // Only release role-based exclusions for an invested recipe. Timing,
        // champion, form, exclusive-group and held-card restrictions still apply.
        if intent != .auto && !context.ownedItemIDs.isEmpty {
            for id in excluded where !MayhemItemTaxonomy.earlyStacks.ids.contains(id) && !MayhemItemTaxonomy.tearFinishes.ids.contains(id) {
                if MayhemBuildPlanner.protectsNextPurchase(id, context: context, catalog: catalog) { excluded.remove(id) }
            }
        }
        if MayhemCoachEngine.allowsMultiHydra(context: context, catalog: catalog) {
            excluded.subtract(MayhemItemTaxonomy.ultraHydraQuest.ids)
        }
        // A crit purchase or converted AP can inflate Shiv's score on spell
        // fighters. Require a confirmed attack payoff even for external routes.
        if MayhemChampionTraits[key].has(.meleeSpellCaster), !roles.contains(.marksman) {
            let attackPayoff = context.heldSelectionConfirmed && context.heldAugmentIDs.contains { id in
                guard let card = catalog.augments[id] else { return false }
                return MayhemAugmentSemantics.hasTrait(.attackPayoff, name: card.name) ||
                    card.tags.contains(.onHit) || card.tags.contains(.attackSpeed)
            }
            if !attackPayoff { excluded.insert(MayhemItemID.statikkShiv) }
        }
        if roles.contains(.marksman), !roles.contains(.fighter), context.enemies.count >= 2, !linkedIDs.contains(MayhemItemID.theCollector) {
            let fronts = armorTargets ?? context.enemies.filter { enemy in
                let gear = enemy.items.compactMap { catalog.items[$0] }
                return MayhemBuildPlanner.TeamDamage.physicalTarget(enemy, catalog: catalog,
                    armor: gear.reduce(0) { $0 + MayhemBuildPlanner.stat($1, "FlatArmorMod") },
                    hp: gear.reduce(0) { $0 + MayhemBuildPlanner.stat($1, "FlatHPPoolMod") })
            }.count
            deferCollector = fronts >= 2
        }
        guard context.heldSelectionConfirmed else { return }
        // A confirmed loss of range must not suggest a ranged-only finish.
        // Never grant access to a melee item on the basis of a card alone.
        if context.buildIntent != .auto && context.heldAugmentIDs.contains(where: {
            MayhemAugmentSemantics.hasTrait(.rangedToMelee, name: catalog.augments[$0]?.name ?? "")
        }) {
            excluded.insert(MayhemItemID.runaansHurricane)
            for item in catalog.items.values where item.requiredAttackForm == .ranged { excluded.insert(item.id) }
        }
        for id in context.heldAugmentIDs {
            if catalog.augments[id]?.linkedItemIDs?.contains(MayhemItemID.theCollector) == true { deferCollector = false }
            if MayhemAugmentSemantics.verified(id: id, name: catalog.augments[id]?.name) == .enchantingButterflies,
               !context.heldAugmentIDs.contains(where: { catalog.augments[$0]?.linkedItemIDs?.contains(MayhemItemID.heartsteel) == true }) {
                excluded.insert(MayhemItemID.heartsteel)
            }
            guard let card = catalog.augments[id],
                  let items = MayhemAugmentSemantics.exclusions(id: id, card: card) else { continue }
            if Self.defersInfinityEdge(augmentID: id, champion: context.championKey) {
                deferEdge = true
            } else {
                excluded.formUnion(items)
            }
        }
    }

    public func permits(_ id: Int, inventory: [Int], completedCores: Int) -> Bool {
        if excluded.contains(id) { return false }
        if id == MayhemItemID.theCollector && deferCollector { return completedCores >= 1 }
        if MayhemItemTaxonomy.earlyStacks.ids.contains(id) { return completedCores < 2 }
        if freshTearRecipes.contains(id) { return completedCores < 2 || inventory.contains(MayhemItemID.tearOfTheGoddess) }
        if id == MayhemItemID.infinityEdge {
            if let shop = onHitShop {
                let cores = inventory.compactMap { shop[$0] }.filter(\.isFinishedCore)
                if cores.filter({ MayhemItemTaxonomy.onHitInvestment.contains($0.purchaseFormID ?? $0.id) }).count >= 2,
                   !cores.contains(where: { MayhemItemTaxonomy.stat($0, "FlatCritChanceMod") > 0 }) { return false }
            }
            if deferEdge { return MayhemItemTaxonomy.critPenetration.intersects(inventory) }
        }
        return true
    }

    func permits(_ route: [Int], context: MayhemContext, catalog: MayhemCatalog) -> Bool {
        var inventory = context.ownedItemIDs
        var cores = inventory.compactMap { catalog.items[$0] }.filter(\.isFinishedCore).count
        for id in route {
            guard permits(id, inventory: inventory, completedCores: cores) else { return false }
            inventory.append(id)
            if catalog.items[id]?.isBoot == false { cores += 1 }
        }
        return true
    }
}
