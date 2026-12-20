import Foundation

/// Protect established purchases without making an illegal or exhausted recipe eligible.
extension MayhemBuildPlanner {
    /// Validate the reviewed prefix before planning its suffix. The completion
    /// callback is intentionally lazy so a veto never triggers another search.
    public static func reviewedRoute(_ proposal: [String], replacing future: [Int],
                                     context: MayhemContext, catalog: MayhemCatalog, prefersWoundsPen: Bool,
                                     complete: ([Int]) -> [Int]?) -> [Int]? {
        let ids = proposal.compactMap(Int.init)
        let protectsCore = future.first.map { protectsNextPurchase($0, context: context, catalog: catalog) } ?? false
        let displacesWounds = prefersWoundsPen && future.contains(MayhemItemID.mortalReminder) &&
            ids.contains(MayhemItemID.lordDominiksRegards)
        let declared = context.buildIntent.effective(in: context, catalog: catalog)
        let owned = MayhemCoachEngine.buildSlotItemIDs(owned: context.ownedItemIDs, catalog: catalog)
        let holdsReset = future.first == MayhemItemID.warmogsArmor && context.heldSelectionConfirmed &&
            MayhemAugmentSemantics.contains(MayhemAugmentID.tankEngine, in: context.heldAugmentIDs,
                                           catalog: catalog, allowMissing: true)
        if holdsReset, ids.first != future.first { return nil }
        func isCore(_ id: Int) -> Bool { catalog.items[id]?.isBoot != true }
        let remaining = max(0, 3 - owned.filter(isCore).count)
        let reserved = future.filter(isCore).prefix(remaining)
        guard ids.count == proposal.count, !displacesWounds, !protectsCore || ids.first == future.first,
              let completed = complete(ids),
              declared == .auto || completed.filter(isCore).starts(with: reserved) else { return nil }
        if prefersWoundsPen, MayhemItemTaxonomy.proactiveWounds.intersects(future),
           MayhemItemTaxonomy.locksOutReminder.intersects(owned + completed),
           !MayhemItemTaxonomy.proactiveWounds.intersects(completed) { return nil }
        return completed
    }

    /// Only count parts actually consumed by the recipe tree. In particular,
    /// holding a completed branch cannot also credit its loose ingredients.
    struct Commitment {
        let gold: Int
        let invested: Bool
        let unused: [Int]

        init(_ item: MayhemItem, owned: [Int], catalog: MayhemCatalog) {
            let recipe = MayhemCoachEngine.applyRecipe(item, owned: owned, catalog: catalog)
            let credit = min(item.totalCost, recipe.credit)
            gold = credit
            unused = recipe.remaining
            guard !item.isBoot, item.isFinished, credit > 0 else { invested = false; return }
            let distinct = Set(owned).filter { id in
                guard let part = catalog.items[id], !part.isBoot, !part.componentIDs.isEmpty else { return false }
                return !recipe.remaining.contains(id) || recipe.remaining.filter({ $0 == id }).count < owned.filter({ $0 == id }).count
            }.count
            // Half built can qualify a recipe, but price must never rank two
            // recipes that consume exactly the same components.
            invested = credit >= 1100 || distinct >= 2 || credit * 2 >= item.totalCost
        }
    }

    public static func protectsNextPurchase(_ id: Int, context: MayhemContext, catalog: MayhemCatalog) -> Bool {
        guard let item = catalog.items[id] else { return false }
        return Commitment(item, owned: context.ownedItemIDs, catalog: catalog).invested
    }

    /// A component counts once, no matter how many branches consume it.
    struct Investment {
        let commitments: [Int: Commitment]
        let componentCredit: [Int: Int]

        init(owned: [Int], items: [MayhemItem], catalog: MayhemCatalog) {
            commitments = owned.isEmpty ? [:] : Dictionary(uniqueKeysWithValues: items.map {
                ($0.id, Commitment($0, owned: owned, catalog: catalog))
            })
            componentCredit = commitments.mapValues(\.gold)
        }

