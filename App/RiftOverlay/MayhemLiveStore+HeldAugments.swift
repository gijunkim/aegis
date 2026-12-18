import Foundation
import MayhemDomainCore
import MayhemLiveCore

extension MayhemLiveStore {
    @MainActor final class HeldState {
        var manualHeldAdditions: [Int] = []
        var manualHeldRemovals = Set<Int>()
        var inferredHeldIDs: [Int] = []
        var attemptedResume = false
        var resumedIDs = Set<Int>()
        var lastInferredDismissal: (offerIDs: Set<Int>, pickedID: Int)?
        var lastHeldObservation = Date.distantPast
        var previewHeldComplete = false

        func clearInferences() {
            inferredHeldIDs = []
            resumedIDs = []
            lastInferredDismissal = nil
        }

        func clearEdits() {
            manualHeldAdditions = []
            manualHeldRemovals = []
            lastHeldObservation = .distantPast
        }
    }

    var heldCoverage: MayhemHeldAugmentCoverage {
        guard heldConfirmed else { return .unknown }
        if !selection.inferredHeldIDs.isEmpty { return .partial }
        if selection.manualHeldAdditions.isEmpty, selection.manualHeldRemovals.isEmpty,
           selection.previewHeldComplete || selectedTracker.state().isComplete { return .complete }
        return heldIDs.isEmpty ? .unknown : .partial
    }
    var heldRecognitionEpoch: UUID { matchGeneration }

    var heldAugmentStatus: String {
        if isPreview { return heldIDs.isEmpty ? "No held augment in this preview" : "Selected in this preview" }
        if !permission { return "Enable Screen Recording once for auto augments" }
        return heldDetectionStatus
    }

    func recoverInterruptedSelection() async {
        guard !selection.attemptedResume, isLive, data.loaded, let sample = context,
              let folder = sessionLogger.recoveryDirectory else { return }
        selection.attemptedResume = true
        func emptyHUD() -> Bool {
            !heldConfirmed && heldIDs.isEmpty && selection.manualHeldAdditions.isEmpty && selection.manualHeldRemovals.isEmpty &&
                !manualOffers && offeredIDs.isEmpty && !picker.anvilVisible && picker.activeOfferSnapshot == nil && !picker.lastChoiceVisible
        }
        guard sample.gameTime >= 90, emptyHUD() else { return }
        let epoch = matchGeneration, catalog = data.catalog
        let resume = await Task.detached(priority: .utility) {
            MayhemMatchReviewReader.interruptedSelection(in: folder, sample: sample, catalog: catalog)
        }.value
        guard !Task.isCancelled, epoch == matchGeneration, isLive, emptyHUD(),
              data.loaded, data.catalog.patch == catalog.patch, let current = context,
              current.capturedAt == sample.capturedAt, current.championKey == sample.championKey,
              current.ownedItemIDs == sample.ownedItemIDs, let resume,
              resume.ids.allSatisfy({ !isIgnoredSkillEmpowermentAugment($0) &&
                  data.catalog.augments[$0]?.name == catalog.augments[$0]?.name }) else { return }
        if resume.fourLanes { matchLaneCount = 4 }
        selection.inferredHeldIDs = resume.ids
        selection.resumedIDs = Set(resume.ids)
        reconcileHeld(selectedTracker.state(), source: "session_resume")
    }

