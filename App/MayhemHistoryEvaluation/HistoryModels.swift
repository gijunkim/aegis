import Foundation

struct HistoryDataset: Codable {
    let schemaVersion: Int
    let retrievedAt: String
    let source: HistorySource
    let matches: [HistoryMatch]
}
struct HistorySource: Codable { let url: String; let label: String }
struct HistoryMatch: Codable {
    let id: String
    let patch: String?
    let mode: String
    let startedAt: String?
    let durationSeconds: Double?
    let playerRef: String
    let participants: [HistoryParticipant]
    let observations: [HistoryObservation]
    let chronology: HistoryChronology
    let sourceURL: String?
}
struct HistoryParticipant: Codable {
    let ref: String
    let championKey: String?
    let championID: Int?
    let team: String
    let finalItems: [Int]
    let finalAugments: [Int]
    let finalLevel: Int?
    let finalKills: Int?
}
struct HistoryChronology: Codable { let kind: String; let limitations: [String] }
struct HistoryObservation: Codable {
    let timeSeconds: Double
    let player: HistoryObservedPlayer
    let participants: [HistoryObservedParticipant]
    let provenance: String
    /// Optional independently observed subsequent purchase, never an inventory-slot inference.
    let nextPurchase: HistoryNextPurchase?
}
struct HistoryNextPurchase: Codable { let timeSeconds: Double; let itemID: Int; let provenance: String }
struct HistoryObservedPlayer: Codable {
    let level: Int
    let gold: Double
    let items: [Int]
    let heldAugments: [Int]
    let heldAugmentsKnown: Bool
}
struct HistoryObservedParticipant: Codable {
    let ref: String
    let level: Int?
    let items: [Int]
    let itemsKnown: Bool
    let kills: Int?
}

struct HistorySources: Codable {
    let catalogs: [HistoryCatalogSpec]
    let guides: [HistoryGuideSpec]
    /// Required explicit source for current-rules scenarios when historical patch is unknown/unavailable.
    let controlledCatalogPatch: String?
}
struct HistoryCatalogSpec: Codable {
    let patch: String
    let assetPatch: String
    let itemData: String
    let championData: String
    let kiwiData: String
    let stringData: String
    let mapData: String
    let shopData: String
    let championDetails: [String: String]?
    let championBins: [String: String]?
    let sourceURLs: [String: String]?
}
struct HistoryGuideSpec: Codable {
    let championKey: String
    let patch: String
    let sourceURL: String
    let capturedAt: String
    let htmlPath: String
}

struct HistoryEvaluationReport: Codable {
    let schemaVersion: Int
    let generatedAt: String
    let source: HistorySource
    let datasetSHA256: String
    let sourceFiles: [HistoryFileEvidence]
    let summary: HistoryEvaluationSummary
    let limitations: [String]
    let matches: [HistoryMatchEvaluation]
}
struct HistoryFileEvidence: Codable { let path: String; let sha256: String; let bytes: Int; let sourceURL: String? }
struct HistoryEvaluationSummary: Codable {
    var inputMatches = 0
    var evaluatedMatches = 0
    var skippedMatches = 0
    var historicalSnapshots = 0
    var controlledOpenings = 0
    var controlledFinalAugmentRebuilds = 0
    var retrospectiveGuidedRebuilds = 0
    var retrospectiveGuidedRebuildsWithRoutes = 0
    var retrospectiveRoutesChecked = 0
    var retrospectiveRoutesPassingLegality = 0
    var retrospectiveGuideFirstItemAgreements = 0
    var finalDescriptions = 0
    var patchMatchedMatches = 0
    var assumedCurrentPatchMatches = 0
    var decisionCases = 0
    var decisionCasesWithRoutes = 0
    var routesChecked = 0
    var routesPassingLegality = 0
    var nextPurchasesObserved = 0
    var nextPurchasesMatchingTopChoice = 0
    var guideReferenceCases = 0
    var independentGuideReferenceCases = 0
    var guideFirstItemAgreements = 0
    var finalEquipmentIDsKnown = 0
    var finalEquipmentIDsTotal = 0
    var finalAugmentIDsKnown = 0
    var finalAugmentIDsTotal = 0
}
struct HistoryMatchEvaluation: Codable {
    let matchID: String
    let champion: String?
    let historicalPatch: String?
    let catalogPatch: String?
    let patchStatus: String
    let chronology: String
    let skipReason: String?
    let limitations: [String]
    let actualFinalItems: [HistoryNamedID]
    let actualFinalAugments: [HistoryNamedID]
    let cases: [HistoryDecisionCase]
}
struct HistoryNamedID: Codable { let id: Int; let name: String; let known: Bool }
struct HistoryDecisionCase: Codable {
    let kind: String
    let timeSeconds: Double
    let inputNotes: [String]
    let inputOwnedItems: [Int]
    let inputHeldAugments: [Int]
    let knownOpponentInventories: Int
    let knownOpponentLevels: Int
    let engineConfidence: String
    let warnings: [String]
    let routes: [HistoryEvaluatedRoute]
    let reference: HistoryReferenceComparison?
    let observedNextPurchase: HistoryNextPurchase?
    let nextPurchaseMatches: Bool?
    let reviewFlags: [String]
}
struct HistoryEvaluatedRoute: Codable {
    let concept: String
    let items: [HistoryNamedID]
    let legal: Bool
    let explanation: String?
    let tradeoffs: [String]
    /// Descriptive coincidence with the final set; never a quality or win metric.
    let actualFinalSetIntersection: [Int]
    let finalSetOverlapDenominator: Int
}
struct HistoryReferenceComparison: Codable {
    let patch: String
    let sourceURL: String
    let capturedAt: String
    let usedAsPlannerInput: Bool
    let reason: String
    let firstRoute: [HistoryNamedID]
    let firstRouteLegalFromSnapshot: Bool
    let topChoiceMatches: Bool?
    let topRouteSetIntersection: [Int]
    let inputRouteSampleCounts: [HistoryRouteSampleCount]
}
struct HistoryRouteSampleCount: Codable { let itemIDs: [Int]; let samples: Int }

enum HistoryEvaluationError: Error, LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let value) = self { return value }; return nil }
}
