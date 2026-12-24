import Foundation

/// Platform IDs in catalog records, saved selections and combat snapshots.
public enum MayhemAugmentID {
    public static let titansResolve = 1001
    public static let apexInventor = 1002
    public static let backToBasics = 1004
    public static let weeWooWeeWoo = 1005
    public static let bladeWaltz = 1006
    public static let bluntForce = 1007
    public static let celestialBody = 1013
    public static let circleOfDeath = 1015
    public static let courageOfTheColossus = 1018
    public static let dashing = 1019
    public static let dawnbringersResolve = 1020
    public static let deft = 1022
    public static let earthwake = 1027
    public static let erosion = 1028
    public static let etherealWeapon = 1029
    public static let eureka = 1030
    public static let veilOfWarding = 1034
    public static let firstAidKit = 1037
    public static let goliath = 1041
    public static let infernalConduit = 1045
    public static let infernalSoul = 1046
    public static let itsCritical = 1047
    public static let jeweledGauntlet = 1048
    public static let masterOfDuality = 1054
    public static let mindToMatter = 1056
    public static let mountainSoul = 1057
    public static let mysticPunch = 1058
    public static let oceanSoul = 1060
    public static let outlawsGrit = 1063
    public static let scopierWeapons = 1071
    public static let sonicBoom = 1076
    public static let soulSiphon = 1077
    public static let symphonyOfWar = 1079
    public static let tankItOrLeaveIt = 1080
    public static let tapDancer = 1081
    public static let typhoon = 1087
    public static let ultimateRevolution = 1088
    public static let vulnerability = 1092
    public static let windspeakersBlessing = 1095
    public static let breadAndButter = 1103
    public static let minionmancer = 1104
    public static let ultimateUnstoppable = 1112
    public static let scopiestWeapons = 1115
    public static let criticalHealing = 1118
    public static let marksmage = 1129
    public static let magicMissile = 1133
    public static let drawYourSword = 1134
    public static let goredrink = 1138
    public static let allForYou = 1141
    public static let breadAndJam = 1150
    public static let breadAndCheese = 1151
    public static let steelYourHeart = 1152
    public static let scopedWeapons = 1170
    public static let bigBrain = 1180
    public static let heavyHitter = 1181
    public static let giantSlayer = 1195
    public static let stackosaurusRex = 1204
    public static let adapt = 1205
    public static let escapade = 1206
    public static let itsKillingTime = 1211
    public static let spinToWin = 1214
    public static let dualWield = 1225
    public static let clownCollege = 1310
    public static let overflow = 1311
    public static let proteinShake = 1324
    public static let glassCannon = 1325
    public static let finalForm = 1344
    public static let ultimateAwakening = 1349
    public static let tankEngine = 1353
    public static let shrinkEngine = 1373
    public static let infiniteRecursion = 1388
    public static let phenomenalEvil = 1390
    public static let hextechSoul = 1416
    public static let zealot = 2009
    public static let doubleTap = 2010
    public static let puristCaster = 2018
    public static let killSecured = 2026
    public static let archmage = 2087
    public static let forgedByTheMaster = 2127
    public static let dontChangeTheChannel = 2131
    public static let warlockJuicebox = 2132
    public static let surgeField = 2134
    public static let ultraHydra = 2141
    public static let bolstered = 2144
    public static let getJinxed = 3004
    public static let bigShot = 3018
    public static let soundBarrier = 3025
    public static let bouncingBees = 3048
    public static let armoredImpact = 3049
    public static let blueBarrier = 3051
    public static let tickleMonster = 3058
    public static let oneHitWonder = 3060
    // Augment and item IDs occupy independent wire namespaces. This number is
    // also used by Trinity Force, whose identity must be free to change separately.
    public static let theBoomAndTheBass = 3_078
    public static let weaponOfDestiny = 3081
    public static let bees = 3086
    public static let arcaneAxiom = 3118
    public static let jeweledBracelet = 3123
    public static let sapMagic = 3129
    public static let lonelyWarrior = 3134
    public static let enchantingButterflies = 3163
    public static let heavy = 3170
    public static let power = 3171
    public static let thrash = 3172
    public static let doom = 3173
    public static let unnamedEmpowerment = 3176
    public static let steadfasterPresence = 3263
    public static let mysticGuard = 3264
    public static let fortified = 3265
}

