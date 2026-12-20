import AppKit
import Combine
import MayhemDomainCore

extension MayhemLiveStore {
    private static func loadInstalledMatchStats() async -> MayhemLocalMatchStats? {
        await Task.detached(priority: .utility) {
            try? MayhemLocalMatchStats.load(from: MayhemLocalMatchStats.installedDirectory)
        }.value
    }

    func start(preview: Bool = false) {
        guard !started else { return }
        started = true
        augmentOnlyAI = true
        isPreview = preview
        if !preview { restoreSubscriptionIfAvailable() }
        let cycle: (NSEvent) -> Void = { [weak self] event in
            let keys: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
            guard !event.isARepeat, event.modifierFlags.intersection(keys) == [.command, .option],
                  event.charactersIgnoringModifiers?.lowercased() == "b" else { return }
            self?.cycleBuildIntent()
        }
        // Both listeners are observers. Never swallow, post or synthesize input.
        let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: cycle)
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in cycle(event); return event }
        shortcutMonitors = [global, local].compactMap { $0 }.map { monitor in
            AnyCancellable { NSEvent.removeMonitor(monitor) }
        }
        if !preview, let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp], handler: { [weak self] event in
            // Read the event position, not the current cursor after main-thread delivery.
            guard let self, self.picker.activeOfferSnapshot != nil else { return }
            let now = Date()
            let source: PressSource = event.type == .leftMouseUp ? .release : .down
            guard self.isLive, let frame = self.capturedGameSurface?.frame else {
                self.logSelection("surface_unavailable", at: now, source: source)
                return
            }
            let age = ProcessInfo.processInfo.systemUptime - event.timestamp
            guard (-0.05...1).contains(age), let cg = event.cgEvent, let top = NSScreen.screens.first?.frame.maxY,
                  let point = Self.normalizedPointer(.init(x: cg.location.x, y: top - cg.location.y), in: frame) else {
                self.logSelection(age > 1 ? "event_expired" : "outside_surface", at: now, source: source)
                return
            }
            self.observePointerClick(normalizedPoint: point, now: now.addingTimeInterval(-max(0, age)), release: source == .release)
        }) {
            clickMonitor = AnyCancellable { NSEvent.removeMonitor(monitor) }
        }
        catalogAvailabilityObserver = data.$loaded.dropFirst().filter { !$0 }.sink { [weak self] _ in
            guard let self, self.context != nil else { return }
            self.analysis = nil
            self.resetSelections(newMatch: false)
        }
        guideObserver = guide.$loading.dropFirst().sink { [weak self] loading in
            if !loading { Task { @MainActor in self?.reanalyze() } }
        }
        Task { [weak self] in
            async let installed = Self.loadInstalledMatchStats()
            await self?.data.load()
            let loadedStats = await installed
            guard let self, self.started else { return }
            // Drop stale patch snapshots immediately instead of retaining ~7 MB
            // of unused rate tables across idle sessions.
            self.matchStats = loadedStats.flatMap { $0.matches(patch: self.data.catalog.patch) ? $0 : nil }
            self.dataStatus = self.data.status
            if preview {
                self.prefetchIconsIfNeeded()
                self.startPreview()
                return
            }
            self.installWorkspaceObservers()
            self.syncLiveWatchers()
            if self.personalDraftEnabled { self.refreshPersonalHistory() }
        }
    }

    /// Cancels all live watchers and removes workspace observers so repeated starts/shutdowns leak zero tasks.
    func stop() {
        clickMonitor = nil
        shortcutMonitors.removeAll()
        cancelLiveTip(matchEnded: true)
        clearOfferSnapshot()
        capture.clearFrame()
        started = false
        debriefTask?.cancel()
        draftState.personalTask?.cancel()
        draftState.personalTask = nil
        coaching.connectionTask?.cancel()
        coaching.connectionTask = nil
        connecting = false
        coaching.nextRestoreRetry = nil
        gamePoller.stop()
        capture.stop()
        lobbyPoller.stop()
        reviewState.aiTask?.cancel(); reviewState.aiTask = nil
        matchState.detailTask?.cancel(); matchState.detailTask = nil
        let nc = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { nc.removeObserver(observer) }
        workspaceObservers.removeAll()
    }

    private func installWorkspaceObservers() {
        guard workspaceObservers.isEmpty else { return }
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.syncLiveWatchers() }
            }
            workspaceObservers.append(token)
        }
    }

    /// Event-driven watcher lifecycle: 0 background timers and 0 wakeups/sec while League & League Client are closed.
    func syncLiveWatchers() {
        guard started, !isPreview else { return }
        let gamePID = GameWindow.runningPID
        let clientOpen = LeagueClientSurface.isClientRunning
        let standbyStatus = "Waiting for ARAM Mayhem · other modes stay inactive"

        if let gamePID {
            bindDraftToGame(pid: gamePID)
            gamePoller.startIfNeeded(store: self, standbyStatus: standbyStatus)
            capture.startIfNeeded(store: self)
        } else {
            gamePoller.stop()
            capture.stop()
            enterStandby(status: standbyStatus)
        }

        if champSelectEnabled && gamePID == nil && clientOpen {
            lobbyPoller.startIfNeeded(store: self)
        } else {
            lobbyPoller.stop()
            if champSelectSession != nil || champSelectAdvice != nil {
                champSelectSession = nil
                champSelectAdvice = nil
            }
        }
    }

    func requestPermission() { permission = CGRequestScreenCaptureAccess() }
    func reloadData() {
        matchState.catalogCheck?.cancel()
        resetSelections(newMatch: false); analysis = nil
        matchState.lastCatalogAttempt = Date()
        matchState.catalogCheck = Task {
            async let installed = Self.loadInstalledMatchStats()
            await data.load()
            let snapshot = await installed
            guard !Task.isCancelled else { return }
            matchStats = snapshot.flatMap { $0.matches(patch: data.catalog.patch) ? $0 : nil }
            tierReports.refreshPublisherReport()
            if isLive || isPreview || champSelectSession != nil { prefetchIconsIfNeeded() }
            dataStatus = data.status; matchState.catalogCheck = nil; reanalyze()
            recomputeChampSelectAdvice()
        }
    }
}
