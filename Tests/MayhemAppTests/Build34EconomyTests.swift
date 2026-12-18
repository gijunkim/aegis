import AppKit
import MayhemLiveCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct Build34EconomyTests {
    private func buy(_ data: MayhemCatalog, _ gold: Double, _ owned: [Int] = [],
                     plan: [Int] = [3115], shopping: Bool = true) -> MayhemBuyPoint? {
        let sample = MayhemContext(championKey: "kayle", championName: "Kayle", gold: gold, level: 12, ownedItemIDs: owned)
        return MayhemBuyPoint.make(context: sample, future: plan, catalog: data, shopping: shopping)
    }

    @Test func largestRecipeStepAndExactBudgetOnlyAtDeath() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let wand = try #require(buy(data, 850))
        #expect(wand.title == "SHOP" && wand.detail == "Blasting Wand (850g)" && wand.gap == 0)
        let combo = try #require(buy(data, 1550))
        #expect(combo.state == .components && combo.detail == "Blasting Wand + Recurve (1550g)")
        #expect(combo.cost == 1550 && buy(data, 1549.99)?.cost != 1550)
        #expect(buy(data, 249.99)?.state == .saving)
        #expect(buy(data, 299, plan: [3031])?.state == .saving)
        #expect(buy(data, 1550, shopping: false)?.detail == "+1350g → Nashor's Tooth")
        #expect(buy(data, 2900)?.state == .ready)
        #expect(buy(data, 2900, shopping: false)?.title == "RESET READY")
        #expect(buy(data, 300, plan: [3031, 3006])?.detail == "Boots (300g)")
        #expect(buy(data, 300, [1001], plan: [3031, 3006])?.detail != "Boots (300g)")
    }

    @Test func combinesInPlaceBeforeFillingFreedSlot() throws {
        var data = try OfflineDecisionAuditTests.catalog()
        // Tome + Mote -> Codex costs 200. Four other items leave one free slot after combining.
        let full = [3006, 3089, 3124, 3153, 1052, 2022]
        #expect(buy(data, 199.99, full)?.state == .saving)
        #expect(buy(data, 200, full)?.detail == "Fiendish Codex (200g)")
        #expect(buy(data, 1050, full)?.detail == "Fiendish Codex + Blasting Wand (1050g)")
        #expect(buy(data, 450, [1042])?.detail == "Recurve Bow (450g)")
        #expect(buy(data, 850, [1026])?.detail == "Fiendish Codex (850g)")
        #expect(buy(data, 1200, [1058], plan: [3089])?.detail == "Needlessly Large Rod (1200g)")
        #expect(buy(data, 1200, [1058, 1058], plan: [3089])?.state == .ready)
        data.items[3108]?.purchasable = false
        #expect(buy(data, 1050, full)?.state == .saving)
        data.items[1043]?.isMayhemShopVerified = false
        #expect(buy(data, 700)?.detail.contains("Recurve") == false)
    }

    @Test func emergencyWoundsWinsOverAffordableCoreParts() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let c = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 800, level: 12, gameTime: 530,
            allies: ["brand", "swain", "garen", "karma"].map { .init(championKey: $0, name: $0) },
            enemies: ["soraka", "ezreal", "vi", "zed", "lux"].map { .init(championKey: $0, name: $0) },
            ownedItemIDs: [6672])
        let cue = try #require(MayhemBuyPoint.make(context: c, future: [3031], catalog: data, shopping: true))
        #expect(cue.state == .counter && cue.cost == 800)
        #expect(MayhemBuyPoint.make(context: c, future: [3031], catalog: data)?.state == .saving)
    }

    @MainActor @Test func componentBundlesFitTheExistingRetinaBanner() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        let width = CompactAdvice.preferredWidth(coreCount: 3, hasBoots: true) - 24
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        for item in data.items.values where item.isFinished && item.isMayhemShopVerified && !item.isBoot {
            let point = buy(data, Double(item.totalCost - 1), plan: [item.id, 3006])
            guard let point, point.state == .components else { continue }
            let size = (point.detail as NSString).size(withAttributes: [.font: font])
            #expect(size.width * 0.74 <= width, "\(point.detail) exceeds \(width)pt")
        }
        let banner = MayhemBuyBanner(buy: buy(data, 1550), shopping: true)
        let renderer = ImageRenderer(content: banner.frame(width: width))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(width * 2) && image.height == 60)
    }

    @Test func pivotUsesEachComponentOnceAndPricesNextNonBootSpike() throws {
        let data = try OfflineDecisionAuditTests.catalog()
        typealias Diff = MayhemPivots.Diff
        // Nashor's takes Wand + Recurve. Dusk reuses Wand, leaving Recurve.
        let gear = [1043, 1026, 1001, 3089, 2031]
        let change = try #require(Diff.compare([3006, 3115], [3006, 2510], catalog: data, owned: gear))
        #expect(change.strandedGold == 700 && change.deltaGold == 900)
        #expect(change.label == "PIVOT → +Dusk and Dawn · +900g")
        #expect(change.itemLabel(intent: .onHit) == "BUILD → +Dusk and Dawn · +900g")
        let cheaper = try #require(Diff.compare([2510], [3115], catalog: data, owned: gear))
        #expect(cheaper.deltaGold == -900 && cheaper.strandedGold == 0)
        #expect(cheaper.label == "PIVOT → +Nashor's Tooth")
        let reused = try #require(Diff.compare([3115], [2510], catalog: data, owned: [1026, 1042]))
        #expect(reused.deltaGold == 200 && reused.strandedGold == 0)
        #expect(reused.label == "PIVOT → +Dusk and Dawn")
        let stranded = try #require(Diff.compare([3115], [3107], catalog: data, owned: [1043]))
        #expect(stranded.deltaGold == 100 && stranded.strandedGold == 700)
        #expect(stranded.label == "PIVOT → +Redemption · strands 700g")
        let duplicate = try #require(Diff.compare([3089], [3115], catalog: data, owned: [1043, 1042, 1026, 1026]))
        #expect(duplicate.strandedGold == 1100 && duplicate.deltaGold == -2150)
        let later = try #require(Diff.compare([3115, 2510], [3115, 3089], catalog: data, owned: gear))
        #expect(later.deltaGold == 0 && later.strandedGold == 0)
        var pivots = MayhemPivots(diffs: [1029: change])
        pivots.rebase(on: [3089], catalog: data, owned: gear)
        #expect(pivots.diffs[1029]?.deltaGold == -1250)
    }
}
