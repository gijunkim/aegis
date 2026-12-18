import Foundation

/// Reject stale lobby responses even across a rapid disable and re-enable.
@MainActor final class MayhemChampSelectPoller {
    private var task: Task<Void, Never>?
    private let client = MayhemLCUChampSelectClient()
    private var generation = UUID()

    func invalidate() { generation = UUID() }

    func stop() {
        task?.cancel()
        task = nil
    }

    func startIfNeeded(store: MayhemLiveStore) {
        guard task == nil else { return }
        let gen = UUID()
        generation = gen
        task = Task { [weak self, weak store] in
            defer {
                if !Task.isCancelled, let self, let store, self.generation == gen {
                    self.task = nil
                    store.champSelectSession = nil
                    store.champSelectAdvice = nil
                }
            }
            while !Task.isCancelled, let self, let store {
                guard store.champSelectEnabled, !store.isLive, LeagueClientSurface.isClientRunning else { return }
                let result = await self.client.pollSession()
                guard !Task.isCancelled, self.generation == gen, store.champSelectEnabled, !store.isLive else { return }
                if result.inChampSelect, let session = result.session {
                    let gainedFallbackKeys = store.draftState.fallbackChampionKeys.isEmpty && !result.fallbackKeys.isEmpty
                    store.draftState.fallbackChampionKeys = result.fallbackKeys
                    if gainedFallbackKeys || store.champSelectSession?.poolIdentity != session.poolIdentity {
                        store.champSelectSession = session
                        store.recomputeChampSelectAdvice()
                    } else if store.champSelectAdvice?.timeLeftSeconds != session.timeLeftSeconds {
                        // Countdown tick only — update timer without re-ranking or respawning portrait tasks.
                        store.champSelectSession = session
                        store.champSelectAdvice = store.champSelectAdvice?.updatingTimeLeft(session.timeLeftSeconds)
                    }
                    try? await Task.sleep(nanoseconds: 350_000_000)
                } else {
                    if store.champSelectSession != nil || store.champSelectAdvice != nil {
                        store.champSelectSession = nil
                        store.champSelectAdvice = nil
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            }
        }
    }
}
