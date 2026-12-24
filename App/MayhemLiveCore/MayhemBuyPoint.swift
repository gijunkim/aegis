import Foundation

public struct MayhemBuyPoint: Equatable, Sendable {
    public enum State: Sendable { case saving, hold, ready, endgame, counter, components }
    public let state: State
    public let title: String
    public let detail: String
    public let cost: Int
    public let gap: Int

    public static func make(context c: MayhemContext, future: [Int], catalog: MayhemCatalog, shopping: Bool = false) -> Self? {
        guard (0...1_000_000).contains(c.gold) else { return nil }
        let gold = Int(c.gold)
        let equipped = c.ownedItemIDs.compactMap { catalog.items[$0] }.filter { $0.occupiesBuildSlot && $0.isFinished }
        if equipped.count == 6 {
            return endgame(c, catalog, equipped, gold)
        }
        // Respect component consumption and actual free slots in both purchase orders.
        let items = future.compactMap { catalog.items[$0] }.filter {
            $0.isFinished && $0.occupiesBuildSlot && $0.minimumLevel <= c.level && !c.ownedItemIDs.contains($0.id)
        }
        let core = items.first { !$0.isBoot }
        let boots = items.first { $0.isBoot }
        let multiHydra = MayhemCoachEngine.allowsMultiHydra(context: c, catalog: catalog)
        func purchase(_ item: MayhemItem, _ inventory: [Int]) -> (Int, [Int])? {
            guard let cost = MayhemCoachEngine.completionCost(item: item, owned: inventory, catalog: catalog),
                  let next = MayhemCoachEngine.inventoryAfterPurchase(item, inventory: inventory, catalog: catalog,
                                                                      allowMultiHydra: multiHydra)
            else { return nil }
            return (cost, next)
        }
        var pairCosts: [Int] = []
        if let core, let boots {
            for (first, second) in [(core, boots), (boots, core)] {
                if let (one, after) = purchase(first, c.ownedItemIDs), let (two, _) = purchase(second, after) {
                    pairCosts.append(one + two)
                }
            }
        }
        if let core, let total = pairCosts.min(), total <= gold {
            return .init(state: .ready, title: "RESET READY", detail: "\(core.name) + Boots (\(total)g)", cost: total, gap: 0)
        }
        if shopping, let core,
           let cost = MayhemCoachEngine.completionCost(item: core, owned: c.ownedItemIDs, catalog: catalog), cost > gold {
            if let counter = MayhemBuildPlanner.woundComponent(c, catalog: catalog, core: core, gold: gold, equipped: equipped) {
                return .init(state: .counter, title: "CUT HEALING", detail: "\(counter.item.name) (\(counter.cost)g)",
                             cost: counter.cost, gap: 0)
            }
            if let point = components(c, catalog: catalog, core: core, boots: boots, gold: gold) { return point }
        }
        for item in [core, boots].compactMap({ $0 }) {
            guard let (cost, _) = purchase(item, c.ownedItemIDs) else { continue }
            let gap = max(0, cost - gold)
            let state: State = gap == 0 ? .ready : gap <= 450 && !item.isBoot ? .hold : .saving
            return .init(state: state, title: state == .ready ? "RESET READY" : state == .hold ? "HOLD" : "NEXT",
                         detail: gap == 0 ? "\(item.name) (\(cost)g)" : "+\(gap)g → \(item.name)", cost: cost, gap: gap)
        }
        return nil
    }

