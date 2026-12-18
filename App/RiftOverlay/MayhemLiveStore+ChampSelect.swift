import Foundation
import MayhemDomainCore
import MayhemLiveCore

extension MayhemLiveStore {
    struct DraftPlanKey: Equatable {
        let champion: String
        let revision: Int
        let patch: String?
        let priors: String?
        let routes: [[Int]]
        let counts: [[Int]: Int]
    }

    @MainActor final class DraftState {
        var personalTask: Task<Void, Never>?
        var draftChampion: String?
        var draftLaunchDeadline: Date?
        var draftGamePID: pid_t?
        var matchIntent: MayhemBuildIntent = .auto
        fileprivate var draftPlanKey: DraftPlanKey?
        fileprivate var draftPlans: [MayhemBuildIntent: MayhemDraftGameplan] = [:]
        var fallbackChampionKeys: [Int: String] = [:]
    }

    func refreshPersonalHistory() {
        draftState.personalTask?.cancel()
        draftState.personalTask = nil
        guard personalDraftEnabled else {
            personalHistory = .init()
            recomputeChampSelectAdvice()
            return
        }
        guard started, !isPreview, data.loaded, !isLive else { return }
        let catalog = data.catalog
        draftState.personalTask = Task { [weak self] in
            let task = Task.detached(priority: .utility) {
                MayhemMatchReviewReader.load(catalog: catalog, includePersonalHistory: true).personal
            }
            let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            guard !Task.isCancelled, let self, self.personalDraftEnabled, self.started else { return }
            self.personalHistory = result
            self.recomputeChampSelectAdvice()
        }
    }

    var buildIntent: MayhemBuildIntent { context?.buildIntent ?? draftIntent }

    func intentOptions(for key: String) -> [MayhemBuildIntent] {
        let sample = MayhemContext(championKey: key, championName: key)
        let guides = plannerGuides(external: championBuilds(for: sample), for: sample)
        return MayhemBuildIntent.availableIntents(for: key, catalog: data.catalog, routes: guides.routes)
    }

    func gameplan(for advice: MayhemChampSelectRecommendation, intent: MayhemBuildIntent) -> MayhemDraftGameplan? {
        guard advice.isMayhemQueue, data.loaded, let key = advice.currentPick?.championKey else { return nil }
        let sample = MayhemContext(championKey: key, championName: key)
        let guides = plannerGuides(external: championBuilds(for: sample), for: sample)
        let identity = DraftPlanKey(champion: key, revision: data.revision, patch: data.catalog.patch,
            priors: currentMetaPriors?.patch, routes: guides.routes, counts: guides.counts)
        if draftState.draftPlanKey != identity {
            draftState.draftPlans.removeAll(keepingCapacity: true)
            draftState.draftPlanKey = identity
        }
        if let hit = draftState.draftPlans[intent] { return hit }
        let plan = MayhemChampSelectAdvisor.gameplan(key: key, intent: intent, catalog: data.catalog,
            icons: isPreview ? [] : data.augmentIcons, routes: guides.routes, counts: guides.counts,
            priors: currentMetaPriors, hints: plannerSynergyHints())
        draftState.draftPlans[intent] = plan
        return plan
    }

    func updateDraftChampion(_ key: String?) {
        guard key != draftState.draftChampion else { return }
        draftState.draftChampion = key
        guard draftIntent != .auto, key.map({ intentOptions(for: $0).contains(draftIntent) }) != true else { return }
        draftIntent = .auto
        if !isPreview { sessionLogger.log("build_intent_changed", intent: .auto) }
    }

    // Bind at launch, before the Live Client API becomes available. A long
    // load cannot expire a matching draft or transfer it to another process.
    func bindDraftToGame(pid: pid_t, now: Date = Date()) {
        guard draftIntent != .auto, draftState.draftGamePID == nil,
              now < (draftState.draftLaunchDeadline ?? .distantFuture) else { return }
        draftState.draftGamePID = pid
    }

