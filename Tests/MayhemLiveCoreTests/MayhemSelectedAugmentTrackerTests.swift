import Foundation
import Testing
@testable import MayhemLiveCore

struct MayhemSelectedAugmentTrackerTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let allowed: Set<Int> = [1001, 1002, 1003, 1004]
    private func panel(epoch: UUID, time: Date, ids: [Int?], visible: Bool = true, offers: Bool = false) -> MayhemHeldPanelObservation {
        MayhemHeldPanelObservation(epoch: epoch, capturedAt: time, selfPanelLocated: visible, choiceVisible: offers,
            slots: ids.enumerated().map { offset, id in
                MayhemHeldSlotEvidence(slot: offset, candidateIDs: id.map { [$0] } ?? [],
                    confidence: 0.99, margin: 0.20, isEmpty: id == nil)
            })
    }
    private func confirm(_ tracker: inout MayhemSelectedAugmentTracker, _ ids: [Int?], offset: Double = 0) -> MayhemHeldSelectionState {
        for frame in 0..<3 {
            let now = start.addingTimeInterval(offset + Double(frame) * 0.5)
            tracker.observe(panel(epoch: tracker.epoch, time: now, ids: ids), allowedIDs: allowed, now: now)
        }
        return tracker.state(now: start.addingTimeInterval(offset + 1))
    }

    @Test func requiresThreeSeparateFreshFramesOfSelfHUD() {
        var tracker = MayhemSelectedAugmentTracker()
        let first = panel(epoch: tracker.epoch, time: start, ids: [1001, nil, nil, nil, nil])
        #expect(tracker.observe(first, allowedIDs: allowed, now: start).heldAugmentIDs.isEmpty)
        // Reusing the same image/timestamp is not an independent observation.
        for _ in 0..<5 { tracker.observe(first, allowedIDs: allowed, now: start) }
        #expect(tracker.state(now: start).heldAugmentIDs.isEmpty)
        #expect(confirm(&tracker, [1001, nil, nil, nil, nil], offset: 1).heldAugmentIDs == [1001])
    }

    @Test func offersRerollsAndDisappearanceNeverBecomeSelections() {
        var tracker = MayhemSelectedAugmentTracker()
        for i in 0..<6 {
            let time = start.addingTimeInterval(Double(i) * 0.5)
            // Even a forged recognized icon row is ignored while choices are visible.
            tracker.observe(panel(epoch: tracker.epoch, time: time, ids: [i < 3 ? 1001 : 1002, nil, nil, nil, nil], offers: true), allowedIDs: allowed, now: time)
        }
        let hidden = panel(epoch: tracker.epoch, time: start.addingTimeInterval(4), ids: [], visible: false)
        #expect(tracker.observe(hidden, allowedIDs: allowed, now: hidden.capturedAt).heldAugmentIDs.isEmpty)
    }

    @Test func newOfferInvalidatesOldPanelCompletenessWithoutErasingIcons() {
        var tracker = MayhemSelectedAugmentTracker()
        let ids: [Int?] = [1001, 1002, 1003, nil, nil]
        #expect(confirm(&tracker, ids).isComplete)
        tracker.beginOffer()
        let now = start.addingTimeInterval(1.2)
        let stale = tracker.observe(panel(epoch: tracker.epoch, time: now, ids: ids), allowedIDs: allowed, now: now)
        #expect(!stale.isComplete && stale.heldAugmentIDs == [1001, 1002, 1003])
        #expect(confirm(&tracker, [1001, 1002, 1003, 1004, nil], offset: 1.5).heldAugmentIDs == [1001, 1002, 1003, 1004])
    }

    @Test func missingFrameBreaksPendingEvidenceButKeepsConfirmedPicks() {
        var tracker = MayhemSelectedAugmentTracker()
        #expect(confirm(&tracker, [1001, nil, nil, nil, nil]).isComplete)
        let hidden = panel(epoch: tracker.epoch, time: start.addingTimeInterval(2), ids: [], visible: false)
        let state = tracker.observe(hidden, allowedIDs: allowed, now: hidden.capturedAt)
        #expect(state.heldAugmentIDs == [1001]); #expect(!state.isComplete)
        let sample = panel(epoch: tracker.epoch, time: start.addingTimeInterval(2.5), ids: [1002, nil, nil, nil, nil])
        tracker.observe(sample, allowedIDs: allowed, now: sample.capturedAt)
        #expect(tracker.state(now: sample.capturedAt).heldAugmentIDs == [1001])
        #expect(confirm(&tracker, [1002, nil, nil, nil, nil], offset: 3).heldAugmentIDs == [1002])
    }

    @Test func darkCellsCannotErasePositivelyIdentifiedAugments() {
        var tracker = MayhemSelectedAugmentTracker()
        _ = confirm(&tracker, [1001, 1002, nil, nil, nil])
        let empty = confirm(&tracker, [nil, nil, nil, nil, nil], offset: 3)
        #expect(!empty.isComplete); #expect(empty.heldAugmentIDs == [1001, 1002])
    }

    @Test func ambiguousUnknownWeakAndDuplicateIconsAreNotCommitted() {
        for kind in 0..<4 {
            var tracker = MayhemSelectedAugmentTracker()
            for frame in 0..<3 {
                let time = start.addingTimeInterval(Double(frame) * 0.5)
                var slots = (0..<5).map { MayhemHeldSlotEvidence(slot: $0, confidence: 0.99, isEmpty: true) }
                slots[0] = MayhemHeldSlotEvidence(slot: 0, candidateIDs: kind == 0 ? [1001, 1002] : [kind == 1 ? 9999 : 1001], confidence: kind == 2 ? 0.85 : 0.99, margin: 0.2)
                if kind == 3 { slots[1] = MayhemHeldSlotEvidence(slot: 1, candidateIDs: [1001], confidence: 0.99, margin: 0.2) }
                tracker.observe(MayhemHeldPanelObservation(epoch: tracker.epoch, capturedAt: time, selfPanelLocated: true, slots: slots), allowedIDs: allowed, now: time)
            }
            #expect(tracker.state(now: start.addingTimeInterval(1)).heldAugmentIDs.isEmpty)
            #expect(!tracker.state(now: start.addingTimeInterval(1)).isComplete)
        }
    }

    @Test func matchEpochAndStaleFramesCannotLeakHeldSelections() {
        var tracker = MayhemSelectedAugmentTracker()
        let oldEpoch = tracker.epoch
        _ = confirm(&tracker, [1001, nil, nil, nil, nil])
        tracker.reset(epoch: UUID())
        for frame in 0..<3 {
            let time = start.addingTimeInterval(Double(frame) * 0.5)
            tracker.observe(panel(epoch: oldEpoch, time: time, ids: [1001, nil, nil, nil, nil]), allowedIDs: allowed, now: time)
            tracker.observe(panel(epoch: tracker.epoch, time: time, ids: [1002, nil, nil, nil, nil]), allowedIDs: allowed, now: time.addingTimeInterval(10))
        }
        #expect(tracker.state(now: start).heldAugmentIDs.isEmpty)
    }

    @Test func accumulatedSlotMigrationDoesNotDuplicateAnAugment() {
        var tracker = MayhemSelectedAugmentTracker()
        _ = confirm(&tracker, [1001, nil, nil, nil, nil])
        for frame in 0..<3 {
            let time = start.addingTimeInterval(3 + Double(frame) * 0.5)
            let slots = [MayhemHeldSlotEvidence(slot: 0), MayhemHeldSlotEvidence(slot: 1, candidateIDs: [1001], confidence: 0.99, margin: 0.2)] +
                (2..<5).map { MayhemHeldSlotEvidence(slot: $0, confidence: 0.99, isEmpty: true) }
            tracker.observe(MayhemHeldPanelObservation(epoch: tracker.epoch, capturedAt: time, selfPanelLocated: true, slots: slots), allowedIDs: allowed, now: time)
        }
        #expect(tracker.state(now: start.addingTimeInterval(4)).heldAugmentIDs == [1001])
        #expect(!tracker.state(now: start.addingTimeInterval(4)).isComplete)
    }

    @Test(arguments: [1.6, 16.0 / 9, 21.0 / 9, 32.0 / 9])
    func selfHUDLayoutScalesWithHeightAndExcludesScoreboard(_ aspect: Double) {
        let spacing = 0.055 / aspect, q = 0.5 - spacing * 2.8
        let keys = ["Q", "W", "E", "R"].enumerated().map { MayhemHUDKey(key: $0.element, x: q + Double($0.offset) * spacing, y: 0.06) }
        let slots = MayhemSelfHUDLayout.slots(keys: keys, aspect: aspect)
        #expect(slots.count == 5)
        #expect(slots.allSatisfy { $0.x < q && $0.y + $0.height / 2 < 0.19 })
        let scoreboard = keys.map { MayhemHUDKey(key: $0.key, x: $0.x, y: $0.y + 0.4) }
        #expect(MayhemSelfHUDLayout.slots(keys: scoreboard, aspect: aspect).isEmpty)
    }

    @Test func iconCatalogUsesOnlyEnabledKIWIPoolAndPreservesSharedArtwork() throws {
        let json = #"{"pool":{"AugmentList":["a","b","c"]},"a":{"__type":"AugmentData","AugmentPlatformId":1001,"AugmentSmallIconPath":"ASSETS/UX/Kiwi/shared.tex"},"b":{"__type":"AugmentData","AugmentPlatformId":1002,"AugmentSmallIconPath":"assets/ux/kiwi/shared.tex"},"c":{"__type":"AugmentData","AugmentPlatformId":1003,"Enabled":false,"AugmentSmallIconPath":"assets/ux/kiwi/disabled.tex"},"unlisted":{"__type":"AugmentData","AugmentPlatformId":1004,"AugmentSmallIconPath":"assets/ux/kiwi/other.tex"}}"#
        let values = try MayhemAugmentIconCatalog.decode(kiwiData: Data(json.utf8), patch: "16.22")
        #expect(values.map(\.id) == [1001, 1002])
        #expect(values.allSatisfy { $0.sharedIconIDs == [1001, 1002] })
        #expect(values.first?.url.absoluteString == "https://raw.communitydragon.org/16.22/game/assets/ux/kiwi/shared.png")
        #expect(throws: (any Error).self) { try MayhemAugmentIconCatalog.decode(kiwiData: Data(json.utf8), patch: "../latest") }
        let bad = json.replacingOccurrences(of: "ASSETS/UX/Kiwi/shared.tex", with: "assets/ux/../../secret.tex")
        #expect(throws: (any Error).self) { try MayhemAugmentIconCatalog.decode(kiwiData: Data(bad.utf8), patch: "16.22") }
    }
}
