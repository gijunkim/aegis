import Foundation
import MayhemDomainCore
import MayhemLiveCore
import RiftCore

extension MayhemLiveStore {
    @MainActor final class MatchState {
        var detailTask: Task<Void, Never>?
        fileprivate var lastSuccessfulPoll = Date.distantPast
        var lastGameTime: Double = 0
        fileprivate var lastGamePID: pid_t?
        var lastChampion = ""
        var lastGuideAttempt = Date.distantPast
        var lastCatalogAttempt = Date.distantPast
        var catalogCheck: Task<Void, Never>?
        fileprivate var idleSelectionsCleared = true
        fileprivate var summonerStabilizer = MayhemSummonerStabilizer()
    }

    func registerGamePoll(_ sample: MayhemContext, now: Date = Date(), pid: pid_t? = nil) -> Bool {
        var sample = sample
        return registerGamePoll(&sample, now: now, pid: pid)
    }

    func registerGamePoll(_ sample: inout MayhemContext, now: Date = Date(), pid: pid_t? = nil) -> Bool {
        if let due = coaching.nextRestoreRetry, now >= due, !connecting, !isPreview {
            coaching.nextRestoreRetry = now.addingTimeInterval(30)
            restoreSubscriptionIfAvailable()
        }
        let changedProcess = pid != nil && matchState.lastGamePID != nil && pid != matchState.lastGamePID
        let sameGame = pid != nil && pid == matchState.lastGamePID && sample.gameTime >= matchState.lastGameTime - 2
        // Possession changes the live client champion, never the match identity.
        // Normalize before publishing context, planning or opening a session log.
        if sameGame, !matchState.lastChampion.isEmpty, sample.championKey != matchState.lastChampion {
            sample.championKey = matchState.lastChampion
        }
        let newMatch = changedProcess || sample.championKey != matchState.lastChampion || sample.gameTime < matchState.lastGameTime - 10 ||
            (!sameGame && now.timeIntervalSince(matchState.lastSuccessfulPoll) > 20)
        if newMatch {
            let matchesLaunch = draftState.draftGamePID.map { $0 == pid } ?? (now < (draftState.draftLaunchDeadline ?? .distantFuture))
            draftState.matchIntent = matchesLaunch && draftState.draftChampion == sample.championKey ? draftIntent : .auto
            draftIntent = .auto
            draftState.draftChampion = nil
            draftState.draftLaunchDeadline = nil
            draftState.draftGamePID = nil
            debriefTask?.cancel()
            cancelLiveTip()
            endMatchLog(allowNetwork: false)
            context = nil
            matchState.summonerStabilizer.reset()
            resetSelections()
        }
        matchState.summonerStabilizer.stabilize(&sample)
        sample.buildIntent = draftState.matchIntent
        matchState.idleSelectionsCleared = false
        matchState.lastGamePID = pid
        matchState.lastChampion = sample.championKey
        matchState.lastGameTime = sample.gameTime
        matchState.lastSuccessfulPoll = now
        return newMatch
    }

    func enterStandby(status standbyStatus: String, matchEnded: Bool = true) {
        let completed = matchEnded && journal.loggingMatch
        if picker.activeOfferSnapshot != nil { logSelection(matchEnded ? "match_ended" : "poll_lost", at: Date()) }
        cancelLiveTip(clear: true, matchEnded: matchEnded)
        if matchEnded {
            planCache.activePlan = nil
            planCache.clearIdleCaches()
            tactics.prefetchedPortraits.removeAll()
            MayhemItemIconCache.shared.trimMemory()
            endMatchLog()
            matchState.lastGamePID = nil
            matchState.lastChampion = ""
            matchState.summonerStabilizer.reset()
        }
        clearTactics()
        capture.clearFrame()
        clearOfferSnapshot()
        picker.lastChoiceVisible = false
        if context != nil { context = nil }
        if matchEnded { clearScoreboard() }
        if analysis != nil { analysis = nil }
        if !cards.isEmpty { cards = [] }
        if aiReview != nil || reviewState.aiTask != nil { invalidateAI() }
        if status != standbyStatus { status = standbyStatus }
        if completed && personalDraftEnabled { refreshPersonalHistory() }
        if matchEnded && !matchState.idleSelectionsCleared && Date().timeIntervalSince(matchState.lastSuccessfulPoll) > 20 {
            resetSelections()
            matchState.idleSelectionsCleared = true
        }
    }

