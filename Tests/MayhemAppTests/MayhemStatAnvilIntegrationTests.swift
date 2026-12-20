import Foundation
import MayhemLiveCore
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

@MainActor
struct MayhemStatAnvilIntegrationTests {
    private let start = Date()
    private var augmentRow: [RecognizedCard] {
        zip([1404, 1205, 1206], [0.31, 0.50, 0.69]).map { id, x in
            RecognizedCard(id: id, anchor: .init(x: x, y: 0.55))
        }
    }

    private func line(_ text: String, _ x: Double, _ y: Double, _ confidence: Float = 0.95) -> RecognizedLine {
        .init(text: text, x: x, y: y, width: 0.14, height: 0.021, confidence: confidence)
    }

    private var reads: [ScannedShard] {
        MayhemPicker.anvil(in: [
            line("Two Random Shards", 0.69, 0.57), line("Gold", 0.68, 0.67),
            line("Critical Strike Shard", 0.31, 0.56), line("+25% Crit Chance", 0.31, 0.46),
            line("Silver", 0.31, 0.70), line("Magic Resistance Shard", 0.50, 0.55),
            line("Magic Resistance Shard", 0.50, 0.55, 0.6), line("+19 MR", 0.51, 0.47),
            line("Armor Shard", 0.51, 0.58, 0.25), line("Health Shard", 0.31, 0.02),
            line("Stats on Stats!", 0.68, 0.44)
        ]).shards
    }

    private func setup() -> MayhemLiveStore {
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = MayhemCatalog(augments: [
            1404: .init(id: 1404, name: "Stats!"), 1205: .init(id: 1205, name: "ADAPt"),
            1206: .init(id: 1206, name: "escAPADe")
        ], champions: ["jinx": .init(key: "jinx", name: "Jinx", tags: [.marksman])])
        store.data.loaded = true
        store.context = .init(championKey: "jinx", championName: "Jinx")
        return store
    }

    // An overlapping crop may still report a stale augment row in the same
    // image. Exercise both the sampled mouse press and independent callback.
    private func picker(at seconds: Double, shards: [ScannedShard]) -> ScannedHints {
        ScannedHints(cards: augmentRow, skillAnchors: [:], summary: "", exactTriple: true,
                     choiceVisible: true, pointer: CGPoint(x: 0.69, y: 0.40), leftMouseDown: true,
                     capturedAt: start.addingTimeInterval(seconds), shards: shards)
    }

    @Test func visionLinesAreBoundToTheirOwnLanesAndPanels() throws {
        let cards = reads
        #expect(cards.map(\.lane) == [0, 1, 2])
        #expect(cards.map(\.shard.kind) == [.crit, .magicResist, .twoRandom])
        #expect(cards.map(\.shard.tier) == [.silver, nil, .gold])
        #expect(cards.map(\.shard.rolls) == [[.crit: 25], [.magicResist: 19], [:]])
        #expect(!MayhemPicker.anvil(in: [line("Stats!", 0.31, 0.6), line("Gain a Stat Anvil", 0.31, 0.55)]).visible)
        let anchors = Dictionary(uniqueKeysWithValues: cards.map { ($0.lane, $0.anchor) })
        for scale: CGFloat in [0.75, 1, 1.25] {
            let bounds = CGRect(x: -1500, y: 72, width: 1460, height: 900)
            let frames = MayhemAugmentBadgeGeometry.frames(anchors: anchors, gameFrame: bounds, bounds: bounds,
                scale: scale, heights: anchors.mapValues { _ in MayhemStatAnvilBadge.height })
            for card in cards {
                let panel = try #require(frames[card.lane])
                #expect(bounds.contains(panel))
                #expect(panel.minY >= bounds.minY + card.anchor.y * bounds.height - 0.01)
                #expect(panel.height == MayhemStatAnvilBadge.height * scale)
                #expect(frames.values.filter { $0.intersects(panel) }.count == 1)
            }
        }
    }

    @Test func conflictingAnvilTitlesBlockBothClickPathsEvenWithoutARankableLane() {
        let result = MayhemPicker.anvil(in: [line("Armor Shard", 0.5, 0.56), line("Health Shard", 0.5, 0.56)])
        #expect(result.visible && result.shards.isEmpty)
        let store = setup()
        store.observeOfferedCards(augmentRow, choiceVisible: true, exactTriple: true, now: start)
        var frame = picker(at: 0.2, shards: result.shards)
        frame.anvilVisible = result.visible
        store.observePicker(frame)
        store.observePointerClick(normalizedPoint: .init(x: 0.69, y: 0.40), now: start.addingTimeInterval(0.25))
        frame.capturedAt = start.addingTimeInterval(1.3)
        store.observePicker(frame)
        #expect(store.cards.isEmpty && store.offeredIDs.isEmpty && store.shardAdvice.isEmpty)
        #expect(store.heldIDs.isEmpty && store.context?.heldAugmentIDs.isEmpty == true)
    }

