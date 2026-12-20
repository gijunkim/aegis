import Foundation
import MayhemDomainCore
import MayhemLiveCore

extension MayhemLiveStore {
    struct BuildIdentity: Equatable {
        let intent: MayhemBuildIntent
        let owned: [Int]
        let planned: [Int]
        let source: String
        let reason: String?
        let concept: String?
        let pressure: MayhemBuildPlanner.Pressure?
    }

    struct ScanIdentity: Equatable {
        var visible = false
        var observed: [Int] = []
        var confirmed: [Int] = []
    }
    struct CardScore: Equatable {
        let id: Int
        let tier: String?
        let score: Int?
    }
    struct OfferIdentity: Equatable {
        let intent: MayhemBuildIntent
        let cards: [CardScore]
        let fresh: Bool
        let best: Int?
        let reroll: MayhemRerollHistory.Decision
        let rarities: [Int: String]
        let held: [Int]
        let recommendations: [Int: MayhemAugmentItemGuide.ResolvedRecommendation]
        let partners: [Int: String]
        let pending: [Int]
    }
    struct LobbyIdentity: Equatable {
        let intent: MayhemBuildIntent
        let pool: MayhemChampSelectSession.PoolIdentity
        let recommended: Int?
        let action: String
        let topIDs: [Int]
        let scores: [Double?]
        let compDeltas: [Double]
    }

    @MainActor final class Journal {
        fileprivate var resetTracker = MayhemResetTracker()
        var loggingMatch = false
        var loggedScan = ScanIdentity()
        var lastLoggedPickerFrame = Date.distantPast
        var loggedOffer: OfferIdentity?
        fileprivate var loggedBuild: BuildIdentity?
        fileprivate var loggedHUDKeys = false
        fileprivate var loggedHeld: (ids: [Int], coverage: MayhemHeldAugmentCoverage, status: String, inferred: [Int])?
        var loggedLobby: LobbyIdentity?
    }

    var canLogMatch: Bool { journal.loggingMatch && !isPreview && context != nil }

    func beginMatchLog(_ sample: MayhemContext) {
        journal.loggedLobby = nil
        journal.resetTracker = .init()
        journal.loggingMatch = true
        journal.loggedScan = ScanIdentity()
        journal.loggedOffer = nil
        journal.loggedBuild = nil
        journal.loggedHUDKeys = false
        journal.loggedHeld = (heldIDs, heldCoverage, heldDetectionStatus, inferredPicks)
        sessionLogger.beginSession(label: sample.championKey)
        sessionLogger.log("match_start", fields: [
            "engineBuild": AegisRelease.build, "engineVersion": AegisRelease.version,
            "champion": sample.championKey, "allies": sample.allies.map(\.championKey),
            "enemies": sample.enemies.map(\.championKey), "catalogPatch": data.catalog.patch,
            "hasMatchStats": activeMatchStats != nil, "hasMetaPriors": (currentMetaPriors?.version ?? 0) > 0
        ])
    }

    func recordShopTransition(_ sample: MayhemContext) {
        guard canLogMatch, let fields = journal.resetTracker.observe(sample, clock: fightClock,
              next: overlayNextCoreItemID, catalog: data.catalog) else { return }
        sessionLogger.log("game_poll", fields: fields)
    }

    func logLobby(_ session: MayhemChampSelectSession, advice: MayhemChampSelectRecommendation) {
        let pick = advice.featuredPick
        let action: String
        if advice.shouldSwap { action = "swap" }
        else if advice.currentPick != nil { action = "keep" }
        else { action = pick == nil ? "wait" : "pick" }
        let top = advice.candidates.prefix(3)
        let identity = LobbyIdentity(intent: draftIntent, pool: session.poolIdentity, recommended: pick?.id, action: action,
                                    topIDs: top.map(\.id), scores: top.map(\.compositeScore), compDeltas: top.map(\.compDelta))
        guard journal.loggedLobby != identity else { return }
        if journal.loggedLobby == nil { sessionLogger.beginSession(label: "champ-select") }
        journal.loggedLobby = identity
        let candidates: [MayhemSessionLogger.Fields] = top.map {
            ["key": $0.championKey, "tier": $0.tier, "score": $0.compositeScore, "note": $0.reason,
             "swapDelta": $0.swapDelta, "swapWarning": $0.swapWarning]
        }
        let bench = session.benchChampionIDs.compactMap { id in
            advice.candidates.first { $0.id == id }?.championKey
        }
        sessionLogger.log("champ_select", intent: identity.intent, fields: [
            "localKey": advice.currentPick?.championKey, "allyKeys": advice.teamSummary.allyKeys,
            "benchKeys": bench, "recommendedKey": pick?.championKey, "action": action,
            "reason": pick?.reason ?? advice.headline, "heroDetail": pick?.heroDetail, "topCandidates": candidates,
            "personalCardIDs": session.personalCardIDs, "allyChampionIDs": session.allyChampionIDs,
            "benchChampionIDs": session.benchChampionIDs, "localChampionID": session.localChampionID,
            "winCondition": advice.winCondition, "bestBench": advice.bestBench?.championKey,
            "benchDelta": advice.bestBench?.swapDelta, "swapWarning": advice.bestBench?.swapWarning
        ])
    }

    func recordActiveOffer() {
        guard canLogMatch else { return }
        guard !offeredIDs.isEmpty else { journal.loggedOffer = nil; return }
        _ = cachedOfferSnapshot
    }

