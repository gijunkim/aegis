import Foundation
import Testing
import RiftCore
import MayhemLiveCore
import MayhemSubscriptionAI
@testable import Aegis
@testable import MayhemDomainCore

/// Synthetic fixtures only. These tests never start polling, screen capture,
/// browser sign-in, account storage, or a provider request.
struct MayhemContextBoundaryTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try decoder.decode(type, from: Data(json.utf8))
    }

    private func game(_ mode: String = "KIWI") throws -> GameStats {
        try decode(GameStats.self, "{\"gameMode\":\"\(mode)\",\"gameTime\":720}")
    }

    private func active() throws -> ActivePlayer {
        try decode(ActivePlayer.self, #"{"riotId":"PrivateSelf#123","summonerName":"Legacy Self","level":11,"currentGold":2345}"#)
    }

    private func roster() throws -> [LiveRosterPlayer] {
        try decode([LiveRosterPlayer].self, #"""
        [
          {"riotId":"PrivateAlly#456","summonerName":"Legacy Self","championName":"Must Not Forward Ally","rawChampionName":"game_character_displayname_Kayle","level":10,"team":"ORDER","items":[{"itemID":3115,"count":1}]},
          {"riotId":"PrivateSelf#123","summonerName":"Legacy Self","championName":"Must Not Forward Self","rawChampionName":"game_character_displayname_MonkeyKing","level":11,"team":"ORDER","items":[{"itemID":3006,"count":1},{"itemID":2003,"count":2}]},
          {"riotId":"PrivateEnemy#789","summonerName":"Legacy Enemy","championName":"Must Not Forward Enemy","rawChampionName":"game_character_displayname_Brand","level":12,"team":"CHAOS","scores":{"kills":8,"deaths":3,"assists":12},"items":[{"itemID":3089,"count":1}]}
        ]
        """#)
    }

    private func formRoster(_ form: String) throws -> [LiveRosterPlayer] {
        try decode([LiveRosterPlayer].self, #"""
        [
          {"riotId":"PrivateAlly#456","championName":"","rawChampionName":"game_character_displayname_\#(form)","level":10,"team":"ORDER"},
          {"riotId":"PrivateSelf#123","championName":"","rawChampionName":"game_character_displayname_\#(form)","level":11,"team":"ORDER"},
          {"riotId":"PrivateEnemy#789","championName":"","rawChampionName":"game_character_displayname_\#(form)","level":12,"team":"CHAOS"}
        ]
        """#)
    }

    @Test func championFormsNormalizeAcrossTheWholeRoster() throws {
        let player = try active()
        for (form, expected) in [
            ("MonkeyKing", "wukong"), ("GnarBig", "gnar"), ("EliseSpider", "elise"),
            ("NidaleeCougar", "nidalee"), ("ShyvanaDragon", "shyvana"), ("JayceHammer", "jayce"),
            ("KaynAssassin", "kayn"), ("KaynSlayer", "kayn"), ("KledRider", "kled"),
            ("KledSkaarl", "kled"), ("QuinnValor", "quinn"), ("JarvanIV", "jarvaniv")
        ] {
            let players = try formRoster(form)
            #expect(ChampionRecognition.key(active: player, roster: players) == expected)
            let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: player)
            #expect(sample.championKey == expected)
            #expect(sample.allies.map(\.championKey) == [expected])
            #expect(sample.enemies.map(\.championKey) == [expected])
        }
    }

    @Test func malformedChampionKeysAreRejected() {
        for raw in [nil, "GnarBig", "game_character_displayname_", "game_character_displayname_Gnar!",
                    "game_character_displayname_Kayn"] {
            #expect(ChampionRecognition.canonicalKey(rawChampionName: raw) == nil)
        }
    }

    @MainActor @Test func gnarTransformPollsPreserveTheMatchAndHeldAugments() throws {
        let store = MayhemLiveStore()
        store.data.catalog.augments[1028] = MayhemAugment(id: 1028, name: "Erosion")
        let start = Date()
        func poll(_ form: String, at second: Int) throws -> Bool {
            let game = try decode(GameStats.self, #"{"gameMode":"KIWI","gameTime":\#(720 + second)}"#)
            let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game, roster: formRoster(form), active: active())
            let newMatch = store.registerGamePoll(sample, now: start.addingTimeInterval(Double(second)))
            store.context = sample
            return newMatch
        }
        #expect(try poll("Gnar", at: 0))
        let epoch = store.heldRecognitionEpoch
        store.setHeld(1028)
        for (second, form) in [(1, "GnarBig"), (2, "Gnar")] {
            #expect(try !poll(form, at: second))
            #expect(store.heldRecognitionEpoch == epoch)
            #expect(store.heldIDs == [1028])
        }
    }

    @Test func onlyRecognizedOwnSummonerPairEntersTheSnapshot() throws {
        var players = try roster()
        let raw = #"{"summonerSpellOne":{"rawDisplayName":"GeneratedTip_SummonerSpell_SummonerFlash_DisplayName"},"summonerSpellTwo":{"displayName":"Dash"}}"#
        players[0].summonerSpells = try decode(LiveSummonerSpells.self, raw)
        let absent = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: active())
        #expect(absent.summonerSpells == nil)
        players[1].summonerSpells = players[0].summonerSpells
        let observed = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: active())
        #expect(observed.summonerSpells == ["Flash", "Mark"])
        players[1].summonerSpells = try decode(LiveSummonerSpells.self, #"{"summonerSpellOne":{"displayName":"Flash"},"summonerSpellTwo":{"displayName":"Unrecognized"}}"#)
        let partial = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: active())
        #expect(partial.summonerSpells == nil)
    }

    @MainActor @Test func observedSpellRanksReachTheAIWithUnlearnedAndMissingSlotsDistinct() throws {
        var player = try active()
        player.abilities = try decode([String: ActivePlayer.Ability].self, #"""
        {"Q":{"abilityLevel":6},"W":{"abilityLevel":0},"E":{},"R":{"abilityLevel":2},"Passive":{"abilityLevel":1}}
        """#)
        let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: player)
        let store = MayhemLiveStore()
        let baseline = MayhemCoachEngine.analyze(context: sample, catalog: store.data.catalog)
        let request = try store.reviewInput(for: sample, analysis: baseline)
        struct Scenario: Decodable { let context: MayhemContext }
        let sent = try JSONDecoder().decode(Scenario.self, from: Data(request.scenarioJSON.utf8)).context
        #expect(sent.spellRanks == ["Q": 6, "W": 0, "R": 2])
        #expect(sent.ultimateRank == 2)
    }

    @Test func invalidOrUnobservedSpellRanksRemainUnknown() throws {
        var player = try active()
        let absent = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: player)
        #expect(absent.spellRanks == nil)
        player.abilities = try decode([String: ActivePlayer.Ability].self, #"""
        {"Q":{"abilityLevel":-1},"E":{"abilityLevel":7},"R":{"abilityLevel":9},"Unknown":{"abilityLevel":3}}
        """#)
        let invalid = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: player)
        #expect(invalid.spellRanks == nil)
        #expect(invalid.ultimateRank == nil)
        player.abilities = try decode([String: ActivePlayer.Ability].self, #"{"R":{"abilityLevel":0},"W":{"abilityLevel":-5}}"#)
        let partial = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: player)
        #expect(partial.spellRanks == ["R": 0])
        #expect(partial.ultimateRank == 0)
    }

    @Test func liveBoundaryRemovesPlayerIdentitiesBeforeSerialization() throws {
        let context = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: active())
        #expect(context.championKey == "wukong")
        #expect(context.championName == "wukong")
        #expect(context.allies.map(\.championKey) == ["kayle"])
        #expect(context.enemies.map(\.championKey) == ["brand"])
        #expect(context.ownedItemIDs == [3006, 2003])
        #expect(context.enemies.first?.items == [3089])
        #expect(context.enemies.first?.kills == 8)
        #expect(context.enemies.first?.deaths == 3)
        #expect(context.enemies.first?.assists == 12)
        #expect(context.allies.first?.kills == nil)
        #expect(context.gold == 2345)
        #expect(context.patch == nil)
        let encoded = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
        for forbidden in ["PrivateSelf", "PrivateAlly", "PrivateEnemy", "Legacy", "Must Not Forward", "riotId", "summonerName", "#123", "#456", "#789"] {
            #expect(!encoded.contains(forbidden))
        }
    }

    @Test func stackedChargesAndSeventhSlotDoNotBlockEquipmentAfterThreeCoreItems() throws {
        // Three completed items, two separate copies of one component, a potion
        // stack in slot 5 and two Poro-Snax charges in the dedicated trinket slot.
        let players = try decode([LiveRosterPlayer].self, #"""
        [{"riotId":"PrivateSelf#123","championName":"Blitzcrank","rawChampionName":"game_character_displayname_Blitzcrank",
          "level":11,"team":"ORDER","items":[{"itemID":1,"slot":0},{"itemID":2,"slot":1},{"itemID":3,"slot":2},
          {"itemID":1052,"slot":3},{"itemID":1052,"slot":4},{"itemID":2003,"count":3,"slot":5},{"itemID":220013,"count":2,"slot":6}]}]
        """#)
        let sample = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: active())
        #expect(sample.ownedItemIDs == [1, 2, 3, 1052, 1052, 2003])
        var items = Dictionary(uniqueKeysWithValues: (1...7).map {
            ($0, MayhemItem(id: $0, name: "Equipment \($0)", effect: "Gain ability power.", tags: [.abilityPower],
                            evidence: .source, totalCost: 2500, isMayhemShopVerified: true))
        })
        items[4]?.componentIDs = [1052, 1052]
        items[1052] = .init(id: 1052, name: "Amplifying Tome", totalCost: 400, isFinished: false)
        items[2003] = .init(id: 2003, name: "Health Potion", purchasable: false, occupiesBuildSlot: false)
        let catalog = MayhemCatalog(items: items)
        let next = try #require(MayhemCoachEngine.analyze(context: sample, catalog: catalog).itemRoutes.first)
        #expect(next.itemIDs.first == 4)
        #expect(MayhemCoachEngine.completionCost(item: items[4]!, owned: sample.ownedItemIDs, catalog: catalog) == 1700)
        #expect(MayhemCoachEngine.projectedBuild(itemIDs: next.itemIDs, context: sample, catalog: catalog).count == 5)
    }

    @Test(arguments: ["ARAM", "CHERRY", "CLASSIC", "TUTORIAL", "", "kiwi"])
    func everyNonMayhemModeIsRejected(_ mode: String) throws {
        #expect(throws: URLError.self) {
            try MayhemLiveProjection.sanitizedMayhemContext(game: game(mode), roster: roster(), active: active())
        }
    }

    @Test func missingActiveIdentityAndOversizedRosterAreRejected() throws {
        let unknown = try decode(ActivePlayer.self, #"{"riotId":"NotInRoster#1","level":11,"currentGold":100}"#)
        #expect(throws: URLError.self) {
            try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: unknown)
        }
        let oversized = try roster() + Array(repeating: roster()[0], count: 8)
        #expect(throws: URLError.self) {
            try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: oversized, active: active())
        }
    }

    @Test func nonfiniteGameDataCannotEnterAdviceContext() throws {
        let invalidGame = try decode(GameStats.self, #"{"gameMode":"KIWI","gameTime":"NaN"}"#)
        #expect(throws: URLError.self) {
            try MayhemLiveProjection.sanitizedMayhemContext(game: invalidGame, roster: roster(), active: active())
        }
        let invalidGold = try decode(ActivePlayer.self, #"{"riotId":"PrivateSelf#123","level":11,"currentGold":"Infinity"}"#)
        #expect(throws: URLError.self) {
            try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: roster(), active: invalidGold)
        }
    }

    @Test func legacyIdentityWorksWithoutEnteringReturnedContext() throws {
        let player = try decode(ActivePlayer.self, #"{"summonerName":"Private Legacy","level":3,"currentGold":75}"#)
        let players = try decode([LiveRosterPlayer].self, #"[{"summonerName":"Private Legacy","championName":"Ignored Name","rawChampionName":"game_character_displayname_Kayle","level":3,"team":"CHAOS"}]"#)
        let context = try MayhemLiveProjection.sanitizedMayhemContext(game: game(), roster: players, active: player)
        #expect(context.championKey == "kayle")
        #expect(context.allies.isEmpty)
        let encoded = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
        #expect(!encoded.contains("Private Legacy"))
        #expect(!encoded.contains("Ignored Name"))
    }
}

@MainActor struct MayhemSelectionStateTests {
    @Test func dismissedOrContradictedOfferCannotRestoreUnseenCardsToTheComparison() {
        let value = store()
        func card(_ id: Int, _ x: Double) -> RecognizedCard { .init(id: id, anchor: .init(x: x, y: 0.55)) }
        let a = card(1, 0.26), b = card(2, 0.50), c = card(3, 0.74), d = card(4, 0.26)
        let original = [a, b, c]
        value.observeOfferedCards(original, choiceVisible: true, exactTriple: true)
        value.observeOfferedCards([], choiceVisible: false, exactTriple: false)
        for _ in 0..<2 { value.observeOfferedCards([a], choiceVisible: true, exactTriple: false) }
        #expect(value.offeredIDs == [1])
        #expect(value.augmentPresentations.values.allSatisfy { !$0.suggested })
        value.observeOfferedCards(original, choiceVisible: true, exactTriple: true)
        for _ in 0..<2 { value.observeOfferedCards([d, c], choiceVisible: true, exactTriple: false) }
        #expect(value.offeredIDs == [4, 3])
        #expect(value.augmentPresentations.values.allSatisfy { !$0.suggested })
        value.observeOfferedCards([d, b, c], choiceVisible: true, exactTriple: true)
        #expect(value.offeredIDs == [4, 2, 3])
    }

    @Test func partialRerollsOnlyDrawConfirmedCardsAtCurrentlyReadPositions() {
        let value = store()
        func card(_ id: Int, _ x: Double) -> RecognizedCard { .init(id: id, anchor: .init(x: x, y: 0.55)) }
        let original = [card(1, 0.26), card(2, 0.5), card(3, 0.74)]
        value.observeOfferedCards(original, choiceVisible: true, exactTriple: true)
        #expect(value.cards == original)
        value.observeOfferedCards([original[2]], choiceVisible: true, exactTriple: false)
        #expect(value.cards == [original[2]])
        #expect(value.offeredIDs == [1, 2, 3])

        let changed = [card(4, 0.26), original[2]]
        value.observeOfferedCards(changed, choiceVisible: true, exactTriple: false)
        #expect(value.cards == [original[2]])
        #expect(!value.offeredIDs.contains(1))
        value.observeOfferedCards(changed, choiceVisible: true, exactTriple: false)
        #expect(value.cards == changed)

        let swapped = [card(2, 0.26), card(4, 0.5)]
        value.observeOfferedCards(swapped, choiceVisible: true, exactTriple: false)
        #expect(value.cards.isEmpty)
        value.observeOfferedCards(swapped, choiceVisible: true, exactTriple: false)
        #expect(value.cards == swapped)
        value.observeOfferedCards([], choiceVisible: false, exactTriple: false)
        #expect(value.cards.isEmpty && value.offeredIDs.isEmpty)
        value.resetSelections()
        value.observeOfferedCards(swapped, choiceVisible: true, exactTriple: false)
        #expect(value.cards.isEmpty)
    }

    private func store(review: MayhemLiveStore.Review? = nil) -> MayhemLiveStore {
        let value = MayhemLiveStore(review: review)
        value.data.catalog = MayhemCatalog(
            augments: Dictionary(uniqueKeysWithValues: (1...10).map {
                ($0, MayhemAugment(id: $0, name: "Fixture \($0)", effect: "Gain ability power.", tags: [.abilityPower], evidence: .source))
            }),
            champions: ["kayle": MayhemChampion(key: "kayle", name: "Kayle", effect: "Source classes: Mage", tags: [.mage], evidence: .source)],
            patch: "16.22.1", source: "Synthetic test catalog")
        value.data.loaded = true
        value.context = MayhemContext(championKey: "kayle", championName: "Kayle", gold: 2200, level: 11, gameTime: 720)
        value.reanalyze()
        return value
    }

    private func review() throws -> SubscriptionReview {
        try JSONDecoder().decode(SubscriptionReview.self, from: Data(#"{"summary":"Synthetic review","alternatives":[],"itemRoutes":[],"uncertainties":[]}"#.utf8))
    }

    @Test func combinedReviewFollowsNewOfferAndConfirmedPickWithoutRepeatingTheSameRequest() async throws {
        var inputs: [SubscriptionReviewInput] = []
        let result = try review()
        let value = store { input, _ in inputs.append(input); return result }
        value.isPreview = true
        value.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"test","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        value.selectedModel = "fixture"
        value.automaticAI = true
        for _ in 0..<100 where inputs.count < 1 { await Task.yield() }
        #expect(inputs.count == 1)
        for id in 1...3 { value.toggleOffer(id) }
        for _ in 0..<100 where inputs.count < 2 { await Task.yield() }
        try #require(inputs.count == 2)
        #expect(inputs[1].offeredChoiceIDs == ["1", "2", "3"])
        value.setHeld(2)
        for _ in 0..<100 where inputs.count < 3 { await Task.yield() }
        try #require(inputs.count == 3)
        #expect(inputs[2].offeredChoiceIDs.isEmpty)
        struct DataSent: Decodable { let context: MayhemContext; let augmentTiers: [MayhemCardTierComparison] }
        let sent = try JSONDecoder().decode(DataSent.self, from: Data(inputs[2].scenarioJSON.utf8))
        #expect(sent.context.heldSelectionConfirmed && sent.context.heldAugmentIDs == [2])
        #expect(sent.augmentTiers == [.init(augmentID: 2, pairing: nil, aramMayhem: nil)])
        value.reanalyze()
        await Task.yield()
        #expect(inputs.count == 3)
    }

    @Test func augmentOnlyReviewsSurviveSoftTicksAndSupersededRerollsCannotPublish() async throws {
        var inputs: [SubscriptionReviewInput] = []
        var replies: [CheckedContinuation<SubscriptionReview, Never>] = []
        let value = store { input, _ in
            inputs.append(input)
            return await withCheckedContinuation { replies.append($0) }
        }
        value.isPreview = true
        value.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"test","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        value.selectedModel = "fixture"
        value.augmentOnlyAI = true
        value.automaticAI = true
        value.context?.gold = 249
        value.context?.gameTime = 119
        value.toggleOffer(1); value.toggleOffer(2)
        await Task.yield()
        #expect(inputs.isEmpty)
        value.toggleOffer(3)
        for _ in 0..<100 where replies.count < 1 { await Task.yield() }
        try #require(replies.count == 1)
        #expect(inputs[0].offeredChoiceIDs == ["1", "2", "3"])
        #expect(inputs[0].allowedItemIDs.isEmpty)
        #expect(inputs[0].scenarioJSON.contains("offeredAugmentsOnly"))
        value.context?.gold = 251
        value.context?.gameTime = 120
        value.data.revision += 1
        value.reanalyze()
        value.toggleOffer(3); value.toggleOffer(4)
        for _ in 0..<100 where replies.count < 2 { await Task.yield() }
        try #require(replies.count == 2)
        #expect(inputs[1].offeredChoiceIDs == ["1", "2", "4"])
        replies[0].resume(returning: try review())
        await Task.yield()
        #expect(value.aiReview == nil)
        let reply = try JSONDecoder().decode(SubscriptionReview.self, from: Data(#"{"summary":"Fixture card comparison","alternatives":[],"uncertainties":["Unknown"],"itemRoutes":[{"itemIDs":["9999"],"explanation":"bad shop route","buildConcept":"fixture"}]}"#.utf8))
        value.context?.gold = 255
        value.context?.gameTime = 126
        value.data.revision += 1
        value.reanalyze()
        replies[1].resume(returning: reply)
        for _ in 0..<100 where value.aiReview == nil { await Task.yield() }
        #expect(value.aiReview?.summary == "Fixture card comparison")
        #expect(value.aiReview?.itemRoutes.isEmpty == true)
        value.context?.ownedItemIDs = [42]
        value.reanalyze()
        #expect(value.aiReview == nil)
        #expect(inputs.count == 2)
    }

    @Test(arguments: [false, true])
    func aNewMatchingGuideSupersedesTheSameOfferReview(firstCompleted: Bool) async throws {
        var inputs: [SubscriptionReviewInput] = []
        var replies: [CheckedContinuation<SubscriptionReview, Never>] = []
        let value = store { input, _ in
            inputs.append(input)
            return await withCheckedContinuation { replies.append($0) }
        }
        value.isPreview = true
        value.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"test","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        value.selectedModel = "fixture"
        value.augmentOnlyAI = true
        value.automaticAI = true
        for id in 1...3 { value.toggleOffer(id) }
        for _ in 0..<100 where replies.isEmpty { await Task.yield() }
        try #require(replies.count == 1)
        func ranking(_ preferred: Int) throws -> SubscriptionReview {
            let choices = [preferred] + [1, 2, 3].filter { $0 != preferred }
            let alternatives = choices.map { ["choiceID": String($0), "assessment": $0 == preferred ? "preferred" : "compared",
                "explanation": "Fixture choice rationale.", "tradeoff": "Fixture condition."] }
            let data = try JSONSerialization.data(withJSONObject: ["summary": "Fixture", "alternatives": alternatives,
                "itemRoutes": [], "uncertainties": []] as [String: Any])
            return try JSONDecoder().decode(SubscriptionReview.self, from: data)
        }
        let original = try ranking(1), guided = try ranking(2)
        if firstCompleted {
            replies[0].resume(returning: original)
            for _ in 0..<100 where value.aiReview == nil { await Task.yield() }
            try #require(value.aiReview?.alternatives.first?.choiceID == "1")
        }
        let collector = BuildItem(id: 6676, name: "The Collector", imageURL: "")
        value.guide.itemBuilds = [ItemBuild(items: [collector], winRate: 0, pickRate: 0, games: 120)]
        value.guide.patch = "16.21"
        value.reanalyze()
        await Task.yield()
        #expect(replies.count == 1)
        #expect((value.aiReview != nil) == firstCompleted)

        value.guide.patch = "16.22"
        value.reanalyze()
        #expect(value.aiReview == nil)
        for _ in 0..<100 where replies.count < 2 { await Task.yield() }
        try #require(replies.count == 2)
        struct Guide: Decodable { let orderedChampionBuilds: [[Int]]; let buildSampleCounts: [Int] }
        let requests = try inputs.map { try JSONDecoder().decode(Guide.self, from: Data($0.scenarioJSON.utf8)) }
        #expect(requests[0].orderedChampionBuilds.isEmpty)
        #expect(requests[1].orderedChampionBuilds == [[6676]] && requests[1].buildSampleCounts == [120])
        if !firstCompleted {
            replies[0].resume(returning: original)
            await Task.yield()
            #expect(value.aiReview == nil)
        }
        replies[1].resume(returning: guided)
        for _ in 0..<100 where value.aiReview == nil { await Task.yield() }
        try #require(value.aiReview?.alternatives.first?.choiceID == "2")
        value.context?.gold += 2
        value.reanalyze()
        #expect(value.aiReview != nil)
        // A change to the evidence clears the visible ranking immediately but
        // cannot run up additional guided requests inside the same window.
        value.guide.itemBuilds = [ItemBuild(items: [collector], winRate: 0, pickRate: 0, games: 124)]
        value.reanalyze()
        await Task.yield()
        #expect(value.aiReview == nil && replies.count == 2)
    }

    @Test func manualOffersDoNotInventHeldSelections() {
        let value = store()
        value.toggleOffer(1); value.toggleOffer(2); value.toggleOffer(3)
        #expect(value.offeredIDs == [1, 2, 3])
        #expect(value.context?.offeredAugmentIDs == [1, 2, 3])
        #expect(value.heldIDs.isEmpty)
        #expect(!value.heldConfirmed)
        value.toggleOffer(4)
        value.toggleOffer(5)
        #expect(value.offeredIDs == [1, 2, 3, 4])
        #expect(value.context?.offeredAugmentIDs == [1, 2, 3, 4])
        #expect(value.heldIDs.isEmpty && !value.heldConfirmed)
        value.toggleOffer(4)
        value.toggleOffer(2)
        #expect(value.offeredIDs == [1, 3])
        #expect(value.heldIDs.isEmpty)
    }

    @Test func aModelCannotPreferAProtectionWindowWhenTheUltimateIsSealed() async throws {
        let reply = try JSONDecoder().decode(SubscriptionReview.self, from: Data(#"{"summary":"Fixture","alternatives":[{"choiceID":"1","assessment":"preferred","explanation":"Use R","tradeoff":"Fixture"},{"choiceID":"2","assessment":"compared","explanation":"Fixture","tradeoff":"Fixture"},{"choiceID":"3","assessment":"compared","explanation":"Fixture","tradeoff":"Fixture"}],"uncertainties":[],"itemRoutes":[]}"#.utf8))
        let value = store { _, _ in reply }
        value.isPreview = true
        value.data.catalog.augments[1]?.effect = "Casting your Ultimate makes you Invulnerable for 2 seconds."
        value.data.catalog.augments[10]?.effect = "Your Ultimate Ability is sealed."
        value.setHeld(10)
        for id in 1...3 { value.toggleOffer(id) }
        let blocked = try #require(value.analysis?.augmentAdvice.first(where: { $0.id == 1 }))
        #expect(blocked.triggerBlocked == true)
        value.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"test","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        value.selectedModel = "fixture"
        #expect(value.requestAI())
        for _ in 0..<100 where !value.aiComparisonIncomplete { await Task.yield() }
        #expect(value.aiComparisonIncomplete && value.aiReview == nil)
    }

    @Test func explicitPickUpdatesSynergyAndInvalidatesPreviousAI() throws {
        let value = store()
        value.toggleOffer(1); value.toggleOffer(2)
        value.aiReview = try review()
        value.setHeld(2)
        #expect(value.heldIDs == [2])
        #expect(value.heldConfirmed)
        #expect(value.offeredIDs.isEmpty)
        #expect(value.context?.heldAugmentIDs == [2])
        #expect(value.context?.offeredAugmentIDs.isEmpty == true)
        #expect(value.aiReview == nil)
        value.setHeld(2); value.setHeld(999); value.toggleOffer(2)
        #expect(value.heldIDs == [2])
        #expect(value.offeredIDs.isEmpty)
    }

    @Test func sessionResetClearsOffersHeldAndPreviousAI() throws {
        let value = store()
        value.setHeld(1); value.toggleOffer(2)
        value.recentOfferIDs = [1, 2, 3]
        value.aiReview = try review()
        value.resetSelections()
        value.reanalyze()
        #expect(value.heldIDs.isEmpty)
        #expect(value.offeredIDs.isEmpty)
        #expect(value.recentOfferIDs.isEmpty)
        #expect(value.cards.isEmpty)
        #expect(!value.heldConfirmed)
        #expect(value.aiReview == nil)
        #expect(value.context?.heldAugmentIDs.isEmpty == true)
        #expect(value.context?.offeredAugmentIDs.isEmpty == true)
    }

    @Test func shortAIPlanKeepsItsPurchasesAndPlansThroughTheRemainingLegalSlots() async throws {
        let reply = try JSONDecoder().decode(SubscriptionReview.self, from: Data(#"{"summary":"Core","alternatives":[],"uncertainties":[],"itemRoutes":[{"itemIDs":["5","4","3"],"explanation":"Three-item core","buildConcept":"AP"}]}"#.utf8))
        let value = store { _, _ in reply }
        value.data.catalog.items = Dictionary(uniqueKeysWithValues: (1...8).map {
            ($0, MayhemItem(id: $0, name: "Equipment \($0)", effect: "Gain ability power.", tags: [.abilityPower],
                            evidence: .source, totalCost: 2500, isMayhemShopVerified: true))
        })
        // An incompatible sibling of an AI-chosen item must never fill a slot.
        value.data.catalog.items[5]?.exclusiveGroups = ["Unique"]
        value.data.catalog.items[1]?.exclusiveGroups = ["Unique"]
        value.data.revision += 1
        value.isPreview = true
        value.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"test","displayName":"Fixture","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        value.selectedModel = "fixture"
        value.reanalyze()
        let aiTaskStarted = value.requestAI()
        #expect(aiTaskStarted)
        for _ in 0..<100 where value.aiReview == nil { await Task.yield() }
        try #require(value.aiReview != nil)
        let items = value.overlayBuildItemIDs
        #expect(Array(items.prefix(3)) == [5, 4, 3])
        #expect(items.count == 6)
        #expect(!items.contains(1))
        #expect(value.overlayNextItemID == 5)
        #expect(value.overlayBuildSource == "AI + Local")
        #expect(MayhemCoachEngine.validateRoute(itemIDs: items, context: value.context!, catalog: value.data.catalog, now: value.context!.capturedAt))
        value.context?.ownedItemIDs = [5, 4, 3]
        value.reanalyze()
        #expect(value.aiReview == nil)
        #expect(value.overlayBuildItemIDs.count == 6)
        let fourth = try #require(value.overlayNextItemID)
        #expect(![1, 5, 4, 3].contains(fourth))
    }

    @Test func visibleBuildAndCatalogChangesInvalidatePreviousAI() throws {
        let value = store()
        value.aiReview = try review()
        value.context?.ownedItemIDs = [3115]
        value.reanalyze()
        #expect(value.aiReview == nil)
        value.aiReview = try review()
        value.data.revision += 1
        value.reanalyze()
        #expect(value.aiReview == nil)
        // A catalog version is not evidence of the running match's patch.
        #expect(value.context?.patch == nil)
        #expect(value.analysis?.warnings.contains(where: { $0.contains("Patch alignment is unverified") }) == true)
    }

    @Test func staleLiveSnapshotPausesRecommendationsAndCannotRequestAI() throws {
        let value = store()
        value.account = try JSONDecoder().decode(SubscriptionAccount.self, from: Data(#"{"id":"synthetic-account","displayName":"Synthetic","email":"fixture@example.invalid","planUsageEnabled":true}"#.utf8))
        value.selectedModel = "synthetic-model"
        #expect(value.canAskAI)
        value.context?.capturedAt = Date().addingTimeInterval(-30)
        value.reanalyze()
        #expect(!value.isLive)
        #expect(value.analysis?.itemRoutes.isEmpty == true)
        #expect(value.analysis?.augmentAdvice.isEmpty == true)
        #expect(value.analysis?.confidence == "Unavailable")
        #expect(!value.canAskAI)
        value.requestAI()
        #expect(value.aiReview == nil)
        #expect(value.account?.id == "synthetic-account")
    }

    @Test func automaticHUDPicksEnterContextWithoutAnyManualReport() {
        let value = store()
        let start = Date().addingTimeInterval(-1)
        for offset in [0.0, 0.35, 0.7] {
            let slots = (0..<5).map { index in
                MayhemHeldSlotEvidence(slot: index, candidateIDs: index == 0 ? [2] : [],
                    confidence: 0.99, margin: 0.2, isEmpty: index != 0)
            }
            value.observeHeldPanel(MayhemHeldPanelObservation(epoch: value.heldRecognitionEpoch,
                capturedAt: start.addingTimeInterval(offset), selfPanelLocated: true, slots: slots))
        }
        #expect(value.heldIDs == [2])
        #expect(value.context?.heldAugmentIDs == [2])
        #expect(value.heldConfirmed)
        #expect(value.heldDetectionStatus.contains("automatically"))
    }

    @Test func unreadableHUDDoesNotEraseManualCorrectionAndPriorMatchCannotApply() {
        let value = store()
        value.setHeld(1)
        value.observeHeldPanel(MayhemHeldPanelObservation(epoch: value.heldRecognitionEpoch, selfPanelLocated: false))
        #expect(value.heldIDs == [1])
        let oldEpoch = value.heldRecognitionEpoch
        value.resetSelections(); value.reanalyze()
        let slots = (0..<5).map { MayhemHeldSlotEvidence(slot: $0, candidateIDs: $0 == 0 ? [2] : [],
            confidence: 0.99, margin: 0.2, isEmpty: $0 != 0) }
        value.observeHeldPanel(MayhemHeldPanelObservation(epoch: oldEpoch, selfPanelLocated: true, slots: slots))
        #expect(value.heldIDs.isEmpty)
        #expect(!value.heldConfirmed)
    }

    @Test func aiInputCarriesTheShopFormAndOriginalGuideSampleCount() throws {
        let value = store()
        var evolved = MayhemItem(id: 3042, name: "Muramana", effect: "Deals physical damage.",
            tags: [.attackDamage], evidence: .source, totalCost: 2900, purchasable: false)
        evolved.purchaseFormID = 3004
        let base = MayhemItem(id: 3004, name: "Manamune", effect: "Grants attack damage.",
            tags: [.attackDamage], evidence: .source, totalCost: 2900, isMayhemShopVerified: true)
        let trinity = MayhemItem(id: 3078, name: "Trinity Force", effect: "Empowers an attack.",
            tags: [.attackDamage], evidence: .source, totalCost: 3333, isMayhemShopVerified: true)
        value.data.catalog.items = [3042: evolved, 3004: base, 3078: trinity]
        value.guide.patch = "16.22"
        value.guide.itemBuilds = [(evolved, 51), (base, 4)].map { item, games in
            ItemBuild(items: [item, trinity].map { BuildItem(id: $0.id, name: $0.name, imageURL: "") },
                winRate: 0, pickRate: 0, games: games)
        }
        struct Guide: Decodable { let orderedChampionBuilds: [[Int]]; let buildSampleCounts: [Int] }
        var sample = try #require(value.context)
        for ownsEvolution in [false, true] {
            sample.ownedItemIDs = ownsEvolution ? [3042] : []
            value.context = sample
            value.reanalyze()
            let request = try value.reviewInput(for: sample, analysis: #require(value.analysis))
            let guide = try JSONDecoder().decode(Guide.self, from: Data(request.scenarioJSON.utf8))
            #expect(guide.orderedChampionBuilds == [[ownsEvolution ? 3042 : 3004, 3078]])
            #expect(guide.buildSampleCounts == [51])
            #expect(request.allowedItemIDs.contains("3004") == !ownsEvolution)
            #expect(!request.allowedItemIDs.contains("3042"))
        }
    }

    @Test func aiInputKeepsOffersHypotheticalAndSendsAnOrderedMatchingGuide() throws {
        let value = store()
        value.data.catalog.items[20] = MayhemItem(id: 20, name: "Hybrid", effect: "Grants bonus attack damage and ability power.",
            tags: [.attackDamage, .abilityPower], evidence: .source, totalCost: 2800,
            stats: ["FlatPhysicalDamageMod": 45, "FlatMagicDamageMod": 45], isMayhemShopVerified: true)
        value.data.catalog.augments[1]?.statConversion = MayhemStatConversion(direction: .bonusADToAP,
            rate: 5.0 / 3, destinationAmp: 0.15)
        value.guide.patch = "16.22"
        value.guide.itemBuilds = [ItemBuild(items: [BuildItem(id: 20, name: "Hybrid", imageURL: "")],
            winRate: 0, pickRate: 0, games: 10)]
        var sample = try #require(value.context)
        sample.offeredAugmentIDs = [1]
        let local = try #require(value.analysis)
        struct Input: Decodable {
            let marginalEquipmentStats: [Int: [String: Double]]
            let orderedChampionBuilds: [[Int]]
            let guidePatch: String?
        }
        func decoded() throws -> Input {
            let request = try value.reviewInput(for: sample, analysis: local)
            return try JSONDecoder().decode(Input.self, from: Data(request.scenarioJSON.utf8))
        }
        #expect(try decoded().marginalEquipmentStats.isEmpty)
        #expect(try decoded().orderedChampionBuilds == [[20]])
        sample.offeredAugmentIDs = []
        sample.heldAugmentIDs = [1]
        sample.heldSelectionConfirmed = true
        #expect(try decoded().marginalEquipmentStats[20] == ["effectiveBonusAD": 0, "effectiveAP": 138])
        value.guide.patch = "16.23"
        #expect(try decoded().guidePatch == nil)
        #expect(try decoded().orderedChampionBuilds.isEmpty)
    }

    @Test func connectedInputSeparatesItemHasteFromFixedGrantsAndEnemyOwnership() throws {
        let value = store()
        value.data.catalog.items[20] = MayhemItem(id: 20, name: "Rival equipment", effect: "Grants attack speed.",
            tags: [.attackSpeed], evidence: .source, totalCost: 2700, stats: ["PercentAttackSpeedMod": 0.5],
            isMayhemShopVerified: false)
        value.data.catalog.items[21] = MayhemItem(id: 21, name: "Candidate equipment", effect: "Grants attack speed.",
            tags: [.attackSpeed], evidence: .source, totalCost: 2900,
            stats: ["PercentAttackSpeedMod": 0.5, "AbilityHaste": 15], isMayhemShopVerified: true)
        value.data.catalog.augments[1]?.statRules = [
            .init(kind: .consumeSource, source: .attackSpeedPercent, destination: .abilityHaste, rate: 0.65, sourceKey: "fixture"),
            .init(kind: .flatGrant, destination: .cooldownReductionPercent, rate: 10, sourceKey: "fixture")]
        var sample = try #require(value.context)
        sample.heldSelectionConfirmed = true
        sample.heldAugmentIDs = [1]
        sample.enemies = [MayhemPlayer(championKey: "kayle", name: "Fixture", items: [20])]
        let input = try value.reviewInput(for: sample, analysis: #require(value.analysis))
        struct Input: Decodable {
            let derivedEquipmentStats: [Int: [String: Double]]
            let ownedEquipmentProjection: MayhemProjectedStats
        }
        let decoded = try JSONDecoder().decode(Input.self, from: Data(input.scenarioJSON.utf8))
        #expect(decoded.ownedEquipmentProjection.cooldownReductionPercent == 10)
        #expect(decoded.derivedEquipmentStats[21] == ["abilityHaste": 47.5])
        #expect(decoded.derivedEquipmentStats[20] == nil)
        value.data.revision += 1
        value.reanalyze()
        #expect(value.overlayNextItemID == 21)
        #expect(value.overlayGoldShortfall == 700)
    }

    @Test func buildHeadingDistinguishesBlockedSlotsFromACompletedBuildAndANextPurchase() {
        let value = store()
        value.isPreview = true
        for id in 10...16 {
            value.data.catalog.items[id] = MayhemItem(id: id, name: "Item \(id)", effect: "Gain ability power.",
                tags: [.abilityPower], evidence: .source, totalCost: 2600, isMayhemShopVerified: true)
        }
        value.data.catalog.items[19] = MayhemItem(id: 19, name: "Potion", isFinished: false, occupiesBuildSlot: false)
        value.data.catalog.items[20] = MayhemItem(id: 20, name: "Trinket", isFinished: false,
            occupiesBuildSlot: false, occupiesInventorySlot: false)
        value.context?.ownedItemIDs = [10, 11, 12, 13, 14, 19, 20]
        value.reanalyze()
        #expect(value.overlayPurchaseTitle == "Inventory full")
        value.context?.ownedItemIDs = [10, 11, 12, 13, 14, 20]
        value.reanalyze()
        #expect(value.overlayNextItemID != nil)
        #expect(value.overlayPurchaseTitle == value.overlayNextItemID.map(value.name))
        value.context?.ownedItemIDs = [10, 11, 12, 13, 14, 15, 20]
        value.reanalyze()
        #expect(value.overlayPurchaseTitle == "Build complete")
        value.context?.ownedItemIDs = [10, 11, 12, 13, 14, 999]
        value.reanalyze()
        #expect(value.overlayPurchaseTitle == "Inventory full")
        value.context?.ownedItemIDs = [10, 11, 12, 13, 19, 999]
        value.reanalyze()
        #expect(value.overlayPurchaseTitle == "Inventory full")
        value.data.loaded = false
        #expect(value.overlayPurchaseTitle == "Waiting for a route")
    }

    @Test func missingCatalogClearsOverlayPlanAndRecoveryRebuildsIt() {
        let value = store()
        value.data.catalog.items[20] = MayhemItem(id: 20, name: "Fixture item", effect: "Gain ability power.",
            tags: [.abilityPower], evidence: .source, totalCost: 2000, isMayhemShopVerified: true)
        value.data.revision += 1; value.reanalyze()
        #expect(value.overlayBuildItemIDs == [20])
        #expect(value.overlayNextItemID == 20)
        value.data.loaded = false; value.reanalyze()
        #expect(value.overlayBuildItemIDs.isEmpty)
        #expect(value.overlayNextItemID == nil)
        value.data.loaded = true; value.reanalyze()
        #expect(value.overlayBuildItemIDs == [20])
    }
}
