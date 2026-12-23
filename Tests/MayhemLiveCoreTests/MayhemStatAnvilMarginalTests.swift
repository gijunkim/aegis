import Foundation
import Testing
@testable import MayhemLiveCore

struct MayhemStatAnvilMarginalTests {
    typealias Solver = MayhemStatAnvil

    private var catalog: MayhemCatalog {
        var mage = MayhemChampion(key: "ahri", name: "Ahri", tags: [.mage])
        mage.basicAbilities = ["Q": .init(name: "Q", description: "", baseCooldownSecondsByRank: [6])]
        mage.defenseStats = .init(armor: 30, armorGrowth: 4, mr: 30, mrGrowth: 1, health: nil, healthGrowth: nil)
        var carry = MayhemChampion(key: "jinx", name: "Jinx", tags: [.marksman])
        carry.baseAttackSpeed = 0.66
        carry.attackSpeedRatio = 0.625
        return .init(items: [
            3065: .init(id: 3065, name: "Spirit Visage", stats: ["FlatSpellBlockMod": 50]),
            3089: .init(id: 3089, name: "Rabadon's Deathcap", stats: ["FlatMagicDamageMod": 130])
        ], champions: ["ahri": mage, "jinx": carry], patch: "16.23.1")
    }

    private func roll(_ kind: MayhemShardKind, _ amount: Double, percent: Bool = false) -> MayhemShard {
        .init(kind: kind, rolls: [kind: amount], percentRolls: percent ? [kind] : [])
    }

    private var carry: MayhemContext { .init(championKey: "jinx", championName: "Jinx") }
    private var mage: MayhemContext { .init(championKey: "ahri", championName: "Ahri") }

    @Test func attackSpeedUsesRatioRoomAndConfirmedModeOrStackEvidence() {
        var context = carry
        let shard = roll(.attackSpeed, 20)
        func advice(_ current: Double) -> MayhemShardAdvice {
            Solver.rank([shard], context: context, catalog: catalog, liveStats: .init(attackSpeed: current))[0]
        }
        #expect(advice(1).impactLabel == "+12.5% DPS")
        #expect(advice(2.4).impactLabel == "+4.2% DPS")
        #expect(advice(2.48).score == 0)
        #expect(advice(2.5).impactLabel == "AS CAPPED")
        context.heldAugmentIDs = [1225]
        #expect(advice(2.5).score == 0)
        context.heldSelectionConfirmed = true
        #expect(advice(2.5).impactLabel == "+5.5% DPS")
        context.heldAugmentIDs = [1081]
        #expect(advice(2.5).impactLabel == "+5.0% DPS")
        context.heldAugmentIDs = []
        context.keystone = "Lethal Tempo"
        #expect(advice(2.5).score > 0)
        context.keystone = nil
        context.isMayhem = true
        #expect(advice(2.5).score > 0)
        #expect(advice(5).score == 0)
        context.heldAugmentIDs = [1079]
        context.observedAugmentStacks = [1079: 5]
        #expect(advice(5).score == 0)
        context.observedAugmentStacks = [1079: 6]
        #expect(advice(5).impactLabel == "+2.5% DPS")
        #expect(advice(10).score == 0)
    }

    @Test func liveCritOverridesGearAndClampsOnlyChance() {
        var context = carry
        let shards = [roll(.crit, 25), roll(.critDamage, 25)]
        context.liveStats = .init(critChance: 50, critDamage: 175)
        let live = Solver.rank(shards, context: context, catalog: catalog, liveCritChance: 1)
        #expect(live.map(\.impactLabel) == ["+13.6% DPS", "+9.1% DPS"])
        let near = Solver.rank(shards, context: context, catalog: catalog, liveStats: .init(critChance: 0.90, critDamage: 2))
        #expect(near[0].impactLabel == "+5.3% DPS" && near[0].reason.contains("Partial"))
        let full = Solver.rank(shards, context: context, catalog: catalog, liveStats: .init(critChance: 1, critDamage: 2))
        #expect(full[0].score == 0 && full[0].impactLabel == "CRIT CAPPED")
        #expect(full[1].impactLabel == "+12.5% DPS" && full[1].score > 0)
        let absent = Solver.rank(shards, context: carry, catalog: catalog, liveStats: .init(critChance: 0.5))
        #expect(absent.allSatisfy { $0.impactLabel == nil })
    }

