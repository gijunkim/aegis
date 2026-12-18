import Foundation
import MayhemDomainCore
import RiftCore

extension MayhemLiveStore {
    struct OfferFrame {
        let cards: [RecognizedCard]
        let laneCount: Int
        let updatedAt: Date
        let unchangedSince: Date
        let pointer: CGPoint?
        let consecutiveFullReads: Int
    }
    enum PressSource: String { case down, release, sampled, motion }
    struct PickEvidence {
        let id: Int
        let point: CGPoint
        let at: Date
        let offerIDs: Set<Int>
        let source: PressSource
        var needsCorroboration = false
        var awaitingFreshAbsence = false
    }

    @MainActor final class PickerState {
        var stable = StableCards()
        var stableShards = StableShards()
        var anvilVisible = false
        var visibleRarities: [Int: String] = [:]
        var rerolls = MayhemRerollHistory()
        var suppressedOffers = Set<Int>()
        var lastPickerFrame: Date?
        var activeOfferSnapshot: OfferFrame?
        var lastClickedCard: PickEvidence?
        fileprivate var dismissalPointer: CGPoint?
        fileprivate var motionBlocked = false
        fileprivate var awaitingRelease = false
        var pendingRerolls: [Int: Date] = [:]
        fileprivate var trackingSampledPress = false
        fileprivate var lastPointerEvent: Date?
        fileprivate var choiceAbsentSince: Date?
        var lastChoiceVisible = false
    }

    func observePicker(_ result: ScannedHints) {
        let rawAnvil = result.anvilVisible || !result.shards.isEmpty
        let stabilizedShards = picker.stableShards.observe(
            result.shards,
            anvilVisible: rawAnvil,
            hasRegularOffer: !rawAnvil && result.choiceVisible && !result.cards.isEmpty,
            now: result.capturedAt
        )
        let anvil = rawAnvil || !stabilizedShards.isEmpty
        picker.anvilVisible = anvil
        if !anvil, result.choiceVisible {
            let observed = Set(result.cards.map(\.id))
            let tiers = picker.visibleRarities.filter { observed.contains($0.key) }
                .merging(result.visibleRarities) { _, fresh in fresh }
            if picker.visibleRarities != tiers { picker.visibleRarities = tiers; offers.invalidate() }
        } else if !picker.visibleRarities.isEmpty { picker.visibleRarities = [:]; offers.invalidate() }
        if shardCards != stabilizedShards {
            shardCards = stabilizedShards
            refreshShards()
        }
        // Only an earlier genuine augment press can survive a transition
        // into an anvil picker. Neither its pointer nor its titles are picks.
        if !anvil, let observation = result.heldPanel { observeHeldPanel(observation) }
        observeOfferedCards(anvil ? [] : result.cards, choiceVisible: !anvil && result.choiceVisible,
            exactTriple: !anvil && result.exactTriple, exactCardIDs: anvil ? [] : result.exactCardIDs,
            pointer: anvil ? nil : result.pointer, leftMouseDown: !anvil && result.leftMouseDown,
            now: result.capturedAt, captureMs: result.captureMs, ocrMs: result.ocrMs,
            fallbackUsed: result.fallbackUsed, laneCount: result.laneCount)
    }

