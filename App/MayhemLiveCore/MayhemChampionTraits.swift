/// Policy for a normalized champion key. Keep draft coverage, observed
/// combat positioning and shop restrictions independent: e.g. a melee
/// marksman can provide physical damage without supplying backline DPS.
/// Unknown keys inherit catalog evidence only.
public struct MayhemChampionTraits: Sendable {
    public enum Trait: Sendable {
        // Intent
        case magicDrain, critSkirmisher, onHitSkirmisher, onHitMarksman, magicOnHit, frontlineBurn
        case armorScaling, bloodmailConversion, etherealOnHit
        // Investment
        case meleeSpellCaster, magicAttacker, damageSupport, flexFighter, physicalSupport, stanceCaster
        case restrictAPCarry, attackFighter
        // Threat
        case persistentSlow, allyShields, allyHeals, innateCrit, incidentalRecovery
        // Positioning
        case mobileAttacker, diver, protector, hypercarry, backlineWithDamageIntent, backlineByDefault, meleeMarksman
        // Draft
        case magicDamage, hybridDamage, supportDamage, enchanter, frontlineFighter, rangedCarry, utility
        case melee, rangedException, waveclear, sustainedRanged, limitedSustainedDamage, shortRangeMage
        // Team composition
        case frontline, heavyCC, diveEngage, poke, carryAlly
        // Team damage
        case physicalCaster, closeRangeCaster, sustainedMagic, magicFighter, magicAlly
        // Skills
        case nonstandardRanks
    }

    enum AttackForm: Sendable { case catalog, stance, rangedAfterSix, melee }
    // Only reductions during combat count. Priority kits can demand a
    // counter alone. Repeatable casts need less evidence than gated heals.
    // Shields, temporary max HP, revives and life steal from items alone
    // (including melee crit carriers) supply no innate healing pressure.
    enum Sustain: Sendable { case none, priority, repeatable, bruiserForm, conditional }

    private let traits: Set<Trait>
    let intents: [MayhemBuildIntent]?
    let attackForm: AttackForm
    let sustain: Sustain
    public let level16Call: String?

    private init(_ traits: [Trait], intents: [MayhemBuildIntent]? = nil, attackForm: AttackForm = .catalog,
                 sustain: Sustain = .none, level16Call: String? = nil) {
        self.traits = Set(traits)
        self.intents = intents
        self.attackForm = attackForm
        self.sustain = sustain
        self.level16Call = level16Call
    }

    public static let defaultGuideKey = "kayle"
    private static let unknown = Self([])
    public static subscript(key: String) -> Self { roster[key] ?? unknown }
    public func has(_ trait: Trait) -> Bool { traits.contains(trait) }
    public static func keys(with trait: Trait) -> Set<String> {
        Set(roster.compactMap { $0.value.has(trait) ? $0.key : nil })
    }