    @Test func shardClicksNeverEnterAugmentTrackingOrOverwriteActualStatsPick() {
        for clicked in [false, true] {
            let store = setup()
            store.observeOfferedCards(augmentRow, choiceVisible: true, exactTriple: true, now: start)
            if clicked {
                store.observePointerClick(normalizedPoint: .init(x: 0.31, y: 0.40), now: start.addingTimeInterval(0.1))
            }
            store.observePicker(picker(at: 0.25, shards: reads))
            store.observePointerClick(normalizedPoint: .init(x: 0.69, y: 0.40), now: start.addingTimeInterval(0.28))
            store.observePicker(picker(at: 1.2, shards: reads))
            #expect(store.shardAdvice.count == 3 && store.shardAdvice.filter(\.best).count == 1)
            #expect(store.cards.isEmpty && store.offeredIDs.isEmpty)
            let expected = clicked ? [1404] : []
            #expect(store.heldIDs == expected)
            #expect(store.context?.heldAugmentIDs == expected)
            #expect(store.context?.offeredAugmentIDs == [])
            store.observePicker(.init(cards: [], skillAnchors: [:], summary: "", capturedAt: start.addingTimeInterval(2)))
            #expect(store.shardCards.isEmpty && store.shardAdvice.isEmpty)
            #expect(store.heldIDs == expected)
        }
    }

    @Test func missingLaneSuppressesStarAndFreshStatsRepriceWithoutNewOCR() throws {
        let store = setup()
        store.observePicker(picker(at: 0, shards: Array(reads.prefix(2))))
        #expect(store.shardAdvice.count == 2 && !store.shardAdvice.contains { $0.best })
        store.observePicker(picker(at: 0.2, shards: reads))
        let before = try #require(store.shardAdvice.first)
        #expect(before.shard.kind == .crit && before.score > 0)
        let state = try #require(store.context)
        store.observeTactics(state, clock: nil, crit: 1)
        store.reanalyze()
        #expect(store.shardAdvice.first?.score == 0)
        #expect(store.heldIDs.isEmpty && store.offeredIDs.isEmpty)
        store.enterStandby(status: "Standby")
        #expect(store.shardCards.isEmpty && store.shardAdvice.isEmpty)
    }

    @Test func accurateAnvilPassIgnoresFastPassDigitConflicts() {
        let fast = [
            line("Attack Damage Shard", 0.31, 0.56), line("+14 AD", 0.31, 0.46),
            line("Armor Shard", 0.50, 0.56), line("+18 Armor", 0.50, 0.46),
            line("Health Shard", 0.69, 0.56), line("+240 HP", 0.69, 0.46)
        ]
        let accurate = [
            line("Attack Damage Shard", 0.31, 0.56), line("Gold", 0.31, 0.67), line("+24 AD", 0.31, 0.46),
            // Lane 1 has a title conflict in accurate OCR -> must remain withheld even if fast saw Armor Shard.
            line("Armor Shard", 0.50, 0.56), line("Health Shard", 0.50, 0.56)
            // Lane 2 omitted from accurate OCR -> rescued from fast pass.
        ]
        let merged = MayhemPicker.anvil(accurate: accurate, fallback: fast)
        #expect(merged.visible)
        #expect(merged.shards.map(\.lane) == [0, 2])
        #expect(merged.shards[0].shard.rolls == [.attackDamage: 24] && merged.shards[0].shard.tier == .gold)
        #expect(merged.shards[1].shard.kind == .health && merged.shards[1].shard.rolls == [.health: 240])
    }

    @Test func statAnvilStabilizerPreventsRollTierAnchorAndDropoutFlicker() throws {
        let store = setup()
        store.observePicker(picker(at: 0.0, shards: reads))
        let initialCards = store.shardCards
        let initialAdvice = store.shardAdvice
        #expect(initialCards.count == 3 && initialAdvice.filter(\.best).count == 1)

        // Sub-threshold anchor jitter, dropped tier/roll, and 1-frame wrong digit must not flicker.
        let noisy = [
            ScannedShard(lane: 0, anchor: .init(x: initialCards[0].anchor.x + 0.01, y: initialCards[0].anchor.y - 0.015),
                         shard: .init(kind: .crit, tier: nil, rolls: [:])),
            ScannedShard(lane: 1, anchor: .init(x: initialCards[1].anchor.x - 0.01, y: initialCards[1].anchor.y + 0.015),
                         shard: .init(kind: .magicResist, tier: nil, rolls: [.magicResist: 10])),
            // Lane 2 temporarily dropped out for one frame.
        ]
        store.observePicker(picker(at: 0.2, shards: noisy))
        #expect(store.shardCards == initialCards)
        #expect(store.shardAdvice == initialAdvice)

        // Single transient full-picker miss (< 0.55s) holds steady without closing panels.
        store.observePicker(.init(cards: [], skillAnchors: [:], summary: "", capturedAt: start.addingTimeInterval(0.4)))
        #expect(store.shardCards == initialCards && store.shardAdvice == initialAdvice)

        // Two consecutive agreeing frames commit a real reroll cleanly.
        let rerolled = [
            ScannedShard(lane: 0, anchor: .init(x: 0.31, y: 0.56), shard: .init(kind: .attackDamage, tier: .gold, rolls: [.attackDamage: 28])),
            initialCards[1], initialCards[2]
        ]
        store.observePicker(picker(at: 0.6, shards: rerolled))
        #expect(store.shardCards[0].shard.kind == .crit)
        store.observePicker(picker(at: 0.8, shards: rerolled))
        #expect(store.shardCards[0].shard.kind == .attackDamage && store.shardCards[0].shard.rolls == [.attackDamage: 28])

        // Two consecutive absent frames dismiss cleanly.
        store.observePicker(.init(cards: [], skillAnchors: [:], summary: "", capturedAt: start.addingTimeInterval(1.0)))
        #expect(store.shardCards.count == 3)
        store.observePicker(.init(cards: [], skillAnchors: [:], summary: "", capturedAt: start.addingTimeInterval(1.2)))
        #expect(store.shardCards.isEmpty && store.shardAdvice.isEmpty)
    }