    func observeOfferedCards(_ scanned: [RecognizedCard], choiceVisible: Bool, exactTriple: Bool,
                             exactCardIDs: Set<Int> = [], pointer: CGPoint? = nil,
                             leftMouseDown: Bool = false, now: Date = Date(), captureMs: Double? = nil,
                             ocrMs: Double? = nil, fallbackUsed: Bool = false, laneCount: Int? = nil) {
        let expectedBeforeScan = hasExpectedOfferCount
        let observed = scanned.filter { !isIgnoredSkillEmpowermentAugment($0.id) }
        let empowermentOnly = !scanned.isEmpty && observed.isEmpty
        let choiceVisible = choiceVisible && !empowermentOnly
        if choiceVisible {
            if !picker.lastChoiceVisible {
                selectedTracker.beginOffer()
                if let lastPickerFrame = picker.lastPickerFrame, now.timeIntervalSince(lastPickerFrame) > 60 {
                    picker.rerolls = MayhemRerollHistory()
                    selection.lastInferredDismissal = nil
                    picker.pendingRerolls.removeAll()
                    clearOfferSnapshot()
                }
            }
            picker.lastPickerFrame = now
        }
        if empowermentOnly {
            if picker.activeOfferSnapshot != nil { logSelection("skill_empowerment", at: now) }
            clearOfferSnapshot()
        }
        let expected = MayhemPicker.columns(observed, lines: [], minimum: max(matchLaneCount, laneCount ?? 3))
        let exactCardIDs = exactTriple ? exactCardIDs.union(observed.map(\.id)) : exactCardIDs
        let exactTriple = exactTriple && observed.count == expected
        let confirmed = picker.stable.observe(observed, choiceVisible: choiceVisible, exactTriple: exactTriple,
                                       discardContradictedSlots: true,
                                       exactCardIDs: exactCardIDs.filter { !isIgnoredSkillEmpowermentAugment($0) },
                                       minimumLaneCount: expected)
        if choiceVisible, confirmed.count == 4 || (observed.count == 4 && Set(observed.map(\.id)).count == 4) {
            matchLaneCount = 4
        }
        // A control press precedes the next OCR result. Don't label or infer
        // the outgoing card while that lane is changing. A failed press can
        // recover on a fresh, unchanged reading.
        if !picker.pendingRerolls.isEmpty, !observed.isEmpty {
            let before = picker.pendingRerolls.count
            let visible = Set(confirmed.filter { observed.contains($0) }.map(\.id))
            picker.pendingRerolls = picker.pendingRerolls.filter { id, at in
                now < at || (visible.contains(id) ? now.timeIntervalSince(at) < 1.5 : visible.count < picker.stable.laneCount)
            }
            if before != picker.pendingRerolls.count {
                offers.invalidate()
                if picker.pendingRerolls.isEmpty { picker.motionBlocked = false }
            }
        }
        if canLogMatch {
            let scan = ScanIdentity(visible: choiceVisible, observed: observed.map(\.id), confirmed: confirmed.map(\.id))
            let refresh = choiceVisible && now.timeIntervalSince(journal.lastLoggedPickerFrame) >= 1.25
            if scan != journal.loggedScan || refresh || (fallbackUsed && (choiceVisible || !observed.isEmpty)) || (ocrMs ?? 0) >= 80 {
                if choiceVisible { journal.lastLoggedPickerFrame = now }
                var fields: MayhemSessionLogger.Fields = [
                    "gameTime": context?.gameTime, "captureMs": captureMs, "ocrMs": ocrMs,
                    "fallbackUsed": fallbackUsed, "choiceVisible": choiceVisible, "laneCount": picker.stable.laneCount,
                    "exactTriple": exactTriple, "observedIDs": scan.observed, "observedNames": scan.observed.map(augmentName),
                    "confirmedX": confirmed.map { ($0.anchor.x * 1000).rounded() / 1000 },
                    "confirmedIDs": scan.confirmed, "confirmedNames": scan.confirmed.map(augmentName), "leftMouseDown": leftMouseDown
                ]
                if let pointer {
                    fields["pointerX"] = (pointer.x * 1000).rounded() / 1000
                    fields["pointerY"] = (pointer.y * 1000).rounded() / 1000
                }
                sessionLogger.log("ocr_scan", at: now, fields: fields)
            }
            journal.loggedScan = scan
        }
        // Keep comparisons through a missed OCR frame, but only draw a badge
        // where this scan and the stabilizer agree on the card and its location.
        let nextCards = confirmed.filter { observed.contains($0) && picker.pendingRerolls[$0.id] == nil }
        if cards != nextCards { cards = nextCards }
        picker.lastChoiceVisible = choiceVisible
        if expectedBeforeScan != hasExpectedOfferCount { offers.invalidate() }
        defer { recordActiveOffer() }
        guard !manualOffers else {
            if picker.activeOfferSnapshot != nil { logSelection("manual_offer", at: now) }
            clearOfferSnapshot()
            return
        }
        trackSelection(confirmed: confirmed, choiceVisible: choiceVisible, pointer: pointer, leftMouseDown: leftMouseDown, now: now)
        let ids = confirmed.map(\.id)
        if nextCards.count == picker.stable.laneCount { picker.rerolls.observe(ids) }
        if !ids.isEmpty, Set(ids) != picker.suppressedOffers {
            recentOfferIDs = ids
            if offeredIDs != ids { offeredIDs = ids; reanalyze() }
        } else if (!choiceVisible || ids.isEmpty && !observed.isEmpty), !offeredIDs.isEmpty {
            offeredIDs = []; reanalyze()
        }
    }

