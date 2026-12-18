import Foundation
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemLiveCore
@testable import MayhemDomainCore

/// Public champion keys, inventory and card identities only. Fixed inputs,
/// bundled shop + priors, no live guide, account or session log dependency.
struct SituationalMatchTests {
    private let priors = MayhemMetaPriors.bundled
    private let guide = MayhemAugmentItemGuide.bundled
    private typealias ID = MayhemItemID
    private typealias Card = MayhemAugmentID

    private func catalog() throws -> MayhemCatalog {
        var data = try OfflineDecisionAuditTests.catalog()
        data.patch = "16.24.1"
        for (id, entry) in guide.entries {
            data.augments[id] = .init(id: id, name: entry.name)
        }
        for (id, rarity) in [1080: "Silver", 1036: "Gold", 1022: "Silver"] {
            data.augments[id]?.rarity = rarity
        }
        for (id, effect) in [
            (2009, "Gain attack speed and critical strike chance, scaling with ability power."),
            (1022, "Gain 60% Attack Speed."),
            (1036, "Your attacks apply a stacking burn On-Hit."),
            (1080, "You can Critically Defend using your Crit Chance (max 50% chance), giving you a chance to reduce damage taken by 20%. Gain 25% Crit Chance."),
            (1353, "Champion takedowns increase max Health. Lose stacks on death.")
        ] {
            data.augments[id]?.effect = effect
            data.augments[id]?.tags = MayhemCatalogDecoder.inferredTags(from: effect)
            data.augments[id]?.evidence = .inferred
        }
        return data
    }

    private func player(_ key: String, _ gear: [Int], _ kills: Int, _ level: Int) -> MayhemPlayer {
        .init(championKey: key, name: key, level: level, items: gear, kills: kills)
    }

