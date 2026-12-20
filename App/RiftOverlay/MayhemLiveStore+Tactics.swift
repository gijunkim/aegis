import AppKit
import MayhemDomainCore
import MayhemLiveCore

extension MayhemLiveStore {
    struct Member: Hashable {
        let key: String
        let enemy: Bool
    }

    @MainActor final class TacticalState {
        struct ShardPricingSnapshot {
            struct StructuralKey: Equatable {
                let championKey: String
                let level: Int
                let ownedItems: [Int]
                let heldAugments: [Int]
                let heldConfirmed: Bool
                let buildIntent: MayhemBuildIntent
                let spellRanks: [String: Int]?
                let catalogRevision: Int
                let critBucket: Int?
            }

            let key: StructuralKey
            let liveStats: MayhemLivePlayerStats?
            let liveCrit: Double?
            let enemies: [MayhemPlayer]
        }

        var bridgeState: MayhemBridgeState?
        fileprivate var relicClock = MayhemRelicClock()
        var scoreboardRoster: MayhemScoreboardRoster?
        fileprivate var teamAugments: [Member: Set<Int>] = [:]
        fileprivate var dismissedTags: [Member: Set<Int>] = [:]
        var clockAudio = MayhemClockAudioGate()
        fileprivate var playingCue: NSSound?
        fileprivate var gateTracker = MayhemGateTracker()
        var prefetchedPortraits = Set<String>()
        fileprivate var visionReading: MayhemVisionReading?
        fileprivate var visionExpiry: Task<Void, Never>?
        fileprivate var lastVisionLog = Date.distantPast
        fileprivate var liveCrit: Double?
        fileprivate var shardPricing: ShardPricingSnapshot?
        var spikes = MayhemSpikeTracker()

        func clearShardPricingSnapshot() {
            shardPricing = nil
        }
    }

    var teamSignals: [String] { planCache.livePressure?.summonerSignals ?? [] }
    var teamWarnings: [String] { planCache.livePressure?.augmentWarnings ?? [] }

    var squadVisionRequest: MayhemVisionRequest? {
        healthVisionEnabled || isPreview ? fightClock?.visionRequest : nil
    }

    /// Synchronous from the current poll. A dead target can't survive in a
    /// cached selection while a build, offer or image download is in flight.
    var targetPriority: MayhemTargetPriority.Selection? {
        guard data.loaded, isLive || isPreview, let context else { return nil }
        let selection = MayhemTargetPriority.rank(context: context, catalog: data.catalog)
        return selection.visible ? selection : nil
    }

    func prefetchEnemyPortraits(_ sample: MayhemContext) {
        guard started, !isPreview, let patch = data.catalog.patch else { return }
        for enemy in sample.enemies.prefix(5) {
            guard let id = data.canonicalChampionID(for: enemy.championKey),
                  tactics.prefetchedPortraits.insert(patch + "/" + id).inserted else { continue }
            Task(priority: .utility) { _ = await MayhemItemIconCache.shared.championImage(canonicalID: id, patch: patch) }
        }
    }

    private func updateSignal(_ clock: MayhemFightClock?) {
        let signal = clock?.signal
        let now = ProcessInfo.processInfo.systemUptime
        clockWindow = signal.flatMap { MayhemClockWindow($0, previous: clockWindow, uptime: now) }
        let audible = started && !isPreview && overlayEnabled && fightClockAudioEnabled &&
            GameWindow.frontmostPID != nil && !CommandLine.arguments.contains("--snapshot-preview") &&
            !Bundle.main.bundlePath.contains(".xctest")
        guard let name = tactics.clockAudio.transition(to: signal?.kind, uptime: now,
            enabled: fightClockAudioEnabled, live: audible),
            let sound = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        sound.volume = 0.22
        tactics.playingCue = sound
        sound.play()
    }

