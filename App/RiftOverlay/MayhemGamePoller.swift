import Foundation
import MayhemDomainCore

/// Keep one read in flight. An invalidated poll cannot publish a stale match.
@MainActor final class MayhemGamePoller {
    private var task: Task<Void, Never>?
    private let live = LiveClient()

    func stop() {
        task?.cancel()
        task = nil
    }

    func startIfNeeded(store: MayhemLiveStore, standbyStatus: String) {
        guard task == nil else { return }
        task = Task { [weak self, weak store] in
            while !Task.isCancelled, let self, let store {
                guard let gamePID = GameWindow.runningPID else {
                    store.enterStandby(status: standbyStatus)
                    self.task = nil
                    store.syncLiveWatchers()
                    return
                }
                var interval = MayhemCadence.backgroundPollNanoseconds
                do {
                    let feed = try await self.live.mayhemFeed(champions: store.data.catalog.champions)
                    var sample = feed.context
                    guard !Task.isCancelled else { return }
                    let newMatch = store.registerGamePoll(&sample, pid: gamePID)
                    store.tactics.scoreboardRoster = feed.scoreboardRoster
                    store.applyTeamAugments(to: &sample)
                    store.observeTactics(sample, clock: feed.clock, crit: feed.crit, bridge: feed.bridge)
                    store.scheduleCatalogCheck(newMatch: newMatch)
                    store.prefetchIconsIfNeeded()
                    store.prefetchEnemyPortraits(sample)
                    // Keep the slower one-second cadence on failure or in the background.
                    if store.overlayEnabled && GameWindow.frontmostPID == gamePID { interval = MayhemCadence.livePollNanoseconds }
                    if MayhemReviewPrivacy.recognized(sample.championKey, catalog: store.data.catalog),
                       store.guideRefreshIsDue(for: sample.championKey, newMatch: newMatch) {
                        store.guide.championKey = sample.championKey
                        store.matchState.lastGuideAttempt = Date()
                        store.guide.load(force: true)
                    }
                    sample.championName = store.championName(sample.championKey)
                    if store.context != sample { store.context = sample }
                    await store.recoverInterruptedSelection()
                    guard !Task.isCancelled else { return }
                    store.refreshPairing()
                    let liveStatus = "Live · \(sample.championName) · ARAM Mayhem"
                    if store.status != liveStatus { store.status = liveStatus }
                    store.reanalyze()
                    store.recordShopTransition(sample)
                    store.requestLiveTip()
                    if store.matchState.detailTask == nil {
                        let keys = [sample.championKey] + sample.allies.map(\.championKey) + sample.enemies.map(\.championKey)
                        store.matchState.detailTask = Task { [weak store] in
                            await store?.data.enrichChampions(keys, playerKey: sample.championKey)
                            store?.reanalyze()
                            store?.matchState.detailTask = nil
                        }
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    // Hide stale advice immediately. A transport outage cannot
                    // erase a proven four-lane layout in the same game process.
                    store.enterStandby(status: standbyStatus, matchEnded: GameWindow.runningPID != gamePID)
                }
                try? await Task.sleep(nanoseconds: interval)
            }
        }
    }
}
