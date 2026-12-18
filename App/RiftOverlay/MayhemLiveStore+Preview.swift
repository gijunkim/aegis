import Foundation
import MayhemDomainCore
import MayhemLiveCore
import MayhemSubscriptionAI

extension MayhemLiveStore {
    func startPreview() {
        setPreview(magic: true)
        setPreviewChampSelect(
            localKey: "jinx",
            allyKeys: ["lux", "xerath", "ezreal", "brand"],
            benchKeys: ["poppy", "kayle", "sona", "ashe", "garen"]
        )
    }

    func setPreview(magic: Bool, champion: String = "kayle", conversion: MayhemStatConversion.Direction? = nil) {
        guard isPreview else { return }
        resetSelections()
        let current = context?.championKey == champion ? buildIntent : .auto
        let enemies = magic ? ["veigar", "brand", "lux", "morgana", "xerath"] : ["yasuo", "yone", "jax", "tryndamere", "masteryi"]
        let allies = [champion == "jinx" ? "ashe" : "jinx", "lux", "sona", "teemo"]
        if let conversion, let augment = data.catalog.augments.values.first(where: { $0.statConversion?.direction == conversion }) {
            heldIDs = [augment.id]
        }
        context = MayhemContext(championKey: champion, championName: championName(champion), gold: 2200, level: 11, gameTime: champion == "volibear" ? 0 : 720,
            allies: allies.enumerated().map { MayhemPlayer(championKey: $1, name: championName($1), level: 11, isDead: $0 >= 2) },
            enemies: enemies.map { MayhemPlayer(championKey: $0, name: championName($0), level: 11, isDead: false) }, ownedItemIDs: champion == "volibear" ? [] : [MayhemItemID.berserkersGreaves], heldSelectionConfirmed: true, buildIntent: current)
        heldConfirmed = true
        selection.previewHeldComplete = true
        if started { refreshPairing() }
        if MayhemReviewPrivacy.recognized(champion, catalog: data.catalog),
           guide.championKey != champion || guide.fetchedAt == nil && !guide.loading {
            guide.championKey = champion
            guide.load()
        }
        status = "PREVIEW · example compositions, real catalog · no game connection"
        let wave = MayhemWaveClock(gameTime: context?.gameTime ?? 720, firstWaveSpawnTime: 50, mode: .kiwi)
        fightClock = .project(selfTimer: 0, team: [6, 12], enemies: [], wave: wave, healthFraction: 0.63,
            squad: .init(allyHPFractions: [0.38, 0.76], ready: [false, true], confidence: .confirmed))
        liveTip = .init(category: .fight, urgency: .action, headline: "Wait for both returns",
                        tip: magic ? "Dodge the first volley. Save your range for the wave." :
                            "Keep your distance. Let their first dash land on your frontline.",
                        focus: "Clear safely until the fight is even")
        reanalyze()
        Task { await data.enrichChampions([champion] + allies + enemies, playerKey: champion); reanalyze() }
    }

    func setTacticalPreview(_ sample: MayhemContext, future: [Int], pivots: MayhemPivots, tip: SubscriptionLiveTip? = nil) {
        guard isPreview, !started else { return }
        context = sample
        liveTip = tip
        heldIDs = sample.heldAugmentIDs
        heldConfirmed = sample.heldSelectionConfirmed
        offeredIDs = sample.offeredAugmentIDs
        picker.visibleRarities = [MayhemAugmentID.etherealWeapon: "Gold", MayhemAugmentID.scopierWeapons: "Gold", MayhemAugmentID.typhoon: "Silver"]
        analysis = MayhemCoachEngine.analyze(context: sample, catalog: data.catalog)
        planCache.cachedFutureItems = future
        planCache.cachedBuildItems = MayhemCoachEngine.projectedBuild(itemIDs: future, context: sample, catalog: data.catalog)
        planCache.livePressure = MayhemBuildPlanner.pressure(sample, data.catalog)
        self.pivots = pivots
    }

    func setPreviewOffers(_ ids: [Int]) {
        guard isPreview else { return }
        let valid = ids.filter { data.catalog.augments[$0] != nil && !isIgnoredSkillEmpowermentAugment($0) && !heldIDs.contains($0) }.prefix(4)
        manualOffers = true
        offeredIDs = Array(valid)
        reanalyze()
    }

    func setPreviewChampSelect(localKey: String, allyKeys: [String], benchKeys: [String], timeLeft: Int = 26) {
        guard isPreview, data.loaded else { return }
        let localID = data.numericChampionID(forKey: localKey) ?? 0
        let allies = allyKeys.compactMap { data.numericChampionID(forKey: $0) }
        let bench = benchKeys.compactMap { data.numericChampionID(forKey: $0) }
        guard localID > 0 else { return }
        champSelectSession = MayhemChampSelectSession(
            localChampionID: localID,
            allyChampionIDs: allies,
            benchChampionIDs: bench,
            timeLeftSeconds: timeLeft,
            queueLabel: "ARAM Mayhem"
        )
        recomputeChampSelectAdvice()
    }

    func swapPreviewChampSelect(to candidateID: Int) {
        guard isPreview, let current = champSelectSession, current.localChampionID != candidateID else { return }
        var bench = current.benchChampionIDs.filter { $0 != candidateID }
        if current.localChampionID > 0 { bench.insert(current.localChampionID, at: 0) }
        champSelectSession = MayhemChampSelectSession(
            localChampionID: candidateID,
            allyChampionIDs: current.allyChampionIDs,
            benchChampionIDs: bench,
            timeLeftSeconds: current.timeLeftSeconds,
            queueLabel: current.queueLabel
        )
        recomputeChampSelectAdvice()
    }
}