    func observeSquadVision(_ reading: MayhemVisionReading?, at now: Date = Date()) {
        tactics.visionExpiry?.cancel()
        tactics.visionExpiry = nil
        tactics.visionReading = nil
        guard var clock = fightClock else { return }
        if let reading, reading.valid(for: squadVisionRequest, at: now) {
            if canLogMatch, reading.capturedAt.timeIntervalSince(tactics.lastVisionLog) >= 5 {
                tactics.lastVisionLog = reading.capturedAt
                sessionLogger.log("squad_vision", at: reading.capturedAt, fields: reading.fields)
            }
            clock.applyVision(reading.squad, enemies: reading.enemies)
            if reading.squad.confidence == .confirmed || reading.enemies.confidence == .confirmed {
                tactics.visionReading = reading
                // Expire independently of API polls, including a hung capture.
                let delay = MayhemVisionReading.maxAge - now.timeIntervalSince(reading.capturedAt)
                tactics.visionExpiry = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(max(0, delay))) } catch { return }
                    guard !Task.isCancelled, self?.tactics.visionReading?.capturedAt == reading.capturedAt else { return }
                    self?.observeSquadVision(nil)
                }
            }
        } else {
            clock.applyVision()
        }
        guard fightClock != clock else { return }
        updateSignal(clock)
        fightClock = clock
    }

    func observeTactics(_ sample: MayhemContext, clock: MayhemFightClock?, crit: Double?, bridge: MayhemBridgeState? = nil) {
        if var bridge {
            bridge.firstWaveSpawnTime = bridge.firstWaveSpawnTime ?? tactics.bridgeState?.firstWaveSpawnTime
            tactics.bridgeState = bridge
        } else { tactics.bridgeState?.momentum = nil }
        var clock = clock
        if clock?.wave != nil {
            if tactics.bridgeState?.firstWaveSpawnTime != nil || !tactics.relicClock.deadlines.isEmpty {
                clock?.wave = MayhemWaveClock(gameTime: sample.gameTime, firstWaveSpawnTime: tactics.bridgeState?.firstWaveSpawnTime,
                                              mode: .kiwi, relicDeadlines: tactics.relicClock.deadlines)
            }
            clock?.bridge = tactics.bridgeState
            clock?.gold = sample.gold
        }
        if let tipInventory = coaching.tipInventory, tipInventory != sample.ownedItemIDs.sorted() {
            self.coaching.tipInventory = nil
            liveTip = nil
        }
        let gate = tactics.gateTracker.update(clock: clock, time: sample.gameTime)
        clock?.gate = gate
        if let reading = tactics.visionReading {
            if reading.valid(for: clock?.visionRequest, at: Date()) {
                clock?.applyVision(reading.squad, enemies: reading.enemies)
            } else {
                tactics.visionExpiry?.cancel()
                tactics.visionExpiry = nil
                tactics.visionReading = nil
            }
        }
        if fightClock != clock {
            updateSignal(clock)
            if clock?.order == .shop && fightClock?.order != .shop { coaching.deathSequence += 1 }
            if liveTip?.remainsRelevant(from: fightClock, to: clock) == false { liveTip = nil; coaching.tipInventory = nil }
            fightClock = clock
        }
        tactics.liveCrit = crit
        if data.loaded {
            let alert = tactics.spikes.observe(sample, catalog: data.catalog)
            if spike != alert { spike = alert }
        }
    }

    private static func shardCritBucket(_ crit: Double?) -> Int? {
        guard let crit, crit.isFinite, crit >= 0 else { return nil }
        if crit >= 1 { return 21 }
        return Int((crit * 20).rounded(.down))
    }

    func refreshShards() {
        let ranked: [MayhemShardAdvice]
        if let context, data.loaded, !shardCards.isEmpty, isLive || isPreview {
            let effectiveCrit = context.liveStats?.critChance ?? tactics.liveCrit
            let structuralKey = TacticalState.ShardPricingSnapshot.StructuralKey(
                championKey: context.championKey,
                level: context.level,
                ownedItems: context.ownedItemIDs.sorted(),
                heldAugments: context.heldAugmentIDs.sorted(),
                heldConfirmed: context.heldSelectionConfirmed,
                buildIntent: context.buildIntent,
                spellRanks: context.spellRanks,
                catalogRevision: data.revision,
                critBucket: Self.shardCritBucket(effectiveCrit)
            )
            // Keep a steady live-stat and opponent baseline while a Stat Anvil
            // stays open so transient combat buffs and enemy shop ticks do not
            // make shard scores jump every 750 ms. Own structural changes
            // (items, level, augments, intent, crit cap/step) refresh immediately.
            let pricing: TacticalState.ShardPricingSnapshot
            if let existing = tactics.shardPricing, existing.key == structuralKey,
               existing.liveStats != nil || context.liveStats == nil {
                pricing = existing
            } else {
                pricing = .init(key: structuralKey, liveStats: context.liveStats,
                                liveCrit: tactics.liveCrit, enemies: context.enemies)
                tactics.shardPricing = pricing
            }
            var stableContext = context
            stableContext.enemies = pricing.enemies
            ranked = MayhemStatAnvil.rank(shardCards.map(\.shard), context: stableContext, catalog: data.catalog,
                                          liveCritChance: pricing.liveCrit, liveStats: pricing.liveStats)
        } else {
            tactics.clearShardPricingSnapshot()
            ranked = []
        }
        if shardAdvice != ranked { shardAdvice = ranked }
    }

    func applyTeamAugments(to sample: inout MayhemContext) {
        func updated(_ player: MayhemPlayer, enemy: Bool) -> MayhemPlayer {
            var entry = player
            if let known = tactics.teamAugments[Member(key: player.championKey, enemy: enemy)] {
                entry.augments = known.sorted()
            }
            return entry
        }
        sample.allies = sample.allies.map { updated($0, enemy: false) }
        sample.enemies = sample.enemies.map { updated($0, enemy: true) }
    }

    func toggleTeamAugment(_ id: Int, championKey: String, enemy: Bool) {
        guard var sample = context, isLive || isPreview, data.catalog.augments[id] != nil,
              !isIgnoredSkillEmpowermentAugment(id), let player = (enemy ? sample.enemies : sample.allies).first(where: { $0.championKey == championKey }) else { return }
        let member = Member(key: championKey, enemy: enemy)
        var ids = Set(player.augments)
        if ids.remove(id) != nil {
            tactics.dismissedTags[member, default: []].insert(id)
        } else {
            guard ids.count < 5 else { return }
            tactics.dismissedTags[member]?.remove(id)
            ids.insert(id)
        }
        tactics.teamAugments[member] = ids
        applyTeamAugments(to: &sample)
        context = sample
        reanalyze()
    }

    func observeScoreboard(_ result: ScannedHints) {
        guard let scan = result.relicScan, !result.choiceVisible, !result.anvilVisible, result.shards.isEmpty,
              result.cards.isEmpty, var sample = context, isLive || isPreview else { return }
        let matches = result.scoreboardAugments
        if canLogMatch {
            let diagnostics = result.scoreboardDiagnostics
            var fields: MayhemSessionLogger.Fields = [
                "visible": scan.scoreboardVisible, "matchedChampions": matches.count,
                "matchedAugments": matches.values.reduce(0) { $0 + $1.count },
                "locatedRows": diagnostics.locatedRows, "candidateIslands": diagnostics.candidateIslands,
                "phase": diagnostics.phase.rawValue, "scoreRows": diagnostics.scoreRows,
                "templateCount": diagnostics.templateCount, "candidateHits": diagnostics.candidateHits,
                "bestScore": (diagnostics.bestScore * 100).rounded() / 100,
                "relicTimers": scan.readings.count, "scanMs": result.scoreboardMs ?? 0
            ]
            if diagnostics.locatedRows > 0 {
                fields["topScore"] = (diagnostics.bestScore * 1000).rounded() / 1000
                fields["secondScore"] = (diagnostics.secondScore * 1000).rounded() / 1000
                fields["topMargin"] = (diagnostics.topMargin * 1000).rounded() / 1000
                fields["topGroupSize"] = diagnostics.topGroupSize
                if let art = diagnostics.art {
                    fields["sharedArtGroups"] = art.sharedGroups
                    fields["templatePairsAbove91"] = art.pairsAbove91
                    fields["maxTemplateCosine"] = (Double(art.highestCosine) * 1000).rounded() / 1000
                }
                fields["rejectedSharedArt"] = diagnostics.rejectedSharedArt
                fields["rejectedMargin"] = diagnostics.rejectedMargin
                fields["rejectedDuplicate"] = diagnostics.rejectedDuplicate
                fields["rejectedScore"] = diagnostics.rejectedScore
                fields["rejectedLocation"] = diagnostics.rejectedLocation
                fields["rejectedOverflow"] = diagnostics.rejectedOverflow
            }
            sessionLogger.log("scoreboard_scan", at: result.capturedAt, fields: fields)
        }
        let offset = result.capturedAt.timeIntervalSince(sample.capturedAt)
        guard (-3...5).contains(offset) else { return }
        let captureTime = sample.gameTime + offset
        tactics.relicClock.observe(scan, at: captureTime)
        if !scan.readings.isEmpty, !tactics.relicClock.deadlines.isEmpty, fightClock?.wave != nil {
            fightClock?.wave = MayhemWaveClock(gameTime: captureTime, firstWaveSpawnTime: tactics.bridgeState?.firstWaveSpawnTime,
                                               mode: .kiwi, relicDeadlines: tactics.relicClock.deadlines)
        }
        guard scan.scoreboardVisible, !matches.isEmpty else { return }
        let keys = ([sample.championKey] + (sample.allies + sample.enemies).map(\.championKey))
        var changed = false
        for (key, ids) in matches where key != sample.championKey && keys.filter({ $0 == key }).count == 1 {
            let member = Member(key: key, enemy: sample.enemies.contains { $0.championKey == key })
            let previous = tactics.teamAugments[member] ?? []
            let observed = Set(ids.filter { data.catalog.augments[$0] != nil && !isIgnoredSkillEmpowermentAugment($0) }).subtracting(tactics.dismissedTags[member] ?? [])
            let updated = previous.union(observed)
            guard updated.count <= 5, previous != updated else { continue }
            tactics.teamAugments[member] = updated
            changed = true
        }
        if changed {
            applyTeamAugments(to: &sample)
            context = sample
            reanalyze()
        }
    }

    func clearScoreboard() {
        tactics.scoreboardRoster = nil
        tactics.teamAugments.removeAll()
        tactics.dismissedTags.removeAll()
        tactics.relicClock = MayhemRelicClock()
        planCache.livePressure = nil
        if var sample = context, (sample.allies + sample.enemies).contains(where: { !$0.augments.isEmpty }) {
            for i in sample.enemies.indices { sample.enemies[i].augments = [] }
            for i in sample.allies.indices { sample.allies[i].augments = [] }
            context = sample
        }
    }

    func clearTactics() {
        picker.anvilVisible = false
        picker.visibleRarities = [:]
        picker.stableShards.reset()
        tactics.clearShardPricingSnapshot()
        if !shardCards.isEmpty { shardCards = [] }
        if !shardAdvice.isEmpty { shardAdvice = [] }
        if !pivots.hunt.isEmpty || !pivots.diffs.isEmpty { pivots = .init() }
        tactics.visionExpiry?.cancel()
        tactics.visionExpiry = nil
        tactics.visionReading = nil
        tactics.lastVisionLog = .distantPast
        if fightClock != nil { fightClock = nil }
        tactics.gateTracker = .init()
        updateSignal(nil)
        if spike != nil { spike = nil }
        tactics.liveCrit = nil
    }
}