    func selectBuildIntent(_ intent: MayhemBuildIntent, draft: Bool = false) {
        if draft {
            guard let key = draftState.draftChampion, intent != draftIntent, intentOptions(for: key).contains(intent) else { return }
            draftIntent = intent
            if !isPreview, let session = champSelectSession, let advice = champSelectAdvice {
                sessionLogger.log("build_intent_changed", intent: intent)
                logLobby(session, advice: advice)
            }
        } else {
            guard var sample = context, isLive || isPreview, sample.buildIntent != intent,
                  intentOptions(for: sample.championKey).contains(intent) else { return }
            draftState.matchIntent = intent
            sample.buildIntent = intent
            context = sample
            if !isPreview { sessionLogger.log("build_intent_changed", intent: intent) }
            cancelLiveTip()
            liveTip = nil
            coaching.tipInventory = nil
            reanalyze()
        }
    }

    func cycleBuildIntent() {
        let draft = context == nil || (isPreview && previewingDraft)
        guard let key = draft ? draftState.draftChampion : context?.championKey,
              !draft || champSelectSession != nil else { return }
        let options = intentOptions(for: key)
        let current = draft ? draftIntent : buildIntent
        let index = options.firstIndex(of: current) ?? 0
        selectBuildIntent(options[(index + 1) % options.count], draft: draft)
    }

    static func allowsBuildClicks(gameTime: Double, isDead: Bool) -> Bool {
        gameTime.isFinite && gameTime >= 0 && (gameTime <= 55 || isDead)
    }

    var canClickBuildPanel: Bool {
        guard isLive, let sample = context, data.loaded else { return false }
        return Self.allowsBuildClicks(gameTime: sample.gameTime, isDead: fightClock?.order == .shop)
            && intentOptions(for: sample.championKey).count > 1
    }

    var manualDraftAdvice: MayhemChampSelectRecommendation? {
        guard data.loaded, champSelectSession == nil, let manualDraft else { return nil }
        return analyzeDraft(manualDraft)
    }

    func recomputeChampSelectAdvice() {
        guard let session = champSelectSession else {
            if champSelectAdvice != nil { champSelectAdvice = nil }
            return
        }
        let advice = analyzeDraft(session)
        updateDraftChampion(advice.currentPick?.championKey)
        champSelectAdvice = advice
        if !isPreview, !journal.loggingMatch, sessionLogger.isEnabled { logLobby(session, advice: advice) }
        if let patch = data.catalog.patch {
            let portraits = Set(advice.candidates.map(\.canonicalID) + advice.teamSummary.allyCanonicalIDs)
            for canonical in portraits {
                Task(priority: .utility) { _ = await MayhemItemIconCache.shared.championImage(canonicalID: canonical, patch: patch) }
            }
        }
    }

    private func analyzeDraft(_ session: MayhemChampSelectSession) -> MayhemChampSelectRecommendation {
        MayhemChampSelectAdvisor.analyze(
            session: session,
            catalog: data.catalog,
            championKeyByID: { [data, fallbackChampionKeys = draftState.fallbackChampionKeys] id in
                data.championKey(forNumericID: id) ?? fallbackChampionKeys[id]
            },
            canonicalIDForKey: { [data] key in data.canonicalChampionID(for: key) },
            matchStats: activeMatchStats,
            priors: currentMetaPriors ?? .empty,
            blendChampionPriors: true,
            personal: personalDraftEnabled ? personalHistory : .init()
        )
    }

    func setManualDraft(localKey: String, allyKeys: [String], benchKeys: [String]) {
        guard !isLive, !isPreview, champSelectSession == nil, data.loaded else { return }
        guard let own = data.numericChampionID(forKey: localKey) else {
            manualDraft = nil
            return
        }
        manualDraft = .init(localChampionID: own, allyChampionIDs: allyKeys.compactMap { data.numericChampionID(forKey: $0) },
            benchChampionIDs: benchKeys.compactMap { data.numericChampionID(forKey: $0) }, timeLeftSeconds: nil, queueLabel: "Manual draft")
    }
}
