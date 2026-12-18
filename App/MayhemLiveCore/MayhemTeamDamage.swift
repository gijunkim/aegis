extension MayhemBuildPlanner {
    /// Compare each recipient against the same targets, with and without the
    /// debuff. Resistance totals are estimated from level, items and
    /// permanent bonuses. Active kit debuffs and stack uptime are unknown. Only the bounded marginal difference is scored.
    struct TeamDamage {
        var armorTargets = 0
        var magicTargets = 0
        var cleaver = 0.0
        var bloodletter = 0.0
        var mask = 0.0
        private var physicalCaster = false
        private var sustainedMagic = false
        private var closeRange = false

        static func resistance(_ initial: Double, kitShred: Double = 0, itemShred: Double = 0,
                               penetration: Double = 0, flatPenetration: Double = 0) -> Double {
            let reduced = initial * (1 - kitShred) * (1 - itemShred)
            return max(0, reduced * (1 - penetration) - flatPenetration)
        }

        static func physicalTarget(_ enemy: MayhemPlayer, catalog: MayhemCatalog, armor: Double, hp: Double) -> Bool {
            let key = MayhemCatalogDecoder.normalizeChampionKey(enemy.championKey)
            return armor >= 40 || hp >= 700 || catalog.champions[key]?.tags.contains(.tank) == true
        }

        init(context: MayhemContext, catalog: MayhemCatalog, pressure: Pressure) {
            let key = MayhemCatalogDecoder.normalizeChampionKey(context.championKey)
            let classes = catalog.champions[key]?.tags ?? []
            physicalCaster = (classes.contains(.fighter) && !classes.contains(.marksman)) ||
                MayhemChampionTraits[key].has(.physicalCaster)
            closeRange = classes.contains(.tank) || (classes.contains(.fighter) && !classes.contains(.marksman)) ||
                MayhemChampionTraits[key].has(.closeRangeCaster)
            sustainedMagic = closeRange || MayhemChampionTraits[key].has(.sustainedMagic)

            var armor: [Double] = [], mr: [Double] = []
            for (index, enemy) in context.enemies.enumerated() {
                let hp = pressure.itemHealth[index]
                if Self.physicalTarget(enemy, catalog: catalog, armor: pressure.itemArmor[index], hp: hp) || pressure.enemyArmorTotals[index] >= 140 {
                    armor.append(pressure.enemyArmorTotals[index])
                }
                let roles = catalog.champions[MayhemCatalogDecoder.normalizeChampionKey(enemy.championKey)]?.tags ?? []
                if pressure.itemMR[index] >= 35 || hp >= 700 || roles.contains(.tank) || pressure.enemyMRTotals[index] >= 95 {
                    mr.append(pressure.enemyMRTotals[index])
                }
            }
            armorTargets = armor.count
            magicTargets = mr.count
            guard context.allies.count >= 2, armorTargets >= 2 || magicTargets >= 2 else { return }

            func marginalGain(_ targets: [Double], _ items: [MayhemItem], magic: Bool) -> Double {
                guard !targets.isEmpty else { return 0 }
                let percent = min(1, items.map { stat($0, magic ? "MagicPenetrationFraction" : "ArmorPenetrationFraction") }.max() ?? 0)
                let flat = items.reduce(0.0) { $0 + stat($1, magic ? "FlatMagicPenetration" : "Lethality") }
                return targets.reduce(0.0) { sum, resist in
                    let before = Self.resistance(resist, penetration: percent, flatPenetration: flat)
                    let after = Self.resistance(resist, itemShred: 0.30, penetration: percent, flatPenetration: flat)
                    return sum + (before - after) / (100 + after)
                } / Double(targets.count)
            }
            var adGains: [Double] = [], apGains: [Double] = []
            var equipped = Set<Int>()
            for ally in context.allies {
                let allyKey = MayhemCatalogDecoder.normalizeChampionKey(ally.championKey)
                let roles = catalog.champions[allyKey]?.tags ?? []
                let gear = ally.items.compactMap { catalog.items[$0] }
                equipped.formUnion(ally.items)
                equipped.formUnion(gear.compactMap(\.purchaseFormID))
                let ad = gear.reduce(0.0) { $0 + stat($1, "FlatPhysicalDamageMod") }
                let ap = gear.reduce(0.0) { $0 + stat($1, "FlatMagicDamageMod") }
                let noInvestment = ad < 25 && ap < 40
                let physicalRole = !roles.contains(.mage) && (roles.contains(.marksman) ||
                    (roles.first == .fighter && !MayhemChampionTraits[allyKey].has(.magicFighter)))
                let magicRole = roles.first == .mage || MayhemChampionTraits[allyKey].has(.magicAlly)
                if (ad >= 25 && ad > ap * 0.75) || (noInvestment && physicalRole) {
                    adGains.append(marginalGain(armor, gear, magic: false))
                } else if (ap >= 40 && ap > ad && gear.contains(where: { stat($0, "FlatMagicDamageMod") > 0 && !MayhemItemTaxonomy.isEnchanterSupportItem($0) })) ||
                            (noInvestment && magicRole) {
                    apGains.append(marginalGain(mr, gear, magic: true))
                }
            }
            // One ordinary guide step and its pick-rate prior are worth up to
            // 37 points. Let two damage dealers contest it after the first core.
            func priority(_ gains: [Double]) -> Double {
                30 + min(10, 60 * gains.reduce(0, +) / Double(gains.count)) + 2 * Double(gains.count - 2)
            }
            if armorTargets >= 2, adGains.count >= 2, !equipped.contains(MayhemItemID.blackCleaver) { cleaver = priority(adGains) }
            if magicTargets >= 2, apGains.count >= 2 {
                if !equipped.contains(MayhemItemID.bloodlettersCurse) { bloodletter = priority(apGains) }
                // A nearby magic damage amplifier is separate from resistance reduction.
                if !equipped.contains(MayhemItemID.abyssalMask) { mask = 24 + 2 * Double(apGains.count) }
            }
        }

        func bonus(_ id: Int, for profile: Profile) -> Double {
            guard !profile.isEnchanter, profile.conversion == nil else { return 0 }
            switch id {
            case MayhemItemID.blackCleaver where physicalCaster && profile.favorsAD && !profile.armoredImpact: return cleaver
            case MayhemItemID.bloodlettersCurse where sustainedMagic && profile.favorsAP && !profile.tank: return bloodletter
            case MayhemItemID.abyssalMask where closeRange && (profile.tank || profile.favorsAP): return mask
            default: return 0
            }
        }

        static func cue(_ id: Int) -> String {
            switch id {
            case MayhemItemID.blackCleaver: return "Stack armor shred before your physical carries commit."
            case MayhemItemID.bloodlettersCurse: return "Keep spells ticking to shred MR for your team."
            default: return "Stay close to amplify allied magic damage."
            }
        }
    }
}
