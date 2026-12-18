import Foundation
import MayhemDomainCore
import MayhemLiveCore
import RiftCore

extension MayhemLiveStore {
    struct PairingKey: Equatable {
        let championID: String
        let patchFamily: String
    }

    @MainActor final class PairingState {
        var pairingKey: PairingKey?
        fileprivate var pairingRequest: Task<Void, Never>?
        fileprivate var nextPairingAttempt = Date.distantPast
    }

    var activeMatchStats: MayhemLocalMatchStats? {
        guard data.loaded, data.allowsPatchMatchedStats, let matchStats, matchStats.matches(patch: data.catalog.patch),
              context?.patch.map({ matchStats.matches(patch: $0) }) != false else { return nil }
        return matchStats
    }

    var pairingGuideURL: URL {
        let guide = URL(string: "\(PublicOrigins.pairingPage)/en/kr/mayhem")!
        guard let id = data.canonicalChampionID(for: context?.championKey ?? matchState.lastChampion) else { return guide }
        return guide.appending(queryItems: [URLQueryItem(name: "champion", value: id)])
    }

    private var catalogMatchesLivePatch: Bool {
        guard let live = context?.patch else { return true }
        guard let loaded = data.catalog.patch else { return false }
        let family = #/([0-9]{1,3})\.([0-9]{1,3})(?:\.[0-9]{1,3})?/#
        guard let a = live.wholeMatch(of: family), let b = loaded.wholeMatch(of: family) else { return false }
        return a.1 == b.1 && a.2 == b.2
    }

    var activePairingKey: PairingKey? {
        guard data.loaded, data.allowsPatchMatchedStats, let patch = data.catalog.patch,
              let champ = context?.championKey, let id = data.canonicalChampionID(for: champ) else { return nil }
        let family = patch.split(separator: ".").prefix(2).joined(separator: ".")
        guard catalogMatchesLivePatch else { return nil }
        return PairingKey(championID: id, patchFamily: family)
    }

    /// One public champion guide serves every card in the match. Offer changes
    /// and held selections only affect how the downloaded reference is displayed.
    @discardableResult
    func refreshPairing(now: Date = Date()) -> Task<Void, Never>? {
        guard let key = activePairingKey else { return nil }
        if key != pairings.pairingKey {
            pairings.pairingRequest?.cancel()
            pairings.pairingRequest = nil
            pairings.pairingKey = key
            pairingGuide = nil
            pairings.nextPairingAttempt = .distantPast
        }
        guard pairings.pairingRequest == nil, now >= pairings.nextPairingAttempt else { return nil }
        pairings.nextPairingAttempt = now.addingTimeInterval(300)
        pairingGuide = nil
        pairings.pairingRequest = Task { [weak self, fetchPairings] in
            let guide = try? await fetchPairings(key.championID)
            guard !Task.isCancelled, let self, self.pairings.pairingKey == key else { return }
            self.pairings.pairingRequest = nil
            if let guide, guide.patch.split(separator: ".").prefix(2).joined(separator: ".") == key.patchFamily {
                self.pairings.nextPairingAttempt = now.addingTimeInterval(6 * 3600)
                self.offers.invalidateDrawPool()
                self.pairingGuide = guide
            }
            self.reanalyze()
        }
        return pairings.pairingRequest
    }

    func pairingRow(for cardID: Int) -> MayhemPairingGuide.Row? {
        guard let key = activePairingKey, key == pairings.pairingKey, let row = pairingGuide?.rows[cardID],
              row.card.id == cardID, data.catalog.augments[cardID]?.name == row.card.name else { return nil }
        return row
    }

    func pairingPickCount(for cardID: Int) -> Int? { pairingRow(for: cardID)?.championPicks }
    func pairingChampionTier(for cardID: Int) -> String? { pairingRow(for: cardID)?.championTier }

    /// Champion badges require a reliable pick sample (>=25 when reported),
    /// falling back explicitly to the overall tier (`isChampionSpecific == false`) when sparse.
    func pairingBadgeRating(for cardID: Int) -> (value: String, isChampionSpecific: Bool)? {
        guard let row = pairingRow(for: cardID) else { return nil }
        if let champ = row.reliableChampionTier { return (champ, true) }
        if let overall = row.overallTier { return (overall, false) }
        if let champ = row.championTier { return (champ, true) }
        return nil
    }

