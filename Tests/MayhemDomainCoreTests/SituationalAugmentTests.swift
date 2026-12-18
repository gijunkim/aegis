import Testing
@testable import MayhemLiveCore
@testable import MayhemDomainCore

struct SituationalAugmentTests {
    private typealias ID = MayhemItemID
    private typealias Card = MayhemAugmentID
    private typealias Rating = MayhemAegisRating
    private typealias Fit = MayhemCompAugmentFit

    private let data: MayhemCatalog = {
        let kits: [String: [MechanicTag]] = [
            "varus": [.marksman, .mage], "jinx": [.marksman], "lucian": [.marksman],
            "vayne": [.marksman, .assassin], "kaisa": [.marksman, .mage], "ashe": [.marksman],
            "brand": [.mage, .support], "xerath": [.mage], "lux": [.mage], "ziggs": [.mage],
            "aatrox": [.fighter], "briar": [.fighter, .assassin], "diana": [.fighter, .mage], "belveth": [.fighter],
            "evelynn": [.assassin, .mage], "tryndamere": [.fighter, .assassin],
            "rammus": [.tank], "ornn": [.tank], "taric": [.support, .tank],
            "milio": [.support], "lulu": [.support], "janna": [.support], "nidalee": [.assassin, .mage]
        ]
        let gear: [(Int, [String: Double])] = [
            (ID.statikkShiv, ["PercentAttackSpeedMod": 0.30, "FlatMagicDamageMod": 45]),
            (ID.guinsoosRageblade, ["PercentAttackSpeedMod": 0.25, "FlatMagicDamageMod": 30]),
            (ID.youmuusGhostblade, ["FlatPhysicalDamageMod": 55]),
            (ID.phantomDancer, ["FlatCritChanceMod": 0.25]),
            (ID.yunTalWildarrows, ["FlatCritChanceMod": 0.25]),
            (ID.liandrysTorment, ["FlatMagicDamageMod": 65]),
            (ID.ludensEcho, ["FlatMagicDamageMod": 100]), (ID.moonstoneRenewer, [:]),
            (ID.jakSho, ["FlatArmorMod": 45, "FlatSpellBlockMod": 45, "FlatHPPoolMod": 350]),
            (ID.thornmail, ["FlatArmorMod": 75]), (ID.kaenicRookern, ["FlatSpellBlockMod": 80]),
            (ID.heartsteel, ["FlatHPPoolMod": 900]), (ID.sunderedSky, ["FlatHPPoolMod": 400]),
            (ID.riftmaker, ["FlatMagicDamageMod": 70]), (ID.nashorsTooth, ["FlatMagicDamageMod": 80])
        ]
        let champions = Dictionary(uniqueKeysWithValues: kits.map { ($0.key, MayhemChampion(key: $0.key, name: $0.key, tags: $0.value)) })
        let items = Dictionary(uniqueKeysWithValues: gear.map { ($0.0, MayhemItem(id: $0.0, name: "Gear", totalCost: 3000, stats: $0.1)) })
        return MayhemCatalog(items: items, champions: champions, patch: "16.24.1")
    }()

    private func team(_ keys: [String]) -> [MayhemPlayer] {
        keys.map { .init(championKey: $0, name: $0, level: 12) }
    }

    private func state(_ key: String, _ gear: [Int] = [], allies: [String] = [], enemies: [String] = []) -> MayhemContext {
        .init(championKey: key, championName: key, level: 9, gameTime: 426, allies: team(allies),
              enemies: team(enemies), ownedItemIDs: gear, heldSelectionConfirmed: true, patch: data.patch)
    }

    private func fit(_ c: MayhemContext, _ name: String, tags: [MechanicTag] = [], text: String = "",
                     id: Int = -1) -> Fit {
        Fit.evaluate(augment: .init(id: id, name: name, effect: text, tags: tags), context: c, catalog: data)
    }

