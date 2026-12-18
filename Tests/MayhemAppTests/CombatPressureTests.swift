import Foundation
@testable import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct CombatPressureTests {
    private func catalog() throws -> MayhemCatalog {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        return try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
    }

    private func player(_ key: String, _ items: [Int] = [], kills: Int? = nil, level: Int = 15) -> MayhemPlayer {
        .init(championKey: key, name: key, level: level, items: items, kills: kills)
    }

    @Test func rosterAuditSeparatesCombatHealingFromPassiveOrEmergencyRecovery() throws {
        let data = try catalog()
        let primary: Set<String> = [
            "aatrox", "bard", "briar", "drmundo", "fiddlesticks", "fiora", "gwen", "illaoi", "irelia",
            "kayle", "maokai", "milio", "nami", "nidalee", "nunu", "olaf", "senna", "seraphine", "sona", "soraka", "swain",
            "sylas", "taric", "vladimir", "volibear", "warwick", "xinzhao", "yuumi", "zaahen", "zac"
        ]
        let secondary: Set<String> = [
            "ahri", "alistar", "ambessa", "aphelios", "aurora", "belveth", "camille", "cassiopeia", "darius",
            "ekko", "elise", "gangplank", "gragas", "hecarim", "janna", "karma", "khazix", "kindred", "ksante",
            "leesin", "lillia", "lissandra", "locke", "masteryi", "mordekaiser", "morgana", "naafiri", "nasus",
            "nilah", "nocturne", "rakan", "reksai", "renekton", "rengar", "shyvana", "sivir", "smolder",
            "tahmkench", "trundle", "tryndamere", "udyr", "viego", "wukong", "yorick"
        ]
        #expect(data.champions.count == 173)
        #expect(primary.union(secondary).isSubset(of: data.champions.keys))
        for key in data.champions.keys {
            let early = player(key, level: 3)
            let mature = player(key)
            #expect(MayhemBuildPlanner.hasCombatSustain(early, catalog: data) == primary.contains(key), "\(key)")
            #expect(MayhemBuildPlanner.hasCombatSustain(mature, catalog: data) ==
                    (primary.contains(key) || secondary.contains(key)), "\(key)")
            let context = MayhemContext(championKey: "jinx", championName: "Jinx", enemies: [mature])
            #expect(MayhemBuildPlanner.pressure(context, data).needsWounds == primary.contains(key), "\(key)")
        }
        for key in ["Nunu & Willump", "Dr. Mundo", "Xin Zhao"] {
            #expect(MayhemBuildPlanner.hasCombatSustain(player(key), catalog: data))
        }
        #expect(!MayhemBuildPlanner.hasCombatSustain(player("Kayn", [6696, 3142]), catalog: data))
        #expect(MayhemBuildPlanner.hasCombatSustain(player("Kayn", [3071, 6333]), catalog: data))
        #expect(MayhemBuildPlanner.hasCombatSustain(player("Darius", [3084], level: 5), catalog: data))
        #expect(!MayhemBuildPlanner.hasCombatSustain(player("Cho'Gath", [3083, 3065]), catalog: data))
    }

    @Test func sustainCountsPerEnemyAndExcludesRegenerationAndEmergencyItems() throws {
        let data = try catalog()
        for id in [1053, 2140, 2525, 3008, 3065, 3083, 3156, 3184, 6333, 6617] {
            #expect(!MayhemBuildPlanner.hasCombatSustain(player("ashe", [id]), catalog: data), "\(id)")
        }
        for id in [2502, 2510, 2530, 3072, 3153, 4633, 6610, 6620, 124011] {
            #expect(MayhemBuildPlanner.hasCombatSustain(player("ashe", [id]), catalog: data), "\(id)")
        }
        var state = MayhemContext(championKey: "ahri", championName: "Ahri",
            enemies: [player("ashe", [3072, 3153, 3139])])
        let lone = MayhemBuildPlanner.pressure(state, data)
        #expect(lone.healingThreat == 1 && !lone.needsWounds && lone.callouts.isEmpty)
        state.enemies = [player("darius"), player("renekton")]
        let conditional = MayhemBuildPlanner.pressure(state, data)
        #expect(conditional.needsWounds && conditional.conditionalHealers == ["darius", "renekton"])
        #expect(!conditional.heavySustain && conditional.callouts.isEmpty)
    }

    private func xinZhao() -> MayhemContext {
        MayhemContext(championKey: "xinzhao", championName: "Xin Zhao", gold: 9, level: 17, gameTime: 915,
            allies: [
                player("swain", [6657, 3047, 3065, 2502, 3075]), player("kayn", [6692, 226668, 2031, 3071]),
                player("jhin", [6676, 3009, 3031, 3036, 3153, 3133]), player("zed", [126697, 6699, 226668, 2020, 1036, 1036])
            ], enemies: [
                player("ornn", [3084, 3047, 3075, 3110, 3211], kills: 2, level: 17),
                player("sett", [3748, 3084, 994403, 3143, 1057, 3111], kills: 3, level: 17),
                player("taric", [3143, 3121, 3009, 6664, 3084, 3075], kills: 10, level: 18),
                player("volibear", [3087, 3143, 3084, 3111, 2510, 1058], kills: 20, level: 18),
                player("talon", [126697, 3814, 3158, 2022, 6696, 3035], kills: 7, level: 17)
            ], ownedItemIDs: [3087, 3111, 2510, 3065, 3115], heldAugmentIDs: [1225, 1029, 1305], heldSelectionConfirmed: true)
    }

    @Test func liveXinZhaoAlertsAndTelemetryTrackActualWoundsCoverage() throws {
        let data = try catalog()
        var state = xinZhao()
        let pressure = MayhemBuildPlanner.pressure(state, data)
        #expect(pressure.kitHealers == ["taric", "volibear"])
        #expect(pressure.healingThreat == 3 && pressure.itemHealers == ["sett"])
        #expect(MayhemCompAugmentFit.profile(context: state, catalog: data).enemyHealing == pressure.healingThreat)
        #expect(pressure.callouts == ["Cut healing", "Fed Volibear"])
        #expect(pressure.alliedWounds == 0 && pressure.reactiveAllies == 1)
        #expect(pressure.needsMagicOnHitWounds && pressure.healthStackers == 4)
        let serialized = try JSONSerialization.data(withJSONObject: pressure.telemetry)
        let logged = try #require(JSONSerialization.jsonObject(with: serialized) as? [String: Any])
        #expect(logged["needsWounds"] as? Bool == true)
        #expect(logged["alliedWounds"] as? Int == 0)
        #expect(logged["reactiveAllies"] as? Int == 1)
        #expect(logged["callouts"] as? [String] == pressure.callouts)
        #expect(logged["kitHealers"] as? [String] == ["taric", "volibear"])

        state.ownedItemIDs.append(3916)
        #expect(MayhemBuildPlanner.pressure(state, data).callouts == ["Fed Volibear", "4 HP stackers"])
        state.ownedItemIDs.removeLast()
        state.allies[1].items = [3123, 3033]
        let partial = MayhemBuildPlanner.pressure(state, data)
        #expect(partial.alliedWounds == 1 && partial.needsWounds && !partial.needsMagicOnHitWounds)
        #expect(!partial.callouts.contains("Cut healing"))
        state.allies[2].items = [3916]
        let covered = MayhemBuildPlanner.pressure(state, data)
        #expect(covered.alliedWounds == 2 && !covered.needsWounds)
        state.enemies[3].kills = nil
        #expect(MayhemBuildPlanner.pressure(state, data).callouts == ["4 HP stackers"])
    }

    @Test func magicOnHitCoreCanBuyProactiveWoundsWithoutForcingTankBuilds() throws {
        let data = try catalog()
        let priors = MayhemMetaPriors.bundled
        let guide = MayhemAugmentItemGuide.bundled
        let builds = priors.empiricalBuilds(for: "xinzhao")
        var state = xinZhao()
        func routes() -> [MayhemItemRoute] {
            MayhemCoachEngine.analyze(context: state, catalog: data, routeCandidates: builds.map(\.items),
                routeSampleCounts: Dictionary(builds.map { ($0.items, $0.games) }, uniquingKeysWith: max),
                empiricalItemPickRates: priors.empiricalItemPickRates(for: "xinzhao"),
                curatedSynergyItems: guide.plannerSynergyMap(catalog: data),
                chooseOneAugmentIDs: guide.chooseOneAugmentIDs(catalog: data), now: state.capturedAt).itemRoutes
        }
        for held in [[1225, 1029, 1305], [1225, 1029, 1305, 3086]] {
            state.heldAugmentIDs = held
            let fill = try #require(routes().first)
            #expect(fill.itemIDs == [3165], "\(fill.itemIDs)")
            #expect(fill.hudReason?.contains("healing") == true)
        }
        state.allies[0].items = [3165]
        state.allies[1].items = [3123]
        #expect(routes().allSatisfy { !$0.itemIDs.contains(3165) })
        state.allies = []
        state.ownedItemIDs = [3089, 4645, 3087]
        #expect(!MayhemBuildPlanner.pressure(state, data).needsMagicOnHitWounds)
        state.ownedItemIDs = [3084, 3111, 3075, 3065, 3087]
        #expect(!MayhemBuildPlanner.pressure(state, data).needsMagicOnHitWounds)
        #expect(routes().allSatisfy { !$0.itemIDs.contains(3165) })
    }

    @Test func radarDemandsEvidenceAndKeepsAtMostTwoSignals() throws {
        var data = try catalog()
        var state = MayhemContext(championKey: "ashe", championName: "Ashe")
        #expect(MayhemBuildPlanner.pressure(state, data).callouts.isEmpty)
        let roster = ["lux", "morgana", "xerath", "veigar", "brand"]
        state.enemies = roster.map { player($0, [1052], kills: 6) }
        #expect(MayhemBuildPlanner.pressure(state, data).callouts.isEmpty)
        for key in roster.prefix(3) { data.champions[key]?.hasReducibleSpellCC = true }
        state.enemies = roster.map { player($0, [3089], kills: 10) }
        let magic = MayhemBuildPlanner.pressure(state, data)
        #expect(magic.callouts == ["AP heavy", "3 CC kits"])
        #expect(magic.telemetry["heavyMagic"] as? Bool == true)
        state.enemies = ["jinx", "jhin", "tristana", "ashe", "draven"].map {
            player($0, [3031, 6676], kills: $0 == "jhin" ? 22 : 6)
        }
        let physical = MayhemBuildPlanner.pressure(state, data)
        #expect(physical.callouts == ["Fed Jhin", "AD heavy"])
        #expect(physical.telemetry["heavyPhysical"] as? Bool == true)
        state.enemies[0].kills = 19
        #expect(MayhemBuildPlanner.pressure(state, data).callouts == ["AD heavy"])
        state.enemies = ["teemo", "kayle", "twitch"].map { player($0, [3115]) }
        #expect(MayhemBuildPlanner.pressure(state, data).callouts == ["Auto heavy"])
    }
}
