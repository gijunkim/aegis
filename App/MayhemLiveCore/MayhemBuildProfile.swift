import Foundation

/// Infer a route’s damage delivery, combat role and stat conversion from one guide.
extension MayhemBuildPlanner {
    public struct Profile: Equatable, Sendable {
        public internal(set) var intent: MayhemBuildIntent = .auto
        var ap: Double = 0
        var ad: Double = 0
        var attacks = false
        public internal(set) var tank = false
        public internal(set) var support = false
        public internal(set) var carry = false
        public internal(set) var conversion: MayhemStatConversion?
        var hasApToAdConversion: Bool { conversion?.direction == .apToBonusAD }
        var physicalDamage = false
        var magicDamage = false
        var marksmanClass = false
        var fighterClass = false
        var usesPhysicalPenetration: Bool { physicalDamage || (attacks && favorsAD && marksmanClass) }
        var usesMagicPenetration: Bool {
            magicDamage || (mageClass && favorsAP && !physicalDamage && !isEnchanter && conversion == nil)
        }
        var assassinClass = false
        var mageClass = false
        var usesMana = true
        var pivotedFromTankGuide = false
        var squishyCarry: Bool { (assassinClass || mageClass || marksmanClass) && !tank }
        var spellRotation = false
        var onHitDelivery = false
        var armoredImpact = false
        var butterflies = false
        var marksmage = false
        public var favorsAP: Bool { ap > ad + 0.3 }
        public var favorsAD: Bool { ad > ap + 0.3 }
        public var isEnchanter: Bool { support && !carry && !tank }

        public var weaponOfDestinyChoices: [Int] {
            if isEnchanter { return [MayhemItemID.dawncore] }
            if tank && !carry { return MayhemItemTaxonomy.Opening.destinyTank }
            if favorsAP { return MayhemItemTaxonomy.Opening.destinyAP }
            return attacks ? MayhemItemTaxonomy.Opening.destinyAttacks : MayhemItemTaxonomy.Opening.destinyAD
        }

        public func offensiveStats(for item: MayhemItem) -> (bonusAD: Double, abilityPower: Double) {
            stats(item, conversion: conversion)
        }

