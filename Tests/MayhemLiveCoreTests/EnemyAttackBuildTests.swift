import Testing
@testable import MayhemLiveCore

struct EnemyAttackBuildTests {
    @Test func attackReductionDistinguishesVisibleBuildsFromClassEstimates() throws {
        // Offer Steelcaps alone so its own explanation is observable even
        // when a different boot would win a full-shop comparison.
        let steelcaps = MayhemItem(id: 3047, name: "Plated Steelcaps",
            effect: "Reduces incoming damage from Attacks by 10%.", tags: [.armor], evidence: .source,
            totalCost: 1200, exclusiveGroup: "Boots", stats: ["FlatArmorMod": 25], isMayhemShopVerified: true)
        func gear(_ id: Int, _ name: String, _ stats: [String: Double]) -> MayhemItem {
            MayhemItem(id: id, name: name, stats: stats)
        }
        let gearRows = [steelcaps,
            gear(6676, "The Collector", ["FlatPhysicalDamageMod": 50, "FlatCritChanceMod": 0.25]),
            gear(6694, "Serylda's Grudge", ["FlatPhysicalDamageMod": 45]),
            gear(3118, "Malignance", ["FlatMagicDamageMod": 90]),
            gear(3091, "Wit's End", ["PercentAttackSpeedMod": 0.5]),
            gear(3115, "Nashor's Tooth", ["FlatMagicDamageMod": 80, "PercentAttackSpeedMod": 0.5]),
            gear(3031, "Infinity Edge", ["FlatPhysicalDamageMod": 75, "FlatCritChanceMod": 0.25])]
        let champions = [MayhemChampion(key: "ashe", name: "Ashe", tags: [.marksman]),
                         MayhemChampion(key: "zed", name: "Zed", tags: [.assassin]),
                         MayhemChampion(key: "irelia", name: "Irelia", tags: [.fighter])]
        let data = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: gearRows.map { ($0.id, $0) }),
            champions: Dictionary(uniqueKeysWithValues: champions.map { ($0.key, $0) }))
        func enemy(_ name: String, _ items: [Int]) -> MayhemPlayer {
            MayhemPlayer(championKey: name.lowercased(), name: name, level: 21, items: items)
        }
        func reasons(_ enemies: [MayhemPlayer]) throws -> [String] {
            let state = MayhemContext(championKey: "blitzcrank", championName: "Blitzcrank", level: 21, enemies: enemies)
            let route = try #require(MayhemCoachEngine.analyze(context: state, catalog: data).itemRoutes.first)
            #expect(route.itemIDs == [3047])
            return route.reasons
        }
        let replayThreats = try reasons([enemy("Zed", [6694, 6676]), enemy("Ashe", [3118]), enemy("Irelia", [3091])])
        #expect(replayThreats.contains("Its attack-damage reduction fits the visible attack gear on Irelia."))

        let attackBuilds = try reasons([enemy("Zed", [6676, 3031]), enemy("Ashe", [6676]), enemy("Hybrid", [3115])])
        #expect(attackBuilds.contains("Its attack-damage reduction fits the visible attack gear on Zed, Ashe, Hybrid."))

        let unknownItems = try reasons([enemy("Ashe", [999999]), enemy("Unknown", [])])
        #expect(unknownItems.contains("The marksman role of Ashe suggests possible basic-attack pressure."))
        let apAshe = try reasons([enemy("Ashe", [3118])])
        #expect(!apAshe.contains { $0.contains("attack-damage reduction") || $0.contains("possible basic-attack") })
    }
}
