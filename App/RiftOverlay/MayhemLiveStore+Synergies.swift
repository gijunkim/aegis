import Foundation
import MayhemDomainCore
import MayhemLiveCore

extension MayhemLiveStore {
    func compProfile(for sample: MayhemContext) -> MayhemCompAugmentFit.MatchProfile {
        if let cached = planCache.cachedCompProfile, cached.revision == data.revision, cached.context == sample {
            return cached.value
        }
        let value = MayhemCompAugmentFit.profile(context: sample, catalog: data.catalog)
        planCache.cachedCompProfile = (sample, data.revision, value)
        return value
    }

    func recommendedItems(for augmentID: Int, limit: Int = 5) -> MayhemAugmentItemGuide.ResolvedRecommendation? {
        itemGuide.recommend(for: augmentID, context: context, catalog: data.catalog,
                            plannedItemIDs: overlayBuildItemIDs, matchStats: activeMatchStats, limit: limit,
                            matchProfile: context.map(compProfile(for:)),
                            empiricalItemPickRates: context.map { empiricalItemPickRates(for: $0.championKey) } ?? [:])
    }

    var offerContext: MayhemOfferContext {
        .init(context: context, catalog: data.catalog, confirmedHeldIDs: heldConfirmed ? heldIDs : [],
              advice: analysis?.augmentAdvice ?? [])
    }

    func championWarning(for id: Int) -> String? {
        offerContext.championWarning(for: id)
    }

    func heldSynergyPartner(for augmentID: Int) -> String? {
        heldSynergySignal(for: augmentID)?.positivePartner
    }

    func heldSynergySignal(for augmentID: Int) -> MayhemAegisRating.SynergySignal? {
        offerContext.synergy(for: augmentID, stats: activeMatchStats, priors: augmentPriors(for: augmentID),
                             fallbackPartner: pairingHasHeldPartner(for: augmentID) ? pairingPartners(for: augmentID).first : nil)
    }

    func heldSynergyPill(for augmentID: Int) -> String? {
        heldSynergySignal(for: augmentID)?.pillText
    }
}
