import AppKit
import RiftCore

/// Own the scanner, last valid game surface and scan loop for one app instance.
@MainActor final class MayhemCaptureCoordinator {
    private var task: Task<Void, Never>?
    private let scanner = CardScanner()
    private var capturedGameFrame: (frame: CGRect, layer: Int, pid: pid_t, at: Date)?

    func clearFrame() { capturedGameFrame = nil }

    func recordCapturedGameFrame(_ scan: ScannedHints, pid: pid_t, primaryScreenTop: CGFloat) {
        capturedGameFrame = scan.windowFrame.map { frame in
            let appKitFrame = GameWindow.appKitFrame(frame, primaryScreenTop: primaryScreenTop)
            return (appKitFrame, scan.windowLayer, pid, scan.capturedAt)
        }
    }

    func capturedGameSurface(now: Date, frontmostPID: pid_t?) -> GameSurface? {
        guard let capture = capturedGameFrame, (0..<2).contains(now.timeIntervalSince(capture.at)),
              frontmostPID == capture.pid else { return nil }
        return GameSurface(frame: capture.frame, layer: capture.layer, foreground: true)
    }

    func stop() {
        task?.cancel()
        task = nil
        let scanner = self.scanner
        Task(priority: .utility) { await scanner.releaseIdleResources() }
    }

    func startIfNeeded(store: MayhemLiveStore) {
        guard task == nil else { return }
        task = Task { [weak self, weak store] in
            var cachedCatalogRevision = -1
            var cachedScanCatalog: [AugmentRating] = []
            while !Task.isCancelled, let self, let store {
                guard GameWindow.isRunning else {
                    await self.scanner.releaseIdleResources()
                    self.task = nil
                    return
                }
                let currentPermission = CGPreflightScreenCaptureAccess()
                if store.permission != currentPermission { store.permission = currentPermission }
                if store.isLive, store.data.loaded, store.permission, let pid = GameWindow.frontmostPID, #available(macOS 14.0, *) {
                    let matchToken = store.matchGeneration
                    let patch = store.data.catalog.patch
                    if cachedCatalogRevision != store.data.revision {
                        cachedScanCatalog = store.data.catalog.augments.values
                            .filter { !store.isIgnoredSkillEmpowermentAugment($0.id) }
                            .sorted { $0.id < $1.id }
                            .map { AugmentRating(id: $0.id, name: $0.name, key: $0.name, tier: 0, rarity: 0) }
                        cachedCatalogRevision = store.data.revision
                    }
                    do {
                        let probe = !store.pickerVisible && store.tactics.scoreboardRoster != nil
                        let result = try await self.scanner.scan(pid: pid, catalog: cachedScanCatalog, recognitionLanguages: ["en-US"],
                            scanSkills: false, scanScoreboard: probe, scanRelicTimers: probe,
                            heldAugmentIcons: store.data.augmentIcons, heldEpoch: matchToken, matchLaneCount: store.matchLaneCount,
                            scoreboardRoster: store.tactics.scoreboardRoster,
                            visionRequest: store.squadVisionRequest)
                        guard !Task.isCancelled, store.matchGeneration == matchToken, store.data.loaded, store.data.catalog.patch == patch,
                              store.isLive, GameWindow.frontmostPID == pid else {
                            if !Task.isCancelled, store.matchGeneration == matchToken { store.observeSquadVision(nil) }
                            continue
                        }
                        store.recordCapturedGameFrame(result, pid: pid, primaryScreenTop: NSScreen.screens.first?.frame.maxY ?? 0)
                        if result.windowFrame != nil {
                            store.observePicker(result)
                            store.observeScoreboard(result)
                            if let reading = result.squadVision { store.observeSquadVision(reading) }
                        } else {
                            store.observeSquadVision(nil)
                            store.clearDetectedOffers(reason: "window_unavailable")
                        }
                    } catch {
                        guard !Task.isCancelled, store.matchGeneration == matchToken else { continue }
                        store.observeSquadVision(nil)
                        await self.scanner.invalidateSquadVision()
                        // A scanner failure is neither a dismissal nor evidence
                        // against an actual press. Wait for a real image.
                        store.clearDetectedOffers(reason: "scan_failed", allowRetry: GameWindow.frontmostPID == pid)
                    }
                    try? await Task.sleep(for: MayhemCadence.captureDelay(pickerVisible: store.pickerVisible))
                } else {
                    store.observeSquadVision(nil)
                    await self.scanner.invalidateSquadVision()
                    if store.picker.activeOfferSnapshot != nil || store.pickerVisible || (!store.manualOffers && !store.offeredIDs.isEmpty) { store.clearDetectedOffers() }
                    try? await Task.sleep(nanoseconds: MayhemCadence.idleCaptureNanoseconds)
                }
            }
        }
    }
}