        public func acceptsSynergy(_ item: MayhemItem, usesAttackSpeed: Bool = false) -> Bool {
            if isEnchanter && (item.purchaseFormID ?? item.id) == MayhemItemID.heartsteel { return false }
            if MayhemItemTaxonomy.isEnchanterSupportItem(item) { return support && !carry && !favorsAD }
            if !attacks && !usesAttackSpeed && (MayhemItemTaxonomy.isMarksmanProcASItem(item) || MayhemItemTaxonomy.onHitAmplifiers.contains(item.id) ||
                (stat(item, "PercentAttackSpeedMod") > 0 && tags(item).contains(.onHit))) { return false }
            let effective = offensiveStats(for: item)
            if favorsAD && effective.abilityPower > 0 && effective.bonusAD == 0 { return false }
            if favorsAP && effective.bonusAD > 0 && effective.abilityPower == 0 { return false }
            if isEnchanter {
                // Utility haste and defenses still fit. Offensive AP and penetration do not.
                let mechanics = tags(item)
                return effective.abilityPower == 0 && effective.bonusAD == 0 &&
                    !mechanics.contains(.magicPenetration) && stat(item, "FlatMagicPenetration") == 0 &&
                    !mechanics.isDisjoint(with: [.haste, .armor, .magicResist, .health, .movementSpeed])
            }
            return true
        }
        var concept: String {
            if intent != .auto { return intent.title }
            if let conversion {
                let destinationFit = conversion.direction == .bonusADToAP ? ap : ad
                if destinationFit < 0.5 { return attacks ? "Converted attack-delivery pivot" : "Unverified stat pivot" }
                if attacks { return conversion.direction == .bonusADToAP ? "Converted AP on-hit" : "Converted AD attacks" }
                return conversion.direction == .bonusADToAP ? "Converted AP core" : "Converted AD core"
            }
            if tank { return "Frontline durability" }
            if support && !carry { return "Support utility" }
            if spellRotation { return "AD spell rotation" }
            if attacks { return ap >= ad ? "AP on-hit" : "Attack damage carry" }
            return ap >= ad ? "AP spell core" : "Attack damage core"
        }
    }
    static func buildConcept(profile: Profile, equipment: [MayhemItem], context: MayhemContext, catalog: MayhemCatalog,
                             curatedSynergyItems: [Int: [Int]] = [:]) -> String {
        guard profile.conversion == nil, profile.intent == .auto else { return profile.concept }
        let held = context.heldSelectionConfirmed ? context.heldAugmentIDs.compactMap { catalog.augments[$0] } : []
        let rules = held.compactMap(MayhemDamageProcOffers.itemProcRule)
        if equipment.contains(where: MayhemDamageProcOffers.hasDamageProc) {
            if rules.contains(.critical) { return "Item damage + crit" }
            if rules.contains(.amplified) { return "Amplified item damage" }
        }
        if profile.ap > 0, activeManaCard(context: context, held: held) != nil,
           equipment.contains(where: { $0.evidence == .source && stat($0, "FlatMPPoolMod") > 0 }) {
            return "Mana-stacking AP"
        }
        let coreIDs = Set(equipment.filter { !$0.isBoot }
            .map { $0.purchaseFormID ?? $0.id })
        if let card = held.first(where: { !coreIDs.isDisjoint(with: curatedSynergyItems[$0.id] ?? []) }) {
            return "\(profile.concept) · \(card.name)"
        }
        if profile.attacks, !profile.spellRotation, profile.ad > profile.ap {
            if equipment.filter({ tags($0).contains(.onHit) }).count >= 2 { return "Sustained on-hit damage" }
            if equipment.filter({ stat($0, "FlatCritChanceMod") > 0 }).count >= 2 { return "Crit attacks" }
        }
        return profile.concept
    }

    public static func profile(context: MayhemContext, catalog: MayhemCatalog, guide: [Int]) -> Profile {
        profile(context: context, catalog: catalog, guide: guide, applyConversion: true)
    }