    /// Search just the two planned recipes. Each edge is one shop click, so an
    /// epic combine can open a slot for the next part even at six occupied slots.
    private static func components(_ c: MayhemContext, catalog: MayhemCatalog, core: MayhemItem,
                                   boots: MayhemItem?, gold: Int) -> Self? {
        guard gold > 0 else { return nil }
        var seen = Set([core.id])
        var choices: [MayhemItem] = []
        let key = MayhemCatalogDecoder.normalizeChampionKey(c.championKey)
        func visit(_ id: Int) {
            guard seen.insert(id).inserted, let part = catalog.items[id] else { return }
            if (!part.isFinished || id == boots?.id), part.isMayhemShopVerified, part.purchasable,
               part.occupiesInventorySlot, part.maps.contains(12), part.minimumLevel <= c.level,
               part.requiredChampion.map({ MayhemCatalogDecoder.normalizeChampionKey($0) == key }) ?? true,
               MayhemPurchasePolicy.permitsForm(part, champion: catalog.champions[key], level: c.level) {
                choices.append(part)
            }
            part.componentIDs.forEach(visit)
        }
        core.componentIDs.forEach(visit)
        if let boots { visit(boots.id) }
        choices.sort { $0.totalCost == $1.totalCost ? $0.id < $1.id : $0.totalCost > $1.totalCost }

        // Allocate shared parts once, to the core first. A purchase must
        // advance these recipes by exactly its net price, including repeats.
        func progress(_ inventory: [Int]) -> (core: Int, total: Int) {
            let recipe = MayhemCoachEngine.applyRecipe(core, owned: inventory, catalog: catalog)
            guard let boots else { return (recipe.credit, recipe.credit) }
            let shoeCredit = inventory.contains(boots.id) ? boots.totalCost :
                MayhemCoachEngine.applyRecipe(boots, owned: recipe.remaining, catalog: catalog).credit
            return (recipe.credit, recipe.credit + shoeCredit)
        }
        let start = progress(c.ownedItemIDs)
        let multiHydra = MayhemCoachEngine.allowsMultiHydra(context: c, catalog: catalog)
        var best: [MayhemItem] = []
        var score = (0, 0, 0)
        var visited = Set<[Int]>()
        func search(_ inventory: [Int], spent: Int, buys: [MayhemItem]) {
            for part in choices {
                guard let price = MayhemCoachEngine.completionCost(item: part, owned: inventory, catalog: catalog),
                      price > 0, price <= gold - spent,
                      let after = MayhemCoachEngine.inventoryAfterPurchase(part, inventory: inventory, catalog: catalog,
                                                                           allowMultiHydra: multiHydra),
                      // Buy a parent directly instead of listing its children too.
                      after.dropLast().suffix(buys.count).elementsEqual(buys.map(\.id)),
                      visited.insert(after.sorted()).inserted else { continue }
                let value = progress(after)
                let cost = spent + price
                guard value.total - start.total == cost,
                      MayhemCoachEngine.inventoryAfterPurchase(core, inventory: after, catalog: catalog,
                                                               allowMultiHydra: multiHydra) != nil
                else { continue }
                let steps = buys + [part]
                let rank = (value.core - start.core, cost, -steps.count)
                if rank > score { best = steps; score = rank }
                if cost < gold && steps.count < 6 { search(after, spent: cost, buys: steps) }
            }
        }
        search(c.ownedItemIDs, spent: 0, buys: [])
        guard !best.isEmpty else { return nil }
        let names = best.map { part -> String in
            guard best.count > 1 else { return part.name }
            switch part.id {
            case MayhemItemID.recurveBow: return "Recurve"
            case MayhemItemID.needlesslyLargeRod: return "Large Rod"
            case MayhemItemID.caulfieldsWarhammer: return "Warhammer"
            case MayhemItemID.nullMagicMantle: return "Mantle"
            default: return part.name
            }
        }
        var parts = names.joined(separator: " + ")
        if parts.count > 30 {
            // Keep the order of combines. An early combine may be what
            // creates space for a later purchase.
            let short = best.map(MayhemItemTaxonomy.componentName)
            var groups: [String] = []
            for i in short.indices where i == 0 || short[i] != short[i-1] {
                let count = short[i...].prefix(while: { $0 == short[i] }).count
                groups.append(count == 1 ? short[i] : "\(count)×\(short[i])")
            }
            parts = groups.joined(separator: groups.count > 3 ? "+" : " + ")
        }
        if best.count > 2 && parts.count > 28 {
            return .init(state: .components, title: "SHOP · \(score.1)g", detail: parts, cost: score.1, gap: 0)
        }
        return .init(state: .components, title: "SHOP", detail: "\(parts) (\(score.1)g)",
                     cost: score.1, gap: 0)
    }

    private static func endgame(_ c: MayhemContext, _ catalog: MayhemCatalog, _ gear: [MayhemItem], _ gold: Int) -> Self? {
        guard c.level >= 9 else { return nil }
        let profile = MayhemBuildPlanner.profile(context: c, catalog: catalog, guide: c.ownedItemIDs)
        let elixir = profile.tank ? MayhemItemID.elixirOfIron : (profile.favorsAD ? MayhemItemID.elixirOfWrath : MayhemItemID.elixirOfSorcery)
        let potion = catalog.items[elixir]
        let price = potion?.totalCost ?? 500
        let name = potion?.name ?? [MayhemItemID.elixirOfIron: "Elixir of Iron", MayhemItemID.elixirOfSorcery: "Elixir of Sorcery", MayhemItemID.elixirOfWrath: "Elixir of Wrath"][elixir]!
        // Only float a mobility-preserving swap if the full price is already
        // covered. No assumed resale value, boots remain the default.
        if gold >= 2000, let boots = gear.first(where: \.isBoot),
           !MayhemItemTaxonomy.defensiveBoots.contains(boots.id),
           !MayhemStatProjection.owned(context: c, catalog: catalog).consumesAttackSpeed {
            var after = c
            after.ownedItemIDs.removeAll { $0 == boots.id }
            let options = catalog.items.values.filter {
                !$0.isBoot && $0.isFinished && $0.occupiesBuildSlot && $0.totalCost <= gold &&
                $0.stats["PercentMovementSpeedMod", default: 0] >= 0.05 && profile.acceptsSynergy($0) &&
                !after.ownedItemIDs.contains($0.id)
            }.sorted { a, b in
                func value(_ item: MayhemItem) -> Double {
                    let stats = profile.offensiveStats(for: item)
                    let offense = profile.favorsAD ? stats.bonusAD : stats.abilityPower
                    return profile.tank ? item.stats["FlatHPPoolMod", default: 0] : offense
                }
                return value(a) == value(b) ? a.id < b.id : value(a) > value(b)
            }
            if let swap = options.first(where: { item in
                let stats = profile.offensiveStats(for: item)
                return (profile.tank ? item.stats["FlatHPPoolMod", default: 0] > 0 :
                        (profile.favorsAD ? stats.bonusAD : stats.abilityPower) > 0) &&
                    MayhemCoachEngine.validateRoute(itemIDs: [item.id], context: after, catalog: catalog)
            }) {
                return .init(state: .endgame, title: "OPTIONAL BOOT SWAP", detail: "\(swap.name) (\(swap.totalCost)g)",
                             cost: swap.totalCost, gap: 0)
            }
        }
        if gold >= 750 || price <= 0 || c.level < (potion?.minimumLevel ?? 9) {
            return .init(state: .endgame, title: "FULL BUILD", detail: gold >= 750 ? "Stat Anvil (750g)" : "+\(750 - gold)g → Stat Anvil",
                         cost: 750, gap: max(0, 750 - gold))
        }
        return .init(state: .endgame, title: "FULL BUILD", detail: gold >= price ? "\(name) (\(price)g)" : "+\(price - gold)g → \(name)",
                     cost: price, gap: max(0, price - gold))
    }
}
