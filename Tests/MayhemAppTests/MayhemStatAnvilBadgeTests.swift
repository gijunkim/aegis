import AppKit
import MayhemLiveCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

@MainActor
struct MayhemStatAnvilBadgeTests {
    @Test func nativeSnapshotUsesLiveRankingAndMarginalGains() throws {
        let sample = MayhemStatAnvilSnapshotCanvas.sample
        #expect(sample.count == 3)
        let winner = try #require(sample.first { $0.best })
        #expect(winner.reason.contains("escAPADe"))
        #expect(sample.contains { $0.reason.contains("AP heavy") })
        #expect(sample.map(\.impactLabel) == ["+11.5% DPS", "+11.2% EHP", "CRIT CAPPED"])
        #expect(sample.last?.score == 0)
        #expect(MayhemStatAnvilBadge(advice: winner).header == "★ BEST SHARD")
        let native = ImageRenderer(content: MayhemStatAnvilSnapshotCanvas().preferredColorScheme(.dark))
        native.scale = 2
        let image = try #require(native.cgImage)
        #expect(image.width == 2200 && image.height == 1240)
    }

    @Test func randomComparisonStillUsesVisibleUtilityPoints() throws {
        let context = MayhemContext(championKey: "jinx", championName: "Jinx", liveStats: .init(attackDamage: 100))
        let catalog = MayhemCatalog(champions: ["jinx": .init(key: "jinx", name: "Jinx", tags: [.marksman])])
        let ranked = MayhemStatAnvil.rank([.init(kind: .attackDamage, rolls: [.attackDamage: 50]),
                                          .init(kind: .twoRandom), .init(kind: .crit)], context: context, catalog: catalog)
        let winner = try #require(ranked.first { $0.best })
        let random = try #require(ranked.first { $0.shard.kind == .twoRandom })
        #expect(winner.comparison == "+\(winner.score - random.score) vs 2 Random")
        #expect(MayhemStatAnvilBadge(advice: random).points.hasPrefix("≈"))
        #expect(random.impactLabel == nil)
    }

    @Test func compactShardBadgesKeepNativeDimensions() throws {
        let context = MayhemContext(championKey: "jinx", championName: "Jinx")
        let cards = [MayhemShard(kind: .healShield, tier: .prismatic, rolls: [.healShield: 12.5]),
                     .init(kind: .twoRandom, tier: .prismatic), .init(kind: .crit, tier: .silver)]
        let stress = [MayhemShard(kind: .shardholder, tier: .prismatic, rolls: [.shardholder: 77.4]),
                      .init(kind: .swiftness, tier: .prismatic, rolls: [.attackSpeed: 15.5, .haste: 20.5]),
                      .init(kind: .magicPen, tier: .prismatic, rolls: [.magicPen: 17.5], percentRolls: [.magicPen])]
        let scored = MayhemStatAnvil.rank(cards, context: context, catalog: .init(), liveCritChance: 1) +
            MayhemStatAnvil.rank(stress, context: context, catalog: .init())
        for width in [140, MayhemStatAnvilBadge.width] {
            for advice in scored + MayhemStatAnvilSnapshotCanvas.sample {
                let badge = MayhemStatAnvilBadge(advice: advice, contentWidth: width)
                let label = (badge.statLabel as NSString).size(withAttributes: [
                    .font: NSFont.systemFont(ofSize: width < 160 ? 13 : 14, weight: .semibold)
                ]).width
                let score = (badge.points as NSString).size(withAttributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: width < 160 ? 18 : 22, weight: .bold)
                ]).width
                let padding: CGFloat = width < 160 ? 18 : 26
                #expect(label * 0.72 + score + padding <= width, "Truncated value: \(badge.statLabel)")
                if let impact = advice.impactLabel {
                    let measured = (impact as NSString).size(withAttributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold)
                    ]).width
                    #expect(measured + 14 <= width, "Truncated combat label: \(impact)")
                }
                let renderer = ImageRenderer(content: badge.preferredColorScheme(.dark))
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(width * 2) && image.height == Int(MayhemStatAnvilBadge.height * 2))
            }
        }
    }
}