    static func profile(context: MayhemContext, catalog: MayhemCatalog, guide: [Int], applyConversion: Bool) -> Profile {
        let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
        let champion = catalog.champions[key]
        let classes = Set(champion?.tags ?? [])
        let kit = Set(MayhemCatalogDecoder.inferredTags(from: champion?.effect ?? ""))
        var value = Profile(ap: classes.contains(.mage) ? 1 : 0,
            ad: !classes.intersection([.marksman, .fighter, .assassin]).isEmpty ? 1 : 0,
            attacks: classes.contains(.marksman) || kit.contains(.onHit),
            tank: classes.contains(.tank) && !classes.contains(.marksman) && !classes.contains(.mage),
            support: classes.contains(.support) && !classes.contains(.marksman),
            carry: !classes.intersection([.marksman, .mage, .assassin, .fighter]).isEmpty,
            conversion: applyConversion ? MayhemStatConversion.active(in: context, catalog: catalog) : nil)
        // Preserve distinct AP and AD guide concepts instead of mixing every
        // item that appeared anywhere in the champion's guide collection.
        let core = guide.prefix(3).compactMap { catalog.items[$0] }
        let gear = context.ownedItemIDs.compactMap { catalog.items[$0] }
        let owned = gear.filter(\.isFinishedCore)
        let attackGear = owned.contains {
            !MayhemItemTaxonomy.isPenetrationFinish($0) && (stat($0, "PercentAttackSpeedMod") > 0 ||
                stat($0, "FlatCritChanceMod") > 0 || $0.tags.contains(.onHit))
        }
        // Fighter/Assassin covers both Nilah and Ambessa. These kit identities are
        // available even on the first frame, before spell data has been enriched.
        let innateAttacker = classes.contains(.marksman) || MayhemChampionTraits[key].has(.attackFighter)
        let usesAttackGear = attackGear && (innateAttacker || !MayhemStatProjection.owned(context: context, catalog: catalog).consumesAttackSpeed)
        value.attacks = value.attacks || usesAttackGear || classes.contains(.onHit) || innateAttacker
        if (classes.contains(.mage) && !classes.contains(.marksman) && !classes.contains(.fighter)) ||
            MayhemChampionTraits[key].has(.magicAttacker) { value.ap = 1; value.ad = 0.2 }
        let visibleDamage = (core + gear)
            .reduce(into: Set<MechanicTag>()) { $0.formUnion(tags($1).intersection([.physicalDamage, .magicDamage])) }
        let spellDamage = Set(champion?.spellDamageTypes ?? [])
        value.physicalDamage = spellDamage.contains(.physicalDamage) || kit.contains(.physicalDamage) || visibleDamage.contains(.physicalDamage)
        value.magicDamage = spellDamage.contains(.magicDamage) || kit.contains(.magicDamage) || visibleDamage.contains(.magicDamage)
        value.marksmanClass = classes.contains(.marksman)
        value.fighterClass = classes.contains(.fighter)
        value.assassinClass = classes.contains(.assassin)
        value.mageClass = classes.contains(.mage)
        let resource = champion?.resourceType?.lowercased()
        value.usesMana = resource == nil || resource == "" || resource == "mana"
        if context.heldSelectionConfirmed && !value.hasApToAdConversion &&
            context.heldAugmentIDs.contains(where: { catalog.augments[$0]?.attackAPRatio != nil }) {
            value.marksmage = true
            value.physicalDamage = true // conditional source-proven attack proc, not AP's general damage type
        }
        let guideAP = core.reduce(0.0) { $0 + stat($1, "FlatMagicDamageMod") / 20 }
        let guideAD = core.reduce(0.0) { $0 + stat($1, "FlatPhysicalDamageMod") / 12 }
        // An on-hit AP purchase alongside an AD weapon is an intentional mixed core.
        // Comparing the summed stats alone can reject the guide's own AP purchase.
        let mixedAttackCore = core.contains {
            stat($0, "FlatMagicDamageMod") > 0 && stat($0, "FlatPhysicalDamageMod") == 0 &&
                stat($0, "PercentAttackSpeedMod") > 0 && tags($0).contains(.onHit)
        } && core.contains { stat($0, "FlatPhysicalDamageMod") > 0 && stat($0, "FlatMagicDamageMod") == 0 }
        if mixedAttackCore { value.ap = 1; value.ad = 1 }
        else if guideAP > guideAD * 1.35, guideAP > 0 { value.ap = 1; value.ad = 0.20 }
        else if guideAD > guideAP * 1.35, guideAD > 0 { value.ad = 1; value.ap = 0.20 }
        // A defensive core or health quest resolves a hybrid tank's opening role.
        if classes.contains(.tank) && value.carry {
            let defenses = core.filter(MayhemItemTaxonomy.defensiveItem)
            let healthQuest = context.heldSelectionConfirmed && context.heldAugmentIDs.contains { id in
                guard let augment = catalog.augments[id], augment.effect.localizedCaseInsensitiveContains("quest") else { return false }
                return (augment.linkedItemIDs ?? []).contains { target in
                    guard let item = catalog.items[target] else { return false }
                    return stat(item, "FlatHPPoolMod") > 0
                }
            }
            if defenses.count >= 2 || healthQuest || (owned.count >= 2 && owned.allSatisfy(MayhemItemTaxonomy.defensiveItem)) {
                value.tank = true
                value.carry = false
                value.ad = min(value.ad, 0.25)
                value.ap = min(value.ap, 0.25)
            }
        }
        // Isolated ability coefficients do not establish a champion's primary
        // damage pattern. They only supply a small fallback when the class and
        // ordered guide provide no destination-stat support at all.
        let spellTerms = champion?.spellScalings ?? []
        let apAbilities = Set(spellTerms.filter { $0.stat == .abilityPower }.map(\.ability))
        let adAbilities = Set(spellTerms.filter { $0.stat == .bonusAD || $0.stat == .totalAD }.map(\.ability))
        func offensiveAPItem(_ item: MayhemItem) -> Bool {
            stats(item, conversion: value.conversion).abilityPower > 0 && !MayhemItemTaxonomy.isEnchanterSupportItem(item) &&
                stat(item, "FlatPhysicalDamageMod") == 0 && tags(item).isDisjoint(with: [.healing, .shielding])
        }
        let apCore = owned.filter(offensiveAPItem)
        let investedAP = apCore.reduce(0.0) { $0 + stats($1, conversion: value.conversion).abilityPower }
        let supportPivot = value.support && !apCore.isEmpty && investedAP >= 60 && !owned.contains(where: MayhemItemTaxonomy.isEnchanterSupportItem)
        // A primary Support label alone incorrectly rejects the entire
        // observed damage opening on Pyke and Zilean.
        let damageGuide = (MayhemChampionTraits[key].has(.damageSupport) && core.contains(where: offensiveAPItem))
            || (MayhemChampionTraits[key].has(.physicalSupport) && core.contains { stat($0, "FlatPhysicalDamageMod") > 0 })
        if value.support, !supportPivot, apCore.count < 2, core.contains(where: MayhemItemTaxonomy.isEnchanterSupportItem) ||
            (champion?.tags.first == .support && !damageGuide) || (core.isEmpty && owned.contains(where: MayhemItemTaxonomy.isEnchanterSupportItem)) {
            value.carry = false
        }
        if core.isEmpty {
            let ownedAP = gear.reduce(0.0) { $0 + stat($1, "FlatMagicDamageMod") }
            let ownedAD = gear.reduce(0.0) { $0 + stat($1, "FlatPhysicalDamageMod") }
            if ownedAP >= 30 && ownedAD >= 25 { value.ap = 1; value.ad = 1 }
            else if ownedAP > ownedAD + 30 { value.ap = 1; value.ad = 0.2 }
            else if ownedAD > ownedAP + 25 { value.ad = 1; value.ap = 0.2 }
        }
        // Committed AP damage gear can change a tank/support's direction. A
        // sourced offensive proc or penetration also works before kit enrichment finishes.
        let offensiveAP = apCore.contains { !tags($0).isDisjoint(with: [.magicDamage, .magicPenetration]) }
        let tankMage = classes.contains(.tank) && classes.contains(.mage)
        let tankMagePivot = tankMage && !apCore.isEmpty && !owned.contains(where: MayhemItemTaxonomy.defensiveItem)
        if tankMagePivot || supportPivot || (apCore.count >= 2 && investedAP >= 100),
           tankMage || !apAbilities.isEmpty || offensiveAP,
           value.conversion?.direction != .apToBonusAD, value.tank || value.support {
            value.pivotedFromTankGuide = tankMage && value.tank
            value.ap = 1
            value.ad = min(value.ad, 0.2)
            value.tank = false
            value.carry = true
        }
        if core.isEmpty && !value.tank && apAbilities.count >= 2 && adAbilities.isEmpty {
            // A generic Fighter label does not prove bonus-AD scaling. Multiple
            // exact AP spell calculations can establish the offensive stat core.
            value.ap = 1; value.ad = min(value.ad, 0.15)
        }
        let kitText = (champion?.effect ?? "").lowercased()
        let shortAttackWindow = kitText.contains("attack speed to maximum for several attacks")
        let transforms = kitText.contains("transforms") && kitText.contains("stance")
        let attackGuide = core.contains { tags($0).contains(.onHit) && stat($0, "PercentAttackSpeedMod") > 0 }
        value.attacks = value.attacks || attackGuide
        value.onHitDelivery = kit.contains(.onHit) || attackGuide
        if MayhemChampionTraits[key].has(.meleeSpellCaster), !attackGear {
            value.attacks = false
        }
        if (MayhemChampionTraits[key].has(.stanceCaster) || (shortAttackWindow && transforms && adAbilities.count >= 2 && !attackGuide)) && !attackGear {
            value.attacks = false; value.spellRotation = true; value.marksmanClass = false
        }
        if value.ap == 0 && !apAbilities.isEmpty { value.ap = apAbilities.count > 1 ? 0.25 : 0.1 }
        if value.ad == 0 && !adAbilities.isEmpty { value.ad = adAbilities.count > 1 ? 0.25 : 0.1 }
        if context.heldSelectionConfirmed {
            if MayhemAugmentSemantics.contains(MayhemAugmentID.armoredImpact, in: context.heldAugmentIDs, catalog: catalog),
               classes.contains(.tank) || (classes.contains(.fighter) && !classes.contains(.marksman)) {
                value.armoredImpact = true
                value.physicalDamage = true
                if classes.contains(.tank), !supportPivot, apCore.isEmpty,
                   !owned.contains(where: { stat($0, "FlatPhysicalDamageMod") >= 35 }) {
                    value.tank = true
                    value.carry = false
                    value.ap = min(value.ap, 0.25)
                    value.ad = min(value.ad, 0.25)
                }
            }
            value.butterflies = MayhemAugmentSemantics.contains(MayhemAugmentID.enchantingButterflies,
                in: context.heldAugmentIDs, catalog: catalog) && value.isEnchanter
            if value.marksmage, value.attacks, !value.isEnchanter, !value.tank, !attackGear || !apCore.isEmpty {
                // AP itself now scales attacks. Preserve an existing AD core.
                value.ap = max(value.ap, 0.85)
            }
        }
        // Adjust the role used for item fit and marginal stats. Keep the kit,
        // damage types, confirmed triggers and conversion math intact.
        value.intent = context.buildIntent.effective(in: context, catalog: catalog)
        if value.intent != .auto {
            value.pivotedFromTankGuide = false
            value.tank = value.intent == .tank
            value.support = value.intent == .enchanter
            value.carry = !value.tank && !value.support
            value.butterflies = value.butterflies && value.support
            value.spellRotation = value.intent == .lethality
            switch value.intent {
            case .tank: value.ad = 0.2; value.ap = 0.2
            case .onHit:
                value.attacks = true; value.onHitDelivery = true
                value.ad = 1; value.ap = 1
            case .enchanter, .apBurn, .apBurst:
                value.ad = 0; value.ap = 1; value.attacks = value.marksmage
            case .drain where MayhemChampionTraits[key].has(.magicDrain):
                value.ap = 1; value.ad = 0
            case .crit, .bruiser, .lethality, .drain:
                value.ad = 1; value.ap = 0
                if value.intent == .crit { value.attacks = true }
            case .auto: break
            }
        }
        if let conversion = value.conversion {
            switch conversion.direction {
            // The augment supplies a stat conversion, not new champion ratios.
            // Preserve evidence for using the destination rather than creating it.
            case .bonusADToAP: value.ad = 0
            case .apToBonusAD: value.ap = 0
            }
        }
        return value
    }
    static func activeManaCard(context: MayhemContext, held: [MayhemAugment]) -> MayhemAugment? {
        guard context.heldSelectionConfirmed, held.count == context.heldAugmentIDs.count,
              let mana = held.first(where: MayhemEquipmentOffers.convertsItemMana),
              held.allSatisfy({ card in
                  card.id == mana.id || (card.evidence != .unknown && !card.effect.isEmpty &&
                      card.statConversion == nil && Set(card.tags).isDisjoint(with: [.convertsADToAP, .convertsAPToAD]) &&
                      !card.effect.localizedCaseInsensitiveContains("convert"))
              }) else { return nil }
        return mana
    }
}
