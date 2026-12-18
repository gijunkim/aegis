import Foundation
import MayhemLiveCore

/// Evaluates how an offered augment fits both the live enemy team composition
/// (tanks, AP/AD skew, healing, heavy CC, dive vs. poke, squishy roster)
/// and your allied team composition (missing frontline, teamwide resist shred,
/// hypercarry buff recipients). Pure, deterministic, <0.1 ms per card.
public struct MayhemCompAugmentFit: Equatable, Sendable {
    public let delta: Int
    public let badgeTag: String?
    public let reasons: [String]

    public static let neutral = Self(delta: 0, badgeTag: nil, reasons: [])

    public struct MatchProfile: Equatable, Sendable {
        let spikes: MayhemEnemySpikes
        let enemyCount: Int
        let allyCount: Int
        let enemyFrontline: Int
        let enemySquishies: Int
        let enemyAP: Double
        let enemyAD: Double
        let enemyHealing: Int
        let enemyCC: Int
        let enemyDive: Int
        let enemyPoke: Int
        let allyFrontlineExcludingPlayer: Int
        let allyCarriesExcludingPlayer: Int
        let allyAP: Double
        let allyAD: Double
        let playerCanFrontline: Bool
        let playerIsSupportOrEnchanter: Bool
        let playerIsBacklineCarry: Bool
        let attackCarry: Bool
        let spellCarry: Bool
        let playerCanMixDamage: Bool
        let mobileAttacker: Bool
        let allySupports: Int
        let enemyShielding: Bool
        let heavySustain: Bool
        let needsDedicatedMR: Bool
        let build: MayhemBuildEvidence
        let round: Int
    }

    // MARK: - Comp Snapshot