    func clearOfferSnapshot() {
        picker.activeOfferSnapshot = nil
        picker.dismissalPointer = nil
        picker.motionBlocked = false
        picker.awaitingRelease = false
        picker.choiceAbsentSince = nil
        picker.lastPointerEvent = nil
        picker.lastClickedCard = nil
        picker.trackingSampledPress = false
    }

    static func normalizedPointer(_ point: CGPoint, in frame: CGRect) -> CGPoint? {
        guard frame.width > 0, frame.height > 0, frame.contains(point) else { return nil }
        return CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
    }

    func logSelection(_ reason: String, at now: Date, source: PressSource? = nil, id: Int? = nil) {
        guard canLogMatch else { return }
        sessionLogger.log("selection_inference", at: now, fields: [
            "reason": reason, "evidence": (source ?? picker.lastClickedCard?.source)?.rawValue,
            "cardID": id ?? picker.lastClickedCard?.id, "offerIDs": picker.activeOfferSnapshot?.cards.map(\.id),
            "snapshotAge": picker.activeOfferSnapshot.map { now.timeIntervalSince($0.updatedAt) },
            "clickAge": picker.lastClickedCard.map { now.timeIntervalSince($0.at) },
            "absentFor": picker.choiceAbsentSince.map { now.timeIntervalSince($0) },
            "pendingIDs": picker.pendingRerolls.keys.sorted(),
            "fullReads": picker.activeOfferSnapshot?.consecutiveFullReads,
            "previousX": picker.activeOfferSnapshot?.pointer?.x, "previousY": picker.activeOfferSnapshot?.pointer?.y,
            "dismissalX": picker.dismissalPointer?.x, "dismissalY": picker.dismissalPointer?.y
        ])
    }

    func observePointerClick(normalizedPoint point: CGPoint, now: Date, release: Bool = false) {
        let source: PressSource = release ? .release : .down
        guard !picker.anvilVisible, let snapshot = picker.activeOfferSnapshot else { return }
        if release && picker.awaitingRelease {
            picker.awaitingRelease = false
            logSelection("paired_release", at: now, source: source)
            return
        }
        guard picker.lastClickedCard?.awaitingFreshAbsence != true else { return }
        guard picker.choiceAbsentSince.map({ now <= $0 }) ?? true, now >= snapshot.unchangedSince else {
            logSelection("event_outside_offer", at: now, source: source)
            return
        }
        picker.awaitingRelease = !release
        if release && (picker.lastClickedCard != nil || picker.motionBlocked || !picker.pendingRerolls.isEmpty ||
                       snapshot.consecutiveFullReads == 0 || now.timeIntervalSince(snapshot.updatedAt) > 0.8) {
            logSelection("release_untrusted", at: now, source: source)
            return
        }
        picker.trackingSampledPress = false
        picker.lastPointerEvent = now
        _ = recordClick(point, over: snapshot.cards, laneCount: snapshot.laneCount, now: now, source: source)
    }

