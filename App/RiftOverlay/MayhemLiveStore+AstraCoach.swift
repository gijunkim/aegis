import AppKit
import MayhemDomainCore
import MayhemLiveCore
import MayhemSubscriptionAI

extension MayhemLiveStore {
    @MainActor final class CoachingState {
        var connectionTask: Task<Void, Never>?
        var nextRestoreRetry: Date?
        var liveTask: Task<Void, Never>?
        fileprivate var pendingLiveTip: (id: UUID, trigger: SubscriptionLiveCoachInput.Trigger, started: TimeInterval)?
        var deathSequence = 0
        var tipInventory: [Int]?
    }

    var showsLiveTipInHUD: Bool {
        liveTip != nil && (isPreview || (isLive && fightClock?.order == .shop &&
            !picker.anvilVisible && !picker.lastChoiceVisible && cards.isEmpty))
    }

    var canAskLiveTip: Bool {
        canAskAI && isLive && models.contains { $0.id == selectedModel } &&
            reviewState.aiTask == nil && !askingLiveTip && !connecting && !(automaticAI && !offeredIDs.isEmpty)
    }

    private func finishLiveTip(_ outcome: String, reason: String) {
        guard let pending = coaching.pendingLiveTip else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - pending.started
        sessionLogger.log("live_coach", fields: [
            "trigger": pending.trigger.rawValue, "outcome": outcome,
            "latencyMs": Int(elapsed * 1000), "reason": reason
        ])
        coaching.pendingLiveTip = nil
        coaching.liveTask = nil
        askingLiveTip = false
    }

    func cancelLiveTip(clear: Bool = false, matchEnded: Bool = false) {
        coaching.liveTask?.cancel()
        finishLiveTip("dropped", reason: "cancelled")
        if clear || matchEnded {
            coaching.tipInventory = nil
            if liveTip != nil { liveTip = nil }
            if !liveTipHistory.isEmpty { liveTipHistory = [] }
        }
        if matchEnded {
            schedule = LiveCoachSchedule()
            tactics.bridgeState = nil
        }
    }

    func pauseForLimit() {
        liveCoachEnabled = false
        automaticAI = false
        cancelLiveTip(clear: true)
    }