    @Test func confirmedGearDifferentiatesSpellAndAttackPathsWithoutLockingIntent() {
        let attacks = state("varus", [ID.statikkShiv, ID.guinsoosRageblade])
        let caster = state("varus", [ID.youmuusGhostblade])
        let idle = state("varus")
        for card in ["Deft", "Dual Wield", "BEES!!!", "Tap Dancer", "Lightning Strikes",
                     "Symphony of War", "Twice Thrice", "Fan the Hammer"] {
            let hit = fit(attacks, card)
            #expect((3...6).contains(hit.delta) && hit.badgeTag == "ON-HIT", "\(card) → \(hit)")
            #expect(fit(caster, card).delta <= -3, "\(card)")
            #expect(fit(idle, card) == .neutral)
        }
        #expect(fit(attacks, "Pure AP", tags: [.abilityPower]).delta <= -3)
        #expect(fit(attacks, "Ambush", text: "Gain 15 lethality.").delta <= -3)
        #expect(fit(caster, "Executioner").delta >= 3)
        #expect(attacks.buildIntent == .auto)
        var explicit = attacks
        explicit.buildIntent = .onHit
        #expect(fit(explicit, "Deft") == .neutral)
        #expect(fit(explicit, "Flat bulk", tags: [.health]).delta == -3)
        #expect(explicit.buildIntent.adjustment(for: .init(id: Card.deft, name: "Deft")) == 6)
    }

    @Test func buildFamiliesUseTriggerAndDelivery() {
        let crit = state("lucian", [ID.phantomDancer, ID.yunTalWildarrows])
        for card in ["Vulnerability", "Jeweled Gauntlet", "It's Critical", "Double Tap"] {
            #expect(fit(crit, card).delta >= 3, "\(card)")
        }
        #expect(fit(crit, "Shadow Runner").badgeTag == "KITING")
        #expect(fit(state("jinx", [ID.phantomDancer]), "Shadow Runner") == .neutral)
        let burn = state("brand", [ID.liandrysTorment])
        for tag in [MechanicTag.magicPenetration, .haste, .abilityPower] {
            #expect(fit(burn, "Amplify", tags: [tag]).delta >= 3)
        }
        #expect(fit(burn, "Infernal Conduit").delta > fit(state("brand", [ID.ludensEcho]), "Infernal Conduit").delta)
        #expect(fit(state("lux", [ID.ludensEcho]), "Executioner").badgeTag == "AP BURST")
        #expect(fit(state("taric", [ID.jakSho]), "Spikes", text: "Reflect damage to attackers.").delta >= 3)
        #expect(fit(state("taric", [ID.jakSho]), "Escape Plan").delta >= 3)
        #expect(fit(state("milio", [ID.moonstoneRenewer]), "All For You").delta >= 3)
        #expect(fit(state("aatrox", [ID.sunderedSky]), "Heavy Hitter").badgeTag == "BRUISER")
        #expect(fit(state("aatrox", [ID.riftmaker]), "Goredrink").badgeTag == "DRAIN")
    }

    @Test func alliedFrontlineIsASymmetricOpportunityCost() {
        let protected = state("jinx", allies: ["rammus", "briar", "lux", "ziggs"])
        let exposed = state("taric", allies: ["jinx", "varus", "brand", "xerath"])
        for tag in [MechanicTag.health, .armor, .magicResist] {
            let cost = fit(protected, "Durability", tags: [tag])
            #expect((-5 ... -3).contains(cost.delta) && cost.badgeTag == "ENOUGH FRONTLINE")
            #expect(fit(exposed, "Durability", tags: [tag]).badgeTag == "NEEDS FRONTLINE")
        }
        #expect(fit(protected, "Deft").badgeTag == "NEED DPS")
        #expect(fit(protected, "Goliath").delta == 0)
        let mage = state("xerath", allies: ["rammus", "briar", "lux", "ziggs"])
        #expect(fit(mage, "Deft") == .neutral)
        #expect(fit(mage, "Recursion").badgeTag == "NEED DPS")
        let fighter = state("belveth", [ID.nashorsTooth], allies: ["jinx", "ashe"])
        #expect(fit(fighter, "Goliath").badgeTag == "NEEDS FRONTLINE")
        #expect(fit(fighter, "Deft").badgeTag == "ON-HIT")
        #expect(fit(state("taric", allies: ["rammus", "briar"]), "Durability", tags: [.health]).delta == 0)
        #expect(fit(state("jinx", allies: ["rammus", "briar", "lucian", "ashe"]), "Durability", tags: [.health]).delta == 0)
        let supports = state("jinx", [ID.phantomDancer], allies: ["lulu", "milio"])
        #expect(fit(supports, "All For You").badgeTag == "SUPPORT COVERED")
        #expect(fit(supports, "Deft").delta > fit(state("jinx", [ID.phantomDancer]), "Deft").delta)
    }