    private func recordClick(_ point: CGPoint, over candidates: [RecognizedCard], laneCount: Int, now: Date,
                             source: PressSource, refiningSampledPress: Bool = false) -> Bool {
        var matched: RecognizedCard?
        var rejected: String?
        defer {
            if canLogMatch {
                sessionLogger.log("card_click", at: now, fields: [
                    "x": (point.x * 1000).rounded() / 1000, "y": (point.y * 1000).rounded() / 1000,
                    "matchedCardID": matched?.id, "matchedCardName": matched.map { augmentName($0.id) },
                    "ignoredReason": rejected, "evidence": source.rawValue, "laneCount": laneCount,
                    "candidateIDs": candidates.map(\.id), "anchors": candidates.map { $0.anchor.x }
                ])
            }
        }
        picker.motionBlocked = true
        if let control = Self.pickerControl(at: point) {
            if control == "reroll_band", let old = clickTarget(x: point.x, candidates: candidates, laneCount: laneCount) {
                picker.pendingRerolls[old.id] = now
                offers.invalidate()
                cards.removeAll { $0.id == old.id }
            }
            if picker.lastClickedCard != nil { logSelection(control, at: now) }
            picker.lastClickedCard = nil
            rejected = control
            return false
        }
        guard (0.315...0.78).contains(point.y) else { rejected = "outside_card"; return false }
        guard let card = clickTarget(x: point.x, candidates: candidates, laneCount: laneCount) else {
            rejected = "no_unique_anchor"
            return false
        }
        guard picker.pendingRerolls[card.id] == nil else { rejected = "reroll_pending"; return false }
        if !refiningSampledPress, let existing = picker.lastClickedCard,
           !existing.needsCorroboration, existing.source != .motion, now.timeIntervalSince(existing.at) < 2 {
            if card.id != existing.id {
                rejected = "post_pick_lock"
                return false
            }
            // A double click can arrive before OCR publishes the first absence.
            // Keep the press that actually preceded that frame.
            if existing.source == .down, let frame = picker.activeOfferSnapshot, frame.updatedAt <= existing.at {
                rejected = "duplicate_down"
                return false
            }
        }
        matched = card
        picker.lastClickedCard = PickEvidence(id: card.id, point: point, at: now, offerIDs: Set(candidates.map(\.id)), source: source)
        return true
    }

    private func clickTarget(x: Double, candidates: [RecognizedCard], laneCount: Int) -> RecognizedCard? {
        guard let slot = StableCards.slot(for: x, laneCount: laneCount) else { return nil }
        let radius = laneCount == 4 ? 0.115 : 0.135
        // Only calibrate across adjacent, visible titles. A missing neighbour
        // must never donate its hit area to a clipped title.
        if candidates.count < laneCount {
            let ids = candidates.map(\.id)
            let known = picker.rerolls.lastRow.count == laneCount && ids.count >= 2 && picker.rerolls.lastRow.filter(ids.contains) == ids
            func lane(_ card: RecognizedCard) -> Int? {
                known ? picker.rerolls.lastRow.firstIndex(of: card.id) : StableCards.slot(for: card.anchor.x, laneCount: laneCount)
            }
            guard let nominal = candidates.first(where: { lane($0) == slot }) else { return nil }
            let neighbor = candidates.first { card in
                guard let index = lane(card), abs(index - slot) == 1 else { return false }
                return (card.anchor.x - x) * (nominal.anchor.x - x) <= 0
            }
            if let neighbor {
                let distance = abs(x - nominal.anchor.x), alternate = abs(x - neighbor.anchor.x)
                guard abs(distance - alternate) > 0.001, min(distance, alternate) <= radius else { return nil }
                return distance < alternate ? nominal : neighbor
            }
            return abs(x - nominal.anchor.x) <= radius ? nominal : nil
        }
        // Full rows calibrate their own midpoints, including narrower game windows.
        let sorted = candidates.sorted { abs(x - $0.anchor.x) < abs(x - $1.anchor.x) }
        guard let first = sorted.first, abs(x - first.anchor.x) <= radius,
              abs(x - sorted[1].anchor.x) - abs(x - first.anchor.x) > 0.001 else { return nil }
        return first
    }