        func leaders(_ committed: [Candidate], among possible: [Candidate], preferredFirstItemID: Int?,
                     guide: [Int], projected: Synergies) -> [Candidate] {
            let most = committed.compactMap { componentCredit[$0.item.id] }.max() ?? 0
            let leaders = committed.filter { componentCredit[$0.item.id] == most }
            // A shared branch is evidence for the active core (or the
            // ordered guide), even if only its cheaper sibling qualified.
            let anchors = [preferredFirstItemID].compactMap { $0 } + guide
            let anchor = anchors.first { id in
                guard let part = commitments[id], part.gold == most,
                      !projected.redundantAlternatives.contains(id),
                      possible.contains(where: { $0.item.id == id && !$0.boots }) else { return false }
                return leaders.contains { commitments[$0.item.id]?.unused == part.unused }
            }
            if let anchor, let part = commitments[anchor], let core = possible.first(where: { $0.item.id == anchor }) {
                return [core] + leaders.filter { commitments[$0.item.id]?.unused != part.unused }
            }
            return leaders
        }

        func select(_ scored: [(Candidate, Double)], activeCore: Int?) -> (Candidate, Double)? {
            // Stabilize only legal contenders. Add an eight-point margin,
            // then account for lost recipe credit (up to two more margins).
            let current = activeCore.flatMap { id in scored.first { $0.0.item.id == id } }
            func rank(_ entry: (Candidate, Double)) -> Double {
                guard let current, !entry.0.boots else { return entry.1 }
                let id = entry.0.item.id
                if id == current.0.item.id { return entry.1 + 8 }
                // Even two cheap basics can be shared, below the normal
                // commitment threshold. A cheaper twin adds no evidence.
                if let active = commitments[current.0.item.id], active.gold > 0,
                   let part = commitments[id], part.gold == active.gold, part.unused == active.unused,
                   entry.0.item.totalCost < current.0.item.totalCost { return -.infinity }
                let activeCredit = componentCredit[current.0.item.id, default: 0]
                let otherCredit = componentCredit[id, default: 0]
                let lost = max(0, activeCredit - otherCredit)
                let penalty: Double
                if lost >= 300 {
                    // Switching away strands at least one full component already bought
                    // for the active core. Hold the recipe unless the player pivots.
                    penalty = min(48, 28 + Double(lost - 300) / 30)
                } else {
                    penalty = Double(lost) / 40
                }
                return entry.1 - penalty
            }
            return scored.max { left, right in
                let lhs = rank(left), rhs = rank(right)
                return lhs == rhs ? left.0.item.id > right.0.item.id : lhs < rhs
            }
        }
    }
}

// Keep this local to a single match. Offered cards and enemy observations
// can change every poll without changing the player's intended purchase.
public struct MayhemActivePlan {
    let champion: String
    let intent: MayhemBuildIntent
    let held: Set<Int>
    let inventory: [Int]

    public init(_ sample: MayhemContext) {
        champion = sample.championKey
        intent = sample.buildIntent
        held = sample.heldSelectionConfirmed ? Set(sample.heldAugmentIDs) : []
        inventory = sample.ownedItemIDs.sorted()
    }

    public func preference(for next: Self, core: Int?, catalog: MayhemCatalog) -> Int? {
        guard champion == next.champion, intent == next.intent, held == next.held,
              let core, let item = catalog.items[core], !item.isBoot, !next.inventory.contains(core)
        else { return nil }
        if inventory == next.inventory { return core }
        let old = MayhemCoachEngine.applyRecipe(item, owned: inventory, catalog: catalog)
        let new = MayhemCoachEngine.applyRecipe(item, owned: next.inventory, catalog: catalog)
        func coreRemaining(_ ids: [Int]) -> [Int] {
            ids.filter { id in
                guard let part = catalog.items[id] else { return true }
                return !part.isBoot && part.occupiesBuildSlot
            }
        }
        guard coreRemaining(new.remaining) == coreRemaining(old.remaining) else { return nil }
        if new.remaining == old.remaining { return new.credit > old.credit ? core : nil }
        return new.credit >= old.credit ? core : nil
    }
}
