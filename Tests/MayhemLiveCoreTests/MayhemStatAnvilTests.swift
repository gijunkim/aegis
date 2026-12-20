import Foundation
import Testing
@testable import MayhemLiveCore

struct MayhemStatAnvilTests {
    private typealias Engine = MayhemStatAnvil
    private typealias Shard = MayhemShard

    @Test func acceptsEveryNamedShardAndConservativeAliases() {
        for kind in MayhemShardKind.allCases {
            #expect(Engine.isShardTitle(kind.rawValue))
            #expect(Engine.parse([kind.rawValue]) == Shard(kind: kind))
        }
        #expect(Engine.parse(["Magic Resistance Shard"])?.kind == .magicResist)
        #expect(Engine.parse(["Critical Strike Shard"])?.kind == .crit)
        #expect(Engine.parse(["Health & Size Shard"])?.kind == .healthAndSize)
        #expect(Engine.parse(["  Heal and Shield", "Power Sharcl"])?.kind == .healShield)
        #expect(Engine.parse(["ATTACK SPEED 5HARD"])?.kind == .attackSpeed)
        #expect(Engine.parse(["2 Random Shards"])?.kind == .twoRandom)
        for noise in ["Stats!", "Stats on Stats!", "Stats on Stats on Stats!", "Big Shot",
                      "Gain an Armor Shard", "Critical Strike", "Gain 2 Random Shards", "Not a Shard",
                      "A random Shard", "750 Gold", "STAT ANVIL", "Gold", ""] {
            #expect(Engine.parse([noise, "+15% Attack Speed"]) == nil)
        }
        #expect(Engine.parse(["Armor Shard", "Ability Power Shard"]) == nil)
        #expect(Engine.parse([String(repeating: "armor shard", count: 200)]) == nil)
    }

    @Test func readsOnlyRelevantVisibleMagnitudeAndTier() throws {
        let haste = try #require(Engine.parse(["Ability Haste Shard  ·  Silver", "750 Gold", "15.5 Ability Haste"]))
        #expect(haste.tier == .silver && haste.rolls == [.haste: 15.5])
        let speed = Engine.parse(["Prismatic", "Attack Speed Shard", "Gain +26,25% Attack Speed."])
        #expect(speed?.tier == .prismatic && speed?.rolls == [.attackSpeed: 26.25])
        #expect(Engine.parse(["GOLD · Magic Resist Shard +25"])?.rolls == [.magicResist: 25])
        let percent = Engine.parse(["Magic Penetration Shard", "+17.5%"])
        #expect(percent?.rolls == [.magicPen: 17.5] && percent?.percentRolls == [.magicPen])
        #expect(Engine.parse(["Magic Penetration Shard", "15 magic penetration"])?.percentRolls.isEmpty == true)
        #expect(Engine.parse(["Critical Damage Shard", "Crit damage: +25%."])?.rolls == [.critDamage: 25])
        #expect(Engine.parse(["Health and Size Shard", "10% size and 15% additional maximum health"])?.rolls == [.healthAndSize: 15])
        #expect(Engine.parse(["Heal & Shield Power Shard", "+8% Heal & Shield Power"])?.rolls == [.healShield: 8])
        #expect(Engine.parse(["Two Random Shards", "Gain 2 random shards."])?.rolls.isEmpty == true)
        #expect(Engine.parse(["Armor Shard", "Silver", "Gold", "200 gold"])?.tier == nil)
        for line in ["7 seconds", "9999 Armor", "-20 Armor", "10–20 Armor", "10 to 20 Armor", "20% attack speed", "0 Armor"] {
            #expect(Engine.parse(["Armor Shard", line])?.rolls.isEmpty == true)
        }
        #expect(Engine.parse(["Attack Damage Shard", "18 Attack Damage (10-20)"])?.rolls == [.attackDamage: 18])
        // Stray unsigned numbers (reroll counters, champion levels, prices) must
        // neither parse as bare rolls nor conflict with a labeled stat line.
        #expect(Engine.parse(["Attack Damage Shard", "+24 Attack Damage", "2", "16", "750"])?.rolls == [.attackDamage: 24])
        #expect(Engine.parse(["Attack Damage Shard", "2", "16"])?.rolls.isEmpty == true)
        // Inline colored stat icons between "+" and the value can OCR as a
        // leading glyph glued onto the roll digits (e.g. "+17 X20% Omnivamp").
        let vamp = try #require(Engine.parse(["Omnivamp Shard", "Stat Anvil", "+17 X20% Omnivamp"]))
        #expect(vamp.rolls == [.omnivamp: 20] && vamp.percentRolls == [.omnivamp])
        let hpSize = try #require(Engine.parse(["Health and Size Shard", "Stat Anvil", "+ 15% Health and 10% Size"]))
        #expect(hpSize.rolls == [.healthAndSize: 15] && hpSize.percentRolls == [.healthAndSize])
        let speedSize = try #require(Engine.parse(["Move Speed Shard", "Stat Anvil", "+ 15.0% Move Speed and -10% Size"]))
        #expect(speedSize.rolls == [.moveSpeed: 15] && speedSize.percentRolls == [.moveSpeed])
        #expect(Engine.parse(["Armor Shard", "Stat Anvil", "+V18 Armor"])?.rolls == [.armor: 18])
    }