    @Test func hasteCurveIsSeparateFromArchmageAndSecondCastUtility() {
        let shard = roll(.haste, 20)
        var context = mage
        context.liveStats = .init(abilityHaste: 0)
        func advice() -> MayhemShardAdvice { Solver.rank([shard], context: context, catalog: catalog)[0] }
        let baseline = advice()
        context.spellRanks = ["Q": 1]
        let next = advice()
        #expect(next.impactLabel == "+20.0% casts" && next.score > baseline.score)
        context.heldSelectionConfirmed = true
        context.heldAugmentIDs = [2087]
        #expect(advice().impactLabel == next.impactLabel && advice().score > next.score)
        context.liveStats?.abilityHaste = 100
        #expect(advice().impactLabel == "+10.0% casts")
        context.heldAugmentIDs = [2018]
        let converted = Solver.rank([roll(.attackSpeed, 20)], context: context, catalog: catalog)
        #expect(converted[0].impactLabel == "+6.5% casts")
    }

    @Test func adApConversionAndAmplificationOnlyApplyToTheMarginalStats() {
        let ad = roll(.attackDamage, 18), ap = roll(.abilityPower, 30)
        var context = carry
        context.liveStats = .init(abilityPower: 100, attackDamage: 180, critChance: 0, critDamage: 1.75)
        func gains() -> [String?] { Solver.rank([ad, ap], context: context, catalog: catalog).map(\.impactLabel) }
        #expect(gains()[0] == "+10.0% DPS")
        context.heldSelectionConfirmed = true
        context.heldAugmentIDs = [1206]
        #expect(gains() == ["+11.5% DPS", "+11.5% DPS"])
        context.heldAugmentIDs = [1041]
        #expect(gains()[0] == "+11.5% DPS")
        context.heldAugmentIDs = [3018]
        #expect(gains()[0] == "+12.5% DPS")
        context.patch = "16.24.1"
        #expect(gains()[0] == "+11.0% DPS")
        context.heldAugmentIDs = [1129]
        #expect(gains()[1] == "+8.8% DPS")
        context.heldAugmentIDs = [1205, 1206]
        #expect(gains() == [nil, nil])
        context = mage
        context.liveStats = .init(abilityPower: 0)
        #expect(gains()[1] == "+30.0% DPS")
        context.liveStats?.abilityPower = 200
        context.ownedItemIDs = [3089]
        #expect(gains()[1] == "+13.0% DPS")
        context.heldSelectionConfirmed = true
        context.heldAugmentIDs = [1205]
        #expect(gains() == ["+15.0% DPS", "+15.0% DPS"])
    }

    @Test func percentAndFlatPenetrationUseEachTargetAndRespectExistingPen() throws {
        let flat = roll(.magicPen, 12)
        let percent = roll(.magicPen, 20, percent: true)
        let soft = MayhemPlayer(championKey: "ahri", name: "Ahri")
        var resistant = soft
        resistant.items = [3065]
        resistant.augments = [3264]
        var context = mage
        context.enemies = [resistant]
        context.liveStats = .init(magicPenetrationFlat: 0, magicPenetrationPercent: 0)
        let high = Solver.rank([flat, percent], context: context, catalog: catalog)
        #expect(high[1].score > high[0].score)
        #expect(high[1].impactLabel == "+12.1% vs MR")
        context.enemies = [soft, resistant]
        let across = Solver.rank([flat, percent], context: context, catalog: catalog,
                                 liveStats: .init(magicPenetrationFlat: 10, magicPenetrationPercent: 0.25))
        // Individual ratios on 30 and 117.5 MR. New penetration leaves 60% before flat.
        let expected = ((112.5 / 108 - 1) + (178.125 / 160.5 - 1)) / 2
        let gain = try #require(Solver.penetrationGain(targets: [30, 117.5], currentFraction: 0.25, currentFlat: 10, addedFraction: 0.2))
        #expect(abs(gain - expected) < 1e-10)
        #expect(across[1].impactLabel == "+7.6% vs MR")
        context = carry
        context.enemies = [soft]
        let armor = try #require(Solver.parse(["Armor Penetration Shard", "+20% Armor Penetration"]))
        let low = Solver.rank([roll(.lethality, 12), armor], context: context, catalog: catalog,
                              liveStats: .init(physicalLethality: 0))
        #expect(low[0].score > low[1].score)
        #expect(low[0].impactLabel == "+10.2% vs AR")
        let exhausted = Solver.rank([roll(.lethality, 12), armor], context: context, catalog: catalog,
                                    liveStats: .init(physicalLethality: 40))
        #expect(exhausted.allSatisfy { $0.score == 0 })
        #expect(Solver.penetrationGain(targets: [], currentFraction: 0, currentFlat: 0) == nil)
    }

