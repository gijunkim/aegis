import Testing
import MayhemLiveCore

struct EarlyStackingRouteTests {
    @Test func heartsteelRushRespectsEnchanterRoleHeldQuestAndTankInvestment() throws {
        let items: [MayhemItem] = [
            .init(id: 4642, name: "Bandleglass Mirror", totalCost: 900, isFinished: false),
            .init(id: 1028, name: "Ruby Crystal", totalCost: 400, isFinished: false),
            .init(id: 1011, name: "Giant's Belt", totalCost: 900, componentIDs: [1028], isFinished: false),
            .init(id: 3801, name: "Crystalline Bracer", totalCost: 800, componentIDs: [1028], isFinished: false),
            .init(id: 6617, name: "Moonstone Renewer", effect: "Amplifies healing on allies.", tags: [.healing],
                  evidence: .source, totalCost: 2200, componentIDs: [4642, 1028],
                  stats: ["FlatMagicDamageMod": 25], isMayhemShopVerified: true),
            .init(id: 3084, name: "Heartsteel", effect: "Gain permanent max health.", tags: [.health],
                  evidence: .source, totalCost: 3000, componentIDs: [1011, 3801],
                  stats: ["FlatHPPoolMod": 800], isMayhemShopVerified: true),
            .init(id: 3083, name: "Warmog's Armor", effect: "Gain max health.", tags: [.health], evidence: .source, totalCost: 3100,
                  stats: ["FlatHPPoolMod": 900], isMayhemShopVerified: true)
        ]
        var quest = MayhemAugment(id: 1, name: "Steel Your Heart", effect: "Quest: Possess Heartsteel.", evidence: .source)
        quest.linkedItemIDs = [3084]
        let catalog = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }),
            augments: [quest.id: quest], champions: [
                "lulu": .init(key: "lulu", name: "Lulu", tags: [.support, .mage]),
                "tahmkench": .init(key: "tahmkench", name: "Tahm Kench", tags: [.tank, .support])
            ])
        var lulu = MayhemContext(championKey: "lulu", championName: "Lulu", gold: 100, level: 3,
                                 gameTime: 34, ownedItemIDs: [4642, 1028])
        func routes(_ context: MayhemContext, guide: [Int]) -> [MayhemItemRoute] {
            MayhemCoachEngine.analyze(context: context, catalog: catalog, routeCandidates: [guide]).itemRoutes
        }
        // Even an explicit guide entry cannot turn the shared Ruby into a Heartsteel recommendation.
        for guide in [[6617], [3084, 6617]] {
            let plans = routes(lulu, guide: guide)
            #expect(try #require(plans.first).itemIDs.first == 6617)
            #expect(plans.allSatisfy { !$0.itemIDs.contains(3084) })
        }
        lulu.heldAugmentIDs = [quest.id]
        #expect(!MayhemCoachEngine.validateRoute(itemIDs: [3084], context: lulu, catalog: catalog))
        lulu.heldSelectionConfirmed = true
        #expect(MayhemCoachEngine.validateRoute(itemIDs: [3084], context: lulu, catalog: catalog))
        #expect(try #require(routes(lulu, guide: [6617]).first).itemIDs.first == 3084)
        let tahm = MayhemContext(championKey: "tahmkench", championName: "Tahm Kench", level: 3,
                                 ownedItemIDs: [1011, 3801])
        #expect(try #require(routes(tahm, guide: [3083]).first).itemIDs.first == 3084)
    }

    @Test func rodOfAgesRushNeedsMoreThanASharedSapphireCrystal() throws {
        let items: [MayhemItem] = [
            .init(id: 1027, name: "Sapphire Crystal", totalCost: 300, isFinished: false),
            .init(id: 1026, name: "Blasting Wand", totalCost: 850, isFinished: false),
            .init(id: 6657, name: "Rod of Ages", effect: "Gain ability power over time.", tags: [.abilityPower],
                  evidence: .source, totalCost: 2600, componentIDs: [1026, 1027],
                  stats: ["FlatMagicDamageMod": 50], isMayhemShopVerified: true),
            .init(id: 2503, name: "Blackfire Torch", effect: "Damaging abilities burn enemies.", tags: [.abilityPower],
                  evidence: .source, totalCost: 2800, componentIDs: [1027],
                  stats: ["FlatMagicDamageMod": 80], isMayhemShopVerified: true)
        ]
        let catalog = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }),
            champions: ["ryze": .init(key: "ryze", name: "Ryze", tags: [.mage])])
        for (component, expected) in [(1027, 2503), (1026, 6657)] {
            let ryze = MayhemContext(championKey: "ryze", championName: "Ryze", level: 3, ownedItemIDs: [component])
            let routes = MayhemCoachEngine.analyze(context: ryze, catalog: catalog, routeCandidates: [[2503]]).itemRoutes
            #expect(try #require(routes.first).itemIDs.first == expected)
        }
    }

    @Test func rellFinishesHeartsteelFirstAgainstMagicPressureAndSkipsItAfterTwoCoreItems() throws {
        let belt = MayhemItem(id: 1011, name: "Giant's Belt", totalCost: 900, isFinished: false)
        let ruby = MayhemItem(id: 1028, name: "Ruby Crystal", totalCost: 400, isFinished: false)
        let heart = MayhemItem(id: 3084, name: "Heartsteel", effect: "Gain permanent max health.", tags: [.health],
            evidence: .source, totalCost: 3000, componentIDs: [1011, 1028], stats: ["FlatHPPoolMod": 800],
            isMayhemShopVerified: true)
        let kaenic = MayhemItem(id: 2504, name: "Kaenic Rookern", effect: "Gain a magic shield.", tags: [.health, .magicResist],
            evidence: .source, totalCost: 2900, componentIDs: [1011], stats: ["FlatHPPoolMod": 400, "FlatSpellBlockMod": 80],
            isMayhemShopVerified: true)
        let warmog = MayhemItem(id: 3083, name: "Warmog's Armor", effect: "Gain max health.", tags: [.health],
            evidence: .source, totalCost: 3100, componentIDs: [1011], stats: ["FlatHPPoolMod": 900], isMayhemShopVerified: true)
        let spirit = MayhemItem(id: 3065, name: "Spirit Visage", effect: "Gain magic resist.", tags: [.magicResist],
            evidence: .source, totalCost: 2900, stats: ["FlatSpellBlockMod": 50], isMayhemShopVerified: true)
        let catalog = MayhemCatalog(items: Dictionary(uniqueKeysWithValues: [belt, ruby, heart, kaenic, warmog, spirit].map { ($0.id, $0) }),
            champions: ["rell": .init(key: "rell", name: "Rell", tags: [.tank, .support]),
                        "aurelionsol": .init(key: "aurelionsol", name: "Aurelion Sol", tags: [.mage]),
                        "ryze": .init(key: "ryze", name: "Ryze", tags: [.mage]),
                        "amumu": .init(key: "amumu", name: "Amumu", tags: [.tank, .mage])])
        var context = MayhemContext(championKey: "rell", championName: "Rell", level: 5, gameTime: 117,
            enemies: ["aurelionsol", "ryze", "amumu"].map { MayhemPlayer(championKey: $0, name: $0) }, ownedItemIDs: [1011, 1028])
        func routes() -> [MayhemItemRoute] {
            MayhemCoachEngine.analyze(context: context, catalog: catalog, routeCandidates: [[2504, 3084, 3083]]).itemRoutes
        }
        #expect(try #require(routes().first).itemIDs.first == 3084)
        // Four ranged opponents remove the automatic rush until a major component is owned.
        context.enemies = ["aurelionsol", "ryze", "aurelionsol", "ryze"].map { MayhemPlayer(championKey: $0, name: $0) }
        context.ownedItemIDs = [1028]
        #expect(try #require(routes().first).itemIDs.first == 2504)
        context.ownedItemIDs = [1011]
        #expect(try #require(routes().first).itemIDs.first == 3084)
        context.ownedItemIDs = [2504, 3083, 1011, 1028]
        let late = routes()
        #expect(late.first?.itemIDs.first == 3065)
        #expect(late.allSatisfy { !$0.itemIDs.contains(3084) })
    }
}