/// Canonical localized identity for rules that operate on names. Future
/// name-only mechanics do not get synthetic platform IDs.
public enum MayhemAugmentEffect: String, CaseIterable, Sendable {
    case adapt = "ADAPt"
    case allForYou = "All For You"
    case apexInventor = "Apex Inventor"
    case arcaneAxiom = "Arcane Axiom"
    case archmage = "Archmage"
    case armoredImpact = "Armored Impact"
    case backToBasics = "Back To Basics"
    case bees = "BEES!!!"
    case bigBrain = "Big Brain"
    case bigShot = "Big Shot"
    case bladeWaltz = "Blade Waltz"
    case blueBarrier = "Blue Barrier"
    case bluntForce = "Blunt Force"
    case bolstered = "Bolstered"
    case bouncingBees = "Bouncing Bees"
    case breadAndButter = "Bread And Butter"
    case breadAndCheese = "Bread and Cheese"
    case breadAndJam = "Bread And Jam"
    case cantTouchThis = "Can't Touch This"
    case celestialBody = "Celestial Body"
    case circleOfDeath = "Circle of Death"
    case clownCollege = "Clown College"
    case courageOfTheColossus = "Courage of the Colossus"
    case criticalHealing = "Critical Healing"
    case dashing = "Dashing"
    case dawnbringersResolve = "Dawnbringer's Resolve"
    case deft = "Deft"
    case dontChangeTheChannel = "Don't Change the Channel"
    case doubleTap = "Double Tap"
    case drawYourSword = "Draw Your Sword"
    case dualWield = "Dual Wield"
    case earthwake = "Earthwake"
    case empoweredByTheFaithful = "Empowered By The Faithful"
    case enchantingButterflies = "Enchanting Butterflies"
    case erosion = "Erosion"
    case escapade = "escAPADe"
    case escapePlan = "Escape Plan"
    case etherealWeapon = "Ethereal Weapon"
    case eureka = "Eureka"
    case executioner = "Executioner"
    case fanTheHammer = "Fan the Hammer"
    case finalForm = "Final Form"
    case firebrand = "Firebrand"
    case firstAidKit = "First-Aid Kit"
    case firstStrike = "First Strike"
    case forgedByTheMaster = "Forged By The Master"
    case fortified = "Fortified"
    case getJinxed = "Get Jinxed"
    case giantSlayer = "Giant Slayer"
    case glassCannon = "Glass Cannon"
    case goliath = "Goliath"
    case goredrink = "Goredrink"
    case groupHug = "Group Hug"
    case heavyHitter = "Heavy Hitter"
    case hextechSoul = "Hextech Soul"
    case holyFire = "Holy Fire"
    case immolate = "Immolate"
    case infernalConduit = "Infernal Conduit"
    case infernalSoul = "Infernal Soul"
    case infiniteRecursion = "Infinite Recursion"
    case itsCritical = "It's Critical"
    case itsKillingTime = "It's Killing Time"
    case jeweledBracelet = "Jeweled Bracelet"
    case jeweledGauntlet = "Jeweled Gauntlet"
    case killSecured = "Kill Secured"
    case lightEmUp = "Light 'Em Up!"
    case lightningStrikes = "Lightning Strikes"
    case lonelyWarrior = "Lonely Warrior"
    case magicMissile = "Magic Missile"
    case marksmage = "Marksmage"
    case masterOfDuality = "Master of Duality"
    case mindToMatter = "Mind to Matter"
    case minionmancer = "Minionmancer"
    case mountainSoul = "Mountain Soul"
    case mysticGuard = "Mystic Guard"
    case mysticPunch = "Mystic Punch"
    case noManaNoProblem = "No Mana, No Problem"
    case oceanSoul = "Ocean Soul"
    case oneHitWonder = "One Hit Wonder"
    case outlawsGrit = "Outlaw's Grit"
    case overflow = "Overflow"
    case perseverance = "Perseverance"
    case phenomenalEvil = "Phenomenal Evil"
    case proteinShake = "Protein Shake"
    case puristCaster = "Purist - Caster"
    case recursion = "Recursion"
    case restlessRestoration = "Restless Restoration"
    case salvation = "Salvation"
    case sapMagic = "Sap Magic"
    case shadowRunner = "Shadow Runner"
    case scopedWeapons = "Scoped Weapons"
    case scopierWeapons = "Scopier Weapons"
    case scopiestWeapons = "Scopiest Weapons"
    case shrinkEngine = "Shrink Engine"
    case sonata = "Sonata"
    case sonicBoom = "Sonic Boom"
    case soulSiphon = "Soul Siphon"
    case soulEater = "Soul Eater"
    case soundBarrier = "Sound Barrier"
    case spinToWin = "Spin To Win"
    case spiritBomb = "Spirit Bomb"
    case spiritLink = "Spirit Link"
    case stackosaurusRex = "Stackosaurus Rex"
    case steadfasterPresence = "Steadfaster Presence"
    case steelYourHeart = "Steel Your Heart"
    case surgeField = "Surge Field"
    case symphonyOfWar = "Symphony of War"
    case tankEngine = "Tank Engine"
    case tankItOrLeaveIt = "Tank It Or Leave It"
    case tapDancer = "Tap Dancer"
    case theBoomAndTheBass = "The Boom and the Bass"
    case threadTheNeedle = "Thread the Needle"
    case tickleMonster = "Tickle Monster"
    case titansResolve = "Titan's Resolve"
    case twiceThrice = "Twice Thrice"
    case typhoon = "Typhoon"
    case ultimateAwakening = "Ultimate Awakening"
    case ultimateRevolution = "Ultimate Revolution"
    case ultimateUnstoppable = "Ultimate Unstoppable"
    case ultraHydra = "Ultra Hydra"
    case upgradeSwordOfBlossomingDawn = "Upgrade Sword of Blossoming Dawn"
    case veilOfWarding = "Veil of Warding"
    case vulnerability = "Vulnerability"
    case warlockJuicebox = "Warlock Juicebox"
    case weaponOfDestiny = "Weapon of Destiny"
    case weeWooWeeWoo = "Wee Woo Wee Woo"
    case windspeakersBlessing = "Windspeaker's Blessing"
    case withHaste = "With Haste"
    case zealot = "Zealot"
}

/// A name can supply a preference. Source calculations, observed stacks
/// and confirmed holdings still gate the corresponding mechanics.
public enum MayhemAugmentSemantics {
    public typealias Effect = MayhemAugmentEffect
    private typealias ID = MayhemAugmentID

    /// Keep evidence standards distinct. In particular, a normalized OCR
    /// match cannot validate an exact catalog rule or a reassigned ID.
    public enum Matching { case exact, caseInsensitive, letters, normalized }