    private static func pickerControl(at point: CGPoint) -> String? {
        if (0.265..<0.315).contains(point.y) { return "reroll_band" }
        if (0.11...0.20).contains(point.y) && (0.38...0.62).contains(point.x) { return "hide_button" }
        return nil
    }

    // A flick ending near a card's center is weaker evidence than a button event.
    // Require repeated complete reads, real movement into the card and a longer
    // continuous absence. Stationary hovers and transitions through controls fail closed.
    private func recoverMotion(in snapshot: OfferFrame, pointer: CGPoint?, now: Date) {
        guard !picker.motionBlocked, picker.pendingRerolls.isEmpty else { logSelection("motion_control", at: now); return }
        guard snapshot.consecutiveFullReads >= 2, (0...0.5).contains(now.timeIntervalSince(snapshot.updatedAt)),
              let previous = snapshot.pointer, let pointer else { logSelection("motion_insufficient", at: now); return }
        guard (0.35...0.70).contains(pointer.y),
              let target = clickTarget(x: pointer.x, candidates: snapshot.cards, laneCount: snapshot.laneCount),
              abs(target.anchor.x - pointer.x) <= 0.05 else { logSelection("motion_off_center", at: now); return }
        let crossedLane = (0.315...0.78).contains(previous.y) &&
            clickTarget(x: previous.x, candidates: snapshot.cards, laneCount: snapshot.laneCount) != nil &&
            abs(previous.x - target.anchor.x) >= 0.11 && abs(previous.x - pointer.x) >= 0.09
        let fromControl = (0.265..<0.315).contains(previous.y) && pointer.y - previous.y >= 0.10 &&
            abs(previous.x - target.anchor.x) <= 0.06
        guard crossedLane || fromControl else { logSelection("motion_hover", at: now); return }
        picker.lastClickedCard = PickEvidence(id: target.id, point: pointer, at: now,
                                       offerIDs: Set(snapshot.cards.map(\.id)), source: .motion)
        logSelection("motion_candidate", at: now)
    }

