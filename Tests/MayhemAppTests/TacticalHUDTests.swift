import AppKit
import MayhemLiveCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

@MainActor
struct TacticalHUDTests {
    private func checkSize<V: View>(_ view: V, width: CGFloat, height: CGFloat, name: String) throws {
        let render = ImageRenderer(content: view.preferredColorScheme(.dark))
        render.scale = 2
        let image = try #require(render.cgImage)
        #expect(image.width == Int(width * 2), "\(name) width")
        #expect(image.height <= Int(height * 2), "\(name) height \(image.height / 2) exceeds \(height)")
    }

    @Test func tacticalRowsFitCompactNativePanels() throws {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        var catalog = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        catalog.patch = "16.24.1"
        let keys = ["jinx", "leona", "braum", "ahri", "orianna", "teemo", "twistedfate", "jhin",
                    "vayne", "kayle", "missfortune", "aurelionsol"]
        let session = MayhemChampSelectSession(localChampionID: 1, allyChampionIDs: [2,3,4,5],
            benchChampionIDs: Array(6...12), timeLeftSeconds: 9, queueLabel: "ARAM Mayhem", isMayhemQueue: true)
        let draft = MayhemChampSelectAdvisor.analyze(session: session, catalog: catalog,
            championKeyByID: { keys[$0 - 1] }, canonicalIDForKey: { $0 }, matchStats: nil, blendChampionPriors: true)
        #expect(draft.winCondition != nil && draft.candidates.count == 8)
        try checkSize(MayhemChampSelectOverlayView(advice: draft, patch: nil), width: 336,
                      height: MayhemChampSelectOverlayView.preferredHeight(candidateCount: 8), name: "draft")
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = catalog
        store.data.loaded = true
        let enemies = ["taric", "volibear", "ornn", "sett", "talon"].map {
            MayhemPlayer(championKey: $0, name: $0, kills: $0 == "volibear" ? 18 : 3)
        }
        store.context = .init(championKey: "jinx", championName: "Jinx", level: 9, gameTime: 360, enemies: enemies)
        store.reanalyze()
        #expect(store.overlayThreats == ["Cut healing", "Fed Volibear"])
        #expect(store.overlayHUDConcept == nil)
        try checkSize(CompactAdvice(store: store), width: 246, height: CompactAdvice.height, name: "radar")
        for cue in ["REROLL +12 EV", "KEEP"] {
            let items = [2510, 3115, 3153].map { MayhemAugmentItemGuide.RecommendedItem(
                id: $0, name: catalog.items[$0]!.name, owned: $0 == 3115, planned: $0 == 2510) }
            let strip = MayhemAugmentItemGuide.ResolvedRecommendation(items: items, origin: .curated,
                avoid: nil, tip: nil, pivot: "ON-HIT · DUSK & DAWN")
            let rating = MayhemAegisRating(score: 49, tier: "C+", confidence: .medium, hasMixedSignals: false,
                                          liveBonus: 0, bonusTag: "ITEM SYNERGY", summary: "")
            let badge = MayhemAugmentBadge(name: "Ethereal Weapon", presentation: .waiting, aegisRating: rating,
                                           decisionCue: cue, recommendation: strip, contentWidth: 140)
            try checkSize(badge, width: 140, height: MayhemAugmentBadge.renderedHeight(isPick: false, hasItems: true),
                          name: cue == "KEEP" ? "keep" : "roll")
        }
    }
}