    public static func normalize(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static let normalized = Dictionary(uniqueKeysWithValues: Effect.allCases.map { (normalize($0.rawValue), $0) })
    private static let folded = Dictionary(uniqueKeysWithValues: Effect.allCases.map { ($0.rawValue.lowercased(), $0) })

    public static func resolve(name: String, matching: Matching = .normalized) -> Effect? {
        switch matching {
        case .exact: return Effect(rawValue: name)
        case .caseInsensitive: return folded[name.lowercased()]
        case .letters: return normalized[name.lowercased().filter(\.isLetter)]
        case .normalized: return normalized[normalize(name)]
        }
    }

    /// An ID can be reassigned. A named mechanic needs the expected identity
    /// as well as the caller's evidence standard. Skill upgrades are handled
    /// separately because they can arrive without a catalog name.
    private static let identities: [Int: Effect] = [
        ID.titansResolve: .titansResolve, ID.apexInventor: .apexInventor, ID.backToBasics: .backToBasics,
        ID.weeWooWeeWoo: .weeWooWeeWoo, ID.bladeWaltz: .bladeWaltz, ID.bluntForce: .bluntForce,
        ID.celestialBody: .celestialBody, ID.circleOfDeath: .circleOfDeath,
        ID.courageOfTheColossus: .courageOfTheColossus, ID.dashing: .dashing,
        ID.dawnbringersResolve: .dawnbringersResolve, ID.deft: .deft, ID.earthwake: .earthwake, ID.erosion: .erosion,
        ID.etherealWeapon: .etherealWeapon, ID.eureka: .eureka, ID.veilOfWarding: .veilOfWarding,
        ID.firstAidKit: .firstAidKit, ID.goliath: .goliath, ID.infernalConduit: .infernalConduit,
        ID.infernalSoul: .infernalSoul, ID.itsCritical: .itsCritical, ID.jeweledGauntlet: .jeweledGauntlet,
        ID.masterOfDuality: .masterOfDuality, ID.mindToMatter: .mindToMatter, ID.mountainSoul: .mountainSoul,
        ID.mysticPunch: .mysticPunch, ID.oceanSoul: .oceanSoul, ID.outlawsGrit: .outlawsGrit,
        ID.scopierWeapons: .scopierWeapons, ID.sonicBoom: .sonicBoom, ID.soulSiphon: .soulSiphon,
        ID.symphonyOfWar: .symphonyOfWar, ID.tankItOrLeaveIt: .tankItOrLeaveIt, ID.tapDancer: .tapDancer, ID.typhoon: .typhoon,
        ID.ultimateRevolution: .ultimateRevolution, ID.vulnerability: .vulnerability,
        ID.windspeakersBlessing: .windspeakersBlessing, ID.breadAndButter: .breadAndButter,
        ID.minionmancer: .minionmancer, ID.ultimateUnstoppable: .ultimateUnstoppable,
        ID.scopiestWeapons: .scopiestWeapons, ID.criticalHealing: .criticalHealing, ID.marksmage: .marksmage,
        ID.magicMissile: .magicMissile, ID.drawYourSword: .drawYourSword, ID.goredrink: .goredrink,
        ID.allForYou: .allForYou, ID.breadAndJam: .breadAndJam, ID.breadAndCheese: .breadAndCheese,
        ID.steelYourHeart: .steelYourHeart, ID.scopedWeapons: .scopedWeapons, ID.bigBrain: .bigBrain,
        ID.heavyHitter: .heavyHitter, ID.giantSlayer: .giantSlayer, ID.stackosaurusRex: .stackosaurusRex,
        ID.adapt: .adapt, ID.escapade: .escapade, ID.itsKillingTime: .itsKillingTime, ID.spinToWin: .spinToWin,
        ID.dualWield: .dualWield, ID.clownCollege: .clownCollege, ID.overflow: .overflow,
        ID.proteinShake: .proteinShake, ID.glassCannon: .glassCannon, ID.finalForm: .finalForm,
        ID.ultimateAwakening: .ultimateAwakening, ID.tankEngine: .tankEngine, ID.shrinkEngine: .shrinkEngine,
        ID.infiniteRecursion: .infiniteRecursion, ID.phenomenalEvil: .phenomenalEvil, ID.hextechSoul: .hextechSoul,
        ID.zealot: .zealot, ID.doubleTap: .doubleTap, ID.puristCaster: .puristCaster, ID.killSecured: .killSecured,
        ID.archmage: .archmage, ID.forgedByTheMaster: .forgedByTheMaster, ID.dontChangeTheChannel: .dontChangeTheChannel,
        ID.warlockJuicebox: .warlockJuicebox, ID.surgeField: .surgeField, ID.ultraHydra: .ultraHydra,
        ID.bolstered: .bolstered, ID.getJinxed: .getJinxed, ID.bigShot: .bigShot,
        ID.soundBarrier: .soundBarrier, ID.bouncingBees: .bouncingBees, ID.armoredImpact: .armoredImpact,
        ID.blueBarrier: .blueBarrier, ID.tickleMonster: .tickleMonster, ID.oneHitWonder: .oneHitWonder,
        ID.theBoomAndTheBass: .theBoomAndTheBass, ID.weaponOfDestiny: .weaponOfDestiny, ID.bees: .bees,
        ID.arcaneAxiom: .arcaneAxiom, ID.jeweledBracelet: .jeweledBracelet, ID.sapMagic: .sapMagic,
        ID.lonelyWarrior: .lonelyWarrior, ID.enchantingButterflies: .enchantingButterflies,
        ID.steadfasterPresence: .steadfasterPresence, ID.mysticGuard: .mysticGuard, ID.fortified: .fortified,
    ]

    public static func verified(id: Int?, name: String?, matching: Matching = .exact) -> Effect? {
        guard let id, let name, let expected = identities[id],
              resolve(name: name, matching: matching) == expected else { return nil }
        return expected
    }

    static func contains(_ id: Int, in observed: [Int], catalog: MayhemCatalog, allowMissing: Bool = false) -> Bool {
        guard observed.contains(id) else { return false }
        guard let card = catalog.augments[id] else { return allowMissing }
        return verified(id: id, name: card.name) != nil
    }

    public enum Trait: Sendable {
        case overridesIntent, rangedToMelee, attackPayoff, defense, penetration
        case enchanter, simulatesPivot, raisesAttackSpeedCap
        case attackScaling, critPayoff, spellScaling, durability, supportOnly
        case slowStacks, immediateProtection, stackProtection, attackEngine
    }

    private static let traits: [Trait: Set<Effect>] = [
        .overridesIntent: [.adapt, .escapade, .drawYourSword],
        .rangedToMelee: [.drawYourSword],
        .attackPayoff: [.dualWield, .theBoomAndTheBass],
        .defense: [.blueBarrier, .veilOfWarding, .cantTouchThis, .escapePlan],
        .penetration: [.erosion, .threadTheNeedle],
        .raisesAttackSpeedCap: [.symphonyOfWar, .tapDancer, .dualWield, .lightningStrikes],
        .attackScaling: [
            .deft, .dualWield, .lightningStrikes, .tapDancer, .symphonyOfWar, .twiceThrice, .fanTheHammer,
            .bees, .zealot, .lightEmUp, .typhoon, .masterOfDuality, .mysticPunch, .doubleTap
        ],
        .attackEngine: [.zealot, .dualWield, .bees],
        // A chance grant alone does not turn an on-hit path into a crit path.
        .critPayoff: [.jeweledGauntlet, .jeweledBracelet, .bigShot, .itsCritical, .vulnerability, .doubleTap],
        .spellScaling: [.infernalConduit, .magicMissile, .recursion, .infiniteRecursion, .eureka, .phenomenalEvil, .archmage],
        .durability: [.fortified, .mysticGuard, .celestialBody, .tankEngine, .steadfasterPresence, .mountainSoul, .soulEater],
        .supportOnly: [.allForYou, .windspeakersBlessing, .enchantingButterflies, .weeWooWeeWoo, .groupHug, .sonicBoom],
        .slowStacks: [.steelYourHeart, .tankEngine, .shrinkEngine, .phenomenalEvil, .soulEater],
        .immediateProtection: [.cantTouchThis, .veilOfWarding, .dawnbringersResolve, .steadfasterPresence, .mountainSoul, .escapePlan],
        .stackProtection: [
            .dawnbringersResolve, .oceanSoul, .mountainSoul, .sapMagic, .perseverance, .restlessRestoration,
            .blueBarrier, .courageOfTheColossus, .cantTouchThis, .veilOfWarding, .steadfasterPresence,
            .goliath, .celestialBody, .fortified, .mysticGuard, .goredrink, .escapePlan, .bigBrain, .soundBarrier
        ],
        .simulatesPivot: [
            .adapt, .escapade, .etherealWeapon, .bigShot, .weaponOfDestiny, .tankEngine,
            .backToBasics, .mindToMatter, .puristCaster, .marksmage, .jeweledGauntlet, .goliath,
            .armoredImpact, .enchantingButterflies, .apexInventor, .dualWield, .masterOfDuality, .mysticPunch
        ],
        .enchanter: [
            .windspeakersBlessing, .enchantingButterflies, .allForYou, .firstAidKit,
            .criticalHealing, .sonata, .weeWooWeeWoo, .empoweredByTheFaithful,
            .groupHug, .spiritBomb, .soundBarrier, .salvation, .upgradeSwordOfBlossomingDawn, .sonicBoom
        ]
    ]

    public static func hasTrait(_ trait: Trait, name: String, matching: Matching = .exact) -> Bool {
        guard let effect = resolve(name: name, matching: matching) else { return false }
        return traits[trait]?.contains(effect) == true
    }

    public static func hasTrait(_ trait: Trait, effect: Effect?) -> Bool {
        guard let effect else { return false }
        return traits[trait]?.contains(effect) == true
    }

    public static func breaksShields(_ text: String) -> Bool {
        text.contains("reduce shield") || text.contains("destroy shield") ||
            text.contains("shield reduction") || text.contains("damage to shields")
    }

    /// Match the target of the debuff. "Gain armor and reduce damage"
    /// grants personal durability and cannot amplify an allied carry.
    public static func resistanceReduction(_ text: String) -> (armor: Bool, magic: Bool) {
        guard text.contains("shred") || text.contains("reduc") || text.contains("lower") else { return (false, false) }
        let verbs = ["reduce", "reduces", "reducing", "shred", "shreds", "lower", "lowers"]
        func cuts(_ stat: String) -> Bool {
            text.contains(stat + " reduction") || text.contains(stat + " shred") ||
                verbs.contains { verb in
                    [" ", " enemy ", " the target's ", " their ", " target "].contains { text.contains(verb + $0 + stat) }
                }
        }
        let armor = cuts("armor"), magic = cuts("magic resist")
        return (armor || (magic && text.contains("magic resist and armor")),
                magic || (armor && text.contains("armor and magic resist")))
    }

    static func hasCritPayoff(_ context: MayhemContext, catalog: MayhemCatalog) -> Bool {
        guard context.heldSelectionConfirmed else { return false }
        let ids = Set(context.heldAugmentIDs)
        if ids.contains(where: { id in
            guard let card = catalog.augments[id] else {
                return identities[id].map { anvilFallbacks.contains($0) && hasTrait(.critPayoff, effect: $0) } == true
            }
            return hasTrait(.critPayoff, effect: verified(id: id, name: card.name, matching: .normalized))
        }) { return true }
        // Multiple confirmed attack-crit triggers can themselves form a core.
        let cards = ids.compactMap { catalog.augments[$0] }
        return cards.contains(where: rewardsCriticalAttacks) &&
            cards.reduce(0.0) { $0 + MayhemCriticalStrike.grantedChance($1) } >= 0.5
    }

    static func rewardsCriticalAttacks(_ card: MayhemAugment) -> Bool {
        let effect = card.effect.lowercased()
        return effect.contains("lifesteal on critical strikes") ||
            (effect.contains("attack speed on critical strikes") && effect.contains("basic attack"))
    }

    static func raisesAttackSpeedCap(_ effects: Set<Effect>) -> Bool {
        !effects.isDisjoint(with: traits[.raisesAttackSpeedCap] ?? [])
    }

    public static let conversionIDs: Set<Int> = [ID.adapt, ID.escapade]
    public static let pivotHintIDs = conversionIDs.union([ID.etherealWeapon, ID.bigBrain])
    public static let empowerments = [ID.heavy: "HEAVY", ID.power: "POWER", ID.thrash: "THRASH", ID.doom: "DOOM"]
    /// Ignore the skill cards only when the catalog agrees with their identity.
    /// An unknown name retains the conservative ID-only fallback.
    public static func isSkillEmpowerment(_ id: Int, name: String?) -> Bool {
        guard let expected = empowerments[id] else { return false }
        guard let name else { return true }
        return name.caseInsensitiveCompare(expected) == .orderedSame
    }

    public static let reviewUpgrades = Set(empowerments.keys).union([ID.unnamedEmpowerment])
    static let damageProcs: Set<Int> = [ID.infernalSoul, ID.vulnerability, ID.hextechSoul, ID.forgedByTheMaster]

    // These are the only effects recoverable from a bare ID during partial
    // enrichment. A present but mismatched name always invalidates the ID.
    private static let anvilFallbacks: Set<Effect> = [
        .goliath, .jeweledGauntlet, .symphonyOfWar, .tapDancer, .marksmage, .adapt,
        .escapade, .dualWield, .tankEngine, .puristCaster, .archmage, .bigShot
    ]

    static func heldEffects(_ context: MayhemContext, _ catalog: MayhemCatalog) -> Set<Effect> {
        guard context.heldSelectionConfirmed else { return [] }
        return Set(context.heldAugmentIDs.compactMap { id -> Effect? in
            let expected = identities[id].flatMap { anvilFallbacks.contains($0) ? $0 : nil }
            guard let name = catalog.augments[id]?.name else { return expected }
            let resolved = resolve(name: name, matching: .letters)
            if let expected, expected != resolved { return nil }
            return resolved
        })
    }

    // Curated affinities are preferences only. They cannot prove a trigger,
    // override a kit conflict or upgrade the evidence for a mechanic.
    private struct Affinity {
        let effects: Set<Effect>
        let aligned: Set<MechanicTag>
        let conflicts: Set<MechanicTag>
    }

    private static let affinity: [MayhemBuildIntent: Affinity] = [
        .tank: .init(
            effects: [.tankEngine, .steelYourHeart, .goliath, .courageOfTheColossus, .titansResolve, .armoredImpact,
                      .sapMagic, .celestialBody, .immolate, .fortified, .mysticGuard],
            aligned: [.armor, .magicResist, .health, .tank, .frontline],
            conflicts: [.attackDamage, .abilityPower, .criticalStrike, .attackSpeed, .onHit]),
        .bruiser: .init(
            effects: [.heavyHitter, .goredrink, .masterOfDuality, .sapMagic, .dashing, .bladeWaltz, .earthwake, .symphonyOfWar],
            aligned: [.fighter, .attackDamage, .health, .lifesteal],
            conflicts: [.abilityPower, .magicPenetration]),
        .onHit: .init(
            effects: [.dualWield, .etherealWeapon, .typhoon, .twiceThrice, .marksmage, .masterOfDuality,
                      .deft, .lightningStrikes, .lightEmUp],
            aligned: [.onHit, .attackSpeed],
            conflicts: [.tank, .support]),
        .apBurn: .init(
            effects: [.infernalConduit, .vulnerability, .phenomenalEvil, .magicMissile, .withHaste, .eureka, .recursion, .soulSiphon],
            aligned: [.abilityPower, .magicPenetration, .haste],
            conflicts: [.attackDamage, .attackSpeed, .armorPenetration, .lifesteal]),
        .apBurst: .init(
            effects: [.jeweledGauntlet, .executioner, .phenomenalEvil, .eureka, .ultimateRevolution, .magicMissile, .firstStrike],
            aligned: [.abilityPower, .magicPenetration, .burst],
            conflicts: [.attackDamage, .attackSpeed, .armorPenetration, .lifesteal]),
        .crit: .init(
            effects: [.jeweledGauntlet, .bigShot, .scopedWeapons, .scopierWeapons, .dualWield, .deft, .tapDancer, .symphonyOfWar],
            aligned: [.criticalStrike, .attackSpeed, .marksman],
            conflicts: [.magicPenetration, .abilityPower]),
        .lethality: .init(
            effects: [.executioner, .clownCollege, .dashing, .ultimateAwakening, .threadTheNeedle],
            aligned: [.armorPenetration, .burst, .haste],
            conflicts: [.magicPenetration, .abilityPower]),
        .enchanter: .init(
            effects: [.weeWooWeeWoo, .blueBarrier, .proteinShake, .firstAidKit, .holyFire, .criticalHealing, .circleOfDeath, .allForYou],
            aligned: [.healing, .shielding, .support],
            conflicts: [.attackDamage, .criticalStrike, .armorPenetration]),
        .drain: .init(
            effects: [.sapMagic, .proteinShake, .perseverance, .oceanSoul, .goredrink, .spiritLink, .soulSiphon, .tankEngine],
            aligned: [.healing, .lifesteal, .regeneration],
            conflicts: [.criticalStrike]),
    ]

    // These additional matches rely on a live hand. A draft has no
    // committed equipment or confirmed delivery and keeps the opener prior.
    private static let liveEffects: [MayhemBuildIntent: Set<Effect>] = [
        .tank: [.steadfasterPresence, .mountainSoul, .soulEater, .dawnbringersResolve, .escapePlan, .perseverance],
        .onHit: [.zealot, .symphonyOfWar, .bees, .tapDancer, .fanTheHammer],
        .apBurn: [.firebrand],
        .crit: [.itsCritical, .jeweledBracelet, .vulnerability, .doubleTap, .zealot, .soulSiphon],
        .enchanter: [.windspeakersBlessing, .enchantingButterflies, .sonicBoom]
    ]

    public static func adjustment(for card: MayhemAugment, intent: MayhemBuildIntent, live: Bool = true) -> Int {
        guard let affinity = affinity[intent] else { return 0 }
        let key = normalize(card.name)
        if intent == .lethality && key.hasPrefix("breadand") { return 6 }
        let effect = normalized[key]
        if let effect, affinity.effects.contains(effect) { return 6 }
        let tags = live && card.tags.isEmpty ? Set(MayhemCatalogDecoder.inferredTags(from: card.effect)) : Set(card.tags)
        if live {
            if let effect, liveEffects[intent]?.contains(effect) == true { return 6 }
            if effect == .tankItOrLeaveIt { return intent == .crit ? 3 : 0 }
            if effect == .firebrand && intent == .onHit { return 3 }
            if intent == .onHit && hasTrait(.attackScaling, effect: effect) { return 4 }
            if intent == .lethality && hasTrait(.attackScaling, effect: effect) { return -4 }
            if intent == .apBurn && card.effect.localizedCaseInsensitiveContains("burn") { return 4 }
            if intent == .tank && card.effect.localizedCaseInsensitiveContains("reflect damage") { return 4 }
            if intent == .onHit && (tags == [.abilityPower] || card.effect.localizedCaseInsensitiveContains("lethality")) { return -4 }
        }
        if !tags.isDisjoint(with: affinity.aligned) { return 4 }
        return !tags.isEmpty && tags.isSubset(of: affinity.conflicts) ? -2 : 0
    }

    /// Mechanical interactions take precedence over empirical pair lift.
    /// Index unordered pairs once. Only explicitly ordered rules inspect the offer.
    public struct PairImpact: Equatable, Sendable {
        public let points: Int
        public let reason: String
        public let orderConflict: Bool

        fileprivate init(_ points: Int, _ reason: String, orderConflict: Bool = false) {
            self.points = points
            self.reason = reason
            self.orderConflict = orderConflict
        }
    }

    private struct Pair: Hashable {
        let lower: Int
        let upper: Int
        init(_ a: Int, _ b: Int) {
            lower = min(a, b)
            upper = max(a, b)
        }
    }

    private enum PairRule {
        case fixed(PairImpact)
        case puristOrder, enhancedSpell, protectionActive
    }

    private static let pairRules: [Pair: PairRule] = {
        var rules: [Pair: PairRule] = [:]
        func register(_ id: Int, _ others: [Int], _ rule: PairRule) {
            for other in others {
                let key = Pair(id, other)
                precondition(rules[key] == nil, "Repeated augment pair")
                rules[key] = rule
            }
        }

        register(ID.puristCaster, [ID.oneHitWonder], .puristOrder)
        register(ID.etherealWeapon, [ID.armoredImpact],
                 .fixed(.init(-8, "Ethereal Weapon cannot proc Armored Impact · attack after casting")))
        register(ID.etherealWeapon, [ID.marksmage, ID.heavyHitter],
                 .fixed(.init(-5, "Ethereal Weapon cannot deliver this attack bonus through spells")))
        register(ID.steelYourHeart, [ID.stackosaurusRex],
                 .fixed(.init(-5, "Stackosaurus Rex only multiplies permanent ability stacks")))
        register(ID.adapt, [ID.escapade],
                 .fixed(.init(-12, "Opposing conversions conflict · keep one damage direction")))
        register(ID.marksmage, [ID.escapade],
                 .fixed(.init(-18, "escAPADe consumes the AP that Marksmage needs for its attack bonus")))
        register(ID.marksmage, [ID.adapt],
                 .fixed(.init(6, "Convert bonus AD into AP and weave real attacks between spells")))
        register(ID.mysticPunch, [ID.dualWield],
                 .fixed(.init(6, "Repeated on-hit triggers shorten your next spell rotation")))
        register(ID.masterOfDuality, [ID.marksmage],
                 .fixed(.init(5, "Alternate casts and attacks to build AP for Marksmage")))
        register(ID.backToBasics, [
            ID.ultimateUnstoppable, ID.itsKillingTime, ID.finalForm,
            ID.ultimateAwakening, ID.arcaneAxiom
        ],
                 .fixed(.init(-20, "Back To Basics seals your ultimate and disables this trigger")))
        register(ID.oneHitWonder, [ID.breadAndButter, ID.breadAndJam, ID.breadAndCheese], .enhancedSpell)
        register(ID.oneHitWonder, [ID.eureka, ID.infiniteRecursion],
                 .fixed(.init(6, "Stack general haste to amplify the enhanced spell")))
        register(ID.proteinShake, [ID.enchantingButterflies],
                 .fixed(.init(7, "Build resists for heal and shield power · spend Butterflies on a champion")))
        register(ID.apexInventor, [ID.enchantingButterflies], .protectionActive)
        register(ID.enchantingButterflies, [ID.firstAidKit, ID.criticalHealing, ID.allForYou],
                 .fixed(.init(3, "Larger ally heals and shields charge Butterflies faster")))
        register(ID.blueBarrier, [ID.enchantingButterflies],
                 .fixed(.init(6, "Spend mana to shield between ally casts · fire the swarm on a champion")))
        register(ID.overflow, [ID.blueBarrier],
                 .fixed(.init(8, "Double mana costs feed Blue Barrier · keep enough for the next rotation")))
        register(ID.bigShot, [ID.jeweledGauntlet, ID.jeweledBracelet],
                 .fixed(.init(7, "Big Shot amplifies crits on the empowered spell")))
        register(ID.circleOfDeath, [ID.dawnbringersResolve, ID.tankEngine],
                 .fixed(.init(6, "Fight near a target while healing to convert sustain into damage")))
        register(ID.archmage, [ID.eureka, ID.infiniteRecursion, ID.puristCaster, ID.ultimateAwakening],
                 .fixed(.init(6, "Chain different spells · haste shortens the gap between Archmage refunds")))
        register(ID.dualWield, [ID.doubleTap], .fixed(.init(7, "Stack crit and on-hit damage to repeat procs")))
        register(ID.soulSiphon, [ID.jeweledGauntlet, ID.vulnerability],
                 .fixed(.init(6, "Critical damage also fuels Soul Siphon healing")))
        register(ID.etherealWeapon, [ID.mysticPunch],
                 .fixed(.init(6, "Tag different targets with spells to trigger Mystic Punch refunds")))
        register(ID.etherealWeapon, [ID.masterOfDuality, ID.tapDancer],
                 .fixed(.init(5, "Spread spell hits to stack on-hit bonuses across targets")))
        register(ID.bees, [ID.masterOfDuality, ID.mysticPunch, ID.tapDancer],
                 .fixed(.init(4, "Land the hive on clustered enemies for repeated on-hit triggers")))
        register(ID.armoredImpact, [ID.fortified, ID.forgedByTheMaster],
                 .fixed(.init(6, "Weave attacks after casts to cash in the larger armor burst")))
        return rules
    }()

    public static func pairImpact(offered: Int, held: Int, inventory: [Int], patch: String?,
                                  offeredName: String? = nil, heldName: String? = nil) -> PairImpact? {
        func identity(_ id: Int, _ name: String?) -> Effect? {
            guard let name else { return identities[id] }
            if identities[id] != nil { return verified(id: id, name: name) }
            return resolve(name: name, matching: .exact)
        }
        let offer = identity(offered, offeredName), partner = identity(held, heldName)
        guard offer != nil, partner != nil else { return nil }
        guard let rule = pairRules[Pair(offered, held)] else {
            return familyPair(offer, partner)
        }
        switch rule {
        case .fixed(let impact):
            return impact
        case .puristOrder:
            if offered == ID.puristCaster {
                return .init(-8, "Late Purist conversion misses One Hit Wonder damage", orderConflict: true)
            }
            return .init(9, "Purist first · converted haste feeds One Hit Wonder")
        case .enhancedSpell:
            if patch?.split(separator: ".").prefix(2).joined(separator: ".") == "16.24" {
                return .init(9, "Match Bread to the enhanced spell for its haste bonus")
            }
            return .init(3, "Match Bread to the enhanced spell for more casts · stack general haste for damage")
        case .protectionActive:
            guard MayhemItemTaxonomy.allyProtectionActives.intersects(inventory) else { return nil }
            return .init(6, "Cycle your team shield or heal active for more Butterflies")
        }
    }

    /// Families share one bounded interaction. Exact rules (including
    /// conflicting conversions) always win, in either pick order.
    static func familyPair(_ a: Effect?, _ b: Effect?) -> PairImpact? {
        guard let a, let b, a != b else { return nil }
        if a == .tankEngine || b == .tankEngine {
            let partner = a == .tankEngine ? b : a
            if hasTrait(.stackProtection, effect: partner) {
                return .init(4, "Survive the disengage to preserve Tank Engine stacks")
            }
            if partner == .glassCannon { return .init(-4, "A smaller health pool puts Tank Engine stacks at risk") }
        }
        if hasTrait(.attackScaling, effect: a) && hasTrait(.attackScaling, effect: b) &&
            (hasTrait(.attackEngine, effect: a) || hasTrait(.attackEngine, effect: b)) {
            return .init(3, "More attacks feed your on-hit effects")
        }
        return nil
    }

    /// Only used for marginal projections. Verified catalog rates and measured
    /// live stats retain priority over these fallback mechanics.
    enum Marginal {
        static let marksmageAP = 0.75
        static let puristHaste = 0.65
        static let dualWieldSpeed = 1.10
        static let bigShotConvertedSpeed = 0.75
        static let goliathOffense = 1.15
        static let goliathHealth = 1.35
        static let tankEngineHealthPerStack = 0.05

        static func healthMultiplier(_ held: Set<Effect>, stacks: [Int: Int]?) -> Double {
            let count = held.contains(.tankEngine) ? max(0, stacks?[ID.tankEngine] ?? 0) : 0
            return (held.contains(.goliath) ? goliathHealth : 1) * (1 + tankEngineHealthPerStack * Double(count))
        }

        static func bigShotMultiplier(_ held: Set<Effect>, patch: String?) -> Double {
            guard held.contains(.bigShot) else { return 1 }
            // The flat grant in 16.24 is already included in live attack damage.
            let version = (patch ?? "").split(separator: ".").compactMap { Int($0) }
            let oldGrant = version.count >= 2 && [16, 26].contains(version[0]) && (21...23).contains(version[1])
            return oldGrant ? 1.25 : 1.10
        }

        static func fallbackConversion(_ held: Set<Effect>) -> MayhemStatConversion? {
            switch (held.contains(.adapt), held.contains(.escapade)) {
            case (true, false): return .init(direction: .bonusADToAP, rate: 1 / 0.6, destinationAmp: 0.15)
            case (false, true): return .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15)
            default: return nil
            }
        }
    }