    /// The detector supplies only the local HUD's repeated visual evidence.
    func observeHeldPanel(_ observation: MayhemHeldPanelObservation) {
        guard context != nil, isPreview || isLive, observation.epoch == matchGeneration,
              observation.capturedAt > selection.lastHeldObservation,
              (-0.5...3).contains(Date().timeIntervalSince(observation.capturedAt)) else { return }
        selection.lastHeldObservation = observation.capturedAt
        selection.previewHeldComplete = false
        let allowedIDs = Set(data.catalog.augments.keys.filter { !isIgnoredSkillEmpowermentAugment($0) })
        let state = selectedTracker.observe(observation, allowedIDs: allowedIDs)
        if let dismissal = selection.lastInferredDismissal, !dismissal.offerIDs.isDisjoint(with: state.heldAugmentIDs) {
            selection.inferredHeldIDs.removeAll { $0 == dismissal.pickedID }
            logSelection("hud_pick_preferred", at: observation.capturedAt, id: dismissal.pickedID)
            selection.lastInferredDismissal = nil
        }
        if state.isComplete {
            if picker.lastClickedCard != nil { logSelection("hud_complete", at: observation.capturedAt) }
            selection.inferredHeldIDs = []
            selection.resumedIDs = []
            selection.lastInferredDismissal = nil
            clearOfferSnapshot()
            selection.manualHeldAdditions = []
            selection.manualHeldRemovals = []
        }
        reconcileHeld(state, source: "hud_panel", diagnostics: observation.hudKeyDiag)
    }

    func reconcileHeld(_ state: MayhemHeldSelectionState, source: String, diagnostics: MayhemHUDKeyDiagnostics? = nil) {
        let ids = (state.heldAugmentIDs + selection.inferredHeldIDs + selection.manualHeldAdditions).reduce(into: [Int]()) { result, id in
            if result.count < 5, !isIgnoredSkillEmpowermentAugment(id), !selection.manualHeldRemovals.contains(id), !result.contains(id) { result.append(id) }
        }
        let status: String
        if !selection.manualHeldAdditions.isEmpty || !selection.manualHeldRemovals.isEmpty { status = "Manual correction · waiting for a clear HUD" }
        else if !selection.resumedIDs.isDisjoint(with: selection.inferredHeldIDs) { status = "Recovered picks · waiting for a clear HUD" }
        else if !selection.inferredHeldIDs.isEmpty { status = "Selection inferred from the augment offer" }
        else { status = state.status }
        if heldDetectionStatus != status { heldDetectionStatus = status }
        let confirmed = state.isComplete || !ids.isEmpty
        let changed = heldIDs != ids || heldConfirmed != confirmed
        if heldIDs != ids { heldIDs = ids }
        if heldConfirmed != confirmed { heldConfirmed = confirmed }
        logHeldIfChanged(source: source, diagnostics: diagnostics)
        if changed || context?.heldAugmentCoverage != heldCoverage {
            offeredIDs.removeAll { heldIDs.contains($0) }
            reanalyze()
        }
    }

    func setHeld(_ id: Int) {
        guard context != nil, data.catalog.augments[id] != nil, !isIgnoredSkillEmpowermentAugment(id),
              !heldIDs.contains(id), heldIDs.count < 5 else { return }
        selection.manualHeldAdditions.append(id); selection.manualHeldRemovals.remove(id)
        clearOfferSnapshot()
        picker.suppressedOffers = Set(offeredIDs)
        heldIDs.append(id); offeredIDs = []; manualOffers = false; heldConfirmed = true
        heldDetectionStatus = "Manual correction · HUD recognition remains active"
        logHeldIfChanged(source: "manual")
        reanalyze()
    }
    func removeHeld(_ id: Int) {
        selection.inferredHeldIDs.removeAll { $0 == id }
        if selection.lastInferredDismissal?.pickedID == id { selection.lastInferredDismissal = nil }
        selection.manualHeldAdditions.removeAll { $0 == id }; selection.manualHeldRemovals.insert(id)
        heldIDs.removeAll { $0 == id }
        logHeldIfChanged(source: "manual")
        reanalyze()
    }
    func useDetectedOffers() { manualOffers = false; offeredIDs = []; reanalyze() }
    func toggleOffer(_ id: Int) {
        guard context != nil, data.catalog.augments[id] != nil, !isIgnoredSkillEmpowermentAugment(id) else { return }
        manualOffers = true
        if offeredIDs.contains(id) { offeredIDs.removeAll { $0 == id } }
        else if offeredIDs.count < 4, !heldIDs.contains(id) { offeredIDs.append(id) }
        reanalyze()
    }
}
