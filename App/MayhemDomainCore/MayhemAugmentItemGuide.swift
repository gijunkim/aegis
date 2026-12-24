import Foundation
import MayhemLiveCore

/// Curated + live-aware recommended item guide for ARAM Mayhem augments.
/// Combines high-elo curated augment-to-item synergies, Riot KIWI linked quest items,
/// and champion-profile-filtered local match stats fallback so every augment surfaces
/// clean, actionable item recommendations directly on its overlay card.
public struct MayhemAugmentItemGuide: Sendable {
    public struct Entry: Decodable, Equatable, Sendable {
        public let id: Int
        public let name: String
        public let items: [Int]
        public let chooseOne: Bool?
        public let source: String
        public let avoid: String?
        public let tip: String?
        public internal(set) var allowLocalItems: Bool? = nil

        func matches(_ augment: MayhemAugment) -> Bool {
            id == augment.id && (name == augment.name ||
                MayhemAugmentSemantics.normalize(name) == MayhemAugmentSemantics.normalize(augment.name))
        }

        func withoutWarning(tip updatedTip: String? = nil) -> Self {
            Self(id: id, name: name, items: items, chooseOne: chooseOne, source: source, avoid: nil,
                 tip: updatedTip ?? tip, allowLocalItems: allowLocalItems)
        }
    }

    private struct FilePayload: Decodable {
        let version: Int
        let entries: [Entry]
    }

    public enum Origin: String, Equatable, Sendable {
        case curated
        case quest
        case meta

        public var shortLabel: String {
            switch self {
            case .curated: return "CORE ITEMS"
            case .quest: return "QUEST ITEMS"
            case .meta: return "META ITEMS"
            }
        }
    }

    public struct RecommendedItem: Equatable, Hashable, Sendable, Identifiable {
        public let id: Int
        public let name: String
        public let owned: Bool
        public let planned: Bool
    }

    public struct ResolvedRecommendation: Equatable, Sendable {
        public init(items: [RecommendedItem], origin: Origin, avoid: String?, tip: String?, pivot: String? = nil) {
            self.items = items
            self.origin = origin
            self.avoid = avoid
            self.tip = tip
            self.pivot = pivot
        }

        public let items: [RecommendedItem]
        public let origin: Origin
        public let avoid: String?
        public let tip: String?
        public var pivot: String? = nil
    }

    public let entries: [Int: Entry]

    public static let bundled: MayhemAugmentItemGuide = {
        guard let url = MayhemBundledResource.json(named: "augment-item-guide"),
              let data = try? Data(contentsOf: url),
              let guide = try? MayhemAugmentItemGuide(data: data) else {
            return MayhemAugmentItemGuide(entries: [:])
        }
        return guide
    }()

    public init(entries: [Int: Entry] = [:]) {
        self.entries = entries
    }

    public init(data: Data) throws {
        guard !data.isEmpty, data.count <= 2_000_000 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let payload = try JSONDecoder().decode(FilePayload.self, from: data)
        var map: [Int: Entry] = [:]
        for entry in payload.entries where entry.id > 0 && !entry.name.isEmpty {
            let cleanIDs = entry.items.filter { $0 > 0 }.reduce(into: [Int]()) { acc, id in
                if !acc.contains(id) { acc.append(id) }
            }
            map[entry.id] = Entry(id: entry.id, name: entry.name, items: cleanIDs,
                                  chooseOne: entry.chooseOne,
                                  source: entry.source, avoid: entry.avoid, tip: entry.tip,
                                  allowLocalItems: entry.allowLocalItems)
        }
        self.entries = map
    }

    /// All distinct item IDs referenced across the guide (used for zero-latency icon prefetching).
    public var allReferencedItemIDs: [Int] {
        Array(Set(entries.values.flatMap(\.items))).sorted()
    }

    /// Verified map of augment ID -> curated item IDs suitable for the local build planner.
    public func plannerSynergyMap(catalog: MayhemCatalog) -> [Int: [Int]] {
        var result: [Int: [Int]] = [:]
        for (id, entry) in entries where !entry.items.isEmpty {
            guard matchesCatalog(entry: entry, catalog: catalog) else { continue }
            let resolved = entry.items.compactMap { resolveShopItemID($0, owned: [], catalog: catalog) }
            if !resolved.isEmpty { result[id] = resolved }
        }
        return result
    }