    public static func profile(context: MayhemContext, catalog: MayhemCatalog) -> MatchProfile {
        func normalizedKey(_ raw: String) -> String { MayhemCatalogDecoder.normalizeChampionKey(raw) }
        func classes(for key: String) -> Set<MechanicTag> { Set(catalog.champions[key]?.tags ?? []) }

        func damageContribution(key: String, itemIDs: [Int], plan: MayhemBuildIntent = .auto) -> (ap: Double, ad: Double) {
            let gear = itemIDs.compactMap { catalog.items[$0] }
            let itemAP = gear.reduce(0.0) { $0 + ($1.stats["FlatMagicDamageMod"] ?? 0) }
            let itemAD = gear.reduce(0.0) { $0 + ($1.stats["FlatPhysicalDamageMod"] ?? 0) }
            if itemAP >= 100 && itemAP > itemAD * 1.5 { return (1.0, 0.0) }
            if itemAD >= 65 && itemAD > itemAP * 1.5 { return (0.0, 1.0) }
            // Until actual purchases resolve a flex pick, use the same role
            // as the declared core. Allies and enemies always use observations.
            switch plan {
            case .auto: break
            case .tank: return (0.25, 0.25)
            case .enchanter: return (0, 0)
            case .onHit: return (0.5, 0.5)
            case .apBurn, .apBurst: return (1, 0)
            case .drain: return MayhemChampionTraits[key].has(.magicDrain) ? (1, 0) : (0, 1)
            case .bruiser, .crit, .lethality: return (0, 1)
            }
            let tags = catalog.champions[key]?.tags ?? []
            switch MayhemChampSelectAdvisor.damageProfile(for: key, tags: tags) {
            case .hybrid: return (0.5, 0.5)
            case .tank: return (0.25, 0.25)
            case .support: return (0, 0)
            case .ap: return (1, 0)
            case .ad: return tags.isEmpty ? (0, 0) : (0, 1)
            }
        }

        func isFrontlinePlayer(key: String, itemIDs: [Int]) -> Bool {
            let tags = classes(for: key)
            if tags.contains(.tank) || MayhemChampionTraits[key].has(.frontline) { return true }
            let gear = itemIDs.compactMap { catalog.items[$0] }
            let bonusHP = gear.reduce(0.0) { $0 + ($1.stats["FlatHPPoolMod"] ?? 0) }
            let bonusResists = gear.reduce(0.0) { $0 + ($1.stats["FlatArmorMod"] ?? 0) + ($1.stats["FlatSpellBlockMod"] ?? 0) }
            return bonusHP >= 500 && bonusResists >= 40
        }

        var enemyFrontline = 0
        var enemySquishies = 0
        var enemyAP = 0.0
        var enemyAD = 0.0
        let pressure = MayhemBuildPlanner.pressure(context, catalog)
        var enemyCC = 0
        var enemyDive = 0
        var enemyPoke = 0

        for enemy in context.enemies {
            let key = normalizedKey(enemy.championKey)
            let tags = classes(for: key)
            let front = isFrontlinePlayer(key: key, itemIDs: enemy.items)
            if front { enemyFrontline += 1 }
            else if !tags.intersection([.marksman, .mage, .assassin, .support]).isEmpty || MayhemChampionTraits[key].has(.magicDamage) || MayhemChampionTraits[key].has(.poke) {
                enemySquishies += 1
            }

            let dmg = damageContribution(key: key, itemIDs: enemy.items)
            enemyAP += dmg.ap
            enemyAD += dmg.ad

            if catalog.champions[key]?.hasReducibleSpellCC == true || MayhemChampionTraits[key].has(.heavyCC) {
                enemyCC += 1
            }
            if MayhemChampionTraits[key].has(.diveEngage) ||
                ((tags.contains(.assassin) && !tags.contains(.marksman) || MayhemChampionTraits[key].has(.diver)) &&
                 !MayhemChampionTraits[key].has(.poke)) {
                enemyDive += 1
            }
            if MayhemChampionTraits[key].has(.poke) || (tags.contains(.marksman) && !MayhemChampionTraits[key].has(.diveEngage)) {
                enemyPoke += 1
            }
        }

        let playerKey = normalizedKey(context.championKey)
        let playerTags = classes(for: playerKey)
        let build = MayhemBuildEvidence(context: context, catalog: catalog)
        let intent = build.intent
        let traits = MayhemChampionTraits[playerKey]
        // One shared AP proc is useful for attack synergy without taking a
        // flex fighter out of the frontline when nobody else can engage.
        let defaultRole = intent == .auto || (intent == .onHit && !build.committedOnHit)
        let playerFront = defaultRole ? isFrontlinePlayer(key: playerKey, itemIDs: context.ownedItemIDs) || playerTags.contains(.fighter)
            : [.tank, .bruiser, .drain].contains(intent)
        let playerSupport = intent == .auto ? catalog.champions[playerKey]?.tags.first == .support || traits.has(.supportDamage)
            : intent == .enchanter
        let ranged = MayhemChampSelectAdvisor.isRangedCarry(key: playerKey, tags: Array(playerTags))
        let hybrid = traits.has(.hybridDamage) || traits.has(.magicOnHit) ||
            (playerTags.contains(.marksman) && playerTags.contains(.mage))

        var allyFront = 0
        var allyCarries = 0
        var allySupports = 0
        var allyAP = 0.0
        var allyAD = 0.0
        let playerDmg = damageContribution(key: playerKey, itemIDs: context.ownedItemIDs, plan: intent)
        allyAP += playerDmg.ap
        allyAD += playerDmg.ad

        for ally in context.allies {
            let key = normalizedKey(ally.championKey)
            let tags = classes(for: key)
            if isFrontlinePlayer(key: key, itemIDs: ally.items) { allyFront += 1 }
            if MayhemChampionTraits[key].has(.carryAlly) || tags.contains(.marksman) { allyCarries += 1 }
            if MayhemChampionTraits[key].has(.enchanter) || catalog.champions[key]?.tags.first == .support ||
                MayhemItemTaxonomy.enchanter.intersects(ally.items) { allySupports += 1 }
            let dmg = damageContribution(key: key, itemIDs: ally.items)
            allyAP += dmg.ap
            allyAD += dmg.ad
        }

        return MatchProfile(
            spikes: pressure.spikes, enemyCount: context.enemies.count,
            allyCount: context.allies.count,
            enemyFrontline: enemyFrontline,
            enemySquishies: enemySquishies,
            enemyAP: enemyAP,
            enemyAD: enemyAD,
            enemyHealing: pressure.healingThreat,
            enemyCC: enemyCC,
            enemyDive: enemyDive,
            enemyPoke: enemyPoke,
            allyFrontlineExcludingPlayer: allyFront,
            allyCarriesExcludingPlayer: allyCarries,
            allyAP: allyAP,
            allyAD: allyAD,
            playerCanFrontline: playerFront,
            playerIsSupportOrEnchanter: playerSupport,
            playerIsBacklineCarry: ranged && !playerFront && !playerSupport,
            attackCarry: [.crit, .onHit].contains(intent) || (intent == .auto &&
                (playerTags.contains(.marksman) || traits.has(.magicOnHit) || traits.has(.onHitMarksman))),
            spellCarry: [.apBurn, .apBurst].contains(intent) || (intent == .auto && playerTags.contains(.mage)),
            playerCanMixDamage: hybrid && build.conversion == nil,
            mobileAttacker: traits.has(.mobileAttacker),
            allySupports: allySupports, enemyShielding: pressure.hasShieldPressure,
            heavySustain: pressure.heavySustain, needsDedicatedMR: pressure.needsDedicatedMR, build: build,
            round: MayhemMetaPriors.slot(level: context.level,
                heldCount: context.heldSelectionConfirmed ? Set(context.heldAugmentIDs).count : 0)
        )
    }