    @Test func defensiveSharesAndHealthDenominatorTrackLiveStats() {
        var context = carry
        context.enemies = [.init(championKey: "ahri", name: "Ahri"), .init(championKey: "jinx", name: "Jinx")]
        let shards = [roll(.armor, 20), roll(.magicResist, 20), roll(.health, 200),
                      MayhemShard(kind: .unbreakable, rolls: [.armor: 20, .magicResist: 20])]
        context.liveStats = .init(armor: 100, currentHealth: 60, magicResist: 50, maxHealth: 2000)
        func gains() -> [String?] { Solver.rank(shards, context: context, catalog: catalog).map(\.impactLabel) }
        #expect(gains() == ["+5.0% EHP", "+6.7% EHP", "+10.0% EHP", "+11.7% EHP"])
        context.liveStats?.maxHealth = 4000
        context.liveStats?.currentHealth = 4000
        #expect(gains()[2] == "+5.0% EHP")
        context.enemies.removeFirst()
        #expect(gains()[0] == "+10.0% EHP")
        context.heldSelectionConfirmed = true
        context.heldAugmentIDs = [1041]
        #expect(gains()[2] == "+6.8% EHP")
    }

    @Test func incompleteReadsAndUnknownStatsNeverPrintAnInventedGain() {
        let shards = [MayhemShard(kind: .attackDamage), .init(kind: .might, rolls: [.attackDamage: 5]),
                      roll(.health, 200), roll(.magicPen, 15), .init(kind: .twoRandom)]
        for stats: MayhemLivePlayerStats? in [nil, .init(attackDamage: 180), .init(attackDamage: .nan)] {
            let advice = Solver.rank(shards, context: carry, catalog: catalog, liveStats: stats)
            #expect(advice.allSatisfy { $0.impactLabel == nil })
        }
    }
}

extension MayhemStatAnvilMarginalTests {
    @Test func speedCapStillPaysBigShotAndMeasuredMayhemRoom() {
        var c = carry
        c.isMayhem = true
        c.heldSelectionConfirmed = true
        c.liveStats = .init(attackSpeed: 4.99, critChance: 1, critDamage: 2)
        func speed() -> MayhemShardAdvice {
            Solver.rank([roll(.attackSpeed, 20)], context: c, catalog: catalog)[0]
        }
        #expect(speed().impactLabel == "+0.2% DPS")
        c.liveStats?.attackSpeed = 5
        #expect(speed().impactLabel == "AS CAPPED")
        c.heldAugmentIDs = [3018]
        #expect(speed().impactLabel == "+5.0% DPS")
        c.liveStats?.critChance = 0
        #expect(speed().score == 0)
        c.heldAugmentIDs = []
        c.liveStats?.attackSpeed = 0.5
        #expect(speed().impactLabel == "+25.0% DPS")
    }

    @Test func marksmageDilutesCritAndADWithoutDoubleProccing() {
        var c = carry
        c.heldAugmentIDs = [1129, 1225]
        c.heldSelectionConfirmed = true
        c.liveStats = .init(abilityPower: 200, attackDamage: 100, critChance: 0.5, critDamage: 2)
        let mixed = MayhemShard(kind: .might, rolls: [.attackDamage: 10, .abilityPower: 20])
        // Current attack 100 * 1.5 + 200 * .75. Each half of Might adds 15.
        let result = Solver.rank([roll(.attackDamage, 10), roll(.abilityPower, 20), roll(.crit, 15),
                                  roll(.critDamage, 30), mixed], context: c, catalog: catalog)
        #expect(result.map(\.impactLabel) == Array(repeating: "+5.0% DPS", count: 4) + ["+10.0% DPS"])
    }