    /// Augment IDs whose curated item list represents mutually exclusive alternatives ("choose one").
    public func chooseOneAugmentIDs(catalog: MayhemCatalog) -> Set<Int> {
        var result = Set<Int>()
        for (id, entry) in entries where entry.chooseOne == true && matchesCatalog(entry: entry, catalog: catalog) {
            result.insert(id)
        }
        return result
    }

    public func entry(for augmentID: Int, catalog: MayhemCatalog, context: MayhemContext? = nil) -> Entry? {
        guard let entry = entries[augmentID], matchesCatalog(entry: entry, catalog: catalog) else { return nil }
        if let context {
            // A warning about the other half of a pair only belongs on the
            // card if we hold that partner. Enemy tags cannot activate it.
            func holds(_ id: Int) -> Bool {
                guard context.heldSelectionConfirmed, context.heldAugmentIDs.contains(id),
                      let card = catalog.augments[id] else { return false }
                return entries[id]?.matches(card) == true
            }
            if (augmentID == MayhemAugmentID.etherealWeapon && !holds(MayhemAugmentID.armoredImpact)) || (augmentID == MayhemAugmentID.armoredImpact && !holds(MayhemAugmentID.etherealWeapon)) {
                return entry.withoutWarning()
            }
            if augmentID == MayhemAugmentID.oneHitWonder, holds(MayhemAugmentID.puristCaster), !context.heldAugmentIDs.contains(MayhemAugmentID.oneHitWonder) {
                return entry.withoutWarning(tip: "Purist is active. Stack global haste and check which spell gets the bonus.")
            }
        }
        if let context, MayhemPurchasePolicy.defersInfinityEdge(augmentID: augmentID, champion: context.championKey) {
            return Entry(id: entry.id, name: entry.name, items: MayhemItemTaxonomy.penetrationGuide.filter(entry.items.contains),
                         chooseOne: entry.chooseOne, source: entry.source,
                         avoid: "Pen before IE",
                         tip: "Nilah can finish Infinity Edge for crit. Prioritize Lord Dominik’s Regards or Mortal Reminder first.")
        }
        if let context, MayhemAugmentSemantics.verified(id: augmentID, name: entry.name) == .weaponOfDestiny {
            if context.ownedItemIDs.contains(where: { id in
                guard let item = catalog.items[id] else { return false }
                return item.isFinishedCore
            }) {
                return Entry(id: entry.id, name: entry.name, items: [], chooseOne: nil, source: entry.source,
                             avoid: entry.avoid, tip: "Your first legendary is set. Join takedowns to stack its stats and build for the next fight.")
            }
            let profile = MayhemBuildPlanner.profile(context: context, catalog: catalog, guide: [])
            let tip: String
            if profile.isEnchanter {
                tip = "Scale heal and shield power with Dawncore. Tag allies before takedowns."
            } else if profile.tank && !profile.carry {
                tip = "Take Jak’Sho into mixed damage. Start Heartsteel only with early, repeatable contact."
            } else if profile.favorsAP {
                tip = "Choose Shadowflame for flat penetration or Stormsurge for burst. Save Void Staff for heavy MR."
            } else {
                tip = "Choose Endless Hunger for spell rotations or Bloodthirster for attacks. Take Serpent’s Fang into shields."
            }
            return Entry(id: entry.id, name: entry.name, items: profile.weaponOfDestinyChoices.filter(entry.items.contains),
                         chooseOne: entry.chooseOne, source: entry.source, avoid: entry.avoid, tip: tip)
        }
        return entry
    }

    private func matchesCatalog(entry: Entry, catalog: MayhemCatalog) -> Bool {
        // Surge Field was absent from the 16.23 pool. Require the live identity before showing it.
        guard let augment = catalog.augments[entry.id] else { return entry.id != MayhemAugmentID.surgeField }
        return entry.matches(augment)
    }

    /// Resolves evolved Tear items to their purchasable shop form unless the player already owns the evolved form.
    private func resolveShopItemID(_ rawID: Int, owned: Set<Int>, catalog: MayhemCatalog) -> Int? {
        if owned.contains(rawID) { return rawID }
        guard let item = catalog.items[rawID] else { return nil }
        if item.purchasable && item.isMayhemShopVerified { return rawID }
        if let purchaseID = item.purchaseFormID, let purchase = catalog.items[purchaseID],
           purchase.purchasable && purchase.isMayhemShopVerified {
            return purchaseID
        }
        return nil
    }