    @Test func teamShredIsDamageSpecificAndHybridDamageCanDiversify() {
        let ap = state("kaisa", allies: ["brand", "xerath", "ziggs"])
        let ad = state("kaisa", allies: ["ashe", "jinx", "lucian"])
        for c in [ap, ad] { #expect(fit(c, "Erosion").delta == 2) }
        #expect(fit(ap, "Break", text: "Shred enemy armor.").delta == 0)
        #expect(fit(ad, "Break", text: "Shred enemy armor.").delta == 2)
        #expect(fit(ap, "Drain", text: "Reduce magic resist.").delta == 2)
        #expect(fit(ad, "Drain", text: "Reduce magic resist.").delta == 0)
        #expect(fit(ap, "Split", tags: [.physicalDamage]).delta == 2)
        #expect(fit(ad, "Split", tags: [.magicDamage]).delta == 2)
        #expect(fit(ad, "Split", tags: [.physicalDamage]).delta == 0)
        #expect(fit(ad, "Private pen", tags: [.armorPenetration]).delta == 0)
        #expect(fit(ad, "Bulk", text: "Gain armor and reduce damage taken.").delta == 0)
        #expect(fit(ap, "Break", text: "Lower their armor and magic resist.").delta == 2)
    }

    @Test func shieldsHealingDivePokeAndObservedSpikesStayDistinct() {
        let healers = state("jinx", enemies: ["milio", "nidalee"])
        let shields = state("jinx", enemies: ["lulu", "milio", "lux"])
        #expect(fit(healers, "Wounds", tags: [.antiHeal]).badgeTag == "VS HEAL")
        #expect(fit(shields, "Break", text: "Destroy shields.").badgeTag == "VS SHIELDS")
        let dive = state("jinx", enemies: ["evelynn", "diana", "tryndamere"])
        let poke = state("jinx", enemies: ["lux", "ziggs", "xerath"])
        #expect(fit(dive, "Escape Plan").badgeTag == "VS DIVE")
        #expect(fit(poke, "Escape Plan").delta == 0)
        #expect(fit(poke, "Second Wind").badgeTag == "VS POKE")
        #expect(fit(dive, "Second Wind").delta == 0)
        #expect(fit(poke, "Wounds", tags: [.antiHeal]).delta < 0)
        var spike = state("varus", enemies: ["ashe"])
        spike.enemies[0].items = [ID.thornmail]
        #expect(fit(spike, "Pen", tags: [.armorPenetration]).badgeTag == "VS ARMOR")
        #expect(fit(spike, "Break", text: "Shred enemy armor.").badgeTag == "VS ARMOR")
        #expect(fit(spike, "Bulk", text: "Gain armor and reduce damage taken.").delta == 0)
        spike.enemies[0].items = [ID.kaenicRookern]
        #expect(fit(spike, "Pen", tags: [.magicPenetration]).badgeTag == "VS MR")
        spike.enemies[0].items = [ID.heartsteel]
        #expect(fit(spike, "Magic Missile").badgeTag == "VS HP")
        spike.enemies[0].items = []
        spike.enemies[0].augments = [Card.mysticGuard]
        #expect(fit(spike, "Pen", tags: [.magicPenetration]).badgeTag == "VS MR")
        spike.enemies[0].augments = [Card.blueBarrier]
        #expect(fit(spike, "Break", text: "Destroy shields.").delta == 4)
        spike.enemies[0].augments = [Card.sapMagic]
        #expect(fit(spike, "Wounds", tags: [.antiHeal]).delta == 3)
    }

    @Test func timingFallbackUsesOneSignalAndHonorsExistingAnchor() {
        var early = state("taric")
        early.level = 3
        early.gameTime = 80
        var last = early
        last.level = 15
        last.gameTime = 930
        let name = MayhemAugmentEffect.steelYourHeart.rawValue
        #expect(fit(early, name, id: Card.steelYourHeart).delta == 2)
        #expect(fit(last, name, id: Card.steelYourHeart).delta == -4)
        #expect(fit(last, "Escape Plan").delta > fit(early, "Escape Plan").delta)
        last.ownedItemIDs = [ID.heartsteel]
        #expect(fit(last, name, id: Card.steelYourHeart).delta > 0)
        last.ownedItemIDs = []
        last.level = 9
        last.gameTime = 630
        last.heldAugmentIDs = [Card.deft, Card.sonicBoom, Card.zealot]
        #expect(fit(last, "Tank Engine", id: Card.tankEngine).badgeTag == "LATE STACKS")
    }

    @Test func calibrationLimitsPlanEquipmentPairsAndSoftPreferences() throws {
        var row = MayhemAugmentAdvice(id: Card.deft, name: "Deft", fitLabel: "Contextual fit",
            reasons: [], tradeoffs: [], eligible: true, confidence: "Moderate", score: 15,
            mechanicsAssessed: true, ownedItemFitScore: 6, heldFitScore: 3, intentFitScore: 6)
        let combo = Rating.SynergySignal(delta: 3, badgeTag: "COMBO", pillText: nil, isAntiSynergy: false, summary: nil)
        let rating = try #require(Rating.evaluate(.init(advice: row, mayhemChampionDelta: (400, 0),
            synergySignal: combo, ownedCuratedItemCount: 2)))
        #expect(rating.liveBonus == 9 && rating.score == 69)
        let cost = Fit(delta: -5, badgeTag: "ENOUGH FRONTLINE", reasons: [])
        #expect(try #require(Rating.evaluate(.init(mayhemChampionDelta: (2_000, 6.3), deltaKind: .posterior, compFit: cost))).score >= 95)
        let trap = Fit(delta: -15, badgeTag: "CHAMP TRAP", reasons: [])
        #expect(try #require(Rating.evaluate(.init(mayhemChampionDelta: (2_000, 8), compFit: trap))).score <= 67)
        row.triggerBlocked = true
        #expect(Rating.evaluate(.init(advice: row, mayhemChampionDelta: (2_000, 8), synergySignal: combo))?.score == 16)
    }

    @Test func automaticCoreAndOwnedItemsShareTheSameCredit() {
        let c = state("varus", [ID.statikkShiv, ID.guinsoosRageblade])
        for n in 0...2 {
            var card = MayhemAugment(id: -1, name: "Deft")
            card.linkedItemIDs = [ID.statikkShiv]
            let credit = Rating.equipmentCredit(count: n, itemFit: n * 3)
            let fit = Fit.evaluate(augment: card, context: c, catalog: data, equipmentCredit: credit)
            #expect(fit.delta + credit == 5)
            #expect(Fit.evaluate(augment: card, context: c, catalog: data).delta == 2)
        }
    }

    @Test func curatedRelationshipsSuppressEmpiricalRecounting() throws {
        var catalog = data
        let cards = [(Card.zealot, "Zealot"), (Card.bees, "BEES!!!"), (Card.deft, "Deft")]
        for (id, name) in cards { catalog.augments[id] = .init(id: id, name: name) }
        let sample = state("varus")
        let offer = MayhemOfferContext(context: sample, catalog: catalog,
                                       confirmedHeldIDs: [Card.zealot, Card.zealot, Card.bees], advice: [])
        var searched = false
        func stats() -> MayhemLocalMatchStats? { searched = true; return nil }
        let match = offer.synergy(for: Card.deft, stats: stats(), priors: .bundled, fallbackPartner: "Other")
        let signal = try #require(match)
        #expect(!searched)
        #expect(signal.delta == 3)
        #expect(signal.partnerIDs == [Card.zealot, Card.bees])
        catalog.augments[Card.zealot]?.name = "Reassigned"
        let stale = MayhemOfferContext(context: sample, catalog: catalog, confirmedHeldIDs: [Card.zealot], advice: [])
        #expect(stale.curatedPair(for: Card.deft) == nil)
    }
}