    /// The combo must agree with the current catalog before it excludes an item.
    private static let exclusions: [Effect: Set<Int>] = [
        .veilOfWarding: [MayhemItemID.edgeOfNight, MayhemItemID.bansheesVeil],
        .ultimateRevolution: [MayhemItemID.malignance],
        .escapade: [MayhemItemID.archangelsStaff, MayhemItemID.riftmaker],
        .getJinxed: [MayhemItemID.spectralCutlass],
        .bigShot: [MayhemItemID.phantomDancer],
        .weaponOfDestiny: [MayhemItemID.infinityEdge]
    ]

    static func exclusions(id: Int, card: MayhemAugment) -> Set<Int>? {
        guard let effect = verified(id: id, name: card.name, matching: .normalized) else { return nil }
        return exclusions[effect]
    }

    // Priority is the declaration order. Preserve the first signal for alerts.
    enum Reaction: Int, CaseIterable {
        case shield, sustain, armor, magicResist, health, attacks, critical, dive, burst
    }

    private static let reactions: [Effect: [Reaction]] = [
        .weeWooWeeWoo: [.sustain],
        .bladeWaltz: [.dive],
        .celestialBody: [.health],
        .circleOfDeath: [.sustain],
        .courageOfTheColossus: [.shield],
        .dashing: [.dive],
        .dawnbringersResolve: [.sustain],
        .deft: [.attacks],
        .earthwake: [.dive],
        .etherealWeapon: [.attacks],
        .firstAidKit: [.sustain],
        .goliath: [.health],
        .itsCritical: [.critical],
        .jeweledGauntlet: [.critical, .burst],
        .mountainSoul: [.shield],
        .oceanSoul: [.sustain],
        .outlawsGrit: [.armor],
        .soulSiphon: [.sustain, .critical],
        .symphonyOfWar: [.attacks],
        .tapDancer: [.attacks],
        .typhoon: [.attacks],
        .vulnerability: [.critical],
        .windspeakersBlessing: [.shield, .sustain],
        .goredrink: [.sustain],
        .allForYou: [.shield],
        .steelYourHeart: [.health],
        .bigBrain: [.shield],
        .giantSlayer: [.dive],
        .itsKillingTime: [.burst],
        .dualWield: [.attacks],
        .clownCollege: [.dive],
        .proteinShake: [.sustain],
        .glassCannon: [.dive],
        .tankEngine: [.health],
        .killSecured: [.burst],
        .warlockJuicebox: [.sustain],
        .bolstered: [.shield],
        .bigShot: [.critical],
        .soundBarrier: [.shield],
        .armoredImpact: [.armor],
        .blueBarrier: [.shield],
        .bees: [.attacks],
        .sapMagic: [.sustain],
        .lonelyWarrior: [.armor],
        .enchantingButterflies: [.shield],
        .steadfasterPresence: [.armor, .magicResist],
        .mysticGuard: [.magicResist],
        .fortified: [.armor],
    ]