    private func trackSelection(confirmed: [RecognizedCard], choiceVisible: Bool, pointer: CGPoint?,
                                leftMouseDown: Bool, now: Date) {
        if !leftMouseDown {
            picker.trackingSampledPress = false
            if let lastPointerEvent = picker.lastPointerEvent, now >= lastPointerEvent {
                self.picker.lastPointerEvent = nil
                picker.awaitingRelease = false
            }
        }
        func sampleClick(over candidates: [RecognizedCard], laneCount: Int, refiningPress: Bool = false) {
            guard leftMouseDown, picker.lastPointerEvent == nil, let pointer else { return }
            picker.trackingSampledPress = recordClick(pointer, over: candidates, laneCount: laneCount, now: now,
                                              source: .sampled, refiningSampledPress: refiningPress)
        }

        if choiceVisible {
            let hadAbsent = picker.choiceAbsentSince != nil
            picker.choiceAbsentSince = nil
            picker.dismissalPointer = nil
            if picker.lastClickedCard?.awaitingFreshAbsence == true { picker.lastClickedCard = nil }
            let offerIDs = Set(confirmed.map(\.id))
            if let click = picker.lastClickedCard, now >= click.at {
                let age = now.timeIntervalSince(click.at)
                if click.source == .motion {
                    logSelection("motion_reopened", at: now)
                    picker.lastClickedCard = nil
                } else if confirmed.count >= 2, offerIDs.isDisjoint(with: click.offerIDs),
                          hadAbsent || age >= 0.35, age <= 6, !click.needsCorroboration {
                    commitInferredClick(click, at: now)
                    picker.lastClickedCard = nil
                } else if !confirmed.isEmpty {
                    let sameSlot = clickTarget(x: click.point.x, candidates: confirmed, laneCount: picker.stable.laneCount)?.id == click.id
                    let newCard = !offerIDs.isSubset(of: click.offerIDs)
                    if !sameSlot || newCard || age > 8 {
                        logSelection(newCard ? "row_changed" : (!sameSlot ? "lane_changed" : "click_expired"), at: now)
                        picker.lastClickedCard = nil
                    } else if !leftMouseDown && age >= 1.5 {
                        if click.source == .down {
                            picker.lastClickedCard?.needsCorroboration = true
                        } else {
                            logSelection("picker_still_open", at: now)
                            picker.lastClickedCard = nil
                        }
                    }
                }
            }
            guard !cards.isEmpty else {
                if confirmed.isEmpty {
                    if picker.lastClickedCard != nil { logSelection("unreadable_row", at: now) }
                    clearOfferSnapshot()
                }
                return
            }
            if let dismissal = selection.lastInferredDismissal,
               dismissal.offerIDs.intersection(cards.map(\.id)).count >= 2 {
                logSelection("same_offer_rollback", at: now, id: dismissal.pickedID)
                selection.inferredHeldIDs.removeAll { $0 == dismissal.pickedID }
                selection.lastInferredDismissal = nil
                reconcileHeld(selectedTracker.state(), source: "inferred_rollback")
            }
            if offerIDs == picker.suppressedOffers {
                if picker.activeOfferSnapshot != nil { logSelection("suppressed_offer", at: now) }
                clearOfferSnapshot()
                return
            }
            let previous = picker.activeOfferSnapshot
            let sameRow = !hadAbsent && previous?.cards.map(\.id) == confirmed.map(\.id)
            let count = sameRow ? (previous?.consecutiveFullReads ?? 0) + 1 : 1
            picker.activeOfferSnapshot = OfferFrame(cards: confirmed, laneCount: picker.stable.laneCount, updatedAt: now,
                                             unchangedSince: sameRow ? previous?.unchangedSince ?? now : now,
                                             pointer: pointer, consecutiveFullReads: cards.count == picker.stable.laneCount ? count : 0)
            if !picker.trackingSampledPress { sampleClick(over: cards, laneCount: picker.stable.laneCount) }
            return
        }
        guard let snapshot = picker.activeOfferSnapshot else { return }
        guard let absent = picker.choiceAbsentSince else {
            if let click = picker.lastClickedCard, click.at > now {
                // The global event can beat an older screenshot through OCR.
                // This image cannot confirm a later press. Wait for two fresh
                // empty frames only for a centered down on a stable hand.
                let target = snapshot.cards.first { $0.id == click.id }
                let nearby = pointer.map { abs($0.x - click.point.x) <= 0.05 && abs($0.y - click.point.y) <= 0.10 } ?? true
                guard !picker.anvilVisible, click.source == .down, !click.awaitingFreshAbsence,
                      !click.needsCorroboration, picker.pendingRerolls.isEmpty, snapshot.consecutiveFullReads >= 2,
                      (0...0.5).contains(now.timeIntervalSince(snapshot.updatedAt)),
                      click.at.timeIntervalSince(now) <= 0.25, click.at.timeIntervalSince(snapshot.updatedAt) <= 0.6,
                      let target, abs(target.anchor.x - click.point.x) <= 0.05, (0.35...0.70).contains(click.point.y),
                      nearby else {
                    logSelection("pre_press_frame", at: now)
                    clearOfferSnapshot()
                    return
                }
                picker.lastClickedCard?.awaitingFreshAbsence = true
                logSelection("awaiting_post_press_frame", at: now)
                return
            }
            if let click = picker.lastClickedCard, click.awaitingFreshAbsence {
                guard !picker.anvilVisible, !leftMouseDown, now.timeIntervalSince(click.at) <= 1.25 else {
                    logSelection("post_press_expired", at: now)
                    clearOfferSnapshot()
                    return
                }
                picker.lastClickedCard?.awaitingFreshAbsence = false
            }
            if !picker.trackingSampledPress || picker.lastClickedCard != nil {
                sampleClick(over: snapshot.cards, laneCount: snapshot.laneCount, refiningPress: picker.trackingSampledPress)
            }
            picker.choiceAbsentSince = now
            picker.dismissalPointer = pointer
            if !leftMouseDown && picker.lastClickedCard == nil { recoverMotion(in: snapshot, pointer: pointer, now: now) }
            logSelection("first_absence", at: now)
            return
        }
        let duration = now.timeIntervalSince(absent)
        guard duration >= (picker.lastClickedCard?.source == .motion ? 2.0 : 0.65) else { return }
        if canLogMatch { sessionLogger.log("picker_clear", at: now) }
        defer { clearOfferSnapshot(); picker.pendingRerolls.removeAll() }
        guard duration <= 10 else { logSelection("confirmation_expired", at: now); return }
        guard let click = picker.lastClickedCard else { logSelection("no_pick_evidence", at: now); return }
        let age = absent.timeIntervalSince(click.at)
        let frameAge = absent.timeIntervalSince(snapshot.updatedAt)
        guard age >= 0, frameAge >= 0 else { logSelection("pre_press_frame", at: now); return }
        guard snapshot.cards.contains(where: { $0.id == click.id }), picker.pendingRerolls[click.id] == nil else {
            logSelection("outgoing_card", at: now)
            return
        }
        if frameAge > 5 || age > 4.5 || click.needsCorroboration {
            // A delayed scan can be accepted only for a real down on a fresh,
            // full offer and an agreeing cursor on the first absent image.
            guard click.source == .down, age <= 8, frameAge <= 10, frameAge - age <= 2,
                  snapshot.consecutiveFullReads > 0, picker.pendingRerolls.isEmpty,
                  let point = picker.dismissalPointer, (0.315...0.78).contains(point.y),
                  abs(point.x - click.point.x) <= 0.05, abs(point.y - click.point.y) <= 0.10,
                  clickTarget(x: point.x, candidates: snapshot.cards, laneCount: snapshot.laneCount)?.id == click.id else {
                logSelection(age > 4.5 ? "click_expired" : (frameAge > 5 ? "snapshot_expired" : "picker_still_open"), at: now)
                return
            }
            logSelection("delayed_corroborated", at: now)
        }
        commitInferredClick(click, at: now)
    }