    @Test func archmageThresholdRequiresTwoKnownLearnedCooldowns() {
        var c = mage, data = catalog
        c.liveStats = .init(abilityHaste: 220)
        c.heldAugmentIDs = [2087]
        c.heldSelectionConfirmed = true
        c.spellRanks = ["Q": 1, "W": 1]
        data.champions["ahri"]?.basicAbilities?["W"] = .init(name: "W", description: "", baseCooldownSecondsByRank: [6, 4])
        func crosses(_ gain: Double) -> Bool {
            Solver.rank([roll(.haste, gain)], context: c, catalog: data)[0].reason == "Archmage pair threshold"
        }
        #expect(!crosses(13) && crosses(14))
        c.spellRanks?["W"] = 2
        #expect(!crosses(14))
        c.spellRanks?["W"] = 0
        #expect(!crosses(14))
        c.spellRanks?["W"] = 1
        c.heldAugmentIDs.append(2018)
        let combined = MayhemShard(kind: .swiftness, rolls: [.haste: 8, .attackSpeed: 10])
        let advice = Solver.rank([combined], context: c, catalog: data)[0]
        #expect(advice.reason == "Archmage pair threshold" && advice.impactLabel == "+4.5% casts")
        c.liveStats?.abilityHaste = 234
        #expect(!crosses(14))
    }

    @Test func slotSpecificHasteChangesOnlyItsOwnBreakpoint() {
        var c = mage, data = catalog
        c.liveStats = .init(abilityHaste: 0)
        c.spellRanks = ["Q": 1]
        c.heldAugmentIDs = [1103]
        c.heldSelectionConfirmed = true
        var bread = MayhemAugment(id: 1103, name: "Q bonus", effect: "Your Q ability gains 50 ability haste.")
        bread.boundAbilitySlot = "Q"
        data.augments[1103] = bread
        func advice() -> MayhemShardAdvice { Solver.rank([roll(.haste, 20)], context: c, catalog: data)[0] }
        #expect(advice().reason != "Extra cast in 5s")
        data.augments[1103]?.boundAbilitySlot = "E"
        #expect(advice().reason == "Extra cast in 5s")
        data.augments[1103]?.boundAbilitySlot = "Q"
        data.augments[1103]?.effect = "Your Q ability gains ??? ability haste."
        #expect(advice().reason == "Extra cast in 5s")
    }

    @Test func resistAndHealthGainsUseRealDenominators() throws {
        var c = carry, data = catalog
        c.enemies = [.init(championKey: "jinx", name: "Jinx")]
        c.liveStats = .init(armor: -20, magicResist: 50, maxHealth: 500)
        let negative = Solver.rank([roll(.armor, 20), roll(.health, 100)], context: c, catalog: data)
        #expect(negative.map(\.impactLabel) == ["+16.7% EHP", "+20.0% EHP"])
        data.items[3031] = .init(id: 3031, name: "Infinity Edge", stats: ["FlatPhysicalDamageMod": 75])
        c.enemies[0].items = [3031]
        c.enemies.append(.init(championKey: "ahri", name: "Ahri", items: [3089]))
        c.liveStats?.armor = 100
        let pressure = MayhemBuildPlanner.pressure(c, data)
        #expect(pressure.magicBuilds == 1 && pressure.physicalBuilds == 1)
        let p = pressure.physicalShare
        let estimated = (p * 0.5 + (1 - p) / 1.5) / (p / 2.2 + (1 - p) / 1.7) - 1
        let joint = MayhemShard(kind: .unbreakable, rolls: [.armor: 20, .magicResist: 20])
        let actual = try #require(Solver.rank([joint], context: c, catalog: data).first)
        #expect(actual.score == Int((estimated * 600).rounded()))
        #expect(actual.impactLabel == String(format: "+%.1f%% EHP", locale: Locale(identifier: "en_US_POSIX"), estimated * 100))
    }