    func logOffer(_ snapshot: OverlayOfferSnapshot, fresh: Bool) {
        guard !offeredIDs.isEmpty else { journal.loggedOffer = nil; return }
        let scores = offeredIDs.map { id in
            CardScore(id: id, tier: snapshot.ratings[id]?.tier, score: snapshot.ratings[id]?.score)
        }
        let best = offeredIDs.first { snapshot.presentations[$0]?.suggested == true }
        let reroll = snapshot.reroll
        let identity = OfferIdentity(intent: context?.buildIntent ?? .auto, cards: scores, fresh: fresh, best: best, reroll: reroll,
                                     rarities: snapshot.rarities, held: heldIDs, recommendations: snapshot.recommendations,
                                     partners: snapshot.heldPartners, pending: picker.pendingRerolls.keys.sorted())
        guard journal.loggedOffer != identity else { return }
        journal.loggedOffer = identity
        let entries: [MayhemSessionLogger.Fields] = scores.map { card in
            let lane = reroll.lanes.first { $0.id == card.id }
            return ["id": card.id, "name": augmentName(card.id), "tier": card.tier, "score": card.score,
             "rarity": snapshot.rarities[card.id], "rerollEV": lane?.gain, "drawPoolSize": lane?.poolSize,
             "limitedDraws": lane?.limitedCount, "supportedEV": lane?.supportedGain,
             "rerollReason": lane?.reason, "cue": reroll.cue(for: card.id),
             "confidence": snapshot.ratings[card.id]?.confidence.rawValue,
             "pivot": pivots.diffs[card.id]?.label ?? snapshot.recommendations[card.id]?.pivot, "avoid": snapshot.recommendations[card.id]?.avoid,
             "heldPartner": snapshot.heldPartners[card.id], "bonusTag": snapshot.ratings[card.id]?.bonusTag,
             "recommendedItems": snapshot.recommendations[card.id]?.items.map(\.id) ?? []]
        }
        sessionLogger.log("offer_scored", intent: identity.intent, fields: [
            "gameTime": context?.gameTime, "hasFreshCompleteOffer": fresh, "bestCardID": best,
            "bestCardName": best.map(augmentName), "shouldConsiderReroll": snapshot.shouldConsiderReroll, "rerollCardID": reroll.target,
            "rerollHeadline": reroll.headline, "rerollEV": reroll.gain, "rerollReason": reroll.reason,
            "fallbackCardID": reroll.fallback, "spentLanes": reroll.spent, "heldIDs": heldIDs,
            "pendingIDs": identity.pending, "cards": entries
        ])
    }

    private var inferredPicks: [Int] {
        guard !selection.inferredHeldIDs.isEmpty else { return [] }
        let seen = Set(selectedTracker.state().heldAugmentIDs + selection.manualHeldAdditions)
        return heldIDs.filter { selection.inferredHeldIDs.contains($0) && !seen.contains($0) }
    }

    func logHeldIfChanged(source: String, diagnostics: MayhemHUDKeyDiagnostics? = nil) {
        guard canLogMatch, let sample = context else { return }
        let state = (heldIDs, heldCoverage, heldDetectionStatus, inferredPicks)
        let diag = journal.loggedHUDKeys ? nil : diagnostics
        if let loggedHeld = journal.loggedHeld {
            if loggedHeld == state && diag == nil { return }
            // Avoid spamming alternating unreadable-HUD messages when no picks changed.
            if diag == nil && loggedHeld.0 == state.0 && loggedHeld.1 == .unknown && state.1 == .unknown &&
                loggedHeld.3 == state.3 && source == "hud_panel" &&
                loggedHeld.2.hasPrefix("Selected augment") && state.2.hasPrefix("Selected augment") {
                return
            }
        }
        journal.loggedHeld = state
        var fields: MayhemSessionLogger.Fields = [
            "gameTime": sample.gameTime, "heldIDs": heldIDs, "heldNames": heldIDs.map(augmentName),
            "coverage": state.1.rawValue, "status": heldDetectionStatus, "source": source, "inferredIDs": state.3
        ]
        if let diag {
            journal.loggedHUDKeys = true
            fields["hudKeyDiag"] = ["w": diag.w, "h": diag.h, "lit": diag.lit, "examined": diag.examined,
                                    "q": diag.q, "wKey": diag.wKey, "e": diag.e, "r": diag.r, "ocr": diag.ocr]
        }
        sessionLogger.log("held_changed", fields: fields)
    }

    func logBuildIfChanged() {
        guard canLogMatch, let sample = context else { return }
        let planned = overlayFutureItemIDs
        let state = BuildIdentity(intent: sample.buildIntent, owned: sample.ownedItemIDs, planned: planned, source: overlayBuildSource,
                                  reason: overlayBuildReason, concept: overlayHUDConcept, pressure: planCache.livePressure)
        if let loggedBuild = journal.loggedBuild, loggedBuild == state { return }
        journal.loggedBuild = state
        // Keep the visible evidence at the pivot. Final replay inventories
        // can include purchases that happened after the recommendation.
        func equipment(_ player: MayhemPlayer) -> MayhemSessionLogger.Fields {
            ["champion": player.championKey, "itemIDs": player.items, "level": player.level, "kills": player.kills, "augments": player.augments]
        }
        sessionLogger.log("build_changed", intent: state.intent, fields: [
            "gameTime": sample.gameTime, "level": sample.level, "gold": sample.gold,
            "enemies": sample.enemies.map(equipment), "allies": sample.allies.map(equipment),
            "nextCoreItemID": overlayNextCoreItemID, "buildSource": state.source,
            "hudReason": state.reason, "hudConcept": state.concept, "hudThreats": overlayThreats,
            "pressure": state.pressure?.telemetry, "alliedWounds": state.pressure?.alliedWounds,
            "ownedItemIDs": sample.ownedItemIDs, "ownedItemNames": sample.ownedItemIDs.map(name),
            "plannedItemIDs": planned, "plannedItemNames": planned.map(name), "heldNames": heldIDs.map(augmentName)
        ])
    }
}
