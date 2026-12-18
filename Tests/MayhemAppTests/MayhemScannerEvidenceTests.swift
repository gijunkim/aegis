import Foundation
import MayhemLiveCore
import RiftCore
import Testing
@testable import Aegis

@MainActor
struct MayhemScannerEvidenceTests {
    private let start = Date(timeIntervalSinceReferenceDate: 4_000)

    @Test func passiveSampleRequiresTheCapturedSurfaceAndFreshForeground() throws {
        func sample(x: CGFloat = -780, pid: pid_t? = 71, delay: Double = 0.01, at: Double = 0, buttons: Int = 0) -> GameWindow.Pointer? {
            GameWindow.Pointer.sample(pid: 71, frontmost: pid,
                frame: CGRect(x: -1560, y: -120, width: 1560, height: 1000), primaryScreenTop: 900,
                location: .init(x: x, y: 620), buttons: buttons, capturedAt: start.addingTimeInterval(at),
                now: start.addingTimeInterval(at + delay))
        }
        let up = try #require(sample(buttons: 2))
        #expect(up.point == .init(x: 0.5, y: 0.6))
        #expect(!up.pressed)
        #expect(sample(x: 10) == nil)
        #expect(sample(pid: nil) == nil)
        #expect(sample(pid: 31) == nil)
        #expect(sample(delay: -0.01) == nil)
        #expect(sample(delay: 0.09) == nil)
        let down = try #require(sample(at: 0.27, buttons: 1))
        #expect(!down.newPress(after: nil))
        #expect(down.newPress(after: up))
        #expect(down.forPicker(after: nil) == nil)
        #expect(sample(at: 0.4, buttons: 1)?.forPicker(after: down)?.pressed == true)
        #expect(sample(at: 2.0, buttons: 1)?.forPicker(after: down) == nil)
        #expect(sample(at: 0.4, buttons: 1)?.newPress(after: down) == false)
        #expect(sample(at: 1.1, buttons: 1)?.newPress(after: up) == false)
    }

    private func line(_ text: String, _ x: Double, _ y: Double = 0.56) -> RecognizedLine {
        .init(text: text, x: x, y: y, width: 0.10, height: 0.02, confidence: 0.94)
    }

    @Test func missingInnerBandTitleRequestsOnlyItsOwnCrop() {
        let catalog = ["Marksmage", "Dual Wield", "Deft", "ADAPt"].enumerated().map {
            AugmentRating(id: $0.offset + 1, name: $0.element, key: $0.element, tier: 0, rarity: 0)
        }
        let index = AugmentRecognition.TitleIndex(catalog: catalog)
        let lines = [line("Marksmage", 0.26), line("Dual Wield", 0.42), line("Deft", 0.74)]
        let read = AugmentRecognition.read(lines: lines, index: index)
        #expect(MayhemPicker.columns(read.cards, lines: lines, minimum: 3) == 4)
        #expect(MayhemPicker.rescueSlots(read, laneCount: 4) == [2])
        let standard = [lines[0], line("Dual Wield", 0.50), lines[2]]
        let triple = AugmentRecognition.read(lines: standard, index: index)
        #expect(MayhemPicker.columns(triple.cards, lines: standard, minimum: 3) == 3)
        #expect(MayhemPicker.rescueSlots(triple, laneCount: 3).isEmpty)
        let uncertain = [line("Marksma9e", 0.26), standard[1], standard[2]]
        #expect(MayhemPicker.rescueSlots(AugmentRecognition.read(lines: uncertain, index: index), laneCount: 3) == [0])
    }

    @Test func wrappedShardAndConflictingCropsDoNotInventARoll() throws {
        let wrapped = [line("Magic Resistance", 0.50), line("Shard", 0.51, 0.53), line("+19 MR", 0.5, 0.46)]
        let result = MayhemPicker.anvil(in: wrapped)
        #expect(result.visible && result.shards.first?.shard.rolls[.magicResist] == 19)
        #expect(!MayhemPicker.anvil(in: [wrapped[0], line("Shard", 0.69, 0.53)]).visible)
        let duplicate = MayhemPicker.anvil(in: wrapped + [line("+19 MR", 0.5, 0.46)])
        #expect(duplicate.shards.first?.shard.rolls[.magicResist] == 19)
        let mixed = MayhemPicker.anvil(in: wrapped + [line("+10 MR", 0.5, 0.46)])
        #expect(mixed.shards.first?.shard.rolls.isEmpty == true)
        let conflict = MayhemPicker.anvil(in: wrapped + [line("Armor Shard", 0.5)])
        #expect(conflict.visible && conflict.shards.isEmpty)
        let pen = try #require(MayhemStatAnvil.parse(["Armor Pen Shard", "+12% Armor Pen", "+12 Armor Pen"]))
        #expect(pen.rolls.isEmpty && pen.percentRolls.isEmpty)
    }
}