    /// Keep polling and recognizing cards while a labeled coherent bundle is rechecked.
    @discardableResult
    func scheduleCatalogCheck(newMatch: Bool, now: Date = Date()) -> Task<Void, Never>? {
        guard matchState.catalogCheck == nil else { return nil }
        let needsRecovery = !data.loaded || data.fallbackCatalogLabel != nil
        if newMatch {
            guard needsRecovery || now.timeIntervalSince(data.lastCurrentPatchCheck) >= 60 else { return nil }
        } else {
            guard needsRecovery, now.timeIntervalSince(matchState.lastCatalogAttempt) >= 60 else { return nil }
        }
        let previousPatch = data.catalog.patch
        matchState.lastCatalogAttempt = now
        data.markPatchCheckPending()
        matchState.catalogCheck = Task {
            await data.refreshForMatch()
            guard !Task.isCancelled else { return }
            // Recognition work and AI comparisons were keyed to the old catalog.
            if previousPatch != data.catalog.patch { resetSelections(newMatch: false) }
            dataStatus = data.status
            matchState.catalogCheck = nil
            reanalyze()
        }
        return matchState.catalogCheck
    }

    var guideMatchesCatalog: Bool {
        guard let patch = data.catalog.patch else { return false }
        return guide.patch.split(separator: ".").prefix(2) == patch.split(separator: ".").prefix(2)
    }

    func guideRefreshIsDue(for champion: String, newMatch: Bool, now: Date = Date()) -> Bool {
        if newMatch || guide.championKey != champion { return true }
        guard !guide.loading, now.timeIntervalSince(matchState.lastGuideAttempt) >= 60 else { return false }
        return guide.fetchedAt == nil || data.loaded && !guideMatchesCatalog
    }

    func resetSelections(newMatch: Bool = true) {
        planCache.activePlan = nil
        cancelLiveTip(clear: true, matchEnded: newMatch)
        clearTactics()
        clearScoreboard()
        planCache.clearRoutes()
        if newMatch {
            matchLaneCount = 3
            selection.attemptedResume = false
            tactics.spikes = MayhemSpikeTracker()
            tactics.prefetchedPortraits.removeAll()
        }
        capture.clearFrame()
        matchGeneration = UUID()
        picker.rerolls = MayhemRerollHistory()
        picker.lastPickerFrame = nil
        picker.pendingRerolls.removeAll()
        resetTierWait()
        planCache.decisions = .init()
        reviewState.clearRequestHistory()
        selection.clearInferences()
        picker.lastChoiceVisible = false
        clearOfferSnapshot()
        planCache.cachedCompProfile = nil
        selectedTracker.reset(epoch: matchGeneration)
        selection.previewHeldComplete = false
        heldDetectionStatus = "Waiting for visible selected augment icons"
        selection.clearEdits()
        heldIDs = []
        offeredIDs = []
        recentOfferIDs = []
        heldConfirmed = false
        cards = []
        picker.suppressedOffers = []
        manualOffers = false
        journal.loggedOffer = nil
        journal.loggedScan = ScanIdentity()
        logHeldIfChanged(source: "reset")
        picker.stable = StableCards()
        picker.stableShards.reset()
        tactics.clearShardPricingSnapshot()
        reviewState.clearFingerprints()
        invalidateAI()
    }

    var capturedGameSurface: GameSurface? {
        capturedGameSurface(now: Date(), frontmostPID: GameWindow.frontmostPID)
    }
    func recordCapturedGameFrame(_ scan: ScannedHints, pid: pid_t, primaryScreenTop: CGFloat) {
        capture.recordCapturedGameFrame(scan, pid: pid, primaryScreenTop: primaryScreenTop)
    }

    func capturedGameSurface(now: Date, frontmostPID: pid_t?) -> GameSurface? {
        capture.capturedGameSurface(now: now, frontmostPID: frontmostPID)
    }

    var pickerVisible: Bool { picker.lastChoiceVisible || picker.anvilVisible || !cards.isEmpty || !shardCards.isEmpty }
}