    // MARK: - Champion interactions

    // A hard warning is reserved for a lost trigger or an essential skill.
    // A working interaction can still be a poor purchase or a weak overall pick.
    private static let trapThreshold = -12
    static func championInteraction(augment: MayhemAugment, championKey: String) -> (delta: Int, tag: String, reason: String)? {
        let key = MayhemCatalogDecoder.normalizeChampionKey(championKey)
        guard let effect = MayhemChampionTraits.interaction(augmentID: augment.id, championKey: key),
              MayhemAugmentItemGuide.bundled.entries[augment.id]?.matches(augment) == true else { return nil }
        let tag = effect.delta <= trapThreshold ? "CHAMP TRAP" : (effect.delta < 0 ? "KIT RISK" : "KIT SYNERGY")
        return (effect.delta, tag, effect.reason)
    }

    public static func championWarning(_ augment: MayhemAugment, championKey: String) -> String? {
        guard let hit = championInteraction(augment: augment, championKey: championKey), hit.delta <= trapThreshold else { return nil }
        return hit.reason
    }

    // MARK: - Augment Comp Evaluation

    public static func evaluate(augment: MayhemAugment, context: MayhemContext, catalog: MayhemCatalog,
                         matchProfile: MatchProfile? = nil, equipmentCredit: Int? = nil) -> Self {
        let champHit = championInteraction(augment: augment, championKey: context.championKey)
        if let champHit, champHit.delta <= trapThreshold {
            // Hard champion traps override normal comp heuristics so players never get baited.
            return Self(delta: champHit.delta, badgeTag: champHit.tag, reasons: [champHit.reason])
        }

        let match = matchProfile ?? profile(context: context, catalog: catalog)
        let counter = match.spikes.counter(augment)
        let effect = MayhemAugmentSemantics.resolve(name: augment.name, matching: .caseInsensitive)
        let hints = MayhemAugmentSemantics.CompositionHints(name: augment.name)
        let armoredImpact = augment.id == MayhemAugmentID.armoredImpact && effect == .armoredImpact
        let drawYourSword = augment.id == MayhemAugmentID.drawYourSword && effect == .drawYourSword
        let text = MayhemCatalogDecoder.plainText(augment.effect).lowercased()
        let tags = Set(augment.tags).union(MayhemCatalogDecoder.inferredTags(from: augment.effect))

        // Classify augment comp axes from catalog text + tags.
        let (armorShred, magicShred) = MayhemAugmentSemantics.resistanceReduction(text)
        let isArmorPenOrShred = tags.contains(.armorPenetration)
            || text.contains("armor penetration")
            || armorShred
            || hints.penetration
        let isMagicPenOrShred = tags.contains(.magicPenetration)
            || text.contains("magic penetration")
            || magicShred
            || hints.penetration
        let isMaxHealthShred = text.contains("target's max")
            || text.contains("target's maximum health")
            || text.contains("enemy's max")
            || text.contains("more maximum health than you")
            || hints.tankShredder
        let isTankKiller = isArmorPenOrShred || isMagicPenOrShred || isMaxHealthShred
        let isTeamShred = armorShred || magicShred || hints.erosion

        let isAntiHeal = tags.contains(.antiHeal) || text.contains("grievous wounds")
        let breaksShields = MayhemAugmentSemantics.breaksShields(text)

        let grantsArmor = !armoredImpact && (tags.contains(.armor) || text.contains("bonus armor") || text.contains("gain armor") || text.contains("physical damage reduction"))
            && !isArmorPenOrShred
        let grantsMR = (tags.contains(.magicResist) || text.contains("magic resist") || text.contains("magic shield"))
            && !isMagicPenOrShred
        let grantsGeneralDurability = !isMaxHealthShred && (tags.contains(.health)
            || MayhemAugmentSemantics.hasTrait(.durability, effect: effect)
            || tags.contains(.frontline)
            || text.contains("damage reduction")
            || text.contains("take less damage")
            || text.contains("gain health")
            || text.contains("maximum health")
            || hints.durability)

        let isAntiCC = tags.contains(.tenacity)
            || text.contains("tenacity")
            || text.contains("unstoppable")
            || text.contains("spell shield")
            || text.contains("immune to crowd control")
            || text.contains("cleanse")
            || hints.antiControl

        let isRangeOrPokeCounter = !drawYourSword && (text.contains("attack range")
            || text.contains("bonus range")
            || text.contains("health regeneration")
            || text.contains("regenerate")
            || text.contains("restore health")
            || hints.pokeDefense)

        let isAntiDive = text.contains("nearby enemies") && (text.contains("slow") || text.contains("knock") || text.contains("exhaust") || text.contains("damage reduction"))
            || text.contains("invulnerable")
            || text.contains("stasis")
            || text.contains("shield yourself")
            || MayhemAugmentSemantics.hasTrait(.defense, effect: effect)
            || hints.diveDefense

        let isAllyBuff = text.contains("allies")
            || text.contains("an ally")
            || text.contains("your ally")
            || text.contains("ally champion")
            || hints.allyBuff

        let isSquishyBurst = text.contains("execute")
            || text.contains("lethality")
            || text.contains("below ") && text.contains("health")
            || hints.burst

        var totalDelta = 0
        var hits: [(weight: Int, tag: String, reason: String)] = []

        if let counter, !isAntiHeal || match.enemyHealing < 2 {
            totalDelta += counter.points
            hits.append((counter.points, counter.label, counter.reason))
        }
        if armoredImpact && context.enemies.contains(where: { $0.items.contains(MayhemItemID.blackCleaver) }) {
            totalDelta -= 4
            hits.append((-4, "ARMOR SHRED", "Enemy Black Cleaver cuts both your armor and Impact damage. Burst before it stacks."))
        }
        if drawYourSword && match.enemyCC >= 3 {
            totalDelta -= 5
            hits.append((-5, "MELEE RISK", "Wait for enemy crowd control before committing to melee range."))
        }

        // 1. Enemy frontline / tank shred
        if match.enemyCount >= 3 && isTankKiller {
            if match.enemyFrontline >= 3 {
                let d = isMaxHealthShred ? 6 : 5
                totalDelta += d
                hits.append((d, "VS TANKS", "High shred value vs \(match.enemyFrontline) enemy tanks/bruisers"))
            } else if match.enemyFrontline == 2 {
                let d = isMaxHealthShred ? 4 : 3
                totalDelta += d
                hits.append((d, "VS TANKS", "Elevated shred value vs 2 enemy tanks/bruisers"))
            } else if counter == nil && isMaxHealthShred && match.enemyFrontline == 0 && match.enemySquishies >= 4 {
                totalDelta -= 2
                hits.append((-2, "OFF-COMP", "Low tank-shred value into 0 enemy frontline"))
            }
        }

        // 2. Teamwide resist shred amplification
        if match.allyCount >= 2 && isTeamShred {
            if (magicShred || hints.erosion) && match.allyAP >= 3.0 {
                totalDelta += 2
                hits.append((2, "TEAM SHRED", "Magic shred amplifies your heavy AP team"))
            } else if (armorShred || hints.erosion) && match.allyAD >= 3.0 {
                totalDelta += 2
                hits.append((2, "TEAM SHRED", "Armor shred amplifies your heavy AD team"))
            }
        }

        // 3. Enemy healing / sustain
        if (match.enemyCount >= 3 || match.heavySustain) && isAntiHeal {
            if match.enemyHealing >= 3 || (match.heavySustain && match.enemyHealing == 1 && counter == nil) {
                totalDelta += 6
                hits.append((6, "VS HEAL", "Counters heavy enemy sustain (\(match.enemyHealing) healers/sustain threats)"))
            } else if match.enemyHealing == 2 {
                totalDelta += 4
                hits.append((4, "VS HEAL", "Useful anti-heal vs 2 enemy sustain threats"))
            } else if match.enemyHealing == 0 {
                totalDelta -= 2
                hits.append((-2, "OFF-COMP", "Minimal enemy healing to counter"))
            }
        }
        if match.enemyShielding && breaksShields && counter == nil {
            totalDelta += 3
            hits.append((3, "VS SHIELDS", "Break repeated shields before your team commits."))
        }

        // 4. Enemy damage skew (Heavy AD vs Heavy AP)
        let heavyAD = match.enemyAD >= 3.2 && match.enemyAD >= match.enemyAP * 1.75
        let heavyAP = match.enemyAP >= 3.2 && match.enemyAP >= match.enemyAD * 1.75
        if match.enemyCount >= 3 {

            if grantsArmor && !grantsMR {
                if heavyAD {
                    let d = match.enemyAD >= 4.2 ? 6 : 4
                    totalDelta += d
                    hits.append((d, "VS HEAVY AD", "High armor value vs heavy physical enemy comp"))
                } else if heavyAP && match.enemyAD <= 1.2 {
                    totalDelta -= 3
                    hits.append((-3, "OFF-COMP", "Armor has low value vs heavy AP enemy comp"))
                }
            }
            if grantsMR && !grantsArmor {
                if heavyAP {
                    let d = match.enemyAP >= 4.2 ? 6 : 4
                    totalDelta += d
                    hits.append((d, "VS HEAVY AP", "High magic resist value vs heavy AP enemy comp"))
                } else if heavyAD && match.enemyAP <= 1.2 {
                    totalDelta -= 3
                    hits.append((-3, "OFF-COMP", "Magic resist has low value vs heavy AD enemy comp"))
                }
            }
        }

        // 5. Enemy heavy CC
        if match.enemyCount >= 3 && isAntiCC {
            if match.enemyCC >= 4 {
                totalDelta += 6
                hits.append((6, "VS HEAVY CC", "Counters heavy enemy CC (\(match.enemyCC) threats)"))
            } else if match.enemyCC == 3 {
                totalDelta += 4
                hits.append((4, "VS HEAVY CC", "Strong tenacity/protection vs 3 enemy CC threats"))
            }
        }

        if !drawYourSword && (match.enemyCC >= 3 || match.enemyDive >= 3) &&
            (text.contains("attack range") || hints.range || tags.contains(.movementSpeed)) {
            totalDelta += 2
            hits.append((2, "VS ENGAGE", "Keep distance from their engage."))
        }

        // 6. Allied missing frontline
        let matchingResist = (grantsArmor && !heavyAP) || (grantsMR && !heavyAD)
        if match.allyCount >= 2 && match.allyFrontlineExcludingPlayer == 0 &&
            (grantsGeneralDurability || (grantsArmor && grantsMR) || (match.playerCanFrontline && matchingResist)) {
            let d = match.playerCanFrontline ? 4 : 2
            totalDelta += d
            hits.append((d, "NEEDS FRONTLINE", "Adds needed durability with 0 allied frontline"))
        }

        let targetedResist = grantsArmor != grantsMR && ((grantsArmor && heavyAD) || (grantsMR && heavyAP))
        let tacticalDefense = (isAntiCC && match.enemyCC >= 3) || (isAntiDive && match.enemyDive >= 3) ||
            (isRangeOrPokeCounter && match.enemyPoke >= 3) || targetedResist || counter != nil
        // Health plus an offensive multiplier still scales the carry's damage.
        let defense = (grantsArmor || grantsMR || grantsGeneralDurability || tags.contains(.tank)) && effect != .goliath &&
            !isTankKiller && !isAllyBuff && !isAntiHeal && !breaksShields &&
            tags.isDisjoint(with: [.attackSpeed, .onHit, .attackDamage, .abilityPower, .magicDamage, .physicalDamage, .trueDamage])
        let situation = situational(augment, effect: effect, tags: tags, match: match, context: context,
                                    defense: defense, tacticalDefense: tacticalDefense, credited: equipmentCredit)
        // A generic preference cannot turn a documented kit conflict into
        // a positive synergy. Preserve hard traps and softer warnings alike.
        for hit in situation where hit.weight < 0 || (champHit?.delta ?? 0) >= 0 {
            totalDelta += hit.weight
            hits.append(hit)
        }

        // 7. Enemy ranged poke vs melee dive
        if match.enemyCount >= 3 {
            if isRangeOrPokeCounter && match.enemyPoke >= 3 {
                let d = match.enemyPoke >= 4 ? 5 : 3
                totalDelta += d
                hits.append((d, "VS POKE", "Helps match or sustain through enemy poke comp"))
            }
            if isAntiDive && match.enemyDive >= 3 {
                let d = match.enemyDive >= 4 ? 5 : 3
                totalDelta += d
                hits.append((d, "VS DIVE", "Strong survival tool vs enemy dive/engage comp"))
            }
        }

        // 8. Allied hypercarry buff value
        if match.allyCount >= 2 && isAllyBuff && match.allyCarriesExcludingPlayer >= 2 {
            let d = match.allyCarriesExcludingPlayer >= 3 ? 5 : 3
            totalDelta += d
            hits.append((d, "ALLY CARRY", "Buffs \(match.allyCarriesExcludingPlayer) allied carries"))
        }

        // 9. Squishy enemy burst/execute
        if match.enemyCount >= 3 && isSquishyBurst && match.enemySquishies >= 4 && match.enemyFrontline == 0 {
            totalDelta += 3
            hits.append((3, "VS SQUISHIES", "High burst/execute value vs squishy enemy lineup"))
        }

        if let champHit {
            totalDelta += champHit.delta
            hits.append((champHit.delta, champHit.tag, champHit.reason))
        }

        let clamped = max(-6, min(10, totalDelta))
        guard clamped != 0, !hits.isEmpty else { return .neutral }

        let primaryHit: (weight: Int, tag: String, reason: String)?
        if clamped > 0 {
            primaryHit = hits.filter { $0.weight > 0 }.max { $0.weight < $1.weight }
        } else {
            primaryHit = hits.filter { $0.weight < 0 }.min { $0.weight < $1.weight }
        }

        let badgeTag: String?
        if clamped >= 3 {
            badgeTag = primaryHit?.tag
        } else if clamped <= -3 {
            badgeTag = primaryHit?.tag ?? "OFF-COMP"
        } else {
            badgeTag = nil
        }

        let orderedReasons = hits
            .sorted { abs($0.weight) > abs($1.weight) }
            .prefix(2)
            .map(\.reason)

        return Self(delta: clamped, badgeTag: badgeTag, reasons: orderedReasons)
    }
}