    /// Resolves the best ordered item strip + tip/avoid warning for an augment in the live match context.
    public func recommend(for augmentID: Int, context: MayhemContext?, catalog: MayhemCatalog,
                   plannedItemIDs: [Int] = [], matchStats: MayhemLocalMatchStats? = nil,
                   limit: Int = 5, matchProfile: MayhemCompAugmentFit.MatchProfile? = nil,
                   empiricalItemPickRates: [Int: Double] = [:]) -> ResolvedRecommendation? {
        let augment = catalog.augments[augmentID]
        let owned = Set(context?.ownedItemIDs ?? [])
        let planned = Set(plannedItemIDs)
        var verifiedEntry = entry(for: augmentID, catalog: catalog, context: context)
        if augmentID == MayhemAugmentID.typhoon, context != nil, let entry = verifiedEntry,
           !owned.union(planned).contains(where: { (catalog.items[$0]?.purchaseFormID ?? $0) == MayhemItemID.runaansHurricane }) {
            verifiedEntry = entry.withoutWarning()
        }
        if let augment, let context,
           let warning = MayhemCompAugmentFit.championWarning(augment, championKey: context.championKey) {
            return ResolvedRecommendation(items: [], origin: .curated, avoid: "Champion trap", tip: warning)
        }
        if let context, let entry = verifiedEntry, MayhemAugmentSemantics.resolve(name: entry.name, matching: .exact) == .marksmage,
           MayhemStatConversion.active(in: context, catalog: catalog)?.direction == .apToBonusAD {
            return ResolvedRecommendation(items: [], origin: .curated, avoid: "AP converted to AD",
                                          tip: "escAPADe converts your AP to AD. Skip Marksmage and keep building for attacks.")
        }
        let linked = augment?.linkedItemIDs ?? []
        let policy = context.map { MayhemPurchasePolicy(context: $0, catalog: catalog, linkedIDs: linked) }
        let cores = owned.compactMap { catalog.items[$0] }.filter(\.isFinishedCore).count
        func permitted(_ id: Int) -> Bool {
            guard let policy, let context else { return true }
            if isOwned(id, owned: owned, catalog: catalog) { return true }
            if let item = catalog.items[id],
               !MayhemPurchasePolicy.permitsForm(item, champion: catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)],
                                                 level: context.level) { return false }
            return policy.permits(catalog.items[id]?.purchaseFormID ?? id, inventory: context.ownedItemIDs, completedCores: cores)
        }

        // 1. Curated synergies and linked quest or upgrade items.
        var combinedIDs: [Int] = []
        for id in linked + (verifiedEntry?.items ?? []) {
            let resolved = catalog.items.isEmpty ? id : resolveShopItemID(id, owned: owned, catalog: catalog)
            if let resolved, permitted(resolved), !combinedIDs.contains(resolved) {
                combinedIDs.append(resolved)
            }
        }

        if !combinedIDs.isEmpty {
            if verifiedEntry?.chooseOne == true, combinedIDs.contains(where: { isOwned($0, owned: owned, catalog: catalog) }) {
                combinedIDs.removeAll { !linked.contains($0) && !isOwned($0, owned: owned, catalog: catalog) }
            }
            let ordered = orderForChampion(combinedIDs, augment: augment, context: context,
                                           catalog: catalog, owned: owned, planned: planned, matchProfile: matchProfile,
                                           empiricalItemPickRates: empiricalItemPickRates)
            let display = ordered.prefix(max(1, limit)).map { id in
                RecommendedItem(id: id, name: catalog.items[id]?.name ?? "Item \(id)",
                                owned: isOwned(id, owned: owned, catalog: catalog),
                                planned: planned.contains(id))
            }
            let origin: Origin = (!linked.isEmpty && (verifiedEntry?.items.isEmpty ?? true)) ? .quest : .curated
            return ResolvedRecommendation(items: display, origin: origin,
                                          avoid: verifiedEntry?.avoid, tip: verifiedEntry?.tip)
        }

        // 2. A tactical tip can coexist with a local item recommendation. Keep
        // explicit abstentions and unavailable quest items out of the fallback.
        if (verifiedEntry == nil || verifiedEntry?.allowLocalItems == true) && linked.isEmpty,
           let context, let matchStats {
            let eligible = Set(MayhemCoachEngine.allowedItemIDs(context: context, catalog: catalog).filter(permitted))
            let fallbackIDs = matchStats.topItems(for: augmentID, context: context, catalog: catalog,
                                                  eligibleIDs: eligible, limit: min(limit, 4), empiricalItemPickRates: empiricalItemPickRates)
            if !fallbackIDs.isEmpty {
                let display = fallbackIDs.map { id in
                    RecommendedItem(id: id, name: catalog.items[id]?.name ?? "Item \(id)",
                                    owned: isOwned(id, owned: owned, catalog: catalog),
                                    planned: planned.contains(id))
                }
                return ResolvedRecommendation(items: display, origin: .meta,
                                              avoid: verifiedEntry?.avoid, tip: verifiedEntry?.tip)
            }
        }

        return verifiedEntry.map { ResolvedRecommendation(items: [], origin: .curated, avoid: $0.avoid, tip: $0.tip) }
    }

    private func isOwned(_ id: Int, owned: Set<Int>, catalog: MayhemCatalog) -> Bool {
        if owned.contains(id) { return true }
        return owned.contains { catalog.items[$0]?.purchaseFormID == id }
    }

    private func orderForChampion(_ itemIDs: [Int], augment: MayhemAugment?, context: MayhemContext?,
                                  catalog: MayhemCatalog, owned: Set<Int>, planned: Set<Int>,
                                  matchProfile: MayhemCompAugmentFit.MatchProfile?, empiricalItemPickRates: [Int: Double]) -> [Int] {
        guard let context else { return itemIDs }
        let classes = Set(catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(context.championKey)]?.tags ?? [])
        let gear = context.ownedItemIDs.compactMap { catalog.items[$0] }
        let finished = gear.filter { $0.isFinished && $0.occupiesBuildSlot }
        let core = finished.filter { !$0.isBoot }
        let held = context.heldSelectionConfirmed ? context.heldAugmentIDs : []
        // Assess a potential purchase with this card active. Never change confirmed inventory.
        var projected = context
        projected.heldAugmentIDs = held
        if let augment, !held.contains(augment.id) {
            projected.heldAugmentIDs.append(augment.id)
            projected.heldSelectionConfirmed = true
        }
        let profile = MayhemBuildPlanner.profile(context: projected, catalog: catalog, guide: [])
        if let conversion = augment?.statConversion, profile.conversion != conversion { return [] }
        let favorsOnHit = profile.intent == .onHit || core.contains { $0.tags.contains(.onHit) } ||
            held.contains { catalog.augments[$0]?.tags.contains(.onHit) == true }
        let supportTags: Set<MechanicTag> = [.healing, .shielding]
        let pureRanged = !classes.isDisjoint(with: [.marksman, .mage]) && classes.isDisjoint(with: [.fighter, .tank])
        let late = core.count >= 2 || context.gameTime >= 720
        let locked = finished.map(\.id)
        let linked = Set((augment?.linkedItemIDs ?? []).compactMap { resolveShopItemID($0, owned: owned, catalog: catalog) })
        let match = matchProfile ?? MayhemCompAugmentFit.profile(context: context, catalog: catalog)
        let effect = MayhemAugmentSemantics.verified(id: augment?.id, name: augment?.name)
        let reset = effect == .tankEngine ? MayhemStackProtection(context: projected, catalog: catalog,
            profile: profile, needsMR: match.needsDedicatedMR)?.readiness(gear: gear) : nil
        let impact = effect == .armoredImpact
        let butterflies = effect == .enchantingButterflies
        let weapon = effect == .weaponOfDestiny
        let penetration = match.enemyHealing > 0 ? MayhemItemID.mortalReminder : MayhemItemID.lordDominiksRegards

        func assess(_ id: Int, index: Int) -> (id: Int, index: Int, score: Double, keep: Bool) {
            let ownedItem = isOwned(id, owned: owned, catalog: catalog)
            var score = Double(itemIDs.count - index) * 0.45
            if ownedItem { score += 2.2 }
            if planned.contains(id) { score += 1.6 }
            // Even a linked upgrade or conversion can't bypass a locked unique group.
            let allowMultiHydra = MayhemCoachEngine.allowsMultiHydra(context: projected, catalog: catalog)
            if !ownedItem, let item = catalog.items[id],
               MayhemCoachEngine.inventoryAfterPurchase(item, inventory: locked, catalog: catalog,
                                                        allowMultiHydra: allowMultiHydra) == nil {
                return (id, index, score, false)
            }
            if effect == .tankEngine && id == MayhemItemID.warmogsArmor {
                return (id, index, score + 8, ownedItem || reset != nil)
            }
            if impact {
                if MayhemItemTaxonomy.critPenetration.contains(id) {
                    if id != penetration && itemIDs.contains(penetration) && !ownedItem { return (id, index, score, false) }
                    score += core.count >= 2 ? 8 : 3
                }
                if id == MayhemItemID.jakSho { score += 5 }
            }
            if butterflies {
                if id == MayhemItemID.echoesOfHelia { score += 6 }
                if id == MayhemItemID.dawncore { score += 4 }
            }
            // Ordinary purchase frequency misses deliberate conversion and role pivots.
            if !empiricalItemPickRates.isEmpty && !impact && !butterflies && !weapon && augment?.statConversion == nil {
                let rate = catalog.items[id]?.empiricalPickRate(in: empiricalItemPickRates) ?? empiricalItemPickRates[id, default: 0]
                guard rate >= 1 || ownedItem || linked.contains(id) || (profile.intent != .auto && planned.contains(id)) else { return (id, index, score, false) }
                score += min(2.5, log2(1 + rate) * 0.45)
            }
            guard let item = catalog.items[id] else { return (id, index, score, true) }
            let (ad, ap) = profile.offensiveStats(for: item)
            let armor = item.stats["FlatArmorMod"] ?? 0, mr = item.stats["FlatSpellBlockMod"] ?? 0
            let tags = Set(item.tags)
            var keep = true
            if !ownedItem && !linked.contains(id) && !profile.acceptsSynergy(item) { return (id, index, score, false) }
            if augment?.id == MayhemAugmentID.adapt && id == MayhemItemID.infinityEdge && !classes.contains(.marksman) &&
                !held.contains(MayhemAugmentID.jeweledGauntlet) && !ownedItem { return (id, index, score, false) }
            if pureRanged && !held.contains(MayhemAugmentID.drawYourSword) && MayhemItemTaxonomy.meleeCore.contains(id) { keep = false }
            if late && (MayhemItemTaxonomy.earlyStacks.contains(id) ||
                (!owned.contains(MayhemItemID.tearOfTheGoddess) && MayhemItemTaxonomy.tearFinishes.contains(id))) { keep = false }
            if profile.favorsAP { score += ap > 0 ? 2 : (ad > 0 ? -2.2 : 0) }
            if profile.favorsAD {
                let attackItem = ad > 0 || (item.stats["PercentAttackSpeedMod"] ?? 0) > 0 || (item.stats["FlatCritChanceMod"] ?? 0) > 0
                score += attackItem ? 2 : (ap > 0 ? -2.2 : 0)
            }
            if favorsOnHit && tags.contains(.onHit) { score += 2 }
            if profile.tank && ((item.stats["FlatHPPoolMod"] ?? 0) > 0 || armor + mr > 0) { score += 1.8 }
            if profile.support && !tags.isDisjoint(with: supportTags) { score += 1.8 }
            if match.enemyAD + match.enemyAP > 0 && ad == 0 && ap == 0 && ((armor > 0) != (mr > 0)) {
                let target = armor > 0 ? match.enemyAD : match.enemyAP
                let opposite = armor > 0 ? match.enemyAP : match.enemyAD
                score += target >= opposite ? 2.2 : -3.5
                if opposite >= 2.5 * target && opposite > 0 { keep = false }
            }
            if match.enemyCount > 0 && tags.contains(.antiHeal) { score += match.enemyHealing > 0 ? 2 : -1.5 }
            if match.enemyFrontline >= 2 && MayhemItemTaxonomy.antiFrontline.contains(id) { score += 1.6 }
            return (id, index, score, keep || ownedItem || planned.contains(id) || linked.contains(id))
        }

        var ranked = itemIDs.enumerated().map { assess($0.element, index: $0.offset) }
        ranked.sort { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        let eligible = ranked.filter(\.keep)
        return eligible.map(\.id)
    }
}