    @Test func apMarksmanFavorsAPOverADMightCritAndLethality() throws {
        var data = catalog
        var tf = MayhemChampion(key: "twistedfate", name: "Twisted Fate", tags: [.mage, .marksman])
        tf.attackSpeedRatio = 0.651
        tf.baseAttackSpeed = 0.651
        data.champions["twistedfate"] = tf
        data.items[6655] = .init(id: 6655, name: "Luden's Echo", stats: ["FlatMagicDamageMod": 100])
        data.items[3100] = .init(id: 3100, name: "Lich Bane", stats: ["FlatMagicDamageMod": 100])
        data.items[3157] = .init(id: 3157, name: "Zhonya's Hourglass", stats: ["FlatMagicDamageMod": 105])
        data.items[3102] = .init(id: 3102, name: "Banshee's Veil", stats: ["FlatMagicDamageMod": 105])
        data.items[3094] = .init(id: 3094, name: "Rapid Firecannon", stats: ["PercentAttackSpeedMod": 0.35, "FlatCritChanceMod": 0.25])
        data.items[3115] = .init(id: 3115, name: "Nashor's Tooth", tags: [.onHit], stats: ["FlatMagicDamageMod": 80, "PercentAttackSpeedMod": 0.50])

        var c = MayhemContext(
            championKey: "twistedfate", championName: "Twisted Fate",
            enemies: [.init(championKey: "ahri", name: "Ahri")],
            ownedItemIDs: [6655, 3100, 3157, 3102, 3094],
            liveStats: .init(abilityPower: 650, attackDamage: 105, attackSpeed: 1.35,
                             critChance: 0.25, critDamage: 1.75, physicalLethality: 0)
        )
        let ap = roll(.abilityPower, 30)
        let might = MayhemShard(kind: .might, rolls: [.attackDamage: 11, .abilityPower: 18])
        let ad = roll(.attackDamage, 18)
        let trio = Solver.rank([ad, might, ap], context: c, catalog: data)
        #expect(trio[2].best && trio[2].score > trio[1].score && trio[1].score > trio[0].score)
        #expect(trio[0].reason == "Low AD scaling")

        // Even at 900 AP, a high AD roll must not beat a standard AP shard.
        c.liveStats?.abilityPower = 900
        let late = Solver.rank([roll(.attackDamage, 36), roll(.abilityPower, 25)], context: c, catalog: data)
        #expect(late[1].score > late[0].score)

        // Crit and Lethality must also stay behind AP on AP-primary TF unless Jeweled Gauntlet is held.
        let offStats = Solver.rank([roll(.crit, 25), roll(.lethality, 12), ap], context: c, catalog: data)
        #expect(offStats[2].best && offStats[2].score > offStats[0].score && offStats[2].score > offStats[1].score)

        c.heldAugmentIDs = [1048]
        c.heldSelectionConfirmed = true
        data.augments[1048] = .init(id: 1048, name: "Jeweled Gauntlet")
        let jeweled = Solver.rank([roll(.crit, 25), ap], context: c, catalog: data)
        #expect(jeweled[0].score > offStats[0].score)

        // Fallback (no liveStats) must also rank AP > Might > AD and keep Crit/Lethality low.
        c.heldAugmentIDs = []
        c.liveStats = nil
        let fallback = Solver.rank([ad, might, ap], context: c, catalog: data)
        #expect(fallback[2].best && fallback[2].score > fallback[1].score && fallback[1].score > fallback[0].score)

        // AP on-hit builds with Nashor's Tooth still preserve full Attack Speed weighting.
        c.liveStats = .init(abilityPower: 400, attackDamage: 105, attackSpeed: 1.5, critChance: 0, critDamage: 1.75)
        let burstAS = Solver.rank([roll(.attackSpeed, 24)], context: c, catalog: data)[0].score
        c.ownedItemIDs = [3115, 3157]
        let onHitAS = Solver.rank([roll(.attackSpeed, 24)], context: c, catalog: data)[0].score
        #expect(onHitAS > burstAS * 2)
    }
}
