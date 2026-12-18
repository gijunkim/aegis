import Foundation
import Testing
import MayhemLiveCore
import MayhemSubscriptionAI
@testable import Aegis

@MainActor struct HeldAugmentCoverageTests {
    private struct Sent: Decodable {
        let context: MayhemContext
        let catalog: MayhemCatalog
    }

    private func scan(_ store: MayhemLiveStore, held: Int?, complete: Bool, startingAt start: Date) {
        let slots = (0..<5).map { index in
            let ids = index == 0 ? [held].compactMap { $0 } : []
            return MayhemHeldSlotEvidence(slot: index, candidateIDs: ids, confidence: 0.99,
                margin: 0.2, isEmpty: ids.isEmpty && complete)
        }
        for offset in [0.0, 0.35, 0.7] {
            store.observeHeldPanel(.init(epoch: store.heldRecognitionEpoch, capturedAt: start.addingTimeInterval(offset),
                                         selfPanelLocated: true, slots: slots))
        }
    }

    @Test func sameKnownCardWithFourNewlyReadSlotsRefreshesAutomaticReview() async throws {
        let result = try JSONDecoder().decode(SubscriptionReview.self, from: Data(#"{"summary":"fixture","alternatives":[],"itemRoutes":[],"uncertainties":[]}"#.utf8))
        var requests: [Sent] = []
        let store = MayhemLiveStore(review: { input, _ in
            requests.append(try JSONDecoder().decode(Sent.self, from: Data(input.scenarioJSON.utf8)))
            return result
        })
        store.isPreview = true
        let cards = (1...4).map { MayhemAugment(id: $0, name: "Card \($0)", effect: "Gain health.", evidence: .source) }
        store.data.catalog = MayhemCatalog(augments: Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) }))
        store.data.loaded = true
        store.context = .init(championKey: "kayle", championName: "Kayle")
        let start = Date().addingTimeInterval(-2)
        scan(store, held: 4, complete: false, startingAt: start)
        store.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"fixture","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        store.selectedModel = "fixture"
        store.augmentOnlyAI = true
        store.automaticAI = true
        for id in 1...3 { store.toggleOffer(id) }
        for _ in 0..<100 where store.aiReview == nil { await Task.yield() }
        try #require(requests.count == 1)
        #expect(requests[0].context.heldAugmentCoverage == .partial)
        #expect(requests[0].context.heldSelectionConfirmed)
        #expect(requests[0].context.heldAugmentIDs == [4] && requests[0].catalog.augments[4] != nil)

        // The main actor may have been busy with other tests during the review.
        // Generate fresh frames within the detector's three-second window.
        scan(store, held: 4, complete: true, startingAt: Date().addingTimeInterval(-1.1))
        #expect(store.aiReview == nil)
        for _ in 0..<100 where store.aiReview == nil { await Task.yield() }
        try #require(requests.count == 2)
        #expect(requests[1].context.heldAugmentCoverage == .complete)
        #expect(requests[1].context.heldAugmentIDs == [4])
        store.reanalyze()
        await Task.yield()
        #expect(requests.count == 2)

        store.observeHeldPanel(.init(epoch: store.heldRecognitionEpoch, choiceVisible: true))
        #expect(store.context?.heldAugmentCoverage == .partial)
        #expect(store.context?.heldAugmentIDs == [4] && store.aiReview == nil)
        store.resetSelections()
        store.reanalyze()
        #expect(store.context?.heldAugmentCoverage == .unknown)
        #expect(store.context?.heldAugmentIDs.isEmpty == true)
    }

    @Test func aReadableEmptyPanelDiffersFromNoReadOrOneManualPick() throws {
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = MayhemCatalog(augments: [7: .init(id: 7, name: "Example")])
        store.data.loaded = true
        store.context = .init(championKey: "kayle", championName: "Kayle")
        store.reanalyze()
        #expect(store.context?.heldAugmentCoverage == .unknown)
        scan(store, held: nil, complete: true, startingAt: Date().addingTimeInterval(-1))
        #expect(store.context?.heldAugmentCoverage == .complete)
        #expect(store.context?.heldAugmentIDs.isEmpty == true)
        store.setHeld(7)
        #expect(store.context?.heldAugmentCoverage == .partial)
        #expect(store.context?.heldAugmentIDs == [7])
        var legacy = try #require(store.context)
        legacy.heldAugmentCoverage = nil
        let olderJSON = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(MayhemContext.self, from: olderJSON)
        let request = try store.reviewInput(for: decoded, analysis: #require(store.analysis))
        let sent = try JSONDecoder().decode(Sent.self, from: Data(request.scenarioJSON.utf8))
        #expect(sent.context.heldAugmentCoverage == .partial && sent.context.heldAugmentIDs == [7])
    }
}
