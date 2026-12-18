/// Validated comparisons used by both local decisions and the coaching transport.
public enum MayhemReviewAssessment: String, Codable, Sendable { case preferred, compared, uncertain }

public struct MayhemReviewChoice: Codable, Equatable, Sendable {
    public init(choiceID: String, assessment: MayhemReviewAssessment, explanation: String, tradeoff: String) {
        self.choiceID = choiceID
        self.assessment = assessment
        self.explanation = explanation
        self.tradeoff = tradeoff
    }

    public let choiceID: String
    public let assessment: MayhemReviewAssessment
    public let explanation: String
    public let tradeoff: String
}

public struct MayhemReviewRoute: Codable, Equatable, Sendable {
    public init(itemIDs: [String], explanation: String, buildConcept: String) {
        self.itemIDs = itemIDs
        self.explanation = explanation
        self.buildConcept = buildConcept
    }

    public let itemIDs: [String]
    public let explanation: String
    public let buildConcept: String
}

public struct MayhemCoachReview: Codable, Equatable, Sendable {
    public init(summary: String, alternatives: [MayhemReviewChoice],
                itemRoutes: [MayhemReviewRoute], uncertainties: [String]) {
        self.summary = summary
        self.alternatives = alternatives
        self.itemRoutes = itemRoutes
        self.uncertainties = uncertainties
    }

    public let summary: String
    public let alternatives: [MayhemReviewChoice]
    public let itemRoutes: [MayhemReviewRoute]
    public let uncertainties: [String]

    /// Route legality is checked by the app separately from the already
    /// validated full card comparison. A bad item route must not hide cards.
    public func filteringItemRoutes(_ isValid: (MayhemReviewRoute) -> Bool) -> MayhemCoachReview {
        MayhemCoachReview(summary: summary, alternatives: alternatives,
            itemRoutes: itemRoutes.filter(isValid), uncertainties: uncertainties)
    }
}