    // Names without a platform ID in this patch require a future catalog match.
    private static let additionalReactions: [Effect: Reaction] = [
        .perseverance: .sustain, .restlessRestoration: .sustain,
        .lightningStrikes: .attacks, .twiceThrice: .attacks, .executioner: .burst
    ]

    /// Known IDs support partial readings. A conflicting observed title
    /// invalidates the signal, even if that title has a different reaction.
    static func reaction(id: Int, name: String?) -> (name: String, kinds: [Reaction])? {
        if let effect = identities[id], let known = reactions[effect] {
            let expected = effect.rawValue
            guard name == nil || name?.caseInsensitiveCompare(expected) == .orderedSame else { return nil }
            return (expected, known)
        }
        guard let name, let effect = resolve(name: name, matching: .exact),
              let kind = additionalReactions[effect] else { return nil }
        return (name, [kind])
    }

    /// Composition advice historically also accepts partial names and
    /// modified titles. Never use these hints to establish a held mechanic.
    public struct CompositionHints {
        private let name: String
        public init(name: String) { self.name = name.lowercased() }

        public var erosion: Bool { contains(.erosion) }
        public var penetration: Bool { erosion || contains(.threadTheNeedle) }
        public var tankShredder: Bool { name.contains("tank shredder") }
        public var durability: Bool {
            contains(.goliath) || contains(.tankEngine) || contains(.celestialBody) || contains(.courageOfTheColossus)
        }
        public var antiControl: Bool { contains(.veilOfWarding) }
        public var range: Bool { name.contains("scope") }
        public var pokeDefense: Bool { range || contains(.perseverance) || name.contains("second wind") }
        public var diveDefense: Bool {
            name.contains("exhaust") || name.contains("repulsor") ||
                name.contains("die another day") || name.contains("zhonya")
        }
        public var allyBuff: Bool {
            name.contains("windspeaker") || contains(.sonicBoom) || contains(.allForYou) || name.contains("first-aid")
        }
        public var burst: Bool { contains(.executioner) || contains(.glassCannon) }