    @Test func combatBuffStatFluctuationsDoNotChurnOpenStatAnvilScores() throws {
        let store = setup()
        var ctx = try #require(store.context)
        ctx.liveStats = MayhemLivePlayerStats(abilityHaste: 10, abilityPower: 0, armor: 80,
                                              attackDamage: 200, attackSpeed: 1.5,
                                              critChance: 0.25, critDamage: 1.75,
                                              magicResist: 50, maxHealth: 2200)
        store.context = ctx
        let hand = [
            ScannedShard(lane: 0, anchor: .init(x: 0.31, y: 0.56), shard: .init(kind: .attackDamage, tier: .gold, rolls: [.attackDamage: 24])),
            ScannedShard(lane: 1, anchor: .init(x: 0.50, y: 0.56), shard: .init(kind: .attackSpeed, tier: .gold, rolls: [.attackSpeed: 24])),
            ScannedShard(lane: 2, anchor: .init(x: 0.69, y: 0.56), shard: .init(kind: .armor, tier: .silver, rolls: [.armor: 18]))
        ]
        store.observePicker(picker(at: 0.0, shards: hand))
        let baseline = store.shardAdvice
        #expect(baseline.count == 3 && baseline[0].score > 0)

        // Temporary mid-fight buffs (AD/AS steroids, HP regen ticks) keep the same baseline.
        ctx.liveStats = MayhemLivePlayerStats(abilityHaste: 10, abilityPower: 0, armor: 130,
                                              attackDamage: 320, attackSpeed: 2.4,
                                              critChance: 0.25, critDamage: 1.75,
                                              magicResist: 50, maxHealth: 2200)
        store.context = ctx
        store.reanalyze()
        #expect(store.shardAdvice == baseline)

        // Structural change (buying an item) refreshes the pricing baseline immediately.
        ctx.ownedItemIDs = [3031]
        store.context = ctx
        store.reanalyze()
        #expect(store.shardAdvice != baseline)
    }

    @Test func prismaticAnvilCueAndEnemyShopTicksKeepOpenAnvilSteady() throws {
        // Standalone "Stat Anvil" pill triggers the per-column rescue pass while
        // augment descriptions mentioning "Stat Anvil" do not.
        #expect(MayhemPicker.hasAnvilCue(in: [line("Stat Anvil", 0.50, 0.56)]))
        #expect(!MayhemPicker.hasAnvilCue(in: [line("Gain a Stat Anvil", 0.50, 0.56)]))

        let store = setup()
        var ctx = try #require(store.context)
        ctx.liveStats = MayhemLivePlayerStats(abilityHaste: 85, abilityPower: 0, armor: 107,
                                              attackDamage: 386, attackSpeed: 1.94,
                                              critChance: 0.74, critDamage: 1.75,
                                              magicResist: 107, maxHealth: 4389)
        ctx.enemies = [.init(championKey: "viktor", name: "Viktor", level: 18, items: [6655])]
        store.context = ctx

        let prismatic = MayhemPicker.anvil(in: [
            line("Omnivamp Shard", 0.309, 0.587), line("Stat Anvil", 0.309, 0.563), line("+17 X20% Omnivamp", 0.309, 0.522),
            line("Health and Size Shard", 0.500, 0.588), line("Stat Anvil", 0.501, 0.563), line("+ 15% Health and 10% Size", 0.501, 0.522),
            line("Move Speed Shard", 0.691, 0.587), line("Stat Anvil", 0.692, 0.562), line("+ 15.0% Move Speed and -10% Size", 0.692, 0.523)
        ])
        #expect(prismatic.visible && prismatic.shards.count == 3)
        store.observePicker(picker(at: 0.0, shards: prismatic.shards))
        let baseline = store.shardAdvice
        #expect(baseline.count == 3)
        #expect(baseline.allSatisfy { !$0.isEstimate })
        #expect(baseline.filter(\.best).count == 1)

        // Enemy shop ticks and transient stat shifts while dead must not churn open shard scores.
        ctx.enemies[0].items = [6655, 3089]
        ctx.liveStats?.attackDamage = 420
        store.context = ctx
        store.reanalyze()
        #expect(store.shardAdvice == baseline)
    }
}