    @discardableResult func requestLiveTip(force: Bool = false) -> Bool {
        guard let sample = context, isLive else { return false }
        let uptime = ProcessInfo.processInfo.systemUptime
        guard let trigger = schedule.trigger(time: sample.gameTime, isDead: fightClock?.order == .shop,
                                             uptime: uptime, force: force),
              force || (liveCoachEnabled && sample.enemies.count == 5 && sample.allies.count == 4 &&
                        (fightClock?.deadline ?? 0) >= 6 && !picker.lastChoiceVisible && !picker.anvilVisible),
              canAskLiveTip, let analysis, analysis.confidence != "Unavailable" else { return false }
        let confirmed = sample.heldSelectionConfirmed ? Set(sample.heldAugmentIDs).subtracting(selection.inferredHeldIDs) : []
        guard let input = SubscriptionLiveCoachInput.snapshot(sample, catalog: data.catalog, trigger: trigger, confirmed: confirmed,
            future: overlayFutureItemIDs, threats: overlayThreats, spike: spike, clock: fightClock, bridge: tactics.bridgeState) else {
            if force { aiStatus = "Waiting for champion data" }
            return false
        }
        schedule.recordDispatch(trigger, uptime: uptime)
        let generation = UUID()
        coaching.pendingLiveTip = (generation, trigger, uptime)
        askingLiveTip = true
        let model = selectedModel
        let initialClock = fightClock
        let initialDeath = coaching.deathSequence
        let request = coachSnapshot
        coaching.liveTask = Task(priority: .utility) { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await request(input, model)
                guard let self, self.coaching.pendingLiveTip?.id == generation else { return }
                guard self.isLive, self.canAskAI, let current = self.context,
                      current.championKey == sample.championKey else {
                    return self.finishLiveTip("dropped", reason: "context_changed")
                }
                guard (0...40).contains(current.gameTime - sample.gameTime),
                      ProcessInfo.processInfo.systemUptime - uptime <= 40 else {
                    return self.finishLiveTip("dropped", reason: "expired")
                }
                guard Set(current.heldAugmentIDs).subtracting(self.selection.inferredHeldIDs) == confirmed else {
                    return self.finishLiveTip("dropped", reason: "augments_changed")
                }
                let purchase = result.dependsOnInventory(catalog: self.data.catalog)
                // A tactical reply can survive shopping. Superseded shopping
                // advice and late replies are visible in history only.
                let relevant = initialDeath == self.coaching.deathSequence &&
                    (!purchase || current.ownedItemIDs.sorted() == sample.ownedItemIDs.sorted()) &&
                    result.remainsRelevant(from: initialClock, to: self.fightClock)
                if relevant {
                    self.coaching.tipInventory = purchase ? current.ownedItemIDs.sorted() : nil
                    self.liveTip = result
                }
                self.liveTipHistory = Array(self.liveTipHistory.suffix(19)) + [.init(gameTime: Int(current.gameTime), tip: result)]
                self.aiStatus = "Tip updated · \(self.schedule.automaticCount)/12 automatic"
                self.finishLiveTip("delivered", reason: relevant && self.showsLiveTipInHUD ? "hud" : "history_only")
            } catch {
                guard let self, self.coaching.pendingLiveTip?.id == generation else { return }
                if error is CancellationError { return self.finishLiveTip("dropped", reason: "cancelled") }
                let issue = error as? SubscriptionAIError
                self.finishLiveTip("error", reason: issue?.reason.rawValue ?? "unavailable")
                if self.handleExpiredSession(issue) { return }
                if issue?.reason == .usageLimit { self.pauseForLimit() }
                if issue?.reason != .busy { self.aiStatus = issue?.localizedDescription ?? "Live tip unavailable" }
            }
        }
        return true
    }

    func restoreSubscriptionIfAvailable() {
        beginConnection(restoring: true)
    }

    func connect() {
        beginConnection(restoring: false)
    }

    private func beginConnection(restoring: Bool) {
        guard !connecting, !isPreview, account == nil else { return }
        automaticAI = false
        preferences?.removeObject(forKey: AstraPreference.legacyReview)
        connecting = true
        aiStatus = restoring ? "Restoring ChatGPT session…" : "Complete ChatGPT sign-in in your browser"
        coaching.connectionTask = Task {
            defer {
                if !Task.isCancelled {
                    connecting = false
                    coaching.connectionTask = nil
                }
            }
            var signedIn = false
            do {
                let identity: SubscriptionAccount
                if restoring {
                    guard let saved = try await provider.restoreSession() else {
                        guard !Task.isCancelled else { return }
                        coaching.nextRestoreRetry = nil
                        aiStatus = "Connect ChatGPT to add AI reasoning"
                        return
                    }
                    identity = saved
                } else {
                    identity = try await provider.signIn { url in
                        let opened = await MainActor.run { NSWorkspace.shared.open(url) }
                        if !opened { throw URLError(.cannotOpenFile) }
                    }
                }
                signedIn = true
                guard identity.planUsageEnabled else {
                    _ = await provider.signOut()
                    throw SubscriptionAIError(.permission)
                }
                let choices = try await provider.models()
                try Task.checkCancellation()
                let saved = preferences?.string(forKey: AstraPreference.model) ?? AegisLocalConfig.current.preferredModel
                guard let model = choices.first(where: { $0.id == saved })?.id ?? SubscriptionModel.preferredID(in: choices)
                else { throw SubscriptionAIError(.unsupported) }
                coaching.nextRestoreRetry = nil
                models = choices
                selectedModel = model
                account = identity
                liveCoachEnabled = preferences?.bool(forKey: AstraPreference.tips) ?? false
                aiStatus = "Connected · persistent session active"
            } catch {
                guard !Task.isCancelled else { return }
                let issue = error as? SubscriptionAIError
                if (restoring || signedIn), issue?.reason == .unavailable || issue?.reason == .timedOut {
                    // First live poll may retry immediately. Subsequent attempts are spaced out.
                    if coaching.nextRestoreRetry == nil { coaching.nextRestoreRetry = .distantPast }
                    aiStatus = "ChatGPT offline · will retry when a match starts"
                } else if restoring, handleExpiredSession(issue) {
                    return
                } else {
                    coaching.nextRestoreRetry = nil
                    aiStatus = issue?.localizedDescription ?? "Connection unavailable"
                }
            }
        }
    }

    @discardableResult func handleExpiredSession(_ issue: SubscriptionAIError?) -> Bool {
        guard let issue, [.signedOut, .invalidIdentity, .permission].contains(issue.reason) else { return false }
        coaching.nextRestoreRetry = nil
        account = nil
        models = []
        selectedModel = ""
        aiStatus = "Session expired · Continue with ChatGPT to reconnect"
        return true
    }

    func disconnect() {
        guard !connecting, !isPreview else { return }
        debriefTask?.cancel()
        connecting = true
        coaching.nextRestoreRetry = nil
        account = nil
        liveCoachEnabled = false
        automaticAI = false
        models = []
        selectedModel = ""
        aiStatus = "Disconnecting ChatGPT…"
        Task {
            let revoked = await provider.signOut()
            aiStatus = revoked ? "ChatGPT disconnected" : "Disconnected locally. Manage app access in ChatGPT to confirm revocation."
            connecting = false
        }
    }
}