    var augmentTierLookupPending: Bool { activePairingKey != nil && pairings.pairingRequest != nil && pairingGuide == nil }

    func importedTier(for id: Int, championKey: String) -> ARAMTierEvidence? {
        guard data.loaded, data.allowsPatchMatchedStats, catalogMatchesLivePatch else { return nil }
        return tierReports.row(for: id, championKey: championKey, catalog: data.catalog)
    }

    func aramMayhemRating(for id: Int) -> (value: String, detail: String)? {
        guard let sample = context, let row = importedTier(for: id, championKey: sample.championKey) else { return nil }
        let scope = row.championKey == nil ? "all champions" : championName(sample.championKey)
        if row.sourceSnapshot, let start = row.windowStart, let end = row.windowEnd {
            return (row.grade, "ARAM Mayhem tier \(row.grade) for \(scope) · \(start) to \(end) · patch \(row.patch)")
        }
        return (row.grade, "ARAM Mayhem tier \(row.grade) for \(scope) · imported for patch \(row.patch)")
    }

    /// Champion-first ARAM Mayhem tier for overlay badges and details:
    /// prefers user-imported champion tier, then local champion-specific match stats (173 champs),
    /// and falls back to the all-champions overall table (clearly flagged as `isChampionSpecific = false`).
    func aramMayhemBadgeRating(for id: Int) -> (value: String, detail: String, isChampionSpecific: Bool)? {
        guard let sample = context else { return nil }
        if let row = importedTier(for: id, championKey: sample.championKey), row.championKey != nil {
            return (row.grade, "ARAM Mayhem tier \(row.grade) for \(championName(sample.championKey)) · imported for patch \(row.patch)", true)
        }
        if let champTier = championAugmentEstimate(for: id, championKey: sample.championKey) {
            return (champTier.grade, champTier.detail, true)
        }
        if let overall = aramMayhemRating(for: id) {
            return (overall.value, overall.detail, false)
        }
        return nil
    }

    func tierComparisons(for sample: MayhemContext) -> [MayhemCardTierComparison] {
        MayhemCardTierComparison.make(for: sample, pairingPatch: pairingGuide?.patch,
            pairingRow: { context?.championKey == sample.championKey ? pairingRow(for: $0) : nil },
            importedTier: { importedTier(for: $0, championKey: sample.championKey) })
    }

    var currentAugmentSlot: Int {
        MayhemMetaPriors.slot(level: context?.level, heldCount: heldIDs.count)
    }

    var currentMetaPriors: MayhemMetaPriors? {
        guard data.allowsPatchMatchedStats, catalogMatchesLivePatch,
              metaPriors.matches(patch: data.catalog.patch) else { return nil }
        return metaPriors
    }

    func empiricalItemPickRates(for championKey: String) -> [Int: Double] {
        currentMetaPriors?.empiricalItemPickRates(for: championKey) ?? [:]
    }

    func augmentPriors(for id: Int) -> MayhemMetaPriors? {
        guard let priors = currentMetaPriors, let card = data.catalog.augments[id],
              card.id == id, priors.matches(card) else { return nil }
        return priors
    }

    func championAugmentEstimate(for id: Int, championKey: String)
        -> MayhemMetaPriors.ChampionEstimate? {
        MayhemMetaPriors.estimate(for: id, championKey: championKey, catalog: data.catalog,
                                  stats: activeMatchStats, priors: augmentPriors(for: id))
    }

    func pairingHasHeldPartner(for cardID: Int) -> Bool {
        guard heldConfirmed, let row = pairingRow(for: cardID) else { return false }
        return row.partners.contains { heldIDs.contains($0.id) && data.catalog.augments[$0.id]?.name == $0.name }
    }

    func pairingPartners(for cardID: Int) -> [String] {
        guard let row = pairingRow(for: cardID) else { return [] }
        let matches = row.partners.filter { data.catalog.augments[$0.id]?.name == $0.name }
        let held = heldConfirmed ? Set(heldIDs) : []
        return (matches.filter { held.contains($0.id) } + matches.filter { !held.contains($0.id) }).map(\.name)
    }
}