    private func commitInferredClick(_ click: PickEvidence, at now: Date) {
        let state = selectedTracker.state()
        let id = click.id
        guard !state.isComplete else { logSelection("hud_complete", at: now); return }
        guard heldIDs.count < 5 else { logSelection("slots_full", at: now); return }
        guard click.offerIDs.isDisjoint(with: state.heldAugmentIDs) else {
            logSelection("hud_pick_preferred", at: now)
            return
        }
        guard !heldIDs.contains(id) else { logSelection("already_held", at: now); return }
        guard !selection.manualHeldRemovals.contains(id) else { logSelection("manual_removal", at: now); return }
        selection.inferredHeldIDs.append(id)
        selection.lastInferredDismissal = (click.offerIDs, id)
        logSelection("committed", at: now)
        reconcileHeld(state, source: click.source == .motion ? "inferred_motion" : "inferred_click")
    }

    func clearDetectedOffers(reason: String = "capture_inactive", allowRetry: Bool = false, now: Date = Date()) {
        capture.clearFrame()
        let retry = allowRetry && picker.lastClickedCard?.source == .down &&
            picker.lastClickedCard.map { (0...8).contains(now.timeIntervalSince($0.at)) } == true
        if picker.activeOfferSnapshot != nil { logSelection(retry ? "awaiting_scan_retry" : reason, at: now) }
        if !retry { clearOfferSnapshot() }
        picker.lastChoiceVisible = false
        cards = []; picker.stable = StableCards(); picker.stableShards.reset()
        picker.anvilVisible = false
        picker.visibleRarities = [:]
        tactics.clearShardPricingSnapshot()
        if !shardCards.isEmpty { shardCards = []; shardAdvice = [] }
        if !manualOffers, !offeredIDs.isEmpty { offeredIDs = []; reanalyze() }
    }
}