    // Class tags alone conflate attack fighters and spell casters, and
    // utility mages and healers. Preserve the declared order of flex plans.
    private static let roster: [String: Self] = [
        "aatrox": .init([.meleeSpellCaster, .frontlineFighter, .diveEngage, .carryAlly],
                intents: [.bruiser, .drain, .lethality], sustain: .priority),
        "ahri": .init([.magicDamage, .rangedCarry, .waveclear], sustain: .conditional),
        "akali": .init([.magicDrain, .diver, .magicDamage, .melee, .diveEngage], intents: [.apBurst, .drain]),
        "akshan": .init([.mobileAttacker]),
        "alistar": .init([.allyHeals, .utility, .frontline, .heavyCC, .diveEngage], sustain: .conditional),
        "ambessa": .init([.meleeSpellCaster, .diver, .frontlineFighter, .melee, .diveEngage], sustain: .conditional),
        "amumu": .init([.frontlineBurn, .magicDamage, .utility, .frontline, .heavyCC, .diveEngage],
                intents: [.tank, .apBurn, .apBurst]),
        "anivia": .init([.persistentSlow, .magicDamage, .rangedCarry, .waveclear, .poke, .sustainedMagic]),
        "annie": .init([.magicDamage, .rangedCarry, .heavyCC]),
        "aphelios": .init([.carryAlly, .nonstandardRanks], sustain: .conditional),
        "ashe": .init([.onHitMarksman, .persistentSlow, .poke, .carryAlly]),
        "aurelionsol": .init([.persistentSlow, .magicDamage, .rangedCarry, .waveclear, .sustainedMagic],
                level16Call: "Split wide"),
        "aurora": .init([.magicDamage, .rangedCarry, .waveclear], sustain: .conditional),
        "azir": .init([.magicOnHit, .magicDamage, .rangedCarry, .waveclear, .sustainedRanged, .carryAlly],
                intents: [.onHit, .apBurn, .apBurst]),
        "bard": .init([.allyHeals, .magicDamage, .enchanter, .utility], intents: [.enchanter, .onHit, .apBurst], sustain: .repeatable),
        "belveth": .init([.onHitSkirmisher, .attackFighter, .melee, .carryAlly], sustain: .conditional),
        "blitzcrank": .init([.utility, .frontline]),
        "brand": .init([.persistentSlow, .magicDamage, .rangedCarry, .waveclear, .poke, .sustainedMagic],
                intents: [.apBurn, .apBurst]),
        "braum": .init([.utility, .frontline, .heavyCC], intents: [.tank, .bruiser]),
        "briar": .init([.diver, .frontlineFighter, .frontline, .diveEngage], sustain: .priority),
        "caitlyn": .init([.mobileAttacker, .waveclear, .poke, .carryAlly]),
        "camille": .init([.diver, .frontlineFighter, .diveEngage], intents: [.bruiser, .drain], sustain: .conditional),
        "cassiopeia": .init([.persistentSlow, .magicDamage, .rangedCarry, .sustainedRanged, .carryAlly,
                .sustainedMagic], sustain: .conditional),
        "chogath": .init([.incidentalRecovery, .magicDamage, .utility, .frontline], sustain: .conditional),
        "corki": .init([.mobileAttacker, .rangedCarry, .waveclear, .poke], intents: [.crit, .lethality]),
        "darius": .init([.frontlineFighter, .frontline], sustain: .conditional),
        "diana": .init([.magicOnHit, .magicAttacker, .flexFighter, .attackFighter, .diver, .magicDamage, .melee,
                .diveEngage, .magicFighter, .magicAlly], intents: [.apBurst, .onHit, .tank]),
        "draven": .init([.carryAlly]),
        "drmundo": .init([.utility, .frontline], sustain: .priority),
        "ekko": .init([.diver, .magicDamage, .melee, .diveEngage], intents: [.apBurst, .tank], sustain: .conditional),
        "elise": .init([.magicOnHit, .diver, .magicDamage, .rangedException, .nonstandardRanks],
                intents: [.apBurst, .onHit], attackForm: .stance, sustain: .conditional),
        "evelynn": .init([.incidentalRecovery, .diver, .magicDamage, .melee], sustain: .conditional),
        "ezreal": .init([.mobileAttacker, .rangedCarry, .limitedSustainedDamage, .poke], intents: [.bruiser, .lethality, .apBurst]),
        "fiddlesticks": .init([.diver, .magicDamage, .heavyCC, .sustainedMagic], sustain: .repeatable),
        "fiora": .init([.allyHeals, .carryAlly], intents: [.bruiser, .drain], sustain: .repeatable),
        "fizz": .init([.magicDrain, .diver, .magicDamage, .melee, .diveEngage], intents: [.apBurst, .drain]),
        "galio": .init([.magicDamage, .melee, .frontline, .heavyCC]),
        "gangplank": .init([.flexFighter], intents: [.crit, .lethality, .bruiser], sustain: .conditional),
        "garen": .init([.incidentalRecovery, .frontlineFighter, .frontline], sustain: .conditional),
        "gnar": .init([.frontlineFighter, .rangedException, .frontline], attackForm: .stance),
        "gragas": .init([.flexFighter, .magicDamage, .frontlineFighter, .melee, .frontline],
                intents: [.apBurst, .tank, .apBurn], sustain: .conditional),
        "graves": .init([.mobileAttacker, .rangedException]),
        "gwen": .init([.magicDrain, .magicOnHit, .magicAttacker, .flexFighter, .attackFighter, .magicDamage, .melee,
                .carryAlly, .magicFighter, .magicAlly], intents: [.onHit, .drain, .apBurst], sustain: .repeatable),
        "hecarim": .init([.diver, .frontlineFighter, .diveEngage], intents: [.bruiser, .tank, .drain],
                sustain: .conditional),
        "heimerdinger": .init([.magicDamage, .rangedCarry, .waveclear]),
        "hwei": .init([.magicDamage, .rangedCarry, .waveclear, .poke, .sustainedMagic]),
        "illaoi": .init([.meleeSpellCaster, .frontlineFighter, .frontline], sustain: .repeatable),
        "irelia": .init([.onHitSkirmisher, .attackFighter, .diver, .frontlineFighter, .diveEngage],
                sustain: .repeatable),
        "ivern": .init([.allyShields, .protector, .magicDamage, .enchanter, .utility],
                intents: [.enchanter, .apBurst]),
        "janna": .init([.allyHeals, .allyShields, .protector, .supportDamage, .enchanter], sustain: .conditional),
        "jarvaniv": .init([.diver, .frontlineFighter, .frontline, .diveEngage],
                intents: [.bruiser, .tank, .lethality]),
        "jax": .init([.magicOnHit, .attackFighter, .diver, .hybridDamage, .frontlineFighter, .diveEngage, .carryAlly],
                intents: [.bruiser, .onHit, .apBurst, .tank]),
        "jayce": .init([.stanceCaster, .backlineWithDamageIntent, .backlineByDefault, .rangedException, .waveclear,
                .limitedSustainedDamage, .poke, .physicalCaster, .nonstandardRanks], intents: [.lethality, .bruiser],
                attackForm: .stance),
        "jhin": .init([.innateCrit, .limitedSustainedDamage, .poke]),
        "jinx": .init([.hypercarry, .waveclear, .poke, .carryAlly], intents: [.crit, .lethality]),
        "kaisa": .init([.mobileAttacker, .hypercarry, .hybridDamage, .rangedCarry, .carryAlly], intents: [.onHit, .apBurst, .crit]),
        "kalista": .init([.mobileAttacker, .onHitMarksman]),
        "karma": .init([.allyShields, .protector, .magicDamage, .enchanter, .utility, .waveclear, .poke,
                .nonstandardRanks], intents: [.enchanter, .apBurst, .apBurn], sustain: .conditional),
        "karthus": .init([.persistentSlow, .magicDamage, .rangedCarry, .waveclear, .sustainedMagic]),
        "kassadin": .init([.magicDrain, .diver, .hypercarry, .magicDamage, .melee, .diveEngage],
                intents: [.apBurst, .drain], level16Call: "Save CC"),
        "katarina": .init([.magicDrain, .magicOnHit, .diver, .magicDamage, .melee, .diveEngage],
                intents: [.apBurst, .onHit, .drain]),
        "kayle": .init([.allyHeals, .magicOnHit, .etherealOnHit, .attackFighter, .hypercarry, .backlineWithDamageIntent,
                .magicDamage, .rangedCarry, .rangedException, .sustainedRanged, .carryAlly],
                intents: [.onHit, .apBurst, .crit], attackForm: .rangedAfterSix, sustain: .repeatable, level16Call: "Bait R"),
        "kayn": .init([.diver, .diveEngage], sustain: .bruiserForm),
        "kennen": .init([.magicDamage, .rangedCarry]),
        "khazix": .init([.diver, .melee, .diveEngage, .physicalCaster], sustain: .conditional),
        "kindred": .init([.mobileAttacker, .onHitMarksman, .attackFighter, .rangedException, .carryAlly], sustain: .conditional),
        "kled": .init([.frontlineFighter]),
        "kogmaw": .init([.hypercarry, .hybridDamage, .rangedCarry, .waveclear, .poke, .carryAlly],
                intents: [.onHit, .apBurn, .apBurst]),
        "ksante": .init([.frontlineFighter, .frontline], sustain: .conditional),
        "leblanc": .init([.diver, .magicDamage, .rangedCarry]),
        "leesin": .init([.meleeSpellCaster, .diver, .frontlineFighter, .diveEngage], sustain: .conditional),
        "leona": .init([.utility, .frontline, .heavyCC, .diveEngage]),
        "lillia": .init([.magicDrain, .flexFighter, .persistentSlow, .magicDamage, .melee, .sustainedMagic,
                .magicFighter, .magicAlly], sustain: .conditional),
        "lissandra": .init([.magicDamage, .rangedCarry, .waveclear, .heavyCC], sustain: .conditional),
        "locke": .init([.magicDamage], sustain: .conditional),
        "lucian": .init([.mobileAttacker, .carryAlly]),
        "lulu": .init([.allyShields, .protector, .supportDamage, .enchanter]),
        "lux": .init([.damageSupport, .magicDamage, .rangedCarry, .waveclear, .heavyCC, .poke],
                intents: [.apBurst, .enchanter, .apBurn]),
        "malphite": .init([.armorScaling, .diver, .magicDamage, .utility, .frontline, .diveEngage],
                intents: [.tank, .apBurst]),
        "malzahar": .init([.magicDamage, .rangedCarry, .waveclear, .heavyCC, .sustainedMagic]),
        "maokai": .init([.frontlineBurn, .magicDamage, .utility, .frontline, .heavyCC], intents: [.tank, .apBurn],
                sustain: .repeatable),
        "masteryi": .init([.onHitSkirmisher, .flexFighter, .attackFighter, .diver, .hypercarry, .melee, .diveEngage,
                .carryAlly], sustain: .conditional),
        "mel": .init([.magicDamage, .rangedCarry, .waveclear, .poke]),
        "milio": .init([.allyShields, .allyHeals, .protector, .supportDamage, .enchanter], sustain: .repeatable),
        "missfortune": .init([.poke], intents: [.crit, .lethality, .apBurn]),
        "monkeyking": .init([.diver, .frontlineFighter, .frontline, .diveEngage], sustain: .conditional),
        "mordekaiser": .init([.magicDrain, .restrictAPCarry, .persistentSlow, .magicDamage, .frontlineFighter,
                .melee, .frontline, .magicAlly], sustain: .conditional),
        "morgana": .init([.damageSupport, .magicDamage, .utility, .waveclear, .heavyCC, .poke, .sustainedMagic],
                intents: [.apBurn, .apBurst, .enchanter], sustain: .conditional),
        "naafiri": .init([.diver, .melee, .diveEngage], sustain: .conditional),
        "nami": .init([.allyHeals, .protector, .supportDamage, .enchanter], sustain: .repeatable),
        "nasus": .init([.persistentSlow, .frontlineFighter, .frontline], intents: [.bruiser, .tank, .apBurn],
                sustain: .conditional),
        "nautilus": .init([.utility, .frontline, .heavyCC, .diveEngage]),
        "neeko": .init([.magicDamage, .rangedCarry, .waveclear, .heavyCC]),
        "nidalee": .init([.allyHeals, .magicDamage, .rangedCarry, .rangedException, .poke, .nonstandardRanks],
                intents: [.apBurst, .enchanter], attackForm: .stance, sustain: .repeatable),
        "nilah": .init([.mobileAttacker, .allyHeals, .flexFighter, .attackFighter, .meleeMarksman, .melee, .diveEngage, .carryAlly],
                intents: [.crit, .bruiser, .drain], attackForm: .melee, sustain: .conditional),
        "nocturne": .init([.diver, .melee, .diveEngage], sustain: .conditional),
        "nunu": .init([.magicDamage, .melee, .frontline], sustain: .repeatable),
        "nunuandwillump": .init([], sustain: .repeatable),
        "nunuwillump": .init([], sustain: .repeatable),
        "olaf": .init([.frontlineFighter, .carryAlly], intents: [.bruiser, .drain, .tank], sustain: .repeatable),
        "orianna": .init([.allyShields, .magicDamage, .rangedCarry, .waveclear, .poke]),
        "ornn": .init([.utility, .frontline, .heavyCC], intents: [.tank, .bruiser]),
        "pantheon": .init([.meleeSpellCaster, .diver, .frontlineFighter, .diveEngage]),
        "poppy": .init([.utility, .frontline], intents: [.tank, .bruiser, .lethality]),
        "pyke": .init([.incidentalRecovery, .physicalSupport, .diver, .melee], intents: [.lethality, .bruiser], sustain: .conditional),
        "qiyana": .init([.meleeSpellCaster, .diver, .melee, .diveEngage, .physicalCaster]),
        "quinn": .init([.mobileAttacker, .rangedException]),
        "rakan": .init([.allyHeals, .rangedException, .heavyCC, .diveEngage], intents: [.tank, .enchanter, .apBurst], sustain: .conditional),
        "rammus": .init([.utility, .frontline], intents: [.tank, .apBurst]),
        "reksai": .init([.frontlineFighter, .frontline, .diveEngage], sustain: .conditional),
        "rell": .init([.frontlineBurn, .utility, .frontline, .heavyCC, .diveEngage], intents: [.tank, .apBurn]),
        "renata": .init([.protector, .supportDamage, .enchanter, .heavyCC], intents: [.enchanter, .tank]),
        "renekton": .init([.meleeSpellCaster, .frontlineFighter, .frontline], sustain: .conditional),
        "rengar": .init([.flexFighter, .diver, .melee, .diveEngage], sustain: .conditional),
        "riven": .init([.meleeSpellCaster, .diver, .frontlineFighter]),
        "rumble": .init([.magicDrain, .flexFighter, .persistentSlow, .magicDamage, .melee, .magicAlly]),
        "ryze": .init([.magicDamage, .rangedCarry, .waveclear, .sustainedRanged, .carryAlly, .sustainedMagic]),
        "samira": .init([.mobileAttacker, .diver, .melee, .diveEngage, .carryAlly]),
        "sejuani": .init([.utility, .frontline, .heavyCC, .diveEngage], intents: [.tank, .apBurst]),
        "senna": .init([.allyHeals, .backlineByDefault, .enchanter, .limitedSustainedDamage, .poke],
                intents: [.crit, .lethality, .enchanter], sustain: .repeatable),
        "seraphine": .init([.allyHeals, .damageSupport, .allyShields, .protector, .magicDamage, .enchanter, .utility, .waveclear,
                .heavyCC, .poke], intents: [.enchanter, .apBurn, .apBurst], sustain: .repeatable),
        "sett": .init([.incidentalRecovery, .frontlineFighter, .frontline], sustain: .conditional),
        "shaco": .init([.diver, .hybridDamage, .melee], intents: [.apBurn, .lethality, .apBurst]),
        "shen": .init([.utility, .frontline], intents: [.tank, .bruiser, .onHit]),
        "shyvana": .init([.hybridDamage, .frontlineFighter, .frontline], intents: [.tank, .bruiser, .apBurst], sustain: .conditional),
        "singed": .init([.incidentalRecovery, .magicDrain, .frontlineBurn, .persistentSlow, .magicDamage, .frontlineFighter, .melee,
                .frontline, .magicAlly], intents: [.apBurn, .tank, .drain], sustain: .conditional),
        "sion": .init([.incidentalRecovery, .utility, .frontline], sustain: .conditional),
        "sivir": .init([.waveclear, .poke, .carryAlly], sustain: .conditional),
        "skarner": .init([.frontlineFighter, .utility, .frontline]),
        "smolder": .init([.hypercarry, .waveclear], intents: [.crit, .apBurn], sustain: .conditional, level16Call: "Spread out"),
        "sona": .init([.allyShields, .allyHeals, .protector, .magicDamage, .enchanter],
                intents: [.enchanter, .apBurst], sustain: .repeatable),
        "soraka": .init([.allyHeals, .protector, .supportDamage, .enchanter], intents: [.enchanter, .tank],
                sustain: .priority),
        "swain": .init([.magicDrain, .persistentSlow, .magicDamage, .frontlineFighter, .rangedCarry, .frontline,
                .heavyCC, .closeRangeCaster], intents: [.apBurn, .drain, .tank], sustain: .priority),
        "sylas": .init([.magicDrain, .diver, .magicDamage, .frontlineFighter, .melee, .diveEngage],
                intents: [.apBurst, .drain], sustain: .repeatable),
        "syndra": .init([.magicDamage, .rangedCarry, .waveclear, .poke]),
        "tahmkench": .init([.utility, .frontline], intents: [.tank, .apBurst, .onHit], sustain: .conditional),
        "taliyah": .init([.magicDamage, .rangedCarry, .waveclear]),
        "talon": .init([.incidentalRecovery, .diver, .melee, .diveEngage, .physicalCaster], sustain: .conditional),
        "taric": .init([.allyHeals, .protector, .supportDamage, .enchanter, .utility, .frontline, .heavyCC],
                intents: [.tank, .enchanter], sustain: .repeatable),
        "teemo": .init([.magicOnHit, .magicDamage, .rangedCarry, .limitedSustainedDamage, .sustainedMagic],
                intents: [.apBurn, .onHit, .apBurst]),
        "thresh": .init([.utility, .rangedException, .frontline, .heavyCC], intents: [.tank, .onHit]),
        "tristana": .init([.mobileAttacker, .diver, .carryAlly]),
        "trundle": .init([.frontlineFighter, .frontline], intents: [.bruiser, .tank, .drain], sustain: .conditional),
        "tryndamere": .init([.critSkirmisher, .flexFighter, .attackFighter, .carryAlly], sustain: .conditional),
        "twistedfate": .init([.magicDamage, .rangedCarry, .waveclear, .limitedSustainedDamage],
                intents: [.apBurst, .onHit, .crit]),
        "twitch": .init([.mobileAttacker, .onHitMarksman, .hypercarry, .rangedCarry, .carryAlly], intents: [.crit, .onHit, .apBurst]),
        "udyr": .init([.frontlineBurn, .magicDamage, .frontlineFighter, .frontline, .nonstandardRanks],
                intents: [.tank, .bruiser, .apBurn], sustain: .conditional),
        "urgot": .init([.frontlineFighter, .rangedException, .frontline]),
        "varus": .init([.rangedCarry, .waveclear, .poke], intents: [.crit, .lethality, .onHit]),
        "vayne": .init([.mobileAttacker, .onHitMarksman, .hypercarry, .carryAlly], intents: [.onHit, .crit]),
        "veigar": .init([.magicDamage, .rangedCarry, .waveclear, .heavyCC]),
        "velkoz": .init([.persistentSlow, .magicDamage, .rangedCarry, .waveclear, .poke]),
        "vex": .init([.magicDamage, .rangedCarry, .waveclear, .heavyCC]),
        "vi": .init([.diver, .frontlineFighter, .frontline, .diveEngage]),
        "viego": .init([.critSkirmisher, .flexFighter, .attackFighter, .diver, .melee], sustain: .conditional),
        "viktor": .init([.magicDamage, .rangedCarry, .waveclear, .poke]),
        "vladimir": .init([.magicDrain, .bloodmailConversion, .magicDamage, .shortRangeMage, .carryAlly,
                .closeRangeCaster], intents: [.apBurst, .drain], sustain: .priority),
        "volibear": .init([.magicOnHit, .diver, .hybridDamage, .frontlineFighter, .frontline],
                intents: [.tank, .bruiser, .onHit], sustain: .repeatable),
        "ww": .init([], sustain: .priority),
        "mundo": .init([], sustain: .priority),
        "redkayn": .init([], sustain: .priority),
        "rhaast": .init([], sustain: .priority),
        "warwick": .init([.diver, .hybridDamage, .frontlineFighter, .frontline],
                intents: [.bruiser, .drain, .tank, .onHit], sustain: .priority),
        "wukong": .init([.diver, .frontlineFighter, .frontline, .diveEngage], sustain: .conditional),
        "xayah": .init([.waveclear, .carryAlly]),
        "xerath": .init([.magicDamage, .rangedCarry, .waveclear, .poke]),
        "xinzhao": .init([.etherealOnHit, .diver, .frontlineFighter, .diveEngage], sustain: .repeatable),
        "yasuo": .init([.mobileAttacker, .critSkirmisher, .flexFighter, .attackFighter, .diver, .melee, .diveEngage, .carryAlly]),
        "yone": .init([.mobileAttacker, .critSkirmisher, .flexFighter, .attackFighter, .diver, .melee, .diveEngage, .carryAlly]),
        "yorick": .init([.frontlineFighter, .frontline], sustain: .conditional),
        "yunara": .init([.mobileAttacker, .onHitMarksman]),
        "yuumi": .init([.allyHeals, .protector, .supportDamage, .enchanter], sustain: .repeatable),
        "zaahen": .init([.frontlineFighter], sustain: .repeatable),
        "zac": .init([.diver, .magicDamage, .utility, .melee, .frontline, .heavyCC, .diveEngage],
                intents: [.tank, .apBurn, .apBurst], sustain: .repeatable),
        "zed": .init([.meleeSpellCaster, .diver, .melee, .diveEngage, .physicalCaster],
                intents: [.lethality, .bruiser]),
        "zeri": .init([.mobileAttacker, .onHitMarksman, .hypercarry, .carryAlly]),
        "ziggs": .init([.magicDamage, .rangedCarry, .waveclear, .poke]),
        "zilean": .init([.damageSupport, .persistentSlow, .protector, .magicDamage, .utility, .waveclear],
                intents: [.enchanter, .apBurst]),
        "zoe": .init([.magicDamage, .rangedCarry, .poke]),
        "zyra": .init([.persistentSlow, .magicDamage, .rangedCarry, .waveclear, .heavyCC, .sustainedMagic],
                intents: [.apBurn, .apBurst]),
    ]
}