    @Test func compoundRollsRetainIndependentUnits() {
        #expect(Engine.parse(["Swiftness Shard", "25% attack speed and 20 ability haste"])?.rolls == [.attackSpeed: 25, .haste: 20])
        #expect(Engine.parse(["Might Shard", "+18 AP", "+11 AD"])?.rolls == [.abilityPower: 18, .attackDamage: 11])
        #expect(Engine.parse(["Unbreakable Shard", "+10 Armor", "+12 MR"])?.rolls == [.armor: 10, .magicResist: 12])
        #expect(Engine.parse(["Unbreakable Shard", "+11"])?.rolls.isEmpty == true)
    }

    private var catalog: MayhemCatalog {
        var mage = MayhemChampion(key: "ahri", name: "Ahri", tags: [.mage])
        mage.hasReducibleSpellCC = true
        mage.resourceType = "Mana"
        let marksman = MayhemChampion(key: "jinx", name: "Jinx", tags: [.marksman])
        var purist = MayhemAugment(id: 3, name: "Purist - Caster")
        purist.statRules = [.init(kind: .consumeSource, source: .attackSpeedPercent, destination: .abilityHaste,
                                  rate: 0.5, sourceKey: "Haste_Per_AS")]
        return .init(items: [
            100: .init(id: 100, name: "Bow", stats: ["FlatCritChanceMod": 0.25, "FlatPhysicalDamageMod": 70]),
            200: .init(id: 200, name: "Tome", stats: ["FlatMagicDamageMod": 110]),
            300: .init(id: 300, name: "Belt", stats: ["FlatHPPoolMod": 800])
        ], augments: [
            1: .init(id: 1, name: "escAPADe", statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15)),
            2: .init(id: 2, name: "ADAPt", statConversion: .init(direction: .bonusADToAP, rate: 1.6, destinationAmp: 0.15)),
            3: purist, 4: .init(id: 4, name: "Big Shot"), 5: .init(id: 5, name: "Jeweled Gauntlet"),
            6: .init(id: 6, name: "Tank Engine"), 7: .init(id: 7, name: "Mind to Matter"), 8: .init(id: 8, name: "Goliath"),
            9: .init(id: 9, name: "It's Critical", effect: "Gain %i:scaleCrit% 50% Crit chance .", evidence: .inferred)
        ], champions: ["jinx": marksman, "ahri": mage])
    }

    private func rank(_ kinds: [MayhemShardKind], champion: String = "jinx", gear: [Int] = [], held: [Int] = [],
                      confirmed: Bool = true, enemies: [MayhemPlayer] = [], crit: Double? = nil) -> [MayhemShardAdvice] {
        let context = MayhemContext(championKey: champion, championName: champion, enemies: enemies,
                                    ownedItemIDs: gear, heldAugmentIDs: held, heldSelectionConfirmed: confirmed)
        return Engine.rank(kinds.map { Shard(kind: $0) }, context: context, catalog: catalog, liveCritChance: crit)
    }

    @Test func conversionUsesDestinationKitAndCannotLeakFromUnconfirmedCards() {
        let pair: [MayhemShardKind] = [.abilityPower, .attackDamage]
        let ad = rank(pair)
        let ap = rank(pair, champion: "ahri")
        #expect(ad[1].score > ad[0].score)
        #expect(ap[0].score > ap[1].score)
        #expect(rank(pair, held: [1], confirmed: false) == ad)
        let escaped = rank(pair, gear: [200], held: [1])
        #expect(escaped[0].reason == "Converts via escAPADe")
        #expect(escaped[0].score == escaped[1].score && escaped[0].score > ad[1].score)
        let adapted = rank(pair, champion: "ahri", gear: [100], held: [2])
        #expect(adapted[1].reason == "Converts via ADAPt" && adapted[1].score > ap[1].score)
        #expect(rank(pair, held: [1, 2]).allSatisfy { $0.score == 0 })
    }

    @Test func liveCritOverridesFallbackAndCreditsOnlyUsableChance() {
        #expect(rank([.crit], gear: [100, 100, 100, 100])[0].score == 0)
        #expect(rank([.crit], gear: [100, 100], held: [9])[0].score == 0)
        #expect(rank([.crit], gear: [100, 100], held: [9, 9], crit: 0.75)[0].score == 64)
        #expect(rank([.crit], crit: 1)[0].reason == "Over-caps crit — skip")
        #expect(rank([.crit], crit: 1.1)[0].score == 0)
        #expect(rank([.crit], crit: 0.875)[0].score == 32)
        #expect(rank([.crit], gear: [100, 100, 100, 100], crit: .nan)[0].score == 0)
        #expect(rank([.crit], champion: "ahri", held: [5])[0].score > rank([.crit], champion: "ahri")[0].score)
        #expect(rank([.critDamage], crit: 1)[0].score > rank([.critDamage], crit: 0)[0].score)
    }

    @Test func hasteCritAndHealthPayoffsTrackHeldMechanics() {
        let asShard: [MayhemShardKind] = [.attackSpeed]
        let purist = rank(asShard, champion: "ahri", held: [3])[0]
        #expect(purist.score == 53 && purist.reason.contains("haste"))
        #expect(purist.score > rank(asShard, champion: "ahri")[0].score)
        #expect(rank(asShard, held: [4], crit: 1)[0].score > rank(asShard, held: [4], crit: 0)[0].score)
        #expect(rank(asShard, held: [4, 3])[0].score == 0)
        for augment in [6, 8] {
            #expect(rank([.health], held: [augment])[0].score > rank([.health])[0].score)
        }
        #expect(rank([.armor], champion: "ahri", held: [7])[0].score > rank([.armor], champion: "ahri")[0].score)
        #expect(rank([.healthAndSize], champion: "ahri", held: [7])[0].score > rank([.healthAndSize], champion: "ahri")[0].score)
    }

    @Test func liveDamageControlAndHealthPressureChangePriorities() {
        let magic = Array(repeating: MayhemPlayer(championKey: "ahri", name: "Ahri", items: [200]), count: 4)
        let physical = Array(repeating: MayhemPlayer(championKey: "jinx", name: "Jinx", items: [100]), count: 4)
        let tanks = Array(repeating: MayhemPlayer(championKey: "jinx", name: "Jinx", items: [300]), count: 2)
        let defense: [MayhemShardKind] = [.armor, .magicResist]
        let ap = rank(defense, enemies: magic)
        let ad = rank(defense, enemies: physical)
        #expect(ap[1].score > ap[0].score && ap[1].reason.contains("AP heavy"))
        #expect(ad[0].score > ad[1].score && ad[0].reason.contains("AD heavy"))
        #expect(rank([.tenacity], enemies: magic)[0].score > rank([.tenacity], enemies: physical)[0].score)
        #expect(rank([.attackSpeed], enemies: tanks)[0].score > rank([.attackSpeed])[0].score)
        #expect(rank([.magicPen], champion: "ahri", enemies: tanks)[0].score > rank([.magicPen], champion: "ahri")[0].score)
    }

    @Test func randomEVAndFortuneFollowDistinctDrawArithmetic() throws {
        let values = [10.0, 20, 30, 70]
        let ev = Engine.drawEstimates(values)
        #expect(ev.pair == 65)
        #expect(ev.bestOfThree == 60) // 30, 70, 70, 70.
        let payout = try #require(Engine.parse(["Fortune Shard", "Gain 500 gold now and 500 every round."]))
        #expect(payout.rolls == [.fortune: 500] && payout.tier == nil)
        #expect(Engine.parse(["Fortune Shard", "500 Gold each round."])?.rolls.isEmpty == true)
        let context = MayhemContext(championKey: "jinx", championName: "Jinx")
        let fortunes = Engine.rank([payout, Shard(kind: .fortune, rolls: [.fortune: 1000]), Shard(kind: .fortune)],
                                   context: context, catalog: catalog)
        #expect(abs(fortunes[0].score * 2 - fortunes[1].score) <= 1)
        #expect(fortunes[1].best && fortunes[2].score == 0)
        #expect(fortunes[2].comparison == nil)
        let ordinary = rank(Engine.ordinaryPool).map { Double($0.score) }
        let random = rank([.crit, .abilityPower, .twoRandom], crit: 1)
        #expect(random[2].best && random[2].isEstimate)
        let baseline = rank([.twoRandom])[0].score
        #expect(abs(Double(baseline) - Engine.drawEstimates(ordinary).pair) <= 1.5)
        #expect(random[2].score != baseline)
    }

    @Test func visibleRollReplacesTierPriorAndPartialReadsNeverStar() {
        let context = MayhemContext(championKey: "jinx", championName: "Jinx")
        let same = MayhemShardTier.allCases.map { Shard(kind: .attackDamage, tier: $0, rolls: [.attackDamage: 12]) }
        let measured = Engine.rank(same, context: context, catalog: catalog)
        #expect(Set(measured.map(\.score)).count == 1)
        #expect(measured.filter(\.best).count == 1)
        let unknown = MayhemShardTier.allCases.map { Shard(kind: .attackDamage, tier: $0) }
        let estimates = Engine.rank(unknown, context: context, catalog: catalog)
        #expect(estimates[2].best && estimates[2].isEstimate && estimates[1].score > estimates[0].score)
        let rolls = [15.0, 30, 34].map { Shard(kind: .attackDamage, rolls: [.attackDamage: $0]) }
        let ranked = Engine.rank(rolls, context: context, catalog: catalog)
        #expect(ranked.map(\.shard) == rolls && ranked[2].best && ranked[1].score > ranked[0].score)
        #expect(rank([]).isEmpty)
        #expect(rank([.attackSpeed, .crit]).allSatisfy { !$0.best })
        #expect(rank(MayhemShardKind.allCases).allSatisfy { !$0.reason.isEmpty && !$0.best })
    }
}
