import Foundation
import MayhemLiveCore
import RiftCore
import Testing
@testable import Aegis

@MainActor
struct MayhemCaptureRegressionTests {
    private let start = Date()
    private func row(_ ids: [Int], xs: [Double] = [0.309, 0.500, 0.691]) -> [RecognizedCard] {
        zip(ids, xs).map { .init(id: $0, anchor: .init(x: $1, y: 0.55)) }
    }

    private func absent(_ store: MayhemLiveStore, at t: Double, cursor: CGPoint? = nil, duration: Double = 0.8,
                        origin: Date? = nil) {
        let start = origin ?? self.start
        for offset in [0, duration] {
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, pointer: offset == 0 ? cursor : nil,
                                      now: start.addingTimeInterval(t + offset))
        }
    }

    // Final recognized hands, event coordinates, and replay picks. Intervening OCR
    // is compressed. The four failed picks use the observed dismissal timing below.
    @Test func sixGamesPreserveAllFourSlots() {
        typealias Round = (ids: [Int], x: Double, y: Double, pick: Int)
        let games: [[Round]] = [
            [([1211,2064,2132],0.691,0.434,2132), ([1098,1322,1084],0.308,0.410,1098),
             ([1103,1113,1029],0.332,0.385,1103), ([1027,1053,1054],0.539,0.454,1053)],
            [([1180,1116,1373],0.521,0.388,1116), ([1205,1386,1044],0.392,0.391,1205),
             ([2076,1057,1348],0.712,0.402,1348), ([1098,1150,3060],0.702,0.469,3060)],
            [([3081,1092,3039],0.358,0.410,3081), ([3051,1320,3055],0.496,0.381,1320),
             ([1074,3131,3123],0.496,0.383,3131), ([2005,2104,1011],0.311,0.379,2005)],
            [([1098,1133,3086],0.747,0.402,3086), ([1211,1996,1180],0.711,0.493,1180),
             ([2099,1058,1048],0.741,0.439,1048), ([1046,1105,1308],0.530,0.386,1105)],
            [([1087,1051,1386],0.507,0.467,1051), ([1326,1029,2116],0.511,0.484,1029),
             ([1115,1329,2087],0.308,0.420,1115), ([1112,1205,2026],0.537,0.358,1205)],
            [([1225,2099,1195],0.377,0.380,1225), ([1074,3081,1029],0.724,0.401,1029),
             ([2127,2016,1305],0.699,0.390,1305), ([2132,1328,3086],0.718,0.457,3086)]
        ]
        for rounds in games {
            let store = MayhemLiveStore()
            for (index, round) in rounds.enumerated() {
                let t = Double(index) * 200
                let nilah = round.pick == 2005
                let xin = round.ids.first == 2132
                let kayle = round.ids.first == 1112
                let cursor = CGPoint(x: round.x, y: round.y)
                let previous = nilah ? CGPoint(x: 0.449, y: 0.383) : CGPoint(x: 0.688, y: 0.300)
                let cards = row(round.ids)
                if xin {
                    store.observeOfferedCards(row([2132,1328,3118]), choiceVisible: true, exactTriple: true,
                                              now: start.addingTimeInterval(t - 1.2))
                    store.observePointerClick(normalizedPoint: .init(x: 0.69, y: 0.313), now: start.addingTimeInterval(t - 1))
                }
                for offset in [-0.24, 0] {
                    store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true,
                                              pointer: previous, now: start.addingTimeInterval(t + offset))
                }
                if nilah || xin {
                    absent(store, at: t + (nilah ? 0.249 : 0.279), cursor: cursor, duration: 2.1)
                } else {
                    let click = t + (kayle ? 1.582 : 0.1)
                    store.observePointerClick(normalizedPoint: cursor, now: start.addingTimeInterval(click))
                    absent(store, at: click + (kayle ? 6.174 : 0.472),
                           cursor: kayle ? .init(x: 0.538, y: 0.399) : cursor, duration: kayle ? 4.778 : 0.8)
                }
                #expect(store.heldIDs == rounds.prefix(index + 1).map { $0.pick })
            }
        }
    }

    @Test func uncertainMotionAndReopenedPickerCannotCommit() {
        let cards = row([1, 2, 3])
        let scenarios: [(Double, Double, Double, Double, Double)] = [
            (0.5, 0.14, 0.31, 0.40, 0.25), (0.04, 0.95, 0.31, 0.40, 0.25),
            (0.562, 0.442, 0.562, 0.442, 0.264), (0.687, 0.308, 0.436, 0.357, 0.285),
            (0.242, 0.607, 0.223, 0.686, 0.225), (0.50, 0.40, 0.309, 0.40, 0.65),
            (0.45, 0.38, 0.311, 0.29, 0.25), (0.70, 0.34, 0.50, 0.12, 0.28)
        ]
        for (x, y, endX, endY, gap) in scenarios {
            let store = MayhemLiveStore()
            for offset in [-0.25, 0] {
                store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true,
                                          pointer: .init(x: x, y: y), now: start.addingTimeInterval(offset))
            }
            absent(store, at: gap, cursor: .init(x: endX, y: endY), duration: 3)
            #expect(store.heldIDs.isEmpty)
        }
        for controlY in [0.15, 0.30, 0.0] {
            let store = MayhemLiveStore()
            for offset in [-0.25, 0] {
                store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true,
                                          pointer: .init(x: 0.49, y: 0.38), now: start.addingTimeInterval(offset))
            }
            if controlY > 0 {
                store.observePointerClick(normalizedPoint: .init(x: 0.5, y: controlY), now: start.addingTimeInterval(0.1))
            }
            absent(store, at: 0.25, cursor: .init(x: 0.31, y: 0.40), duration: controlY > 0 ? 2.1 : 1.7)
            #expect(store.heldIDs.isEmpty)
            store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(2.5))
            absent(store, at: 2.7, duration: 2.1)
            #expect(store.heldIDs.isEmpty)
        }
    }

    @Test func releaseAndRerollUseCalibratedEdgesAndRejectAmbiguity() {
        for (x, expected) in [(0.392, [1]), (0.4045, []), (0.41, [2]), (0.603, [3])] {
            let store = MayhemLiveStore()
            store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: .init(x: x, y: 0.40), now: start.addingTimeInterval(0.1), release: true)
            absent(store, at: 0.2)
            #expect(store.heldIDs == expected)
        }
        let store = MayhemLiveStore()
        store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true, now: start)
        store.observePointerClick(normalizedPoint: .init(x: 0.392, y: 0.30), now: start)
        #expect(store.cards.map(\.id) == [2, 3])
        store.observePointerClick(normalizedPoint: .init(x: 0.392, y: 0.40), now: start.addingTimeInterval(0.1), release: true)
        absent(store, at: 0.2)
        #expect(store.heldIDs.isEmpty)
    }

    @Test func delayedClickRequiresMatchingCursorAndExpires() {
        for (x, delay, expected) in [(0.538, 6.174, [2]), (0.7, 6.174, []), (0.538, 8.1, [])] {
            let store = MayhemLiveStore()
            store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: .init(x: 0.537, y: 0.358), now: start)
            store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(2))
            absent(store, at: delay, cursor: .init(x: x, y: 0.399))
            #expect(store.heldIDs == expected)
        }
    }

    @Test func adjacentPartialTitlesAndDelayedCallbacksRespectActualDownTime() {
        let store = MayhemLiveStore()
        let partial = row([1205, 1386])
        store.observeOfferedCards(partial, choiceVisible: true, exactTriple: false,
                                  exactCardIDs: [1205, 1386], now: start)
        let down = CGPoint(x: 0.392, y: 0.391)
        store.observePointerClick(normalizedPoint: down, now: start.addingTimeInterval(0.1))
        store.observePointerClick(normalizedPoint: down, now: start.addingTimeInterval(0.4))
        absent(store, at: 0.3)
        #expect(store.heldIDs == [1205])

        store.resetSelections()
        for t in [-0.25, 0] {
            store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true,
                                      pointer: .init(x: 0.5, y: 0.40), now: start.addingTimeInterval(t))
        }
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false,
                                  pointer: .init(x: 0.31, y: 0.40), now: start.addingTimeInterval(0.2))
        store.observePointerClick(normalizedPoint: .init(x: 0.69, y: 0.41), now: start.addingTimeInterval(0.12))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(1))
        #expect(store.heldIDs == [3])
    }

    @Test func delayedOCRBeforeARealDownRequiresTwoSubsequentEmptyFrames() {
        for mode in ["valid", "old", "off-center", "weak", "moved", "reopened", "stale", "release", "shop"] {
            let store = MayhemLiveStore()
            let cards = row([1328, 3118, 3004])
            func frame(_ t: Double, visible: Bool, point: CGPoint? = nil) {
                store.observeOfferedCards(visible ? cards : [], choiceVisible: visible, exactTriple: visible,
                    pointer: point, now: start.addingTimeInterval(t))
            }
            if mode != "weak" { frame(-0.296, visible: true) }
            frame(0, visible: true)
            let press = CGPoint(x: mode == "off-center" ? 0.76 : 0.717, y: 0.481)
            if mode == "shop" { frame(0.268, visible: false) }
            store.observePointerClick(normalizedPoint: press, now: start.addingTimeInterval(mode == "old" ? 0.55 : 0.492),
                                      release: mode == "release")
            if mode != "shop" {
                frame(0.268, visible: false, point: mode == "moved" ? .init(x: 0.31, y: 0.46) : nil)
            }
            store.observePointerClick(normalizedPoint: press, now: start.addingTimeInterval(0.566), release: true)
            if mode == "reopened" { frame(0.8, visible: true) }
            frame(mode == "stale" ? 2.0 : 0.841, visible: false)
            #expect(store.heldIDs.isEmpty)
            frame(2.85, visible: false)
            #expect(store.heldIDs == (mode == "valid" ? [3004] : []))
        }
    }

    @Test func unambiguousHUDSlotCorrectsMotionEvenIfOtherArtworkIsShared() {
        for confirmFirst in [true, false] {
            // The suite can wait behind other main-actor tests for longer
            // than a live HUD frame is valid. Start all offsets at execution.
            let start = Date()
            let store = MayhemLiveStore()
            store.isPreview = true
            store.data.catalog = .init(augments: [1: .init(id: 1, name: "One"), 2: .init(id: 2, name: "Two")])
            store.context = .init(championKey: "kayle", championName: "Kayle")
            for t in [-0.25, 0] {
                store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true,
                                          pointer: .init(x: 0.5, y: 0.40), now: start.addingTimeInterval(t))
            }
            absent(store, at: 0.2, cursor: .init(x: 0.31, y: 0.40), duration: confirmFirst ? 0.8 : 2.1, origin: start)
            #expect(store.heldIDs == (confirmFirst ? [] : [1]))
            let slots = (0...4).map { i in
                MayhemHeldSlotEvidence(slot: i, candidateIDs: i == 0 ? [2] : [8,9], confidence: 0.99, margin: 0.2)
            }
            for dt in [-1.0, -0.6, -0.2] {
                store.observeHeldPanel(.init(epoch: store.heldRecognitionEpoch, capturedAt: start.addingTimeInterval(dt),
                                             selfPanelLocated: true, slots: slots))
            }
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(2.5))
            #expect(store.heldIDs == [2])
        }
    }

    @Test func captureFailureNeverCommitsButAFreshImageCanResolveARealPress() {
        for retry in [false, true] {
            let store = MayhemLiveStore()
            let cards = row([1,2,3])
            for t in [0.0, 0.3] {
                store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(t))
            }
            // Delivered after the 0.3 image but recorded during the very same row.
            store.observePointerClick(normalizedPoint: .init(x: 0.392, y: 0.4), now: start.addingTimeInterval(0.2))
            store.clearDetectedOffers(reason: "scan_failed", allowRetry: retry, now: start.addingTimeInterval(0.5))
            #expect(store.heldIDs.isEmpty && store.cards.isEmpty && store.offeredIDs.isEmpty)
            absent(store, at: 1.3)
            #expect(store.heldIDs == (retry ? [1] : []))
        }
    }

    @Test func lateHandWithTwoRepeatedCardsCannotRescindAnEarlierPick() {
        let store = MayhemLiveStore()
        store.observeOfferedCards(row([1,2,3]), choiceVisible: true, exactTriple: true, now: start)
        store.observeOfferedCards(row([1,4,3]), choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(0.25))
        store.observePointerClick(normalizedPoint: .init(x: 0.5, y: 0.4), now: start.addingTimeInterval(0.5))
        absent(store, at: 0.75)
        #expect(store.heldIDs == [4])
        store.observeOfferedCards(row([1,5,3]), choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(120))
        #expect(store.heldIDs == [4] && store.cachedOfferSnapshot.reroll.spent.isEmpty)
    }
}