// MARK: - Champion and augment interactions
extension MayhemChampionTraits {
    public static func interaction(augmentID: Int, championKey: String) -> KitEffect? {
        kitEffects[augmentID]?[championKey]
    }

    public struct KitEffect: Sendable {
        public let delta: Int
        public let reason: String
    }

    private static let kitEffects: [Int: [String: KitEffect]] = {
        var table: [Int: [String: KitEffect]] = [:]
        func add(_ id: Int, _ champions: [String], _ delta: Int, _ reason: String) {
            for champion in champions {
                table[id, default: [:]][champion] = KitEffect(delta: delta, reason: reason)
            }
        }

        // Spell-delivered on-hits do not automatically consume attack resets.
        add(MayhemAugmentID.etherealWeapon, ["talon"], -22, "Hitting a unit with R can break Talon's stealth immediately.")
        add(MayhemAugmentID.etherealWeapon, ["ambessa"], -20, "Spells spend Ambessa's empowered attack without returning energy.")
        add(MayhemAugmentID.etherealWeapon, ["gangplank"], -16, "Spells no longer trigger Trial by Fire or tick down barrels.")
        add(MayhemAugmentID.etherealWeapon, ["darius"], -15, "Spell hits grant no extra bleed stacks. Keep weaving attacks.")
        add(MayhemAugmentID.etherealWeapon, ["nasus"], -12, "E cannot deliver Siphoning Strike. Last-hit with Q yourself.")
        add(MayhemAugmentID.etherealWeapon, ["camille"], -12, "W cannot spend Precision Protocol. Q still needs an attack.")
        add(MayhemAugmentID.etherealWeapon, ["akali"], -5, "Cross the ring and attack. Close-range spell hits rarely deliver the passive.")
        add(MayhemAugmentID.etherealWeapon, ["lux"], 5, "Spells can pop Illumination from outside attack range.")
        add(MayhemAugmentID.etherealWeapon, ["seraphine"], 2, "Cast near allies, then land a spell to release stored notes.")
        add(MayhemAugmentID.etherealWeapon, ["gragas"], 3, "Prime W before landing a ranged spell to deliver its bonus hit.")
        add(MayhemAugmentID.etherealWeapon, ["ezreal"], 2, "Q can apply on-hits twice. Spellblade still has its own cooldown.")
        add(MayhemAugmentID.etherealWeapon, ["azir"], 3, "Soldiers already apply on-hits. W adds a second application.")
        add(MayhemAugmentID.etherealWeapon, ["katarina"], 5, "Land daggers and channel R through a group for repeated on-hits.")
        add(MayhemAugmentID.etherealWeapon, ["kaisa"], 5, "Evolved W applies extra Plasma. Follow up before the marks fade.")
        add(MayhemAugmentID.etherealWeapon, ["ekko", "aurora", "diana"], 4, "Land consecutive spells to accelerate the three-hit passive.")
        add(MayhemAugmentID.etherealWeapon, ["tahmkench", "braum"], 5, "Q applies an extra passive stack. Follow with an attack for the next proc.")
        add(MayhemAugmentID.etherealWeapon, ["viego"], 5, "Spell hits can consume your Q mark immediately.")
        add(MayhemAugmentID.etherealWeapon, ["kayle", "teemo"], 4, "Spell hits carry E's bonus damage. Space spells across targets.")
        add(MayhemAugmentID.etherealWeapon, ["hecarim", "garen"], 3, "Repeated spins deliver on-hits while you stay in melee range.")
        add(MayhemAugmentID.etherealWeapon, ["malzahar", "zyra", "naafiri"], 1, "Summons apply on-hits. Keep your normal core unless the matchup rewards a pivot.")
        add(MayhemAugmentID.etherealWeapon, ["amumu", "mordekaiser", "blitzcrank", "mel", "rell"], 2, "Repeated spell hits can apply your kit's on-hit effects.")

        // Soldier attacks have distinct rules for range, damage and flat refunds.
        for id in [MayhemAugmentID.scopierWeapons, MayhemAugmentID.scopiestWeapons, MayhemAugmentID.scopedWeapons] {
            add(id, ["azir"], -18, "Extra attack range leaves soldier reach and command range unchanged.")
            add(id, ["ashe"], 3, "Tag the nearest target from range and kite behind Frost Shot.")
        }
        for id in [MayhemAugmentID.scopierWeapons, MayhemAugmentID.scopiestWeapons] {
            add(id, ["jinx", "yunara"], 3, "Use the extra reach to start attacking before enemy divers can connect.")
        }
        add(MayhemAugmentID.theBoomAndTheBass, ["azir"], 6, "Each soldier strike can prime and trigger the bonus hit.")
        add(MayhemAugmentID.masterOfDuality, ["azir"], 5, "W stacks both AD and AP with each soldier strike.")
        add(MayhemAugmentID.mysticPunch, ["azir"], 5, "Soldier hits grant the full flat cooldown refund.")
        add(MayhemAugmentID.minionmancer, ["azir"], 4, "Summon damage applies to soldiers. Keep two in range of the same target.")
        add(MayhemAugmentID.jeweledGauntlet, ["azir"], 3, "Soldier hits count as ability damage and can crit.")
        add(MayhemAugmentID.marksmage, ["azir"], 4, "W carries reduced physical damage from AP. Keep attacking through magic resist.")
        add(MayhemAugmentID.phenomenalEvil, ["azir"], 4, "Soldier hits on champions stack permanent AP.")
        add(MayhemAugmentID.magicMissile, ["azir"], 2, "Soldiers trigger missiles. Attack from the edge of command range.")
        add(MayhemAugmentID.minionmancer, ["malzahar"], -12, "Voidlings still die to a single attack. Do not count on a durable frontline.")
        add(MayhemAugmentID.minionmancer, ["heimerdinger"], 4, "Hold the fight inside overlapping upgraded turret fire.")
        add(MayhemAugmentID.minionmancer, ["zyra"], 3, "Save seeds for the root so larger plants get time to attack.")

        // Attack replacements, kit stacks and triggered damage.
        add(MayhemAugmentID.armoredImpact, ["leona", "rammus", "malphite", "sejuani", "taric"], 5,
            "Attack after each cast while bonus armor is active to splash physical damage.")
        add(MayhemAugmentID.armoredImpact, ["nasus", "poppy", "thresh", "ksante", "rell", "braum"], 4,
            "Build armor and weave an attack after each cast to trigger the splash.")
        add(MayhemAugmentID.bouncingBees, ["zeri"], -16, "Zeri Q is unreliable for bounces. Avoid building around its quest.")
        add(MayhemAugmentID.bouncingBees, ["draven", "ezreal", "gangplank", "irelia", "jhin", "yasuo", "yone"], 4,
            "Aim a heavy hit through the wave. Bounces copy damage without applying on-hits.")
        add(MayhemAugmentID.bees, ["braum", "ekko", "kaisa", "vi", "tahmkench", "varus"], 5,
            "Land the ready hive on a cluster. Four on-hits per target accelerate passive stacks.")
        add(MayhemAugmentID.bees, ["renekton"], 3, "Land the hive on several targets to build Fury before the next cast.")
        add(MayhemAugmentID.bees, ["teemo", "gwen", "orianna", "neeko"], 4,
            "Time the hive for grouped enemies to spread your kit's on-hit damage.")
        add(MayhemAugmentID.marksmage, ["katarina"], -12, "Daggers and R apply on-hits. Marksmage needs actual attacks.")
        add(MayhemAugmentID.marksmage, ["kayle", "gwen", "varus", "kogmaw", "sylas"], 4,
            "Weave attacks between spells. AP adds physical damage to each attack.")
        add(MayhemAugmentID.masterOfDuality, ["kayle", "gwen", "volibear", "xinzhao"], 4,
            "Alternate spells and sustained attacks to keep both stat stacks active.")
        add(MayhemAugmentID.masterOfDuality, ["twistedfate"], -4, "Short gold-card trades leave little time to maintain both stat stacks.")
        add(MayhemAugmentID.mysticPunch, ["hecarim", "volibear", "jax", "briar"], 4,
            "Stay on the nearest target. Each hit brings your next basic spell forward.")
        add(MayhemAugmentID.mysticPunch, ["fiora", "irelia", "yasuo", "yone"], 4,
            "Use Q's on-hit application and weave an attack for a second refund.")
        add(MayhemAugmentID.dualWield, ["vayne", "kalista", "varus", "kaisa", "kogmaw", "masteryi"], 4,
            "Focus one target. The extra bolt repeats your on-hit effects.")
        add(MayhemAugmentID.dualWield, ["ashe", "jinx", "tristana", "twitch", "senna"], 3,
            "Keep firing into the front line. Add one on-hit item, then finish crit.")
        add(MayhemAugmentID.dualWield, ["ezreal", "smolder"], -5, "Spell poke alone wastes the extra bolt. Take it only if you can keep attacking.")
        add(MayhemAugmentID.doubleTap, ["vayne", "kaisa", "masteryi", "belveth"], 3,
            "Build reliable crit chance so attacks apply an extra round of on-hits.")
        add(MayhemAugmentID.tapDancer, ["ashe", "jinx", "zeri", "kalista"], 3,
            "Start stacking speed on the wave, then kite the closest champion.")
        add(MayhemAugmentID.drawYourSword, ["samira", "graves", "corki", "ezreal", "lucian"], 4,
            "Fight at close range for melee item bonuses. Save your dash until they commit.")
        add(MayhemAugmentID.drawYourSword, ["kindred", "kalista"], -5, "Giving up range makes it harder to kite through the enemy frontline.")

        // Spell rotations and combat windows.
        add(MayhemAugmentID.backToBasics, ["kassadin", "malphite", "kennen", "swain", "samira"], -15,
            "Losing R removes your main teamfight tool. Keep the ultimate.")
        add(MayhemAugmentID.backToBasics, ["gangplank"], 5, "Q and barrels both benefit. Set up chains before the enemy walks in.")
        add(MayhemAugmentID.backToBasics, ["ryze", "smolder", "ambessa", "kaisa"], 4,
            "Trade R for faster, harder-hitting basic rotations. Fight behind your frontline.")
        add(MayhemAugmentID.jeweledGauntlet, ["lucian", "smolder", "corki", "ezreal", "nilah"], 4,
            "Your spell rotation can crit. Finish damage and crit before chasing more haste.")
        add(MayhemAugmentID.jeweledGauntlet, ["twitch", "ashe"], -4, "Your main damage already comes from attacks. Prioritize attack uptime.")
        add(MayhemAugmentID.infernalConduit, ["brand", "lillia", "malzahar", "rumble", "amumu", "swain"], 4,
            "Keep ability damage ticking across the fight. Item burns add no cooldown refund.")
        add(MayhemAugmentID.erosion, ["brand", "zyra", "singed", "aurelionsol", "rumble", "malzahar"], 3,
            "Spread sustained damage before allied burst to shred both defenses.")
        add(MayhemAugmentID.clownCollege, ["katarina", "viego", "talon", "rengar", "masteryi"], 4,
            "Blink behind the backline after peel is down. Save your own gap closer for pursuit.")
        add(MayhemAugmentID.spinToWin, ["garen", "katarina", "draven"], 4,
            "Repeat spins for amplified damage. Use the shorter cooldown to re-enter.")
        add(MayhemAugmentID.archmage, ["zilean"], 5, "Alternate Q and W. Keep E ready to direct refunds into the bomb loop.")
        add(MayhemAugmentID.archmage, ["ashe"], 4, "Match rank-four E with rank-three R. Keep W ready to direct the refunds.")
        add(MayhemAugmentID.ultimateRevolution, ["malphite", "karthus"], 4, "Force a defensive cooldown with R, then punish the next exposed carry.")
        add(MayhemAugmentID.ultimateAwakening, ["hecarim", "renekton", "blitzcrank"], 3,
            "Use your basic rotation before R. Recast your control spell immediately after the reset.")
        add(MayhemAugmentID.dontChangeTheChannel, ["aurelionsol", "nunu"], 3, "Start channeling before enemy burst lands so the shield can build.")
        add(MayhemAugmentID.bigShot, ["gangplank"], 4, "Use Q to detonate the barrel chain. Prioritize AD and penetration to amplify crits.")
        add(MayhemAugmentID.bigShot, ["vayne", "tryndamere", "viego"], -5, "Converting attack speed into crit damage costs repeated attacks.")
        add(MayhemAugmentID.tickleMonster, ["jinx", "yunara"], -5, "Converting AD to attack speed weakens your AD ratios and crits.")
        add(MayhemAugmentID.mindToMatter, ["ryze", "kassadin"], 3, "Use your mana core to add health without giving up spell scaling.")
        add(MayhemAugmentID.blueBarrier, ["kassadin"], 5, "Stack R before the commit. High mana costs build a larger shield.")
        add(MayhemAugmentID.blueBarrier, ["cassiopeia", "ryze", "sona"], 3, "Stagger your rapid casts to refresh shields through enemy burst.")
        add(MayhemAugmentID.stackosaurusRex, ["senna", "smolder", "veigar", "aurelionsol", "nasus"], 4,
            "Start stacking your passive or Q early. Reach the next breakpoint before forcing a fight.")
        add(MayhemAugmentID.phenomenalEvil, ["lillia", "cassiopeia", "heimerdinger", "zyra"], 3,
            "Keep damaging champions between waves for permanent AP.")
        add(MayhemAugmentID.hextechSoul, ["brand", "xerath", "ziggs", "malzahar"], 2,
            "Chain poke into the backline to disable Homeguard before engaging.")

        // Utility and frontline kits.
        add(MayhemAugmentID.courageOfTheColossus, ["nautilus", "maokai", "alistar", "rakan", "thresh"], 3,
            "Stagger immobilizations to shield successive bursts of damage.")
        add(MayhemAugmentID.sonicBoom, ["yuumi", "janna", "milio", "karma", "ivern"], 3,
            "Buff the teammate entering melee to slow nearby enemies and extend the engage.")
        add(MayhemAugmentID.proteinShake, ["taric"], 4, "Stack armor to scale Bastion and add heal and shield power to every rotation.")
        add(MayhemAugmentID.windspeakersBlessing, ["soraka", "milio", "yuumi", "sona", "lulu", "nami", "janna"], 3,
            "Refresh the resistance buff on the ally taking damage. Spread it before area burst lands.")
        add(MayhemAugmentID.enchantingButterflies, ["sona", "milio", "karma", "seraphine", "janna", "soraka", "yuumi", "ivern", "nami", "lulu"], 4,
            "Spread shields and real healing across allies, then poke at seven stacks to recharge Helia.")
        return table
    }()
}