    private func analyze(_ sample: MayhemContext, _ data: MayhemCatalog, active: Int? = nil) -> MayhemAnalysis {
        let builds = priors.empiricalBuilds(for: sample.championKey)
        return MayhemCoachEngine.analyze(context: sample, catalog: data, routeCandidates: builds.map(\.items),
            routeSampleCounts: Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max),
            empiricalItemPickRates: priors.empiricalItemPickRates(for: sample.championKey),
            curatedSynergyItems: guide.plannerSynergyMap(catalog: data),
            chooseOneAugmentIDs: guide.chooseOneAugmentIDs(catalog: data),
            preferredFirstItemID: active, now: sample.capturedAt)
    }

    private func varus(late: Bool) -> MayhemContext {
        var c = MayhemContext(championKey: "varus", championName: "Varus", gold: late ? 942 : 2172,
            level: late ? 15 : 9, gameTime: late ? 893 : 426,
            allies: late ? [
                player("briar", [6610,3065,4401,1029,1029,1036], 3, 15),
                player("aurora", [6655,4646,4645,1058,1058], 5, 15),
                player("rammus", [3075,6664,3083,1028,3111,1033], 3, 15),
                player("sylas", [6657,3157,4633,3065,1058], 10, 15)
            ] : [
                player("briar", [6610,3211,1033,2022], 1, 8), player("aurora", [6655,2031,3145,1052], 1, 8),
                player("rammus", [3076,3111,1029,3211], 2, 9), player("sylas", [6657,3147], 2, 9)
            ], enemies: late ? [
                player("milio", [6655,4646,4628,3145,1058,1001], 2, 16),
                player("ezreal", [3078,3042,3031,3158,1037,2021], 3, 16),
                player("ziggs", [3118,3003,3020,6653,1058], 6, 15),
                player("evelynn", [6655,4646,3100,3145,3020], 12, 15),
                player("nidalee", [3165,3020,3100,3089], 15, 15)
            ] : [
                player("milio", [6655,3113], 1, 9), player("ezreal", [3057,3070,3051,1028,1036], 1, 9),
                player("ziggs", [3118,2031,1001], 0, 9), player("evelynn", [3145,3802,1001], 3, 9),
                player("nidalee", [3916,1001,2022], 7, 9)
            ], ownedItemIDs: late ? [3087,3006,3124,3091,3302] : [3087,1001,1042,1052],
            heldAugmentIDs: late ? [2009,1022,3086,1105] : [2009],
            offeredAugmentIDs: late ? [] : [1080,1036,1022], heldSelectionConfirmed: true,
            patch: "16.24.1", liveStats: .init(critChance: 0.25),
            momentum: late ? .init(hotEnemyChampionKey: "evelynn", hotEnemyRecentKills: 4) : nil)
        c.isMayhem = true
        c.heldAugmentCoverage = .complete
        return c
    }

    private func taric() -> MayhemContext {
        var c = MayhemContext(championKey: "taric", championName: "Taric", gold: 4135, level: 15, gameTime: 729,
            allies: [
                player("nasus", [3084,3158,3078,3065,2021,1028], 9, 14), player("quinn", [3086,3144,3031,3006,3032], 6, 14),
                player("leesin", [1036,3084,3111,3065,6676,3057], 13, 15), player("karthus", [3118,6653,1026,3020,3089,4630], 10, 14)
            ], enemies: [
                player("udyr", [3118,1028,6653,3020,3116,1011], 9, 14), player("tryndamere", [3006,3031,3046,3036,1042], 10, 14),
                player("lux", [6655,3020,4645,4646], 6, 15), player("diana", [4646,4633,3115,3020,1058], 14, 15),
                player("twistedfate", [6655,2031,3020,6653,3089], 11, 15)
            ], ownedItemIDs: [3121,3111,6665,3075], heldAugmentIDs: [3263,2107,1076,1353],
            heldSelectionConfirmed: true, patch: "16.24.1")
        c.isMayhem = true
        c.heldAugmentCoverage = .complete
        return c
    }

    @Test func protectedCarryHand() throws {
        let data = try catalog()
        for intent in [MayhemBuildIntent.auto, .onHit] {
            var c = varus(late: false)
            c.buildIntent = intent
            let analysis = analyze(c, data)
            let profile = MayhemCompAugmentFit.profile(context: c, catalog: data)
            let offer = MayhemOfferContext(context: c, catalog: data, confirmedHeldIDs: c.heldAugmentIDs,
                                           advice: analysis.augmentAdvice)
            var ratings = [Int: MayhemAegisRating]()
            for row in analysis.augmentAdvice {
                let card = try #require(data.augments[row.id])
                let estimate = try #require(MayhemMetaPriors.estimate(for: row.id, championKey: c.championKey,
                                                                     catalog: data, stats: nil, priors: priors))
                let fit = MayhemCompAugmentFit.evaluate(augment: card, context: c, catalog: data, matchProfile: profile)
                let pair = offer.synergy(for: row.id, stats: nil, priors: priors, fallbackPartner: nil)
                ratings[row.id] = MayhemAegisRating.evaluate(.init(advice: row,
                    mayhemChampionDelta: (estimate.games, estimate.delta), deltaKind: .posterior,
                    synergySignal: pair, compFit: fit, slotTiming: priors.slotTimingSignal(for: row.id, slot: 2),
                    championName: c.championName))
            }
            let hand = MayhemMixedTier.calibrate(ratings, offered: c.offeredAugmentIDs,
                                                  rarities: [1080:"Silver", 1036:"Gold", 1022:"Silver"])
            let scores = c.offeredAugmentIDs.compactMap { hand[$0]?.score }
            let expected = intent == .auto ? [54, 64, 69] : [54, 64, 70]
            #expect(scores == expected)
            let route = try #require(analysis.itemRoutes.first)
            #expect(!route.itemIDs.contains(ID.infinityEdge))
            if intent == .auto {
                #expect(route.itemIDs == [ID.guinsoosRageblade, ID.terminus, ID.chempunkChainsword,
                                          ID.berserkersGreaves, ID.witsEnd])
            }
            let deft = try #require(hand[Card.deft])
            let defense = try #require(hand[Card.tankItOrLeaveIt])
            #expect(profile.allyFrontlineExcludingPlayer >= 2)
            #expect(deft.score > defense.score)
            #expect(deft.summary.contains("On-Hit"))
            #expect(defense.summary.localizedCaseInsensitiveContains("frontline"))
            let cards = Dictionary(uniqueKeysWithValues: c.offeredAugmentIDs.map {
                ($0, MayhemAugmentPresentation(source: "Local", label: "", detail: ""))
            })
            let shown = offer.endorsements(cards, offeredIDs: c.offeredAugmentIDs, ratings: hand,
                                           freshComplete: true, hasReview: false)
            #expect(shown[Card.deft]?.suggested == true)
        }
    }

    @Test func lastSlotAfterTerminus() throws {
        let data = try catalog()
        var c = varus(late: true)
        let p = MayhemBuildPlanner.pressure(c, data)
        #expect(p.kitHealers == ["milio", "nidalee"])
        #expect(p.heavySustain && p.alliedWounds == 0 && p.reactiveAllies == 1)
        for intent in [MayhemBuildIntent.auto, .onHit] {
            c.buildIntent = intent
            let plans = analyze(c, data).itemRoutes
            let route = try #require(plans.first)
            #expect(route.itemIDs == [ID.chempunkChainsword])
            #expect(plans.allSatisfy { !$0.itemIDs.contains(ID.mortalReminder) && !$0.itemIDs.contains(ID.infinityEdge) })
            #expect(route.hudReason?.contains("healing") == true)
        }
    }

    @Test func stackProtectionAndControl() throws {
        let data = try catalog()
        for boots in [ID.mercurysTreads, ID.boots] {
            var c = taric()
            c.ownedItemIDs[1] = boots
            for held in [c.heldAugmentIDs, [Card.tankEngine], []] {
                c.heldAugmentIDs = held
                let route = try #require(analyze(c, data).itemRoutes.first)
                if !held.isEmpty && boots == ID.mercurysTreads {
                    #expect(route.itemIDs == [ID.warmogsArmor, ID.kaenicRookern])
                }
                if held.isEmpty {
                    #expect(route.itemIDs.first == ID.kaenicRookern)
                } else {
                    #expect(route.itemIDs.first == ID.warmogsArmor)
                    #expect(route.hudReason?.contains("Tank Engine") == true)
                }
            }
        }
    }

    @Test @MainActor func hudUsesCurrentInventoryAndConfirmedHeldCards() throws {
        let data = try catalog()
        let c = varus(late: false)
        let store = MayhemLiveStore(metaPriors: priors)
        store.isPreview = true
        store.data.catalog = data
        store.data.loaded = true
        store.context = c
        store.heldConfirmed = true
        store.heldIDs = c.heldAugmentIDs
        let cards = zip(c.offeredAugmentIDs, [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55))
        }
        store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true)
        let snapshot = store.cachedOfferSnapshot
        let deft = try #require(snapshot.ratings[Card.deft])
        let defense = try #require(snapshot.ratings[Card.tankItOrLeaveIt])
        #expect(snapshot.rerollID == nil)
        #expect(store.hasFreshCompleteOffer)
        #expect(deft.score >= defense.score + 3)
        #expect(snapshot.presentations[Card.deft]?.suggested == true)
        #expect(snapshot.heldPartners[Card.deft]?.contains("Zealot") == true)
        #expect(snapshot.recommendations[Card.tankItOrLeaveIt]?.avoid == "50% defense cap")
        store.heldConfirmed = false
        store.reanalyze()
        #expect(store.cachedOfferSnapshot.heldPartners[Card.deft] == nil)
    }

    @Test func uncoveredHealingRespectsPenGroupsComponentsAndDamageChannel() throws {
        let data = try catalog()
        var c = varus(late: true)
        c.heldAugmentIDs = [Card.zealot]
        let initial = c.ownedItemIDs
        for pen in [ID.terminus, ID.lordDominiksRegards, ID.seryldasGrudge] {
            c.ownedItemIDs = Array(initial.dropLast()) + [pen]
            let route = try #require(analyze(c, data, active: ID.infinityEdge).itemRoutes.first)
            #expect(route.itemIDs == [ID.chempunkChainsword], "\(pen) → \(route.itemIDs)")
            #expect(MayhemCoachEngine.validateRoute(itemIDs: route.itemIDs, context: c, catalog: data, now: c.capturedAt))
            #expect(!MayhemCoachEngine.validateRoute(itemIDs: [ID.mortalReminder], context: c, catalog: data, now: c.capturedAt))
        }
        c.ownedItemIDs = initial
        let purchase = try #require(MayhemBuyPoint.make(context: c, future: [ID.chempunkChainsword], catalog: data, shopping: true))
        #expect(purchase.state == .counter && purchase.detail.contains("Executioner"))
        c.ownedItemIDs.append(ID.executionersCalling)
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.chempunkChainsword])
        c.ownedItemIDs = [ID.nashorsTooth, ID.berserkersGreaves, ID.krakenSlayer, ID.witsEnd, ID.terminus]
        #expect(MayhemBuildEvidence(context: c, catalog: data).abilityPower == 80)
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.morellonomicon])
        let ap = try #require(MayhemBuyPoint.make(context: c, future: [ID.morellonomicon], catalog: data, shopping: true))
        #expect(ap.state == .counter && ap.detail.contains("Oblivion Orb"))
        c.ownedItemIDs = initial
        c.allies[0].items = [ID.morellonomicon]
        c.allies[1].items = [ID.executionersCalling]
        let covered = try #require(analyze(c, data).itemRoutes.first)
        #expect(!MayhemItemTaxonomy.proactiveWounds.intersects(covered.itemIDs))
        #expect(!covered.itemIDs.contains(ID.infinityEdge))
    }

    @Test func conversionAndShopAvailabilitySelectALegalWoundsChannel() throws {
        var data = try catalog()
        var c = varus(late: true)
        data.augments[Card.adapt]?.statConversion = .init(direction: .bonusADToAP, rate: 1 / 0.6, destinationAmp: 0.15)
        data.augments[Card.escapade]?.statConversion = .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15)
        c.heldAugmentIDs = [Card.adapt]
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.morellonomicon])
        c.ownedItemIDs[0] = ID.nashorsTooth
        c.heldAugmentIDs = [Card.escapade]
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.chempunkChainsword])
        c.heldAugmentIDs = []
        data.items[ID.morellonomicon]?.purchasable = false
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.chempunkChainsword])
        let part = try #require(MayhemBuyPoint.make(context: c, future: [ID.chempunkChainsword], catalog: data, shopping: true))
        #expect(part.state == .counter && part.detail.contains("Executioner"))
        data.items[ID.chempunkChainsword]?.isMayhemShopVerified = false
        let plan = try #require(analyze(c, data).itemRoutes.first)
        #expect(!MayhemItemTaxonomy.proactiveWounds.intersects(plan.itemIDs))
        #expect(!plan.itemIDs.contains(ID.infinityEdge))
    }

    @Test func beforeTerminusCompareMixedPenToCombinedWoundsAndArmorPen() throws {
        let data = try catalog()
        var c = varus(late: true)
        c.heldAugmentIDs = []
        c.ownedItemIDs.removeLast()
        for intent in [MayhemBuildIntent.auto, .onHit] {
            c.buildIntent = intent
            let route = try #require(analyze(c, data).itemRoutes.first)
            if intent == .auto { #expect(route.itemIDs == [ID.terminus, ID.chempunkChainsword]) }
            #expect(route.itemIDs.contains(ID.chempunkChainsword))
            #expect(!route.itemIDs.contains(ID.infinityEdge))
        }
        c.buildIntent = .auto
        c.ownedItemIDs.append(ID.krakenSlayer)
        c.enemies[2] = player("rammus", [ID.thornmail, ID.frozenHeart, ID.jakSho], 2, 16)
        let armored = try #require(analyze(c, data).itemRoutes.first)
        #expect(armored.itemIDs == [ID.mortalReminder])
        c.ownedItemIDs.append(ID.lastWhisper)
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.mortalReminder])
        c.ownedItemIDs = [ID.statikkShiv, ID.guinsoosRageblade, ID.berserkersGreaves]
        let early = try #require(MayhemBuyPoint.make(context: c, future: [ID.terminus], catalog: data, shopping: true))
        #expect(early.state == .counter && early.detail.contains("Executioner"))
    }

    @Test func lateDamageSlotPrefersShieldCutOrOnHitAndStillAllowsRealCrit() throws {
        var data = try catalog()
        data.champions["varus"]?.baseAttackRange = 575
        var c = varus(late: true)
        c.momentum = nil
        c.enemies = ["lulu", "ivern", "orianna", "lux", "renata"].map { player($0, [ID.locketOfTheIronSolari], 1, 14) }
        let shield = try #require(analyze(c, data).itemRoutes.first)
        #expect(shield.itemIDs == [ID.serpentsFang])
        c.enemies = []
        for held in [[], [Card.zealot]] {
            c.heldAugmentIDs = held
            let plain = try #require(analyze(c, data).itemRoutes.first)
            #expect(!plain.itemIDs.contains(ID.infinityEdge))
            #expect(MayhemItemTaxonomy.onHitFinishes.intersects(plain.itemIDs))
        }
        c.heldAugmentIDs = [Card.jeweledGauntlet]
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [ID.infinityEdge], context: c, catalog: data, now: c.capturedAt))
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.infinityEdge])
        c.heldAugmentIDs = []
        c.ownedItemIDs = [ID.yunTalWildarrows, ID.phantomDancer, ID.berserkersGreaves]
        c.liveStats = .init(critChance: 0.5)
        #expect(analyze(c, data).itemRoutes.first?.itemIDs.first == ID.infinityEdge)
        c.buildIntent = .crit
        #expect(analyze(c, data).itemRoutes.first?.itemIDs.first == ID.infinityEdge)
    }

    @Test func standalonePenLocksStillCoverHealingOnADBuilds() throws {
        let data = try catalog()
        var c = varus(late: true)
        c.heldAugmentIDs = []
        c.ownedItemIDs = [ID.phantomDancer, ID.infinityEdge, ID.berserkersGreaves, ID.theCollector, ID.lordDominiksRegards]
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.chempunkChainsword])
        c.ownedItemIDs = [ID.youmuusGhostblade, ID.axiomArc, ID.berserkersGreaves, ID.theCollector, ID.seryldasGrudge]
        #expect(analyze(c, data).itemRoutes.first?.itemIDs == [ID.chempunkChainsword])
    }

    @Test func tankEngineRequiresAnAnchorAndAFrontlineRole() throws {
        let data = try catalog()
        var c = taric()
        c.heldAugmentIDs = [Card.tankEngine]
        c.gameTime = 120
        c.level = 6
        c.ownedItemIDs = []
        let anchors = MayhemItemTaxonomy.tankAnchors
        let first = try #require(analyze(c, data).itemRoutes.first)
        #expect(first.itemIDs.first.map(anchors.contains) == true)
        #expect(first.itemIDs.first != ID.warmogsArmor)
        #expect((first.itemIDs.first.flatMap { data.items[$0]?.stats["FlatSpellBlockMod"] } ?? 0) >= 40)
        #expect(first.itemIDs.dropFirst().first == ID.warmogsArmor)
        let strip = try #require(guide.recommend(for: Card.tankEngine, context: c, catalog: data))
        #expect(!strip.items.contains(where: { $0.id == ID.warmogsArmor }))
        c.ownedItemIDs = [ID.tearOfTheGoddess]
        let mana = try #require(analyze(c, data).itemRoutes.first)
        #expect(Array(mana.itemIDs.dropFirst().prefix(2)) == [ID.wintersApproach, ID.warmogsArmor])
        c.ownedItemIDs = [ID.fimbulwinter]
        let naked = try #require(analyze(c, data).itemRoutes.first)
        #expect(naked.itemIDs.first != ID.warmogsArmor)
        c.ownedItemIDs = [ID.jakSho]
        c.enemies = []
        for intent in [MayhemBuildIntent.auto, .tank] {
            c.buildIntent = intent
            let anchored = try #require(analyze(c, data).itemRoutes.first)
            #expect(anchored.itemIDs.first == ID.warmogsArmor)
            #expect(anchored.hudReason?.contains("2,000") == true)
        }
        c.observedAugmentStacks = [Card.tankEngine: 9]
        #expect(analyze(c, data).itemRoutes.first?.hudReason?.contains("Reset between fights") == true)
        c.championKey = "warwick"
        c.championName = "Warwick"
        c.buildIntent = .bruiser
        c.ownedItemIDs = [ID.jakSho, ID.sunderedSky]
        #expect(analyze(c, data).itemRoutes.first?.itemIDs.first == ID.warmogsArmor)
        for key in ["varus", "lux"] {
            var carry = varus(late: true)
            carry.championKey = key
            carry.championName = key.capitalized
            carry.heldAugmentIDs = [Card.tankEngine]
            if key == "lux" { carry.ownedItemIDs = [ID.ludensEcho, ID.sorcerersShoes, ID.shadowflame] }
            let route = try #require(analyze(carry, data).itemRoutes.first)
            #expect(!route.itemIDs.contains(ID.warmogsArmor), "\(key) → \(route.itemIDs)")
            let advice = try #require(guide.recommend(for: Card.tankEngine, context: carry, catalog: data))
            #expect(!advice.items.contains(where: { $0.id == ID.warmogsArmor }))
        }
    }

    @Test func guideAndReviewHonorLivePriorities() throws {
        let data = try catalog()
        var tank = taric()
        let strip = try #require(guide.recommend(for: Card.tankEngine, context: tank, catalog: data,
            empiricalItemPickRates: [ID.kaenicRookern: 55, ID.warmogsArmor: 0.01]))
        #expect(strip.items.first?.id == ID.warmogsArmor && strip.tip?.contains("stacks") == true)
        #expect(MayhemBuildPlanner.reviewedRoute([String(ID.kaenicRookern)], replacing: [ID.warmogsArmor, ID.kaenicRookern],
            context: tank, catalog: data, prefersWoundsPen: false) { $0 } == nil)
        tank.heldSelectionConfirmed = false
        #expect(analyze(tank, data).itemRoutes.first?.itemIDs.first == ID.kaenicRookern)
        let carry = varus(late: true)
        #expect(MayhemBuildPlanner.reviewedRoute([String(ID.krakenSlayer)], replacing: [ID.chempunkChainsword],
            context: carry, catalog: data, prefersWoundsPen: true) { $0 } == nil)
    }
}
