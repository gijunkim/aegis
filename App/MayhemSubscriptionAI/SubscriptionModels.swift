import Foundation
import MayhemLiveCore

public struct SubscriptionAccount: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let displayName: String
    public let email: String
    public let planUsageEnabled: Bool
}

public struct SubscriptionModel: Equatable, Sendable, Identifiable {
    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }

    public static func preferredID(in models: [Self]) -> String? {
        let ids = models.map(\.id)
        return ids.first { $0 == "gpt-6.3-astra" }
            ?? ids.first { $0.localizedCaseInsensitiveContains("astra") }
            ?? ids.first { $0.hasPrefix("gpt-6") }
            ?? ids.first { $0.hasPrefix("gpt-5.4") }
            ?? ids.first { $0.hasPrefix("gpt-5") }
            ?? ids.first
    }

    public let id: String
    public let displayName: String
}

public struct SubscriptionReviewInput: Sendable {
    public let scenarioJSON: String
    public let baseAnalysisJSON: String
    public let offeredChoiceIDs: [String]
    public let allowedItemIDs: [String]
    public init(scenarioJSON: String, baseAnalysisJSON: String = "{}",
                offeredChoiceIDs: [String], allowedItemIDs: [String]) {
        self.scenarioJSON = scenarioJSON; self.baseAnalysisJSON = baseAnalysisJSON
        self.offeredChoiceIDs = offeredChoiceIDs; self.allowedItemIDs = allowedItemIDs
    }
}

public typealias SubscriptionAssessment = MayhemReviewAssessment
public typealias SubscriptionAlternative = MayhemReviewChoice
public typealias SubscriptionItemRoute = MayhemReviewRoute
public typealias SubscriptionReview = MayhemCoachReview

/// Deliberately omits provider messages, bodies, authorization URLs and credentials.
public struct SubscriptionAIError: Error, LocalizedError, Sendable {
    public enum Reason: String, Sendable {
        case signedOut, permission, declined, invalidIdentity, invalidCallback, invalidInput
        case invalidResponse, incomplete, refused, unavailable, usageLimit, ineligible
        case unsupported, busy, storage, timedOut
    }
    public let reason: Reason
    public let httpStatus: Int?
    public let code: String?
    public let requestID: String?
    public init(_ reason: Reason, httpStatus: Int? = nil, code: String? = nil, requestID: String? = nil) {
        self.reason = reason; self.httpStatus = httpStatus
        self.code = code?.range(of: #"\A[A-Za-z0-9_.-]{1,120}\z"#, options: .regularExpression) == nil ? nil : code
        self.requestID = requestID?.range(of: #"\A[A-Za-z0-9_.-]{1,160}\z"#, options: .regularExpression) == nil ? nil : requestID
    }
    public var errorDescription: String? {
        switch reason {
        case .signedOut: return "Continue with ChatGPT to connect this app."
        case .permission: return "ChatGPT plan usage is not enabled for this connection. Reconnect to grant permission."
        case .declined: return "ChatGPT sign-in was declined."
        case .invalidIdentity: return "The ChatGPT identity could not be verified. Sign in again."
        case .invalidCallback: return "The sign-in callback could not be verified. Try signing in again."
        case .invalidInput: return "The scenario or selected model is invalid."
        case .invalidResponse: return "The AI result failed validation. No recommendation was accepted."
        case .incomplete: return "The AI response ended before completion. No recommendation was accepted."
        case .refused: return "The model declined this request."
        case .unavailable: return "ChatGPT could not complete this request. Try again later."
        case .usageLimit: return "This app reached a ChatGPT usage limit. Review ChatGPT Settings → Usage before resuming."
        case .ineligible: return "ChatGPT plan usage is unavailable for this account or workspace."
        case .unsupported: return "This model or request capability is not available through ChatGPT plan usage."
        case .busy: return "A ChatGPT operation is already running."
        case .storage: return "The app could not save its own sign-in registration."
        case .timedOut: return "ChatGPT sign-in timed out. Try again."
        }
    }
}
