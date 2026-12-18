import Foundation
import MayhemLiveCore

extension MayhemOfferContext {
    /// Evaluate each distinct partner once. A disabled trigger or a known
    /// pick-order conflict takes precedence over other attractive pairings.
    public func curatedPair(for offeredID: Int) -> MayhemAegisRating.SynergySignal? {
        guard !heldIDs.isEmpty else { return nil }
        var pairs: [(id: Int, impact: MayhemAugmentSemantics.PairImpact)] = []
        let names = MayhemMetaPriors.bundled
        func identity(_ id: Int) -> String? { catalog.augments[id]?.name ?? names.name(for: id) }
        guard let offer = identity(offeredID), names.name(for: offeredID).map({ $0 == offer }) != false else { return nil }
        for held in Set(heldIDs) where held != offeredID {
            guard let partner = identity(held), names.name(for: held).map({ $0 == partner }) != false else { continue }
            guard let pair = MayhemAugmentSemantics.pairImpact(offered: offeredID, held: held,
                inventory: context?.ownedItemIDs ?? [], patch: context?.patch ?? catalog.patch,
                offeredName: offer, heldName: partner) else { continue }
            pairs.append((held, pair))
        }
        guard !pairs.isEmpty else { return nil }
        pairs.sort {
            if $0.impact.points == $1.impact.points { return $0.id < $1.id }
            return $0.impact.points < 0 || $1.impact.points < 0 ? $0.impact.points < $1.impact.points : $0.impact.points > $1.impact.points
        }
        let first = pairs[0]
        guard let partner = identity(first.id) else { return nil }
        if first.impact.points < 0 {
            let order = first.impact.orderConflict
            return .init(delta: first.impact.points, badgeTag: order ? "ORDER BUG" : "ANTI-SYNERGY",
                         pillText: "Clashes w/ \(partner)", isAntiSynergy: true,
                         summary: first.impact.reason, partnerIDs: [first.id])
        }
        let extra = (pairs.dropFirst().first { $0.impact != first.impact }?.impact.points ?? 0) / 2
        let total = min(13, first.impact.points + extra)
        let badge = total >= 9 ? "GOD COMBO" : (total >= 6 ? "STRONG COMBO" : "COMBO")
        let suffix = pairs.count > 1 ? " +\(pairs.count - 1)" : ""
        return .init(delta: total, badgeTag: badge, pillText: "Pairs w/ \(partner)\(suffix)",
                     positivePartner: partner, isAntiSynergy: false,
                     summary: first.impact.reason, partnerIDs: Set(pairs.map(\.id)))
    }

    /// Evaluates true excess synergy lift, multi-held combo stacking, and anti-synergy clashes
    /// across all confirmed held augments.
    public func synergy(for augmentID: Int, stats: @autoclosure () -> MayhemLocalMatchStats?,
                        priors: @autoclosure () -> MayhemMetaPriors?,
                        fallbackPartner: @autoclosure () -> String?) -> MayhemAegisRating.SynergySignal? {
        guard !heldIDs.isEmpty, championWarning(for: augmentID) == nil else { return nil }
        if let curated = curatedPair(for: augmentID) {
            return curated
        }
        let uniqueHeld = Set(heldIDs).subtracting([augmentID])
        var matches = stats()?.heldSynergyAnalysis(for: augmentID, heldIDs: Array(uniqueHeld), catalog: catalog) ?? []
        if let priors = priors() {
            for heldID in uniqueHeld.subtracting(matches.map(\.partnerID)) {
                guard let partner = catalog.augments[heldID], priors.matches(partner),
                      let pair = priors.pairSignal(firstID: augmentID, secondID: heldID) else { continue }
                matches.append(.init(partnerID: heldID, partnerName: partner.name, games: pair.games, winRate: pair.winRate,
                                     shrunkLift: pair.diff, scoreDelta: pair.points, isAntiSynergy: pair.points < 0))
            }
        }
        matches.sort {
            if abs($0.scoreDelta) != abs($1.scoreDelta) { return abs($0.scoreDelta) > abs($1.scoreDelta) }
            if $0.games != $1.games { return $0.games > $1.games }
            return $0.partnerID < $1.partnerID
        }
        let positives = matches.filter { !$0.isAntiSynergy }
        let clashes = matches.filter(\.isAntiSynergy)

        if !positives.isEmpty {
            let primary = positives[0]
            var totalDelta = primary.scoreDelta
            if positives.count >= 2 {
                totalDelta += max(2, (positives[1].scoreDelta + 1) / 2)
            }
            if let clash = clashes.first {
                totalDelta += clash.scoreDelta / 2
            }
            let clamped = max(-10, min(13, totalDelta))
            guard clamped > 0 else { return nil }
            let tag: String
            if positives.count >= 2 && clamped >= 9 { tag = "GOD COMBO" }
            else if primary.scoreDelta >= 8 { tag = "GOD COMBO" }
            else if positives.count >= 2 { tag = "\(positives.count)× COMBO" }
            else if primary.scoreDelta >= 6 { tag = "STRONG COMBO" }
            else { tag = "COMBO" }
            let pill = positives.count >= 2
                ? "Pairs w/ \(primary.partnerName) +\(positives.count - 1)"
                : "Pairs w/ \(primary.partnerName)"
            let partnerNames = positives.prefix(2).map(\.partnerName).joined(separator: " & ")
            let summary = positives.count >= 2
                ? "Multi-augment combo with \(partnerNames)"
                : (primary.scoreDelta >= 8 ? "High-synergy combo with \(primary.partnerName)" : "Pairs strongly with \(primary.partnerName)")
            return MayhemAegisRating.SynergySignal(
                delta: clamped, badgeTag: tag, pillText: pill, positivePartner: primary.partnerName, isAntiSynergy: false, summary: summary
            )
        }

        if let clash = clashes.first {
            return MayhemAegisRating.SynergySignal(
                delta: clash.scoreDelta,
                badgeTag: "ANTI-SYNERGY",
                pillText: "Clashes w/ \(clash.partnerName)",
                isAntiSynergy: true,
                summary: "Anti-synergy with your held \(clash.partnerName)"
            )
        }

        if let partner = fallbackPartner() {
            return MayhemAegisRating.SynergySignal(
                delta: 4,
                badgeTag: "COMBO",
                pillText: "Pairs w/ \(partner)", positivePartner: partner,
                isAntiSynergy: false,
                summary: "Pairs strongly with \(partner)"
            )
        }
        return nil
    }
}
