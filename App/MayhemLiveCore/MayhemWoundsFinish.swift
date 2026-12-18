extension MayhemBuildPlanner {
    /// Choose an applier after shop, recipe and exclusive-group validation.
    /// Popularity of an illegal finish cannot exclude the remaining choices.
    struct WoundsFinish {
        private typealias Shop = MayhemItemTaxonomy
        private typealias ID = MayhemItemID
        private let onHit: Bool
        private let mustCover: Bool
        private let armor: Bool
        private let critPath: Bool
        private let needsSecondCore: Bool
        private let converted: MayhemStatConversion.Direction?

        init?(build: MayhemBuildEvidence, pressure: Pressure, profile: Profile, inventory: [Int]) {
            guard pressure.prefersWoundsPen || (pressure.heavySustain && pressure.alliedWounds == 0),
                  !inventory.contains(where: { Shop.finishedWounds.contains($0) && Shop.proactiveWounds.contains($0) })
            else { return nil }
            let locked = Shop.locksOutReminder.intersects(inventory)
            onHit = build.committedOnHit || (locked && build.intent == .onHit)
            needsSecondCore = onHit && build.declared == .auto && build.onHitCores < 2
            let adCarry = profile.favorsAD || profile.marksmanClass || [.crit, .lethality].contains(build.intent)
            guard onHit || (locked && adCarry && !profile.tank && !profile.isEnchanter) else { return nil }
            mustCover = pressure.alliedWounds == 0
            armor = pressure.frontlineEnemyArmor >= 120 || pressure.spikes.armor > 0 || pressure.armorAugments > 0
            critPath = build.critPayoff || build.itemCrit > 0
            converted = build.conversion
        }

        func includes(_ id: Int) -> Bool {
            Shop.adWounds.contains(id) || id == ID.morellonomicon
        }

        func target(_ slot: PurchaseStep, legal: [Candidate]) -> Int? {
            guard slot.finishedNonBootBuilt >= 2,
                  !slot.built.contains(where: { includes($0.item.id) }) else { return nil }
            let ownsPart = Shop.proactiveWounds.intersects(slot.inventory)
            if ownsPart && slot.built.count < 5 { return nil }
            let penLocked = Shop.locksOutReminder.intersects(slot.inventory)
            if needsSecondCore && !penLocked &&
                slot.built.filter({ Shop.onHitInvestment.contains($0.item.purchaseFormID ?? $0.item.id) }).count < 2 {
                return nil
            }
            let magic = converted == .bonusADToAP || (converted == nil && slot.existingAP >= 80)
            // Leave the penetration slot for the mixed on-hit payoff unless
            // crit, an owned recipe, or armor pressure warrants a combined answer.
            let combine = !penLocked && !magic &&
                (critPath || slot.inventory.contains(ID.lastWhisper) || (armor && slot.built.count >= 5))
            var choices = [magic ? ID.morellonomicon : ID.chempunkChainsword]
            if !penLocked { choices.insert(ID.mortalReminder, at: combine ? 0 : 1) }
            if onHit || magic { choices.append(magic ? ID.chempunkChainsword : ID.morellonomicon) }
            return choices.first { id in legal.contains { $0.item.id == id } }
        }

        func bonus(_ slot: PurchaseStep) -> Double {
            if Shop.proactiveWounds.intersects(slot.inventory) { return 12 }
            if !mustCover { return 22 }
            return slot.built.count >= 5 ? 54 : 34
        }

        func reserveLastSlot(_ slot: PurchaseStep) -> Bool {
            mustCover && slot.built.count >= 5 && !Shop.proactiveWounds.intersects(slot.inventory)
        }

        static func cue(_ id: Int) -> String {
            id == ID.mortalReminder ? "Cut healing while penetrating armor." :
                "Cut healing without replacing your penetration slot."
        }
    }
}
