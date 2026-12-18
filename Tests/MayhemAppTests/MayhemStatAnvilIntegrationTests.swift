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
}