        private func contains(_ effect: Effect) -> Bool { name.contains(effect.rawValue.lowercased()) }
    }
}

// MARK: - Verified game-data rules
extension MayhemAugmentSemantics {
    private enum SourceRule: String {
        case adapt = "ARAM_ADAPt", escapade = "ARAM_escAPADe", marksmage = "ARAM_Marksmage"
        case recursion = "ARAM_Recursion", puristCaster = "ARAM_Purist_Caster", withHaste = "ARAM_WithHaste"
        case eureka = "ARAM_Eureka", shrinkEngine = "ShrinkEngine"
    }

    private static func sourceRule(_ record: [String: Any]) -> SourceRule? {
        (record["AugmentNameId"] as? String).flatMap(SourceRule.init(rawValue:))
    }

    /// Only register a dependency when both the stable rule and the localized
    /// mechanic name the item. A quest's stack progress remains unknown.
    static func linkedItemIDs(ruleID: String?, effect: String) -> [Int]? {
        let items: [(id: Int, name: String)]
        switch ruleID {
        case "Upgrade_Stormsurge": items = [(MayhemItemID.stormsurge, "Stormsurge")]
        case "ARAM_Upgrade_ZH": items = [(MayhemItemID.zhonyasHourglass, "Zhonya's Hourglass")]
        case "ARAM_Quest_SteelYourHeart": items = [(MayhemItemID.heartsteel, "Heartsteel")]
        case "ARAM_Upgrade_IE": items = [(MayhemItemID.infinityEdge, "Infinity Edge")]
        case "ARAM_Upgrade_Collector": items = [(MayhemItemID.theCollector, "The Collector")]
        case "ARAM_Upgrade_Immolate": items = [(MayhemItemID.hollowRadiance, "Hollow Radiance"), (MayhemItemID.sunfireAegis, "Sunfire Aegis")]
        case "ARAM_Quest_WoogletsWitchcap": items = [(MayhemItemID.rabadonsDeathcap, "Rabadon's Deathcap"), (MayhemItemID.zhonyasHourglass, "Zhonya's Hourglass")]
        case "ARAM_Quest_VoidImmolation": items = [(MayhemItemID.sunfireAegis, "Sunfire Aegis"), (MayhemItemID.hollowRadiance, "Hollow Radiance")]
        case "Quest_UltraHydra": items = [(MayhemItemID.ravenousHydra, "Ravenous Hydra"), (MayhemItemID.profaneHydra, "Profane Hydra"), (MayhemItemID.titanicHydra, "Titanic Hydra")]
        case "Upgrade_SwordOfBlossom": items = [(MayhemItemID.swordOfBlossomingDawn, "Sword of Blossoming Dawn")]
        case "Upgrade_Ravenous": items = [(MayhemItemID.ravenousHydra, "Ravenous Hydra")]
        case "Upgrade_SunderedSky": items = [(MayhemItemID.sunderedSky, "Sundered Sky")]
        case "Upgrade_DeathDance": items = [(MayhemItemID.deathsDance, "Death's Dance")]
        default: return nil
        }
        let normalized = effect.replacingOccurrences(of: "’", with: "'").lowercased()
        let result = items.filter { normalized.contains($0.name.lowercased()) }.map(\.id)
        return result.isEmpty ? nil : result
    }

