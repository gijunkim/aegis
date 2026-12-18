import Foundation
@testable import MayhemLiveCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct ReplayItemFitTests {
    private let guide = MayhemAugmentItemGuide.bundled
    private let support = [6617, 6621, 3504, 6616, 3107, 6620, 3222, 124011, 3109, 3190, 4005, 2526]
    private let tanks = [6662, 6664, 8020, 3742, 2502]

    private func catalog() -> MayhemCatalog {
        // Source roles from the installed client's champion summary. Several damage
        // and attack patterns share the same two class tags.
        let roles: [String: [MechanicTag]] = [
            "ambessa": [.fighter, .assassin], "jayce": [.fighter, .marksman], "zed": [.assassin],
            "aatrox": [.fighter], "riven": [.fighter, .assassin], "pantheon": [.fighter, .assassin],
            "nilah": [.fighter, .assassin], "masteryi": [.fighter, .assassin], "tryndamere": [.fighter, .assassin],
            "yasuo": [.fighter, .assassin], "yone": [.fighter, .assassin], "lucian": [.marksman, .assassin],
            "caitlyn": [.marksman], "ahri": [.mage, .assassin], "nami": [.support, .mage],
            "lux": [.mage, .support], "seraphine": [.support, .mage], "morgana": [.support, .mage],
            "galio": [.tank, .mage], "alistar": [.tank, .support], "twistedfate": [.mage, .marksman],
            "kayle": [.marksman, .mage], "kaisa": [.marksman, .mage], "diana": [.fighter, .assassin]
        ]
        let names = [1068: "Recursion", 1097: "Witchful Thinking", 2099: "Rite of Ascension",
                     1301: "Divine Intervention", 3262: "Slime Time", 3078: "The Boom and the Bass",
                     1006: "Blade Waltz", 3086: "BEES!!!", 3163: "Enchanting Butterflies"]
        var data = MayhemCatalog(augments: Dictionary(uniqueKeysWithValues: names.map { ($0, .init(id: $0, name: $1)) }),
            champions: Dictionary(uniqueKeysWithValues: roles.map { ($0, .init(key: $0, name: $0, tags: $1, evidence: .source)) }),
            patch: "16.23.1")
        func add(_ ids: [Int], _ tags: [MechanicTag], _ stats: [String: Double]) {
            for id in ids {
                data.items[id] = .init(id: id, name: "Item \(id)", effect: "Equipment.", tags: tags,
                    evidence: .source, totalCost: 2800, stats: stats, isMayhemShopVerified: true)
            }
        }
        add(support, [.abilityPower, .shielding], ["FlatMagicDamageMod": 45])
        add(tanks, [.health, .armor], ["FlatHPPoolMod": 350, "FlatArmorMod": 40])
        add([3087, 3153], [.attackDamage, .attackSpeed, .onHit], ["FlatPhysicalDamageMod": 40, "PercentAttackSpeedMod": 0.3])
        add([3085], [.attackSpeed, .criticalStrike], ["PercentAttackSpeedMod": 0.4, "FlatCritChanceMod": 0.25])
        add([3115], [.abilityPower, .attackSpeed, .onHit], ["FlatMagicDamageMod": 80, "PercentAttackSpeedMod": 0.5])
        add([3124], [.attackSpeed, .onHit], ["FlatPhysicalDamageMod": 30, "FlatMagicDamageMod": 30, "PercentAttackSpeedMod": 0.25])
        add([3004, 3074, 3071], [.attackDamage], ["FlatPhysicalDamageMod": 45])
        add([3135, 4646, 3089, 6655], [.abilityPower, .magicPenetration], ["FlatMagicDamageMod": 100])
        add([3157], [.abilityPower, .armor], ["FlatMagicDamageMod": 105, "FlatArmorMod": 50])
        add([3020], [.movementSpeed, .magicPenetration], ["FlatMagicPenetration": 12])
        data.items[3020]?.exclusiveGroup = "Boots"
        return data
    }

    @Test func boomAndBassUsesAttackArchetypeOnCardAndInHeldBuild() throws {
        let data = catalog()
        for (key, attacks) in [("ambessa", false), ("jayce", false), ("zed", false), ("aatrox", false),
            ("riven", false), ("pantheon", false), ("nilah", true), ("masteryi", true), ("yasuo", true),
            ("yone", true), ("tryndamere", true), ("caitlyn", true), ("lucian", true)] {
            let state = MayhemContext(championKey: key, championName: key, level: 1, heldAugmentIDs: [3078], heldSelectionConfirmed: true)
            let card = try #require(guide.recommend(for: 3078, context: state, catalog: data))
            let plan = try #require(MayhemCoachEngine.analyze(context: state, catalog: data,
                curatedSynergyItems: guide.plannerSynergyMap(catalog: data)).itemRoutes.first)
            #expect(card.items.contains { $0.id == 3087 } == attacks, "\(key)")
            #expect(plan.itemIDs.contains(3087) == attacks, "\(key)")
            if !attacks {
                #expect(card.items.isEmpty && card.origin == .curated && card.tip != nil)
                #expect(!plan.itemIDs.contains(3085))
            }
        }
    }

    @Test func bladeWaltzKeepsTheOnHitItemThatFitsTheChampion() throws {
        let data = catalog()
        for key in ["lucian", "kayle", "diana", "kaisa"] {
            let state = MayhemContext(championKey: key, championName: key, heldAugmentIDs: [1006], heldSelectionConfirmed: true)
            let card = try #require(guide.recommend(for: 1006, context: state, catalog: data, plannedItemIDs: [3115]))
            let plan = try #require(MayhemCoachEngine.analyze(context: state, catalog: data,
                curatedSynergyItems: guide.plannerSynergyMap(catalog: data)).itemRoutes.first)
            #expect(card.items.contains { $0.id == 3115 } == (key != "lucian"), "\(key)")
            #expect(plan.itemIDs.contains(3115) == (key != "lucian"), "\(key)")
            if key == "lucian" {
                #expect(card.items.map(\.id) == [3153] && plan.itemIDs.contains(3153))
            }
        }
    }

    @Test func enchanterBuildPrioritizesUtilityUntilOffensiveCommitment() throws {
        let data = catalog()
        for held in [[], [3163]] {
            let state = MayhemContext(championKey: "nami", championName: "Nami", level: 1, heldAugmentIDs: held, heldSelectionConfirmed: true)
            #expect(!MayhemBuildPlanner.profile(context: state, catalog: data, guide: [6617, 6621]).carry)
            #expect(!MayhemBuildPlanner.profile(context: state, catalog: data, guide: [6655]).carry)
            let plan = try #require(MayhemCoachEngine.analyze(context: state, catalog: data,
                curatedSynergyItems: guide.plannerSynergyMap(catalog: data)).itemRoutes.first)
            #expect(plan.itemIDs.first.map(support.contains) == true)
            #expect(Set(plan.itemIDs).isDisjoint(with: [3135, 3089, 3020, 3157]))
            let card = try #require(guide.recommend(for: 3163, context: state, catalog: data))
            #expect(Set(card.items.map(\.id)) == [6621, 6620, 6617, 124011])
        }
        for key in ["nami", "lux", "seraphine", "morgana"] {
            var state = MayhemContext(championKey: key, championName: key, ownedItemIDs: [6617, 6621])
            #expect(!MayhemBuildPlanner.profile(context: state, catalog: data, guide: [6617]).carry)
            state.ownedItemIDs = [6655, 3089]
            #expect(MayhemBuildPlanner.profile(context: state, catalog: data, guide: [6617]).carry)
            if key != "nami" {
                state.ownedItemIDs = []
                #expect(MayhemBuildPlanner.profile(context: state, catalog: data, guide: [6655, 3089]).carry)
            }
        }
    }

    @Test func uncataloguedSynergiesUseStatsAndAllyUtilityText() {
        let data = catalog()
        let state = MayhemContext(championKey: "ahri", championName: "Ahri")
        let mage = MayhemBuildPlanner.profile(context: state, catalog: data, guide: [])
        let byStat = MayhemItem(id: 9000, name: "Utility", stats: ["HealShieldPower": 0.1])
        let byText = MayhemItem(id: 9001, name: "Utility", effect: "Shield nearby allied champions.")
        let bySpeed = MayhemItem(id: 9002, name: "Attack proc", stats: ["PercentAttackSpeedMod": 0.25])
        #expect(!mage.acceptsSynergy(byStat) && !mage.acceptsSynergy(byText) && !mage.acceptsSynergy(bySpeed))
        #expect(mage.acceptsSynergy(.init(id: 9003, name: "Mage item", effect: "Occasionally heals you.")))
    }

    @Test func levelOneGlobalRowsAndCuratedBeesExcludeReplayLeaks() throws {
        let data = catalog()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let names = Dictionary(uniqueKeysWithValues: data.augments.values.map {
            (String($0.id), ["gameID": $0.id, "name": $0.name] as [String: Any])
        })
        let manifest: [String: Any] = ["source": "aggregate-v1", "queueID": 2400,
            "catalogPatch": "16.23", "window": "recent7", "startDay": "2026-11-18", "endDay": "2026-11-24", "augmentMap": names]
        let rates = Dictionary(uniqueKeysWithValues: data.items.keys.map { (String($0), ["games": 500, "winRate": 65, "pickRate": 20]) })
        let rows = Dictionary(uniqueKeysWithValues: names.keys.map { ($0, rates) })
        let files: [String: Any] = ["manifest.json": manifest, "augment_item_recent7.json": rows,
            "augment_pairs_recent7.json": [:], "champion_augment_recent7.json": [:]]
        for (file, object) in files { try JSONSerialization.data(withJSONObject: object).write(to: dir.appendingPathComponent(file)) }
        let stats = try MayhemLocalMatchStats.load(from: dir)
        for (key, id) in [("ahri", 1068), ("ahri", 1097), ("ahri", 3086), ("ahri", 2099), ("jayce", 1301), ("masteryi", 3262)] {
            let state = MayhemContext(championKey: key, championName: key, level: 1)
            let all = stats.topItems(for: id, context: state, catalog: data, eligibleIDs: Set(data.items.keys), limit: 100)
            let card = try #require(guide.recommend(for: id, context: state, catalog: data, matchStats: stats))
            let forbidden = support + tanks + (key == "ahri" ? [3004, 3087, 3085, 3115, 3124] :
                (key == "jayce" ? [3115, 3085, 3087] : [3115]))
            #expect(!card.items.isEmpty && !all.isEmpty)
            #expect(Set(all + card.items.map(\.id)).isDisjoint(with: forbidden), "\(key), \(id)")
        }
        for (key, expected) in [("galio", 6664), ("alistar", 2502), ("twistedfate", 3115)] {
            let state = MayhemContext(championKey: key, championName: key)
            let items = stats.topItems(for: 1068, context: state, catalog: data, eligibleIDs: Set(data.items.keys), limit: 100)
            #expect(items.contains(expected), "\(key)")
        }
        let state = MayhemContext(championKey: "ambessa", championName: "Ambessa")
        let empty = try #require(guide.recommend(for: 3078, context: state, catalog: data, matchStats: stats))
        #expect(empty.items.isEmpty && empty.origin == .curated)
    }
}
