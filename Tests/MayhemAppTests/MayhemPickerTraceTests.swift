import Foundation
import RiftCore
import Testing
@testable import Aegis

/// Replay confirmed title locations that were also observed on that frame.
/// This isolates selection inference; it cannot reproduce OCR on the pixels.
@MainActor
struct MayhemPickerTraceTests {
    private struct Step: Decodable {
        let ms: Int
        let point: [Double]
        let press: String?
        let visible, down, estimated: Bool?
        let width: Int?
        let cards: [Int]?
        let xs: [Double]?
    }

    private struct Game: Decodable {
        let segments: [[Step]]
        let expected, recorded: Set<Int>
    }

    private func recover(_ steps: [Step], allowEstimated: Bool, usePointer: Bool = true) -> Set<Int> {
        let store = MayhemLiveStore()
        for step in steps {
            let time = Date(timeIntervalSinceReferenceDate: Double(step.ms) / 1000)
            let point = step.point.count == 2 ? CGPoint(x: step.point[0], y: step.point[1]) : nil
            if let source = step.press, let point {
                store.observePointerClick(normalizedPoint: point, now: time, release: source == "release")
                continue
            }
            guard let visible = step.visible, let ids = step.cards, let xs = step.xs, let width = step.width,
                  ids.count == xs.count, (3...4).contains(width), ids.count <= width,
                  allowEstimated || step.estimated != true else { continue }
            let cards = zip(ids, xs).map { RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
            store.observeOfferedCards(cards, choiceVisible: visible, exactTriple: ids.count == width,
                exactCardIDs: Set(ids), pointer: usePointer ? point : nil, leftMouseDown: usePointer && step.down == true, now: time, laneCount: width)
        }
        return Set(store.heldIDs)
    }

    @Test func eventReplaySeparatesInferenceFromEvaluationLabels() async throws {
        let fixture = """
        [{"segments":[[
          {"ms":0,"point":[],"width":3,"cards":[1028,1088,1116],"xs":[0.309,0.5,0.691],"visible":true,"estimated":true},
          {"ms":120,"point":[0.5,0.42],"press":"down"},
          {"ms":300,"point":[],"width":3,"cards":[],"xs":[],"visible":false},
          {"ms":1050,"point":[],"width":3,"cards":[],"xs":[],"visible":false}]],"expected":[1028],"recorded":[1116]}]
        """
        let decoder = JSONDecoder()
        let demo = try #require(decoder.decode([Game].self, from: Data(fixture.utf8)).first)
        #expect(recover(demo.segments[0], allowEstimated: true) == [1088])
        #expect(recover(demo.segments[0], allowEstimated: false).isEmpty)
        guard let file = getenv("AEGIS_PICKER_CASES") else { return }
        let data = try Data(contentsOf: URL(fileURLWithPath: String(cString: file)))
        let games = try decoder.decode([Game].self, from: data)
        #expect(!games.isEmpty)
        for (measuredOnly, usePointer) in [(false, false), (false, true), (true, true)] {
            var counts = [String: Int]()
            for game in games {
                // Keep each game synchronous but let other live-state tests
                // process their simulated polls between games.
                await Task.yield()
                let steps = game.segments.flatMap { $0 }
                if measuredOnly && steps.contains(where: { $0.estimated == true }) { continue }
                let captured = game.segments.reduce(into: Set<Int>()) { result, segment in
                    result.formUnion(recover(segment, allowEstimated: !measuredOnly, usePointer: usePointer))
                }
                let seen = Set(steps.flatMap { $0.cards ?? [] })
                let before = game.recorded.intersection(game.expected)
                let after = captured.intersection(game.expected)
                counts["games", default: 0] += 1
                counts["expected", default: 0] += game.expected.count
                counts["seen", default: 0] += seen.intersection(game.expected).count
                counts["logged", default: 0] += before.count
                counts["loggedExtra", default: 0] += game.recorded.subtracting(game.expected).count
                counts["replayed", default: 0] += after.count
                counts["replayedExtra", default: 0] += captured.subtracting(game.expected).count
                counts["gained", default: 0] += after.subtracting(before).count
                counts["lost", default: 0] += before.subtracting(after).count
                counts["exact", default: 0] += captured == game.expected ? 1 : 0
                counts["exactBefore", default: 0] += game.recorded == game.expected ? 1 : 0
                #expect(captured.isSubset(of: seen))
            }
            print("PICKER AUDIT", measuredOnly ? "measured" : usePointer ? "all" : "eventsOnly",
                  counts.keys.sorted().map { "\($0)=\(counts[$0]!)" }.joined(separator: " "))
        }
    }
}
