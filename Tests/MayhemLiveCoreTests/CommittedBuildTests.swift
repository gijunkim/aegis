import Testing
@testable import MayhemLiveCore

struct CommittedBuildTests {
    private typealias ID = MayhemItemID
    private typealias Card = MayhemAugmentID
    private typealias Rules = MayhemAugmentSemantics

    private func item(_ id: Int, _ stats: [String: Double] = [:], part: Bool = false) -> MayhemItem {
        .init(id: id, name: "Equipment", totalCost: part ? 900 : 2900, isFinished: !part,
              stats: stats, isMayhemShopVerified: true, occupiesBuildSlot: !part)
    }

    private func read(_ gear: [MayhemItem], intent: MayhemBuildIntent = .auto) -> MayhemBuildEvidence {
        let state = MayhemContext(championKey: "varus", championName: "Varus", ownedItemIDs: gear.map(\.id),
                                  buildIntent: intent)
        let data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: gear.map { ($0.id, $0) }),
                                 champions: ["varus": .init(key: "varus", name: "Varus", tags: [.marksman, .mage])])
        return .init(context: state, catalog: data)
    }

    @Test func singleSignaturesAndConvergingComponents() {
        let cores: [(MayhemBuildIntent, [Int])] = [
            (.onHit, [ID.statikkShiv, ID.guinsoosRageblade, ID.bladeOfTheRuinedKing,
                      ID.witsEnd, ID.krakenSlayer, ID.terminus, ID.nashorsTooth]),
            (.crit, [ID.phantomDancer, ID.infinityEdge, ID.yunTalWildarrows]),
            (.lethality, [ID.youmuusGhostblade, ID.axiomArc, ID.seryldasGrudge]),
            (.apBurn, [ID.liandrysTorment, ID.blackfireTorch]),
            (.apBurst, [ID.ludensEcho, ID.stormsurge, ID.shadowflame]),
            (.tank, [ID.jakSho, ID.kaenicRookern, ID.fimbulwinter, ID.thornmail]),
            (.enchanter, [ID.moonstoneRenewer, ID.ardentCenser, ID.redemption]),
            (.bruiser, [ID.trinityForce, ID.sunderedSky, ID.steraksGage]),
            (.drain, [ID.riftmaker, ID.ravenousHydra, ID.endlessHunger])
        ]
        for (intent, ids) in cores {
            for id in ids {
                let evidence = read([item(id)])
                #expect(evidence.declared == .auto && evidence.intent == intent, "\(id) → \(evidence)")
            }
        }
        let parts: [(MayhemBuildIntent, Int, Int)] = [
            (.tank, ID.wardensMail, ID.spectresCowl), (.apBurn, ID.fatedAshes, ID.hauntingGuise),
            (.enchanter, ID.forbiddenIdol, ID.bandleglassMirror), (.bruiser, ID.phage, ID.tunneler)
        ]
        for (intent, a, b) in parts {
            let one = item(a, part: true), two = item(b, part: true)
            #expect(read([one]).intent == .auto)
            #expect(read([one, two]).intent == intent)
            #expect(read([one, two]) == read([two, one]))
        }
        let bow = item(ID.recurveBow, ["PercentAttackSpeedMod": 0.15], part: true)
        #expect(read([bow]).observed == .auto)
        #expect(read([bow, item(99, ["PercentAttackSpeedMod": 0.2], part: true)]).intent == .onHit)
        #expect(read([item(ID.longSword, part: true), item(ID.blastingWand, part: true)]).intent == .auto)
        #expect(read([item(ID.statikkShiv), item(ID.youmuusGhostblade)]).intent == .auto)
        #expect(read([item(ID.statikkShiv), item(ID.jakSho)]).intent == .onHit)
        #expect(read([item(ID.statikkShiv)], intent: .crit).intent == .crit)
        #expect(read([item(ID.witsEnd), item(ID.terminus)], intent: .onHit).declared == .onHit)
        let proc = item(ID.nashorsTooth, ["FlatMagicDamageMod": 80])
        #expect(!read([proc]).committedOnHit)
        #expect(read([proc], intent: .onHit).committedOnHit)
        #expect(read([proc, item(ID.terminus)]).committedOnHit)
        #expect(read([item(ID.statikkShiv)]).committedOnHit)
    }

    @Test func critGuardChecksActualPurchasesAndConfirmedPayoffs() {
        let gear = [item(ID.statikkShiv), item(ID.guinsoosRageblade),
                    item(ID.runaansHurricane, ["FlatCritChanceMod": 0.25]), item(ID.infinityEdge)]
        var data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: gear.map { ($0.id, $0) }))
        data.augments[Card.zealot] = .init(id: Card.zealot, name: "Zealot")
        data.augments[Card.jeweledGauntlet] = .init(id: Card.jeweledGauntlet, name: "Jeweled Gauntlet")
        var c = MayhemContext(championKey: "varus", championName: "Varus",
            ownedItemIDs: [ID.statikkShiv, ID.guinsoosRageblade], heldAugmentIDs: [Card.zealot],
            heldSelectionConfirmed: true, liveStats: .init(critChance: 0.25))
        func edge(after extra: [Int] = []) -> Bool {
            MayhemPurchasePolicy(context: c, catalog: data).permits(ID.infinityEdge,
                inventory: c.ownedItemIDs + extra, completedCores: c.ownedItemIDs.count + extra.count)
        }
        #expect(!edge())
        #expect(edge(after: [ID.runaansHurricane]))
        c.heldAugmentIDs = []
        c.liveStats = nil
        #expect(!edge())
        c.buildIntent = .crit
        #expect(edge())
        c.buildIntent = .auto
        c.heldAugmentIDs = [Card.jeweledGauntlet]
        #expect(edge())
        c.heldSelectionConfirmed = false
        #expect(!edge())
        c.heldSelectionConfirmed = true
        data.augments.removeValue(forKey: Card.jeweledGauntlet)
        #expect(edge())
        data.augments[Card.jeweledGauntlet] = .init(id: Card.jeweledGauntlet, name: "Reassigned")
        #expect(!edge())
        c.ownedItemIDs.append(ID.runaansHurricane)
        #expect(edge())
        #expect(MayhemBuildEvidence(context: c, catalog: data).itemCrit == 0.25)
    }

    @Test func namedFamiliesRequireIdentitiesAndRespectConversionOrder() {
        func pair(_ a: Int, _ b: Int) -> Rules.PairImpact? {
            Rules.pairImpact(offered: a, held: b, inventory: [], patch: "16.24.1")
        }
        for engine in [Card.dualWield, Card.bees, Card.zealot] {
            for delivery in [Card.deft, Card.tapDancer, Card.masterOfDuality] {
                #expect((pair(delivery, engine)?.points ?? 0) > 0)
                #expect(pair(delivery, engine) == pair(engine, delivery))
            }
        }
        for partner in [Card.oceanSoul, Card.goliath, Card.veilOfWarding, Card.mountainSoul,
                        Card.dawnbringersResolve, Card.courageOfTheColossus, Card.blueBarrier] {
            #expect(pair(Card.tankEngine, partner)?.points == 4)
            #expect(pair(Card.tankEngine, partner) == pair(partner, Card.tankEngine))
        }
        #expect(pair(Card.glassCannon, Card.tankEngine)?.points == -4)
        #expect(pair(Card.marksmage, Card.escapade)?.points == -18)
        #expect(pair(Card.escapade, Card.marksmage)?.points == -18)
        #expect(pair(Card.marksmage, Card.adapt)?.points == 6)
        #expect(pair(Card.adapt, Card.marksmage)?.points == 6)
        #expect(Rules.pairImpact(offered: Card.deft, held: Card.zealot, inventory: [], patch: nil,
                                 offeredName: "Reassigned", heldName: "Zealot") == nil)
        #expect(Rules.pairImpact(offered: 9123, held: Card.tankEngine, inventory: [], patch: nil,
                                 offeredName: "Escape Plan", heldName: "Tank Engine")?.points == 4)
    }

    @Test func healerTiersSeparateSustainFromShieldsFormsAndRecovery() {
        for key in ["nidalee", "kayle", "taric", "bard", "milio", "senna"] {
            #expect(MayhemChampionTraits[key].sustain == .repeatable)
        }
        for key in ["ww", "warwick", "mundo", "drmundo", "aatrox", "briar", "rhaast", "redkayn"] {
            #expect(MayhemChampionTraits[key].sustain == .priority)
        }
        #expect(MayhemChampionTraits["kayn"].sustain == .bruiserForm)
        let none = ["lulu", "ivern", "renata", "yasuo", "yone", "samira"]
        for key in none { #expect(MayhemChampionTraits[key].sustain == .none) }
        for key in ["tryndamere", "aphelios", "ambessa", "janna", "rakan", "karma", "chogath", "sion"] {
            #expect(MayhemChampionTraits[key].sustain == .conditional)
        }
        let enemies = (none + ["chogath", "garen", "pyke", "sett", "sion", "evelynn", "singed"]).map {
            MayhemPlayer(championKey: $0, name: $0, level: 16)
        }
        let c = MayhemContext(championKey: "sample", championName: "Sample", enemies: enemies)
        let p = MayhemBuildPlanner.pressure(c, .init())
        #expect(p.healingThreat == 0 && !p.heavySustain && !p.needsWounds)
    }
}