    static func statConversion(record: [String: Any], tags: [MechanicTag],
                                       constants: [String: Double]) -> MayhemStatConversion? {
        guard let rate = constants["conversionrate"], rate > 0, rate <= 10 else { return nil }
        let direction: MayhemStatConversion.Direction
        let ampKey: String
        switch sourceRule(record) {
        case .adapt where tags.contains(.convertsADToAP):
            direction = .bonusADToAP
            ampKey = "apamp"
        case .escapade where tags.contains(.convertsAPToAD):
            direction = .apToBonusAD
            ampKey = "adamp"
        default: return nil
        }
        let amp = constants[ampKey].flatMap { (0...2).contains($0) ? $0 : nil }
        return MayhemStatConversion(direction: direction, rate: rate, destinationAmp: amp)
    }

    /// Narrow, source-keyed mechanics. Similar names or broad haste/AS tags are
    /// never enough to create a rule. Description semantics must also agree.
    static func derivedStatRules(record: [String: Any], summary: String, tooltip: String,
                                 constants: [String: Double], spell: [String: Any]) -> [MayhemStatRule]? {
        let prose = (summary + " " + tooltip).lowercased()
        func constant(_ key: String, maximum: Double = 100) -> Double? {
            constants[key.lowercased()].flatMap { $0.isFinite && $0 > 0 && $0 <= maximum ? $0 : nil }
        }
        var rules: [MayhemStatRule] = []
        switch sourceRule(record) {
        case .recursion where prose.contains("gain") && prose.contains("ability haste") && !prose.contains("ultimate") && !prose.contains("snowball"):
            if let haste = constant("AbilityHaste", maximum: 1_000) {
                rules.append(MayhemStatRule(kind: .flatGrant, destination: .abilityHaste, rate: haste, sourceKey: "AbilityHaste"))
            }
        case .puristCaster where prose.contains("convert all of your attack speed") && prose.contains("into ability haste"):
            guard let rate = constant("Haste_Per_AS"), prose.contains("per 1% attack speed") else { return nil }
            rules.append(MayhemStatRule(kind: .consumeSource, source: .attackSpeedPercent, destination: .abilityHaste,
                rate: rate, sourceKey: "Haste_Per_AS"))
            if let calculations = spell["mSpellCalculations"] as? [String: [String: Any]],
               let calc = calculations["Calc_CDR"], calc["__type"] as? String == "GameCalculation",
               calc["mDisplayAsPercent"] as? Bool == true, calc["mMultiplier"] == nil,
               let parts = calc["mFormulaParts"] as? [[String: Any]], parts.count == 1,
               parts[0]["__type"] as? String == "NumberCalculationPart",
               let number = parts[0]["mNumber"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
               number.doubleValue.isFinite, (0...1).contains(number.doubleValue), number.doubleValue > 0 {
                rules.append(MayhemStatRule(kind: .flatGrant, destination: .cooldownReductionPercent,
                    rate: number.doubleValue * 100, sourceKey: "Calc_CDR.NumberCalculationPart"))
            }
        case .withHaste where prose.contains("move speed equal to") && prose.contains("of your ability haste") && !prose.contains("convert"):
            if let rate = constant("AbilityHasteToMSConversion") {
                rules.append(MayhemStatRule(kind: .grantFromSource, source: .abilityHaste, destination: .movementSpeedFlat,
                    rate: rate, sourceKey: "AbilityHasteToMSConversion"))
            }
        case .eureka where prose.contains("ability haste equal to") && prose.contains("ability power") && !prose.contains("convert"):
            if let rate = constant("APToHasteConversion") {
                rules.append(MayhemStatRule(kind: .grantFromSource, source: .abilityPower, destination: .abilityHaste,
                    rate: rate, sourceKey: "APToHasteConversion"))
            }
        case .shrinkEngine where prose.contains("takedowns grant a stack") && prose.contains("lose") && prose.contains("stacks on death"):
            if let haste = constant("HastePerStack"), let movement = constant("MoveSpeedAmpPerStack", maximum: 1) {
                rules.append(MayhemStatRule(kind: .perObservedStack, destination: .abilityHaste, rate: haste, sourceKey: "HastePerStack"))
                rules.append(MayhemStatRule(kind: .perObservedStack, destination: .movementSpeedPercent, rate: movement * 100, sourceKey: "MoveSpeedAmpPerStack"))
            }
        default: return nil
        }
        return rules.isEmpty ? nil : rules
    }

    static func attackAPRatio(record: [String: Any], summary: String, constants: [String: Double], spell: [String: Any]) -> Double? {
        let text = summary.lowercased()
        guard sourceRule(record) == .marksmage,
              text.contains("your attacks deal additional physical damage"), text.contains("ability power"),
              let ratio = constants["apratio"], ratio.isFinite, ratio > 0, ratio <= 10,
              let calculations = spell["mSpellCalculations"] as? [String: [String: Any]],
              let calculation = calculations["APDamage"], calculation["__type"] as? String == "GameCalculation",
              calculation["mMultiplier"] == nil,
              let parts = calculation["mFormulaParts"] as? [[String: Any]], parts.count == 1,
              parts[0]["__type"] as? String == "StatByNamedDataValueCalculationPart",
              parts[0]["mDataValue"] as? String == "APRatio",
              (parts[0]["mStat"] as? Int ?? 0) == 0, (parts[0]["mStatFormula"] as? Int ?? 0) == 0 else { return nil }
        return ratio
    }
}
