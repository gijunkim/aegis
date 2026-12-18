import Foundation

/// An explicitly supplied offline what-if scenario. This module never discovers a game,
/// reads credentials, or accesses a user's saved settings.
public struct AIReviewInput: Sendable {
    public let scenarioJSON: String
    public let baseAnalysisJSON: String
    public let offeredChoiceIDs: [String]
    public let allowedItemIDs: [String]

    public init(scenarioJSON: String, baseAnalysisJSON: String,
                offeredChoiceIDs: [String], allowedItemIDs: [String]) {
        self.scenarioJSON = scenarioJSON
        self.baseAnalysisJSON = baseAnalysisJSON
        self.offeredChoiceIDs = offeredChoiceIDs
        self.allowedItemIDs = allowedItemIDs
    }
}

public struct AIAlternative: Codable, Equatable, Sendable {
    public let choiceID: String
    public let explanation: String
    public let tradeoff: String

    public init(choiceID: String, explanation: String, tradeoff: String) {
        self.choiceID = choiceID
        self.explanation = explanation
        self.tradeoff = tradeoff
    }
}

public struct AIItemRoute: Codable, Equatable, Sendable {
    public let itemIDs: [String]
    public let explanation: String

    public init(itemIDs: [String], explanation: String) {
        self.itemIDs = itemIDs
        self.explanation = explanation
    }
}

public struct AIReview: Codable, Equatable, Sendable {
    public let summary: String
    public let alternatives: [AIAlternative]
    public let itemRoutes: [AIItemRoute]
    public let uncertainties: [String]

    public init(summary: String, alternatives: [AIAlternative],
                itemRoutes: [AIItemRoute], uncertainties: [String]) {
        self.summary = summary
        self.alternatives = alternatives
        self.itemRoutes = itemRoutes
        self.uncertainties = uncertainties
    }
}

/// These messages deliberately exclude provider bodies, request contents, and credentials.
public enum AIReviewError: Error, LocalizedError, Equatable, Sendable {
    case invalidInput, invalidCredentials, invalidModel
    case unavailable, unauthorized, rateLimited, refused, incomplete
    case invalidResponse, unsupportedRecommendation, ungroundedStatistics

    public var errorDescription: String? {
        switch self {
        case .invalidInput: return "The offline scenario or its allowed choices are invalid."
        case .invalidCredentials: return "Enter a valid API key for this request."
        case .invalidModel: return "Enter a valid OpenAI model ID."
        case .unavailable: return "The AI request could not be completed. Try again later."
        case .unauthorized: return "OpenAI did not authorize this request. Check your key and access."
        case .rateLimited: return "OpenAI limited this request. Check your API quota or try again later."
        case .refused: return "The model declined to review this scenario."
        case .incomplete: return "The AI response was incomplete. No recommendations were accepted."
        case .invalidResponse: return "The AI response did not match the required review format."
        case .unsupportedRecommendation: return "The AI suggested a choice outside this scenario. No recommendations were accepted."
        case .ungroundedStatistics: return "The AI included numerical outcome claims. No recommendations were accepted."
        }
    }
}
