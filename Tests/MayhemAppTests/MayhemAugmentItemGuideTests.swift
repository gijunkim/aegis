import AppKit
import Foundation
import Testing
import RiftCore
import MayhemLiveCore
@testable import Aegis
@testable import MayhemDomainCore

struct MayhemAugmentItemGuideTests {
    private func sampleCatalog() -> MayhemCatalog {
        var items: [Int: MayhemItem] = [
            6653: MayhemItem(id: 6653, name: "Liandry's Torment", effect: "Damaging abilities burn enemies for magic damage per second.",
                             tags: [.abilityPower, .health, .magicDamage], evidence: .source, totalCost: 3000,
                             stats: ["FlatMagicDamageMod": 70, "FlatHPPoolMod": 300], isMayhemShopVerified: true),
            2503: MayhemItem(id: 2503, name: "Blackfire Torch", effect: "Damaging abilities burn enemies for magic damage per second.",
                             tags: [.abilityPower, .mana, .haste], evidence: .source, totalCost: 2800,
                             stats: ["FlatMagicDamageMod": 80, "FlatMPPoolMod": 600], isMayhemShopVerified: true),
            3071: MayhemItem(id: 3071, name: "Black Cleaver", effect: "Dealing physical damage reduces armor.",
                             tags: [.attackDamage, .health, .armorPenetration], evidence: .source, totalCost: 3000,
                             stats: ["FlatPhysicalDamageMod": 40, "FlatHPPoolMod": 400], isMayhemShopVerified: true),
            8010: MayhemItem(id: 8010, name: "Bloodletter's Curse", effect: "Dealing magic damage shreds magic resist.",
                             tags: [.abilityPower, .health, .magicPenetration], evidence: .source, totalCost: 2900,
                             stats: ["FlatMagicDamageMod": 60, "FlatHPPoolMod": 350], isMayhemShopVerified: true),
            3087: MayhemItem(id: 3087, name: "Statikk Shiv", effect: "Your energized attacks fire chain lightning dealing magic damage.",
                             tags: [.attackDamage, .abilityPower, .attackSpeed], evidence: .source, totalCost: 2700,
                             stats: ["FlatPhysicalDamageMod": 45, "FlatMagicDamageMod": 45, "PercentAttackSpeedMod": 0.3], isMayhemShopVerified: true),
            3085: MayhemItem(id: 3085, name: "Runaan's Hurricane", effect: "Attacks fire additional bolts on-hit.",
                             tags: [.attackSpeed, .criticalStrike, .onHit], evidence: .source, totalCost: 2650,
                             stats: ["PercentAttackSpeedMod": 0.4, "FlatCritChanceMod": 0.25], isMayhemShopVerified: true),
            3031: MayhemItem(id: 3031, name: "Infinity Edge", effect: "Critical strikes deal bonus damage.",
                             tags: [.attackDamage, .criticalStrike], evidence: .source, totalCost: 3400,
                             stats: ["FlatPhysicalDamageMod": 70, "FlatCritChanceMod": 0.25, "FlatCritDamageMod": 0.4], isMayhemShopVerified: true),
            3089: MayhemItem(id: 3089, name: "Rabadon's Deathcap", effect: "Increases your total ability power by 30%.",
                             tags: [.abilityPower], evidence: .source, totalCost: 3600,
                             stats: ["FlatMagicDamageMod": 130], isMayhemShopVerified: true),
            3004: MayhemItem(id: 3004, name: "Manamune", effect: "Grants bonus AD from mana.",
                             tags: [.attackDamage, .mana], evidence: .source, totalCost: 2900,
                             stats: ["FlatPhysicalDamageMod": 35, "FlatMPPoolMod": 500], isMayhemShopVerified: true),
            3146: MayhemItem(id: 3146, name: "Hextech Gunblade", effect: "Hybrid damage and omnivamp.",
                             tags: [.attackDamage, .abilityPower, .healing], evidence: .source, totalCost: 3250,
                             stats: ["FlatPhysicalDamageMod": 40, "FlatMagicDamageMod": 80], isMayhemShopVerified: true),
            3006: MayhemItem(id: 3006, name: "Berserker's Greaves", effect: "Grants attack speed and movement speed.",
                             tags: [.attackSpeed, .movementSpeed], evidence: .source, totalCost: 1100,
                             stats: ["PercentAttackSpeedMod": 0.25, "FlatMovementSpeedMod": 45],
                             exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            3042: MayhemItem(id: 3042, name: "Muramana", effect: "Deals bonus physical damage.",
                             tags: [.attackDamage, .mana], evidence: .source, totalCost: 2900, purchasable: false,
                             stats: ["FlatPhysicalDamageMod": 35, "FlatMPPoolMod": 860], isMayhemShopVerified: false)
        ]
        items[3042]?.purchaseFormID = 3004

        let augments: [Int: MayhemAugment] = [
            1028: MayhemAugment(id: 1028, name: "Erosion", effect: "Damaging enemies shreds armor and magic resist.", tags: [.armorPenetration, .magicPenetration], evidence: .inferred),
            1034: MayhemAugment(id: 1034, name: "Veil of Warding", effect: "Gain a spell shield every 30 seconds.", tags: [.shielding], evidence: .inferred),
            1054: MayhemAugment(id: 1054, name: "Master of Duality", effect: "Attacks grant AP and spells grant AD.", tags: [.attack, .spell], evidence: .inferred),
            1076: MayhemAugment(id: 1076, name: "Sonic Boom", effect: "Buffing or healing an ally damages nearby enemies.", tags: [.healing, .shielding], evidence: .inferred),
            1205: MayhemAugment(id: 1205, name: "ADAPt", effect: "Convert bonus AD into AP.", tags: [.convertsADToAP], evidence: .inferred,
                                statConversion: MayhemStatConversion(direction: .bonusADToAP, rate: 5.0 / 3.0, destinationAmp: 0.15)),
            1007: MayhemAugment(id: 1007, name: "Blunt Force", effect: "Increase your Attack Damage by 20%.", tags: [.attackDamage], evidence: .inferred)
        ]
        var champions: [String: MayhemChampion] = [
            "brand": MayhemChampion(key: "brand", name: "Brand", effect: "Source classes: Mage", tags: [.mage], evidence: .source),
            "jinx": MayhemChampion(key: "jinx", name: "Jinx", effect: "Source classes: Marksman", tags: [.marksman], evidence: .source)
        ]
        champions["jinx"]?.baseAttackRange = 525
        return MayhemCatalog(items: items, augments: augments, champions: champions, patch: "16.23.1")
    }

    @Test func bundledVideoGuideLoadsCompleteCuratedDatasetAndFinalRevisions() throws {
        let guide = MayhemAugmentItemGuide.bundled
        #expect(guide.entries.count >= 120)
        let surgeField = try #require(guide.entries[2134])
        #expect(surgeField.name == "Surge Field")
        #expect(surgeField.items.isEmpty)
        #expect(guide.entries[1026]?.items == [3116, 6694, 3009])
        // Final review revision at 02:20:40 adds Whispering Circlet (2526) and excludes Dawncore (6621).
        let sonicBoom = try #require(guide.entries[1076])
        #expect(sonicBoom.items.contains(2526))
        #expect(!sonicBoom.items.contains(6621))
        // Explicit trap warnings from the video are preserved.
        #expect(guide.entries[1034]?.avoid == "Skip Edge/Banshee")
        #expect(guide.entries[1088]?.avoid == "Skip Malignance")
        #expect(guide.entries[1118]?.avoid == "No IE synergy")
        #expect(guide.entries[3081]?.avoid == "Skip IE (trap)")
        #expect(guide.allReferencedItemIDs.count >= 75)
    }

    @Test func curatedRecommendationsOrderByChampionFitAndMarkOwnedOrPlannedItems() throws {
        let guide = MayhemAugmentItemGuide.bundled
        let catalog = sampleCatalog()

        let brand = MayhemContext(championKey: "brand", championName: "Brand", gold: 2000, level: 9, gameTime: 400,
                                  ownedItemIDs: [6653])
        let brandErosion = try #require(guide.recommend(for: 1028, context: brand, catalog: catalog, plannedItemIDs: [2503]))
        #expect(brandErosion.origin == .curated)
        #expect(brandErosion.items.first?.id == 6653)
        #expect(brandErosion.items.first?.owned == true)
        #expect(brandErosion.items.contains { $0.id == 2503 && $0.planned })
        #expect(!brandErosion.items.contains { $0.id == 3071 })

        let jinx = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 2000, level: 9, gameTime: 400)
        let jinxErosion = try #require(guide.recommend(for: 1028, context: jinx, catalog: catalog))
        #expect(jinxErosion.items.first?.id == 3071)

        // Evolved Tear item owned marks its shop form as owned on ADAPt.
        let brandMuramana = MayhemContext(championKey: "brand", championName: "Brand", gold: 2000, level: 11, gameTime: 600,
                                          ownedItemIDs: [3042])
        let adapt = try #require(guide.recommend(for: 1205, context: brandMuramana, catalog: catalog))
        #expect(adapt.items.contains { $0.id == 3004 && $0.owned })

        // Trap-only augment (Veil of Warding) still returns warning without inventing items.
        let veil = try #require(guide.recommend(for: 1034, context: brand, catalog: catalog))
        #expect(veil.items.isEmpty)
        #expect(veil.avoid == "Skip Edge/Banshee")
    }

    @Test func localMatchStatsSupplyChampionFilteredFallbackAndBreakTiesBeforeAlphabetical() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
             "startDay":"2026-11-18","endDay":"2026-11-24",
             "augmentMap":{"7":{"gameID":1007,"name":"Blunt Force"},"28":{"gameID":1028,"name":"Erosion"},"54":{"gameID":1054,"name":"Master of Duality"}}}
            """,
            "champion_augment_recent7.json": """
            {"jinx":{"7":{"games":200,"winRate":56.5,"pickRate":12},"28":{"games":200,"winRate":49.2,"pickRate":8},"54":{"games":200,"winRate":51.0,"pickRate":9}}}
            """,
            "augment_pairs_recent7.json": """
            {"7|54":{"games":120,"winRate":57.8,"pickRate":4.0}}
            """,
            "augment_item_recent7.json": """
            {"7":{"3031":{"games":500,"winRate":55.0,"pickRate":18},"3085":{"games":300,"winRate":53.0,"pickRate":12},
                  "3089":{"games":800,"winRate":60.0,"pickRate":20},"3006":{"games":900,"winRate":54.0,"pickRate":25}}}
            """
        ]
        for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
        let stats = try MayhemLocalMatchStats.load(from: dir)
        let catalog = sampleCatalog()
        let jinx = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 2000, level: 11, gameTime: 500)

        // Generic augment Blunt Force falls back to champion-filtered meta items, excluding Rabadon's (AP) and Boots.
        let rec = try #require(MayhemAugmentItemGuide.bundled.recommend(for: 1007, context: jinx, catalog: catalog, matchStats: stats))
        #expect(rec.origin == .meta)
        #expect(rec.items.map(\.id) == [3031, 3085])

        // Held-pair synergy detects confirmed partner.
        let pair = try #require(stats.heldPairSynergy(for: 1054, heldIDs: [1007], catalog: catalog))
        #expect(pair.partnerID == 1007 && pair.partnerName == "Blunt Force")

        // Champion-specific ARAM Mayhem tier separates strong (+2.85% above mean -> S) from weak (-2.0% -> C).
        let strongTier = try #require(stats.championAugmentGrade(for: 1007, championKey: "jinx", catalog: catalog))
        let weakTier = try #require(stats.championAugmentGrade(for: 1028, championKey: "jinx", catalog: catalog))
        #expect(strongTier.grade == "S" && weakTier.grade == "C")

        // Win-rate tiebreak beats alphabetical order when grades are unavailable.
        let tied: [MayhemAugmentAdvice] = try [1007, 1028, 1054].map { id in
            let object: [String: Any] = [
                "id": id,
                "name": catalog.augments[id]!.name,
                "fitLabel": "No clear preference",
                "reasons": ["Effect: Source."],
                "tradeoffs": [String](),
                "eligible": true,
                "confidence": "Low",
                "score": 0,
                "mechanicsAssessed": false
            ]
            return try JSONDecoder().decode(MayhemAugmentAdvice.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let presentations = MayhemAugmentPresentation.make(
            offeredIDs: [1007, 1028, 1054], advice: tied, review: nil, championName: "Jinx",
            championWinRates: [1007: (200, 56.5), 1028: (200, 49.2), 1054: (200, 51.0)]
        )
        #expect(presentations[1007]?.suggested == true && presentations[1007]?.label == "Strong pick")
    }

    @Test func heldCuratedSynergyBoostsBuildPlannerAndOfferedOwnedItemSynergyBoostsScore() throws {
        let catalog = sampleCatalog()
        let jinx = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 3000, level: 11, gameTime: 500,
                                 ownedItemIDs: [6653], heldAugmentIDs: [1054], offeredAugmentIDs: [1028, 1034, 1007],
                                 heldSelectionConfirmed: true)
        let synergyMap = MayhemAugmentItemGuide.bundled.plannerSynergyMap(catalog: catalog)
        let analysis = MayhemCoachEngine.analyze(context: jinx, catalog: catalog, curatedSynergyItems: synergyMap)
        let route = try #require(analysis.itemRoutes.first)
        // Held Master of Duality (1054) promotes Statikk Shiv (3087) / Runaan's Hurricane (3085) into the build route.
        #expect(route.itemIDs.contains(3087) || route.itemIDs.contains(3085))
        // Offered Erosion (1028) sees owned Liandry's Torment (6653) and credits that synergy.
        let erosion = try #require(analysis.augmentAdvice.first { $0.id == 1028 })
        #expect(erosion.reasons.contains { $0.contains("Liandry's Torment") })
    }

    @Test func badgeGeometryWithRecommendedItemsStaysInBoundsAndNeverCollides() throws {
        let heights: [Int: CGFloat] = [
            1: MayhemAugmentBadge.renderedHeight(isPick: true, hasItems: true, hasWarning: false, hasPartner: true),
            2: MayhemAugmentBadge.renderedHeight(isPick: false, hasItems: true, hasWarning: true, hasPartner: false),
            3: MayhemAugmentBadge.renderedHeight(isPick: false, hasItems: false, hasWarning: true, hasPartner: false)
        ]
        #expect(heights[1]! > MayhemAugmentBadge.renderedHeight(isPick: true))
        for size in [CGSize(width: 1280, height: 720), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440)] {
            let bounds = CGRect(origin: .zero, size: size)
            let scale = min(CGFloat(1.0), size.width / 980, size.height / 700)
            let frames = MayhemAugmentBadgeGeometry.frames(
                anchors: [1: CGPoint(x: 0.28, y: 0.56), 2: CGPoint(x: 0.50, y: 0.56), 3: CGPoint(x: 0.72, y: 0.56)],
                gameFrame: bounds, bounds: bounds, scale: scale, picks: [1], heights: heights
            )
            #expect(frames.count == 3)
            let a = try #require(frames[1]), b = try #require(frames[2]), c = try #require(frames[3])
            #expect(bounds.contains(a) && bounds.contains(b) && bounds.contains(c))
            #expect(!a.intersects(b) && !b.intersects(c) && !a.intersects(c))
        }
    }

    @MainActor @Test(arguments: [true, false])
    func coreHUDRevealsPurchasesProgressively(hasBoots: Bool) {
        let store = MayhemLiveStore()
        store.isPreview = true
        var catalog = sampleCatalog()
        let coreIDs = [3031, 3085, 3087, 3071, 3146, 3004]
        let build = hasBoots ? Array(coreIDs.prefix(5)) + [3006] : coreIDs
        catalog.items = catalog.items.filter { build.contains($0.key) }
        catalog.patch = nil
        store.data.catalog = catalog
        store.data.loaded = true
        store.context = MayhemContext(championKey: "jinx", championName: "Jinx", level: 11)

        let visibleCounts = hasBoots ? [3, 3, 4, 5, 5, 5] : [3, 3, 4, 5, 6, 6, 6]
        for (ownedCount, visibleCount) in visibleCounts.enumerated() {
            var inventory = Array(coreIDs.prefix(ownedCount))
            if hasBoots && ownedCount > 0 { inventory.append(3006) }
            store.context?.ownedItemIDs = inventory
            store.reanalyze()

            let full = store.overlayBuildItemIDs
            let core = full.filter { $0 != 3006 }
            #expect(full.count == 6 && Set(full) == Set(build))
            #expect(store.overlayRecommendedBootID == (hasBoots ? 3006 : nil))
            #expect(store.overlayOwnedCoreCount == ownedCount)
            #expect(store.overlayCoreItemIDs == core)
            #expect(store.overlayVisibleCoreItemIDs == Array(core.prefix(visibleCount)))
            #expect(CompactAdvice.preferredWidth(for: store) == CompactAdvice.preferredWidth(coreCount: visibleCount, hasBoots: hasBoots))
        }
    }

    @MainActor @Test func ownedCoreCountIncludesUnplannedFinishedEquipmentOnly() {
        let store = MayhemLiveStore()
        store.isPreview = true
        var catalog = sampleCatalog()
        catalog.items[3004]?.isFinished = false
        catalog.items[3085]?.occupiesBuildSlot = false
        store.data.catalog = catalog
        store.context = MayhemContext(championKey: "jinx", championName: "Jinx",
                                      ownedItemIDs: [3031, 3087, 3004, 3085, 3006])
        #expect(store.overlayCoreItemIDs.isEmpty)
        #expect(store.overlayOwnedCoreCount == 2)
    }

    @MainActor @Test func compactAdviceSizesForVisibleSlots() {
        #expect([3, 4, 5].map { CompactAdvice.preferredWidth(coreCount: $0, hasBoots: true) } == [246, 286, 324])
        #expect([3, 4, 5, 6].map { CompactAdvice.preferredWidth(coreCount: $0, hasBoots: false) } == [246, 246, 266, 312])
    }

    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func increment() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    @MainActor private func iconPNG() throws -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 24, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    @MainActor @Test func itemIconCachePersistsToDiskAndServesSynchronouslyFromMemory() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try iconPNG()
        let fetches = AtomicCounter()
        let cache = MayhemItemIconCache(diskDirectory: dir) { _ in
            fetches.increment()
            return png
        }
        #expect(cache.cachedImage(itemID: 3031, patch: "16.23.1") == nil)
        let first = await cache.image(itemID: 3031, patch: "16.23.1")
        #expect(first != nil && fetches.value == 1)
        #expect(cache.cachedImage(itemID: 3031, patch: "16.23.1") != nil)
        // New cache instance reads straight from disk with zero network fetch.
        let diskFetches = AtomicCounter()
        let cold = MayhemItemIconCache(diskDirectory: dir) { _ in
            diskFetches.increment()
            return png
        }
        let fromDisk = await cold.image(itemID: 3031, patch: "16.23.1")
        #expect(fromDisk != nil && diskFetches.value == 0)
    }

    @MainActor @Test func itemIconCacheEvictsCorruptionBeforeFetchingReplacement() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("16.23.1/3031.png")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("corrupted".utf8).write(to: file)
        let png = try iconPNG()
        let cache = MayhemItemIconCache(diskDirectory: dir) { _ in
            #expect(!FileManager.default.fileExists(atPath: file.path))
            return png
        }
        let image = await cache.image(itemID: 3031, patch: "16.23.1")
        #expect(image != nil)
        #expect(try Data(contentsOf: file) == png)
    }

    @MainActor @Test(arguments: [true, false])
    func itemIconCacheRetriesTimeoutOnce(retrySucceeds: Bool) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fetches = AtomicCounter()
        let png = try iconPNG()
        let cache = MayhemItemIconCache(diskDirectory: dir) { _ in
            fetches.increment()
            if fetches.value == 1 || !retrySucceeds { throw URLError(.timedOut) }
            return png
        }
        let image = await cache.image(itemID: 3031, patch: "16.23.1")
        #expect((image != nil) == retrySucceeds)
        #expect(fetches.value == 2)
    }

    @MainActor @Test func itemIconCacheFallsBackToBaseIDAndCachesUnderModeID() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fetches = AtomicCounter()
        let png = try iconPNG()
        let cache = MayhemItemIconCache(diskDirectory: dir) { url in
            fetches.increment()
            if fetches.value == 1 {
                #expect(url.lastPathComponent == "126697.png")
                throw URLError(.badServerResponse)
            }
            #expect(url.lastPathComponent == "6697.png")
            return png
        }
        let image = await cache.image(itemID: 126697, patch: "16.23.1")
        #expect(image != nil && fetches.value == 2)
        #expect(cache.cachedImage(itemID: 126697, patch: "16.23.1") != nil)
        #expect(try Data(contentsOf: dir.appendingPathComponent("16.23.1/126697.png")) == png)
    }

    @Test func champSelectDistinguishesMeleeFightersFromSquishyCarries() throws {
        let url = try #require(Bundle.module.url(forResource: "roster-shop-16.23", withExtension: "json"))
        let data = try JSONDecoder().decode(MayhemCatalog.self, from: Data(contentsOf: url))
        let warning = "Adds 4th squishy with no frontline"
        for (pick, allies, frontline, squishy) in [
            ("zaahen", ["kogmaw", "camille", "samira", "nami"], 2, 2),
            ("lillia", ["nidalee", "ryze", "veigar", "kayn"], 0, 3),
            ("caitlyn", ["lux", "jinx", "ziggs", "velkoz"], 0, 5)
        ] {
            let keys = [pick] + allies
            let session = MayhemChampSelectSession(localChampionID: 1, allyChampionIDs: [2, 3, 4, 5],
                benchChampionIDs: [], timeLeftSeconds: 18, queueLabel: "ARAM Mayhem", isMayhemQueue: true)
            let advice = MayhemChampSelectAdvisor.analyze(session: session, catalog: data, championKeyByID: { keys[$0 - 1] },
                canonicalIDForKey: { $0.capitalized }, matchStats: nil)
            #expect(advice.teamSummary.frontlineCount == frontline)
            #expect(advice.teamSummary.squishyCount == squishy)
            let current = try #require(advice.currentPick)
            #expect(current.reason.contains(warning) == (pick == "caitlyn"), "\(pick): \(current.reason)")
        }
    }

    @Test func champSelectAdvisorReactsToTeammateSwapsAndCompGaps() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
             "startDay":"2026-11-18","endDay":"2026-11-24","augmentMap":{"7":{"gameID":1007,"name":"Blunt Force"}}}
            """,
            "champion_augment_recent7.json": """
            {
              "jinx":{"7":{"games":500,"winRate":50.0,"pickRate":10,"baseGames":20000}},
              "poppy":{"7":{"games":500,"winRate":55.4,"pickRate":10,"baseGames":17000}},
              "kayle":{"7":{"games":500,"winRate":56.1,"pickRate":10,"baseGames":23000}},
              "ashe":{"7":{"games":500,"winRate":44.8,"pickRate":10,"baseGames":50000}},
              "lux":{"7":{"games":500,"winRate":50.5,"pickRate":10,"baseGames":20000}},
              "brand":{"7":{"games":500,"winRate":49.0,"pickRate":10,"baseGames":20000}},
              "xerath":{"7":{"games":500,"winRate":51.0,"pickRate":10,"baseGames":20000}},
              "ezreal":{"7":{"games":500,"winRate":49.5,"pickRate":10,"baseGames":20000}},
              "nautilus":{"7":{"games":500,"winRate":51.2,"pickRate":10,"baseGames":18000}}
            }
            """,
            "champions_recent7.json": """
            {
              "jinx":{"games":20000,"wins":10000},
              "poppy":{"games":17000,"wins":9418},
              "kayle":{"games":23000,"wins":12903},
              "ashe":{"games":50000,"wins":22400},
              "lux":{"games":20000,"wins":10100},
              "brand":{"games":20000,"wins":9800},
              "xerath":{"games":20000,"wins":10200},
              "ezreal":{"games":20000,"wins":9900},
              "nautilus":{"games":18000,"wins":9216}
            }
            """,
            "augment_pairs_recent7.json": "{}",
            "augment_item_recent7.json": "{}"
        ]
        for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
        let stats = try MayhemLocalMatchStats.load(from: dir)
        let champions: [String: MayhemChampion] = [
            "jinx": MayhemChampion(key: "jinx", name: "Jinx", effect: "", tags: [.marksman], evidence: .source),
            "poppy": MayhemChampion(key: "poppy", name: "Poppy", effect: "", tags: [.tank, .fighter], evidence: .source),
            "kayle": MayhemChampion(key: "kayle", name: "Kayle", effect: "", tags: [.fighter, .support], evidence: .source),
            "ashe": MayhemChampion(key: "ashe", name: "Ashe", effect: "", tags: [.marksman], evidence: .source),
            "lux": MayhemChampion(key: "lux", name: "Lux", effect: "", tags: [.mage], evidence: .source),
            "brand": MayhemChampion(key: "brand", name: "Brand", effect: "", tags: [.mage], evidence: .source),
            "xerath": MayhemChampion(key: "xerath", name: "Xerath", effect: "", tags: [.mage], evidence: .source),
            "ezreal": MayhemChampion(key: "ezreal", name: "Ezreal", effect: "", tags: [.marksman], evidence: .source),
            "nautilus": MayhemChampion(key: "nautilus", name: "Nautilus", effect: "", tags: [.tank], evidence: .source)
        ]
        let catalog = MayhemCatalog(items: [:], augments: [:], champions: champions, patch: "16.23.1")
        let idMap: [Int: String] = [222: "jinx", 78: "poppy", 10: "kayle", 22: "ashe", 99: "lux", 63: "brand", 101: "xerath", 81: "ezreal", 111: "nautilus"]

        // 0 frontline lobby -> Poppy fixes 0 frontline and beats Kayle/Jinx.
        let noFrontSession = MayhemChampSelectSession(
            localChampionID: 222,
            allyChampionIDs: [99, 63, 101, 81],
            benchChampionIDs: [78, 10, 22],
            timeLeftSeconds: 20,
            queueLabel: "ARAM Mayhem"
        )
        let noFrontAdvice = MayhemChampSelectAdvisor.analyze(
            session: noFrontSession, catalog: catalog,
            championKeyByID: { idMap[$0] }, canonicalIDForKey: { $0.capitalized }, matchStats: stats
        )
        #expect(noFrontAdvice.teamSummary.needs.contains("Needs Frontline"))
        #expect(noFrontAdvice.shouldSwap == true)
        #expect(noFrontAdvice.bestPick?.championKey == "poppy")
        #expect(noFrontAdvice.bestPick?.fitTag == "+Frontline")
        #expect(noFrontAdvice.headline == "Swap to Poppy")

        // Teammate switches Xerath -> Nautilus (now we have frontline) -> Kayle (56.1% WR) takes #1!
        let hasFrontSession = MayhemChampSelectSession(
            localChampionID: 10,
            allyChampionIDs: [99, 63, 111, 81],
            benchChampionIDs: [78, 222, 22],
            timeLeftSeconds: 14,
            queueLabel: "ARAM Mayhem"
        )
        let hasFrontAdvice = MayhemChampSelectAdvisor.analyze(
            session: hasFrontSession, catalog: catalog,
            championKeyByID: { idMap[$0] }, canonicalIDForKey: { $0.capitalized }, matchStats: stats
        )
        #expect(hasFrontAdvice.teamSummary.needs == ["Balanced Comp"])
        #expect(hasFrontAdvice.shouldSwap == false)
        #expect(hasFrontAdvice.bestPick?.championKey == "kayle")
        #expect(hasFrontAdvice.headline == "Keep Kayle")
    }

    @Test func reproducedLucianHandPrefersOpBigShotOverWeakInferredTapDancer() throws {
        func makeRow(_ id: Int, name: String, score: Int, assessed: Bool, confidence: String) throws -> MayhemAugmentAdvice {
            let obj: [String: Any] = [
                "id": id, "name": name,
                "fitLabel": assessed ? (score >= 6 ? "Contextual fit" : "Possible fit") : "Needs review",
                "reasons": ["Effect: Source description.", "Possible fit from class or effect-text signals; this is an inference."],
                "tradeoffs": [String](), "eligible": true, "confidence": confidence,
                "score": score, "mechanicsAssessed": assessed
            ]
            return try JSONDecoder().decode(MayhemAugmentAdvice.self, from: JSONSerialization.data(withJSONObject: obj))
        }
        let tapDancer = try makeRow(1001, name: "Tap Dancer", score: 3, assessed: true, confidence: "Low")
        let bigShot = try makeRow(1002, name: "Big Shot", score: 0, assessed: false, confidence: "Low")
        let glassCannon = try makeRow(1003, name: "Glass Cannon", score: 0, assessed: false, confidence: "Low")

        let cards = MayhemAugmentPresentation.make(
            offeredIDs: [1001, 1002, 1003],
            advice: [tapDancer, bigShot, glassCannon],
            review: nil,
            championGrades: [1001: "C", 1002: "OP", 1003: "C"],
            championName: "Lucian",
            mayhemChampionGrades: [1001: "D", 1002: "S"],
            championMayhemDeltas: [1001: (1059, -4.4), 1002: (7356, 5.5)]
        )
        #expect(cards[1002]?.suggested == true)
        #expect(cards[1001]?.suggested == false)
        #expect(cards[1003]?.suggested == false)
        #expect(cards[1002]?.source == "Champion guide")

        let deltaOnly = MayhemAugmentPresentation.make(offeredIDs: [1001, 1002, 1003],
            advice: [tapDancer, bigShot, glassCannon], review: nil, championName: "Lucian",
            championMayhemDeltas: [1001: (40, 0), 1002: (40, 2), 1003: (40, 0)])
        #expect(deltaOnly[1002]?.suggested == true && deltaOnly[1002]?.source == "Match stats")

        // When one rerolled lane is unread (freshCompleteRead == false), suppress the BEST PICK star.
        let stale = MayhemAugmentPresentation.make(
            offeredIDs: [1001, 1002, 1003],
            advice: [tapDancer, bigShot, glassCannon],
            review: nil,
            championGrades: [1001: "C", 1002: "OP", 1003: "C"],
            championName: "Lucian",
            freshCompleteRead: false
        )
        #expect(stale.values.allSatisfy { !$0.suggested })
    }

    @Test func explicitEmptyCuratedGuidesWithholdFallbackItemsEvenWithMatchStats() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
             "startDay":"2026-11-18","endDay":"2026-11-24",
             "augmentMap":{"34":{"gameID":1034,"name":"Veil of Warding"}}}
            """,
            "champion_augment_recent7.json": "{}",
            "augment_pairs_recent7.json": "{}",
            "augment_item_recent7.json": """
            {"34":{"3031":{"games":900,"winRate":56.0,"pickRate":22},"3085":{"games":700,"winRate":55.0,"pickRate":18}}}
            """
        ]
        for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
        let stats = try MayhemLocalMatchStats.load(from: dir)
        let catalog = sampleCatalog()
        let jinx = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 2000, level: 11, gameTime: 500)

        let veil = try #require(MayhemAugmentItemGuide.bundled.recommend(for: 1034, context: jinx, catalog: catalog, matchStats: stats))
        #expect(veil.origin == .curated)
        #expect(veil.items.isEmpty)
        #expect(veil.avoid == "Skip Edge/Banshee")
    }

    @Test func chooseOneDualWieldSuppressesSecondAlternativeInBuildPlanner() throws {
        var catalog = sampleCatalog()
        catalog.items[3153] = MayhemItem(id: 3153, name: "Blade of the Ruined King", effect: "On-hit percent current health physical damage.",
                                         tags: [.attackDamage, .attackSpeed, .onHit, .healing], evidence: .source, totalCost: 3200,
                                         stats: ["FlatPhysicalDamageMod": 40, "PercentAttackSpeedMod": 0.25], isMayhemShopVerified: true)
        catalog.items[6672] = MayhemItem(id: 6672, name: "Kraken Slayer", effect: "Every third attack deals bonus physical damage on-hit.",
                                         tags: [.attackDamage, .attackSpeed, .onHit], evidence: .source, totalCost: 3100,
                                         stats: ["FlatPhysicalDamageMod": 45, "PercentAttackSpeedMod": 0.40], isMayhemShopVerified: true)
        catalog.augments[1225] = MayhemAugment(id: 1225, name: "Dual Wield", effect: "Attacks fire a second bolt on-hit.", tags: [.attackSpeed, .onHit], evidence: .inferred)

        let guide = MayhemAugmentItemGuide.bundled
        let chooseOne = guide.chooseOneAugmentIDs(catalog: catalog)
        #expect(chooseOne.contains(1225))
        let synergyMap = guide.plannerSynergyMap(catalog: catalog)

        let owningBotRK = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 3200, level: 11, gameTime: 600,
                                        ownedItemIDs: [3153], heldAugmentIDs: [1225], heldSelectionConfirmed: true)
        var fresh = owningBotRK
        fresh.ownedItemIDs = []
        let unrestricted = MayhemCoachEngine.analyze(context: fresh, catalog: catalog, routeCandidates: [],
                                                     curatedSynergyItems: synergyMap)
        #expect(Set(try #require(unrestricted.itemRoutes.first).itemIDs).isSuperset(of: [3153, 6672]))
        let projected = MayhemCoachEngine.analyze(context: fresh, catalog: catalog, routeCandidates: [],
                                                   curatedSynergyItems: synergyMap, chooseOneAugmentIDs: chooseOne)
        let route = try #require(projected.itemRoutes.first)
        #expect(Set(route.itemIDs).intersection([3153, 6672]).count == 1)

        let withoutChooseOne = MayhemCoachEngine.analyze(context: owningBotRK, catalog: catalog, routeCandidates: [[3153, 6672, 3031, 3085, 3006]],
                                                         curatedSynergyItems: synergyMap, chooseOneAugmentIDs: [])
        let withoutRoute = try #require(withoutChooseOne.itemRoutes.first)
        #expect(withoutRoute.reasons.contains { $0.contains("curated synergy item for your held Dual Wield") })

        let withChooseOne = MayhemCoachEngine.analyze(context: owningBotRK, catalog: catalog, routeCandidates: [[3153, 6672, 3031, 3085, 3006]],
                                                      curatedSynergyItems: synergyMap, chooseOneAugmentIDs: chooseOne)
        let withRoute = try #require(withChooseOne.itemRoutes.first)
        // With BotRK already owned and Dual Wield marked choose-one, Dual Wield does not boost Kraken Slayer as a second curated synergy.
        #expect(!withRoute.reasons.contains { $0.contains("curated synergy item for your held Dual Wield") })
    }

    @Test func champSelectEnforcesTrueChampionWinRatesQueueGatingFeaturedPickAndHttpsLockfile() throws {
        // 1. Lockfile parser rejects insecure http protocol.
        #expect(MayhemLCUChampSelectClient.Connection.parseLockfile("LeagueClient:123:55555:secret:http") == nil)
        let valid = try #require(MayhemLCUChampSelectClient.Connection.parseLockfile("LeagueClient:123:55555:secret:https"))
        #expect(valid.port == 55555)

        // 2. Missing champions_recent7.json never fabricates 50.0% WR or forces a swap.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
             "startDay":"2026-11-18","endDay":"2026-11-24","augmentMap":{"7":{"gameID":1007,"name":"Blunt Force"}}}
            """,
            "champion_augment_recent7.json": """
            {"jinx":{"7":{"games":500,"winRate":56.0,"pickRate":10,"baseGames":20000}}}
            """,
            "augment_pairs_recent7.json": "{}",
            "augment_item_recent7.json": "{}"
        ]
        for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
        let noTotalsStats = try MayhemLocalMatchStats.load(from: dir)
        #expect(noTotalsStats.championOverview(for: "jinx", catalogPatch: "16.23.1") == nil)

        // 3. Classic ARAM (queue 450) does not label ARAM Mayhem WR onto classic ARAM champions.
        let champions: [String: MayhemChampion] = [
            "jinx": MayhemChampion(key: "jinx", name: "Jinx", effect: "", tags: [.marksman], evidence: .source),
            "poppy": MayhemChampion(key: "poppy", name: "Poppy", effect: "", tags: [.tank], evidence: .source),
            "lux": MayhemChampion(key: "lux", name: "Lux", effect: "", tags: [.mage], evidence: .source)
        ]
        let catalog = MayhemCatalog(items: [:], augments: [:], champions: champions, patch: "16.23.1")
        let classicSession = MayhemChampSelectSession(
            localChampionID: 222, allyChampionIDs: [99], benchChampionIDs: [78],
            timeLeftSeconds: 18, queueLabel: "ARAM", isMayhemQueue: false
        )
        let classicAdvice = MayhemChampSelectAdvisor.analyze(
            session: classicSession, catalog: catalog,
            championKeyByID: { [222: "jinx", 78: "poppy", 99: "lux"][$0] },
            canonicalIDForKey: { $0.capitalized }, matchStats: noTotalsStats
        )
        #expect(classicAdvice.candidates.allSatisfy { $0.winRate == nil })

        // 4. Sub-threshold Keep headline matches featuredPick == currentPick.
        let keepSession = MayhemChampSelectSession(
            localChampionID: 222, allyChampionIDs: [78, 99], benchChampionIDs: [],
            personalCardIDs: [78], timeLeftSeconds: 22, queueLabel: "ARAM Mayhem", isMayhemQueue: true
        )
        let keepAdvice = MayhemChampSelectAdvisor.analyze(
            session: keepSession, catalog: catalog,
            championKeyByID: { [222: "jinx", 78: "poppy", 99: "lux"][$0] },
            canonicalIDForKey: { $0.capitalized }, matchStats: nil
        )
        #expect(keepAdvice.shouldSwap == false)
        #expect(keepAdvice.featuredPick?.championKey == "jinx")
    }

    @Test func pairingRowGuardsSparseChampionSamplesAndDecodesOverallTier() throws {
        let sparse = MayhemPairingGuide.Row(
            card: .init(id: 1001, name: "Tap Dancer"),
            partners: [],
            championPicks: 8,
            championTier: "OP",
            overallTier: "B",
            rarity: "Prismatic"
        )
        #expect(sparse.reliableChampionTier == nil)
        #expect(sparse.overallTier == "B")

        let solid = MayhemPairingGuide.Row(
            card: .init(id: 1002, name: "Big Shot"),
            partners: [],
            championPicks: 142,
            championTier: "OP",
            overallTier: "S",
            rarity: "Prismatic"
        )
        #expect(solid.reliableChampionTier == "OP")

        let overallRef = try #require(MayhemAugmentReference(
            partners: [], hasHeldPartner: false, picks: 8,
            champion: "Lucian", championTier: "B", pairingChampionScoped: false
        ))
        #expect(overallRef.pairingGrade == "B" && overallRef.pairingChampionScoped == false)
        #expect(overallRef.detail.contains("Guide grade B overall."))
    }

    @Test func pickingHeldAugmentPivotsTopLeftBuildIntoItsCuratedCoreItems() throws {
        let catalog = sampleCatalog()
        let guideRoute = [[3031, 3085, 3006]]
        let synergyMap = MayhemAugmentItemGuide.bundled.plannerSynergyMap(catalog: catalog)

        // Before picking Master of Duality (1054), Jinx follows her standard IE -> Runaan's route without Statikk Shiv in core.
        let beforePick = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 3400, level: 11, gameTime: 500)
        let before = MayhemCoachEngine.analyze(context: beforePick, catalog: catalog, routeCandidates: guideRoute, curatedSynergyItems: synergyMap)
        let beforeItems = try #require(before.itemRoutes.first?.itemIDs)
        #expect(beforeItems.first == 3031)
        #expect(!beforeItems.prefix(3).contains(3087))

        // After picking Master of Duality (1054), the build pivots to include both Runaan's and Statikk Shiv in the 3-item core.
        let afterPick = MayhemContext(championKey: "jinx", championName: "Jinx", gold: 3400, level: 11, gameTime: 500,
                                      heldAugmentIDs: [1054], heldSelectionConfirmed: true)
        let after = MayhemCoachEngine.analyze(context: afterPick, catalog: catalog, routeCandidates: guideRoute, curatedSynergyItems: synergyMap)
        let afterItems = try #require(after.itemRoutes.first?.itemIDs)
        #expect(afterItems != beforeItems)
        #expect(afterItems.prefix(3).contains(3085))
        #expect(afterItems.prefix(3).contains(3087))
    }

    @Test func kayleSmallSampleHellbentRanksBelowMarksmage() throws {
        let hellbent = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "OP",
            pairingChampionPicks: 60, pairingChampionWinRate: 76.7, championBaselineWinRate: 55.5)))
        let marksmage = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "OP",
            pairingChampionPicks: 3813, pairingChampionWinRate: 59.6, championBaselineWinRate: 55.5,
            mayhemChampionDelta: (5355, 59.5 - 55.5))))
        #expect(hellbent.score == 79 && hellbent.score < marksmage.score)
        let gradeOnly = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "OP", pairingChampionPicks: 60)))
        #expect(gradeOnly.score == 69)
    }

    @Test func tahmBelowBaselineHeavyRanksBelowBackToBasics() throws {
        let heavy = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "S",
            pairingChampionPicks: 1854, pairingChampionWinRate: 53, championBaselineWinRate: 53.5)))
        let backToBasics = try #require(MayhemAegisRating.evaluate(.init(mayhemChampionDelta: (3134, 3))))
        #expect(heavy.tier == "B+" && heavy.score < backToBasics.score)
    }

    @Test func overallSupportFallbackCapOnlyAppliesWithoutChampionEvidence() throws {
        var input = MayhemAegisRating.Input(pairingOverallGrade: "OP")
        #expect(MayhemAegisRating.evaluate(input)?.score == 77)
        input.isOffRoleSupportFallback = true
        #expect(MayhemAegisRating.evaluate(input)?.score == 56)
        input.heldSynergyPartner = "Protein Shake"
        #expect(MayhemAegisRating.evaluate(input)?.score == 56)
        input.mayhemChampionDelta = (300, 4)
        #expect(MayhemAegisRating.evaluate(input)?.score == 83)
    }

    @Test func unifiedAegisRatingFusesSignalsAddsLiveSynergyAndHidesThirdPartyBrands() throws {
        let mixed = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "F", pairingChampionPicks: 25,
                                                                  mayhemChampionDelta: (1000, 6.0))))
        #expect(mixed.confidence == .low && mixed.summary.contains("Mixed signals"))
        let single = try #require(MayhemAegisRating.evaluate(.init(mayhemChampionDelta: (100, 3.0))))
        #expect(single.score == 69)
        let bigShot = try #require(MayhemAegisRating.evaluate(.init(
            pairingChampionGrade: "OP", pairingChampionPicks: 1400,
            mayhemChampionDelta: (7356, 5.5), mayhemChampionGrade: "OP",
            ownedCuratedItemCount: 1, championName: "Lucian"
        )))
        let tapDancer = try #require(MayhemAegisRating.evaluate(.init(
            pairingChampionGrade: "C", pairingChampionPicks: 400,
            mayhemChampionDelta: (1059, -4.4), mayhemChampionGrade: "D",
            championName: "Lucian"
        )))
        let withCombo = try #require(MayhemAegisRating.evaluate(.init(
            pairingChampionGrade: "A", pairingChampionPicks: 500,
            mayhemChampionDelta: (800, 1.5), mayhemChampionGrade: "A",
            heldSynergyPartner: "Dual Wield", championName: "Lucian"
        )))
        #expect(bigShot.tier == "OP" && bigShot.score >= 95)
        #expect(bigShot.bonusTag == "ITEM SYNERGY")
        #expect(tapDancer.score < 50 && ["C+", "C", "C-", "D"].contains(tapDancer.tier))
        #expect(withCombo.bonusTag == "COMBO" && withCombo.liveBonus == 5 && withCombo.score == 74)
        // Verify full 14-tier OP..D scale boundaries.
        let expectedTiers: [(Int, String)] = [
            (96, "OP"), (92, "S+"), (87, "S"), (82, "S-"),
            (77, "A+"), (73, "A"), (69, "A-"),
            (65, "B+"), (60, "B"), (55, "B-"),
            (50, "C+"), (45, "C"), (40, "C-"), (32, "D")
        ]
        for (score, tier) in expectedTiers {
            #expect(MayhemAegisRating.tier(for: score) == tier)
        }
        // Commercial white-label hygiene: zero third-party source names in Aegis summaries.
        for summary in [bigShot.summary, tapDancer.summary, withCombo.summary] {
            #expect(!summary.localizedCaseInsensitiveContains(".gg"))
            #expect(!summary.localizedCaseInsensitiveContains("aram-mayhem"))
        }

        // All 3 cards < 55 triggers honest reroll cue.
        let weak = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "C", mayhemChampionDelta: (200, -2.5))))
        #expect(MayhemAegisRating.shouldConsiderReroll(offeredIDs: [1, 2, 3], ratings: [1: weak, 2: tapDancer, 3: weak]))
        #expect(!MayhemAegisRating.shouldConsiderReroll(offeredIDs: [1, 2, 3], ratings: [1: bigShot, 2: tapDancer, 3: weak]))
        let four = [1, 2, 3, 4]
        #expect(MayhemAegisRating.shouldConsiderReroll(offeredIDs: four, ratings: [1: weak, 2: weak, 3: weak, 4: weak]))
        #expect(!MayhemAegisRating.shouldConsiderReroll(offeredIDs: four, ratings: [1: weak, 2: weak, 3: weak]))
        #expect(!MayhemAegisRating.shouldConsiderReroll(offeredIDs: four, ratings: [1: weak, 2: weak, 3: weak, 4: bigShot]))
    }

    @Test func apAssassinPrefersSorcererShoesOverSteelcapsAgainstStandardADComps() throws {
        let items: [Int: MayhemItem] = [
            3020: MayhemItem(id: 3020, name: "Sorcerer's Shoes", effect: "12 Magic Penetration", tags: [.magicPenetration],
                             evidence: .source, totalCost: 1100, stats: ["FlatMagicPenetration": 12],
                             exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            3047: MayhemItem(id: 3047, name: "Plated Steelcaps", effect: "Reduces incoming damage from Attacks by 10%.",
                             tags: [.armor], evidence: .source, totalCost: 1200, stats: ["FlatArmorMod": 25],
                             exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            3111: MayhemItem(id: 3111, name: "Mercury's Treads", effect: "20 Magic Resist, 30% Tenacity",
                             tags: [.magicResist, .tenacity], evidence: .source, totalCost: 1300, stats: ["FlatSpellBlockMod": 20],
                             exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            3158: MayhemItem(id: 3158, name: "Ionian Boots of Lucidity", effect: "10 Ability Haste",
                             tags: [.haste], evidence: .source, totalCost: 900, stats: ["AbilityHaste": 10],
                             exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            4645: MayhemItem(id: 4645, name: "Shadowflame", effect: "Deals magic damage.", tags: [.abilityPower, .magicDamage],
                             evidence: .source, totalCost: 3200, stats: ["FlatMagicDamageMod": 110], isMayhemShopVerified: true),
            3031: MayhemItem(id: 3031, name: "Infinity Edge", effect: "Physical crit.", tags: [.attackDamage, .criticalStrike],
                             evidence: .source, totalCost: 3400, stats: ["FlatPhysicalDamageMod": 70, "FlatCritChanceMod": 0.25], isMayhemShopVerified: true)
        ]
        var akali = MayhemChampion(key: "akali", name: "Akali", effect: "Deals magic damage.", tags: [.assassin, .mage], evidence: .source)
        akali.spellDamageTypes = [.magicDamage]
        let poppy = MayhemChampion(key: "poppy", name: "Poppy", effect: "Frontline tank.", tags: [.tank, .fighter], evidence: .source)
        let adc = MayhemChampion(key: "jinx", name: "Jinx", effect: "Physical marksman.", tags: [.marksman], evidence: .source)
        let adFighter = MayhemChampion(key: "zed", name: "Zed", effect: "Physical assassin.", tags: [.assassin], evidence: .source)
        let mage = MayhemChampion(key: "lux", name: "Lux", effect: "Magic damage.", tags: [.mage], evidence: .source)
        let catalog = MayhemCatalog(items: items, augments: [:], champions: [
            "akali": akali, "poppy": poppy, "jinx": adc, "zed": adFighter, "lux": mage
        ], patch: "16.23.1")
        let enemies = [
            MayhemPlayer(championKey: "jinx", name: "Jinx", level: 11, items: [3031]),
            MayhemPlayer(championKey: "zed", name: "Zed", level: 11, items: [3031]),
            MayhemPlayer(championKey: "zed", name: "Talon", level: 11, items: [3031]),
            MayhemPlayer(championKey: "lux", name: "Lux", level: 11, items: [4645]),
            MayhemPlayer(championKey: "lux", name: "Ahri", level: 11, items: [4645])
        ]
        let bootIDs: Set<Int> = [3020, 3047, 3111, 3158]
        let akaliState = MayhemContext(championKey: "akali", championName: "Akali", gold: 1500, level: 11, gameTime: 500,
                                       enemies: enemies, ownedItemIDs: [4645])
        let akaliBoot = MayhemCoachEngine.analyze(context: akaliState, catalog: catalog)
            .itemRoutes.first?.itemIDs.first(where: bootIDs.contains)
        #expect(akaliBoot == 3020)

        let poppyState = MayhemContext(championKey: "poppy", championName: "Poppy", gold: 1500, level: 11, gameTime: 500,
                                       enemies: enemies, ownedItemIDs: [])
        let poppyBoot = MayhemCoachEngine.analyze(context: poppyState, catalog: catalog)
            .itemRoutes.first?.itemIDs.first(where: bootIDs.contains)
        #expect(poppyBoot == 3047)
    }

    @Test func compAugmentFitBoostsCountersAndPenalizesOffCompPicksEndToEnd() throws {
        let champions: [String: MayhemChampion] = [
            "jinx": MayhemChampion(key: "jinx", name: "Jinx", tags: [.marksman], evidence: .source),
            "lux": MayhemChampion(key: "lux", name: "Lux", tags: [.mage], evidence: .source),
            "veigar": MayhemChampion(key: "veigar", name: "Veigar", tags: [.mage], evidence: .source),
            "brand": MayhemChampion(key: "brand", name: "Brand", tags: [.mage], evidence: .source),
            "morgana": MayhemChampion(key: "morgana", name: "Morgana", tags: [.mage], evidence: .source),
            "xerath": MayhemChampion(key: "xerath", name: "Xerath", tags: [.mage], evidence: .source),
            "ornn": MayhemChampion(key: "ornn", name: "Ornn", tags: [.tank], evidence: .source),
            "sion": MayhemChampion(key: "sion", name: "Sion", tags: [.tank], evidence: .source),
            "chogath": MayhemChampion(key: "chogath", name: "Cho'Gath", tags: [.tank], evidence: .source),
            "nautilus": MayhemChampion(key: "nautilus", name: "Nautilus", tags: [.tank], evidence: .source),
            "soraka": MayhemChampion(key: "soraka", name: "Soraka", tags: [.support], evidence: .source),
            "aatrox": MayhemChampion(key: "aatrox", name: "Aatrox", tags: [.fighter], evidence: .source),
            "vladimir": MayhemChampion(key: "vladimir", name: "Vladimir", tags: [.mage], evidence: .source),
            "yasuo": MayhemChampion(key: "yasuo", name: "Yasuo", tags: [.fighter, .assassin], evidence: .source),
            "yone": MayhemChampion(key: "yone", name: "Yone", tags: [.fighter, .assassin], evidence: .source),
            "zed": MayhemChampion(key: "zed", name: "Zed", tags: [.assassin], evidence: .source),
            "masteryi": MayhemChampion(key: "masteryi", name: "Master Yi", tags: [.assassin, .fighter], evidence: .source),
            "draven": MayhemChampion(key: "draven", name: "Draven", tags: [.marksman], evidence: .source),
            "vayne": MayhemChampion(key: "vayne", name: "Vayne", tags: [.marksman], evidence: .source),
            "lulu": MayhemChampion(key: "lulu", name: "Lulu", tags: [.support], evidence: .source)
        ]
        let catalog = MayhemCatalog(items: [:], augments: [:], champions: champions, patch: "16.23.1")
        func p(_ key: String) -> MayhemPlayer { MayhemPlayer(championKey: key, name: key.capitalized, level: 11) }

        let giantSlayer = MayhemAugment(id: 1, name: "Giant Slayer", effect: "Deal bonus damage to enemies larger than you.", tags: [], evidence: .inferred)
        let armorAug = MayhemAugment(id: 2, name: "Iron Skin", effect: "Gain 60 bonus armor.", tags: [.armor], evidence: .inferred)
        let mrAug = MayhemAugment(id: 3, name: "Nullifying Shell", effect: "Gain 60 magic resist.", tags: [.magicResist], evidence: .inferred)
        let veil = MayhemAugment(id: 4, name: "Veil of Warding", effect: "Gain a spell shield that blocks crowd control.", tags: [.tenacity], evidence: .inferred)
        let wounds = MayhemAugment(id: 5, name: "Executioner's Curse", effect: "Apply Grievous Wounds to enemies.", tags: [.antiHeal], evidence: .inferred)
        let windspeaker = MayhemAugment(id: 6, name: "Windspeaker's Blessing", effect: "Healing or shielding an ally grants them bonus resistances.", tags: [.healing, .shielding], evidence: .inferred)

        // Tank classes alone do not establish a size advantage for Giant Slayer.
        let vsTanks = MayhemContext(championKey: "jinx", championName: "Jinx",
                                    allies: [p("lux"), p("brand"), p("xerath"), p("lulu")],
                                    enemies: [p("ornn"), p("sion"), p("chogath"), p("lux"), p("jinx")])
        let tankFit = MayhemCompAugmentFit.evaluate(augment: giantSlayer, context: vsTanks, catalog: catalog)
        #expect(tankFit == .neutral)
        let rating = try #require(MayhemAegisRating.evaluate(.init(pairingChampionGrade: "A", compFit: tankFit, championName: "Jinx")))
        #expect(rating.score == 74 && rating.bonusTag == nil)

        // 2. 5 AP poke/CC enemies: Armor is OFF-COMP (-3), MR is VS HEAVY AP (+6), Veil is VS HEAVY CC (+6).
        let vs5AP = MayhemContext(championKey: "jinx", championName: "Jinx",
                                  allies: [p("ornn"), p("lulu"), p("draven"), p("vayne")],
                                  enemies: [p("lux"), p("veigar"), p("brand"), p("morgana"), p("xerath")])
        let armorVsAP = MayhemCompAugmentFit.evaluate(augment: armorAug, context: vs5AP, catalog: catalog)
        #expect(armorVsAP.delta <= -3 && armorVsAP.badgeTag == "OFF-COMP")
        let mrVsAP = MayhemCompAugmentFit.evaluate(augment: mrAug, context: vs5AP, catalog: catalog)
        #expect(mrVsAP.delta >= 4 && mrVsAP.badgeTag == "VS HEAVY AP")
        let veilVsCC = MayhemCompAugmentFit.evaluate(augment: veil, context: vs5AP, catalog: catalog)
        #expect(veilVsCC.delta >= 4 && veilVsCC.badgeTag == "VS HEAVY CC")
        let slayerVsSquish = MayhemCompAugmentFit.evaluate(augment: giantSlayer, context: vs5AP, catalog: catalog)
        #expect(slayerVsSquish == .neutral)

        // 3. 5 AD enemies: Armor is VS HEAVY AD (+6), MR is OFF-COMP (-3).
        let vs5AD = MayhemContext(championKey: "ornn", championName: "Ornn",
                                  allies: [p("jinx"), p("draven"), p("vayne"), p("lulu")],
                                  enemies: [p("yasuo"), p("yone"), p("zed"), p("masteryi"), p("draven")])
        #expect(MayhemCompAugmentFit.evaluate(augment: armorAug, context: vs5AD, catalog: catalog).badgeTag == "VS HEAVY AD")
        #expect(MayhemCompAugmentFit.evaluate(augment: mrAug, context: vs5AD, catalog: catalog).badgeTag == "OFF-COMP")

        // 4. 3 enemy healers: anti-heal -> VS HEAL (+6).
        let vsHeal = MayhemContext(championKey: "jinx", championName: "Jinx",
                                   enemies: [p("soraka"), p("aatrox"), p("vladimir"), p("lux"), p("ornn")])
        let healFit = MayhemCompAugmentFit.evaluate(augment: wounds, context: vsHeal, catalog: catalog)
        #expect(healFit.delta >= 5 && healFit.badgeTag == "VS HEAL")

        // 5. Allied hypercarries: ally buff -> ALLY CARRY (+5).
        let allyCarryCtx = MayhemContext(championKey: "lulu", championName: "Lulu",
                                         allies: [p("jinx"), p("draven"), p("vayne"), p("ornn")],
                                         enemies: [p("lux"), p("zed"), p("ornn"), p("jinx"), p("brand")])
        let buffFit = MayhemCompAugmentFit.evaluate(augment: windspeaker, context: allyCarryCtx, catalog: catalog)
        #expect(buffFit.delta >= 4 && buffFit.badgeTag == "ALLY CARRY")
    }

    @Test @MainActor func heldSynergyLiftDetectsGodCombosMultiHeldStackingAndAntiSynergies() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7",
             "startDay":"2026-11-18","endDay":"2026-11-24",
             "augmentMap":{
               "30":{"gameID":1030,"name":"Eureka"},
               "98":{"gameID":1098,"name":"With Haste"},
               "10":{"gameID":1010,"name":"Echo Cast"},
               "11":{"gameID":1011,"name":"Recoil"},
               "12":{"gameID":1012,"name":"Skilled Sniper"},
               "13":{"gameID":1013,"name":"Overflow"}
             }}
            """,
            "champion_augment_recent7.json": """
            {"lux":{
              "30":{"games":5000,"winRate":51.5,"pickRate":10},
              "98":{"games":5000,"winRate":50.2,"pickRate":10},
              "10":{"games":3000,"winRate":49.6,"pickRate":8},
              "11":{"games":3000,"winRate":50.0,"pickRate":8},
              "12":{"games":3000,"winRate":49.5,"pickRate":8},
              "13":{"games":3000,"winRate":50.2,"pickRate":8}
            }}
            """,
            "augment_pairs_recent7.json": """
            {
              "30|98":{"games":10438,"winRate":54.1,"pickRate":4.8},
              "10|11":{"games":1561,"winRate":63.4,"pickRate":2.1},
              "12|13":{"games":1380,"winRate":41.2,"pickRate":1.4}
            }
            """,
            "augment_item_recent7.json": "{}"
        ]
        for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
        let stats = try MayhemLocalMatchStats.load(from: dir)
        let catalog = MayhemCatalog(
            items: [:],
            augments: [
                1030: MayhemAugment(id: 1030, name: "Eureka"),
                1098: MayhemAugment(id: 1098, name: "With Haste"),
                1010: MayhemAugment(id: 1010, name: "Echo Cast"),
                1011: MayhemAugment(id: 1011, name: "Recoil"),
                1012: MayhemAugment(id: 1012, name: "Skilled Sniper"),
                1013: MayhemAugment(id: 1013, name: "Overflow")
            ],
            champions: ["lux": MayhemChampion(key: "lux", name: "Lux", tags: [.mage], evidence: .source)],
            patch: "16.23.1"
        )

        // Eureka + With Haste (+2.4% excess lift, 10,438g) -> positive COMBO (+4).
        let whMatches = stats.heldSynergyAnalysis(for: 1098, heldIDs: [1030], catalog: catalog)
        #expect(whMatches.first?.partnerName == "Eureka")
        #expect(whMatches.first?.isAntiSynergy == false && whMatches.first?.scoreDelta == 4)

        // Echo Cast + Recoil (+13.8% excess lift, 63.4% WR) -> GOD COMBO (+9).
        let godMatches = stats.heldSynergyAnalysis(for: 1011, heldIDs: [1010], catalog: catalog)
        #expect(godMatches.first?.partnerName == "Echo Cast")
        #expect(godMatches.first?.isAntiSynergy == false && godMatches.first?.scoreDelta == 9)

        // Skilled Sniper + Overflow (-8.5% excess lift, 1,380g) -> ANTI-SYNERGY (-8).
        let antiMatches = stats.heldSynergyAnalysis(for: 1013, heldIDs: [1012], catalog: catalog)
        #expect(antiMatches.first?.partnerName == "Skilled Sniper")
        #expect(antiMatches.first?.isAntiSynergy == true && antiMatches.first?.scoreDelta == -8)

        // The local Eureka finding wins a conflict; the second partner exists only in the bundled table.
        let priors = MayhemMetaPriors(version: 1, patch: "16.23", classCurves: [:], championWR: [:], slotTiming: [:],
                                     empiricalPairs: ["1030|1098": [-6, 1200], "1098|1311": [4.5, 400]])
        let store = MayhemLiveStore(matchStats: stats, metaPriors: priors)
        store.data.catalog = catalog
        store.data.catalog.augments[1311] = .init(id: 1311, name: "Overflow")
        store.data.loaded = true
        store.heldConfirmed = true
        store.heldIDs = [1030]
        #expect(store.heldSynergySignal(for: 1098)?.delta == 4)
        store.heldIDs = [1030, 1311]
        let combined = try #require(store.heldSynergySignal(for: 1098))
        #expect(combined.delta == 8 && combined.positivePartner == "Overflow")
        #expect(combined.pillText == "Pairs w/ Overflow +1")
    }

    @Test @MainActor func oneHitWonderAndBreadAccountForPatchInEitherPickOrder() throws {
        let store = MayhemLiveStore()
        store.heldConfirmed = true
        for breadID in [1103, 1150, 1151] {
            for (held, offered) in [(3060, breadID), (breadID, 3060)] {
                store.heldIDs = [held]
                store.data.catalog.patch = "16.23.1"
                let earlier = try #require(store.heldSynergySignal(for: offered))
                #expect(earlier.delta == 3 && earlier.badgeTag == "COMBO")
                #expect(earlier.summary?.contains("general haste") == true)
                store.data.catalog.patch = "16.24.1"
                let signal = try #require(store.heldSynergySignal(for: offered))
                #expect(signal.delta == 9)
                #expect(signal.badgeTag == "GOD COMBO")
            }
        }
    }

    @Test @MainActor func trainedMechanicsGuideTrapsPickOrderBugAndMayhemBootsWorkEndToEnd() throws {
        let guide = MayhemAugmentItemGuide.bundled
        // 1. Curated patch 16.23 interactions.
        let bigShot = try #require(guide.entries[3018])
        #expect(bigShot.items.prefix(3) == [3031, 3036, 3032])
        #expect(!bigShot.items.contains(3046))
        #expect(bigShot.avoid == "Avoid pure AS (PD)")

        let escapade = try #require(guide.entries[1206])
        #expect(escapade.items.contains(2503))
        #expect(!escapade.items.contains(3003) && !escapade.items.contains(4633))

        let butterflies = try #require(guide.entries[3163])
        #expect(butterflies.items.prefix(3) == [6621, 6620, 6617])
        #expect(butterflies.avoid == "Skip Heartsteel and raw AP")

        #expect(guide.entries[1045]?.avoid == "Item burns ≠ CDR")
        #expect(guide.entries[3048]?.avoid == "No on-hit on bees")
        #expect(guide.entries[3060]?.avoid == "Pick Purist FIRST")
        #expect(guide.entries[1361]?.items == [3068, 6664])

        // 2. Champion-specific hard traps & kit abusers.
        let catalog = MayhemCatalog(patch: "16.23.1")
        let ethereal = MayhemAugment(id: 1029, name: "Ethereal Weapon")
        let scopier = MayhemAugment(id: 1071, name: "Scopier Weapons")
        let boom = MayhemAugment(id: 3078, name: "The Boom and the Bass")

        let talonTrap = MayhemCompAugmentFit.evaluate(augment: ethereal, context: MayhemContext(championKey: "talon", championName: "Talon"), catalog: catalog)
        #expect(talonTrap.badgeTag == "CHAMP TRAP" && talonTrap.delta <= -20)
        let ambessaTrap = MayhemCompAugmentFit.evaluate(augment: ethereal, context: MayhemContext(championKey: "ambessa", championName: "Ambessa"), catalog: catalog)
        #expect(ambessaTrap.badgeTag == "CHAMP TRAP" && ambessaTrap.delta <= -18)
        let azirRangeTrap = MayhemCompAugmentFit.evaluate(augment: scopier, context: MayhemContext(championKey: "azir", championName: "Azir"), catalog: catalog)
        #expect(azirRangeTrap.badgeTag == "CHAMP TRAP" && azirRangeTrap.delta <= -15)
        let azirBoom = MayhemCompAugmentFit.evaluate(augment: boom, context: MayhemContext(championKey: "azir", championName: "Azir"), catalog: catalog)
        #expect(azirBoom.badgeTag == "KIT SYNERGY" && azirBoom.delta >= 5)
        let luxEthereal = MayhemCompAugmentFit.evaluate(augment: ethereal, context: MayhemContext(championKey: "lux", championName: "Lux"), catalog: catalog)
        #expect(luxEthereal.badgeTag == "KIT SYNERGY" && luxEthereal.delta >= 4)

        // 3. One Hit Wonder <-> Purist - Caster directional pick-order rule.
        let store = MayhemLiveStore()
        store.heldConfirmed = true
        store.heldIDs = [3060]
        let badOrder = try #require(store.heldSynergySignal(for: 2018))
        #expect(badOrder.isAntiSynergy && badOrder.badgeTag == "ORDER BUG" && badOrder.delta <= -8)

        store.heldIDs = [2018]
        let goodOrder = try #require(store.heldSynergySignal(for: 3060))
        #expect(!goodOrder.isAntiSynergy && goodOrder.badgeTag == "GOD COMBO" && goodOrder.delta >= 9)

        // 4. Boots of Swiftness & Gluttonous Greaves outrank Ionian Boots in ARAM Mayhem.
        let bootItems: [Int: MayhemItem] = [
            3009: MayhemItem(id: 3009, name: "Boots of Swiftness", effect: "55 Move Speed. Gain 25% Slow Resist.",
                             tags: [.movementSpeed], evidence: .source, totalCost: 1000,
                             stats: ["FlatMovementSpeedMod": 55], exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            3008: MayhemItem(id: 3008, name: "Gluttonous Greaves", effect: "45 Move Speed. Gain 10% Omnivamp.",
                             tags: [.movementSpeed, .lifesteal], evidence: .source, totalCost: 1100,
                             stats: ["FlatMovementSpeedMod": 45], exclusiveGroups: ["Boots"], isMayhemShopVerified: true),
            3158: MayhemItem(id: 3158, name: "Ionian Boots of Lucidity", effect: "45 Move Speed, 10 Ability Haste.",
                             tags: [.movementSpeed, .haste], evidence: .source, totalCost: 900,
                             stats: ["FlatMovementSpeedMod": 45, "AbilityHaste": 10], exclusiveGroups: ["Boots"], isMayhemShopVerified: true)
        ]
        let bootCatalog = MayhemCatalog(items: bootItems, champions: [
            "darius": MayhemChampion(key: "darius", name: "Darius", tags: [.fighter], evidence: .source),
            "ashe": MayhemChampion(key: "ashe", name: "Ashe", tags: [.marksman], evidence: .source)
        ], patch: "16.23.1")
        let vsAshe = MayhemContext(championKey: "darius", championName: "Darius", gold: 1500, level: 11,
                                   enemies: [MayhemPlayer(championKey: "ashe", name: "Ashe", level: 11),
                                             MayhemPlayer(championKey: "ashe", name: "Ashe", level: 11)])
        let pickedVsAshe = MayhemCoachEngine.analyze(context: vsAshe, catalog: bootCatalog).itemRoutes.first?.itemIDs.first
        #expect(pickedVsAshe == 3009)
    }
}

extension MayhemAugmentItemGuideTests {
    @Test func aChoiceNeedsAHeadingOrAlignedTitles() {
        let titles = ["Marksmage", "Mystic Punch"]
        let index = AugmentRecognition.TitleIndex(catalog: titles.enumerated().map {
            AugmentRating(id: $0.offset, name: $0.element, key: $0.element, tier: 0, rarity: 0)
        })
        func line(_ title: String, _ x: Double, _ y: Double = 0.52) -> RecognizedLine {
            RecognizedLine(text: title, x: x, y: y, width: 0.15, height: 0.03, confidence: 0.95)
        }
        let single = AugmentRecognition.read(lines: [line("Marksmage", 0.5)], index: index)
        #expect(single.cards.isEmpty && !single.hasChoiceEvidence)
        let heading = AugmentRecognition.read(lines: [line("Select an augment", 0.5)], index: index)
        #expect(heading.cards.isEmpty && heading.hasChoiceEvidence)
        let partial = [line("Marksmage", 0.25), line("Mystic Puncb", 0.5)]
        let aligned = AugmentRecognition.read(lines: partial, index: index)
        #expect(aligned.cards.isEmpty && aligned.hasChoiceEvidence)
        #expect(!AugmentRecognition.read(lines: [partial[0], line("Mystic Punch", 0.5, 0.7)], index: index).hasChoiceEvidence)
    }

    @Test func exactTitlesCommitImmediatelyOnInitialRowAndSingleSlotReroll() {
        let titles = ["Scopier Weapons", "Marksmage", "Mystic Punch", "Soul Siphon"]
        let catalog = titles.enumerated().map { AugmentRating(id: $0.offset, name: $0.element, key: $0.element, tier: 0, rarity: 0) }
        func line(_ title: String, _ x: Double, _ confidence: Float = 0.95) -> RecognizedLine {
            RecognizedLine(text: title, x: x, y: 0.52, width: 0.15, height: 0.03, confidence: confidence)
        }
        var stable = StableCards()
        func frame(_ lines: [RecognizedLine]) -> [Int] {
            let cards = AugmentRecognition.visibleCards(lines: lines, catalog: catalog)
            return stable.observe(cards, choiceVisible: true, discardContradictedSlots: true,
                exactCardIDs: AugmentRecognition.exactCardIDs(lines: lines, catalog: catalog)).map(\.id)
        }
        let middle = line(titles[1], 0.50, 0.5)
        let left = line(titles[0], 0.26)
        #expect(frame([left, middle]) == [0, 1])
        #expect(frame([line("SELECT AN AUGMENT", 0.5), line(titles[3], 0.26)]) == [3])
        let fuzzyRow = [line("Scopier Weap0ns", 0.26), middle, line(titles[2], 0.74)]
        #expect(frame(fuzzyRow) == [1, 2])
        #expect(frame(fuzzyRow) == [0, 1, 2])
    }

    @Test @MainActor func jhinMaestroFourCardOfferRerollsRanksAndSelectsFourthCard() throws {
        var catalog = sampleCatalog()
        catalog.augments[1048] = MayhemAugment(id: 1048, name: "Jeweled Gauntlet")
        let titles = catalog.augments.values.map {
            AugmentRating(id: $0.id, name: $0.name, key: $0.name, tier: 0, rarity: 0)
        }
        let index = AugmentRecognition.TitleIndex(catalog: titles)
        let centers = [0.19, 0.39, 0.61, 0.81]
        func read(_ ids: [Int], at positions: [Double]) throws -> AugmentRecognition.CardRead {
            let lines = try zip(ids, positions).map { id, x in
                RecognizedLine(text: try #require(catalog.augments[id]).name, x: x, y: 0.52,
                               width: 0.15, height: 0.03, confidence: 0.95)
            }
            return AugmentRecognition.read(lines: lines, index: index)
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tiers = ARAMTierReports(fileURL: folder.appendingPathComponent("tiers.json"))
        try tiers.importTable(text: "Erosion\tC\nBlunt Force\tC\nADAPt\tD\nSonic Boom\tD\nJeweled Gauntlet\tS",
                              patch: "16.23", championKey: "jinx", catalog: catalog)
        let store = MayhemLiveStore(tierReports: tiers)
        store.data.catalog = catalog
        store.data.loaded = true
        store.context = MayhemContext(championKey: "jinx", championName: "Jinx", level: 11)
        let start = Date()
        let firstIDs = [1028, 1007, 1205, 1048]
        let rerolledIDs = [1028, 1007, 1076, 1048]
        let edgeRead = try read(firstIDs, at: [0.06, 0.49, 0.60, 0.94])
        #expect(edgeRead.cards.map(\.id) == firstIDs && edgeRead.isExactTriple)
        for (frame, ids) in [firstIDs, rerolledIDs].enumerated() {
            let row = try read(ids, at: centers)
            #expect(row.isExactTriple && row.exactCardIDs == Set(ids))
            #expect(row.cards.map(\.id) == ids && row.cards.map(\.anchor.x) == centers)
            store.observeOfferedCards(row.cards, choiceVisible: row.hasChoiceEvidence, exactTriple: row.isExactTriple,
                                      exactCardIDs: row.exactCardIDs, now: start.addingTimeInterval(Double(frame) * 0.1))
            #expect(store.cards == row.cards && store.offeredIDs == ids)
            #expect(Set(try #require(store.analysis).augmentAdvice.map(\.id)) == Set(ids))
            let ratings = store.aegisRatings
            #expect(Set(ratings.keys) == Set(ids))
            #expect(ratings.values.allSatisfy { $0.tier == MayhemAegisRating.tier(for: $0.score) })
            let picks = store.augmentPresentations.filter { $0.value.suggested }
            #expect(Set(picks.keys) == [1048] && picks[1048]?.source == "Aegis")
        }

        let anchors = Dictionary(uniqueKeysWithValues: store.cards.map { ($0.id, CGPoint(x: $0.anchor.x, y: $0.anchor.y)) })
        for size in [CGSize(width: 1280, height: 720), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440)] {
            let bounds = CGRect(origin: .zero, size: size)
            let frames = MayhemAugmentBadgeGeometry.frames(anchors: anchors, gameFrame: bounds, bounds: bounds,
                                                            scale: min(1.25, size.width / 1120), picks: [1048])
            #expect(Set(frames.keys) == Set(rerolledIDs))
            for (id, frame) in frames {
                #expect(!frame.isEmpty && bounds.contains(frame))
                #expect(frames.allSatisfy { $0.key == id || !frame.intersects($0.value) })
            }
        }
        store.augmentOnlyAI = true
        let input = try store.reviewInput(for: #require(store.context), analysis: #require(store.analysis))
        #expect(input.offeredChoiceIDs == rerolledIDs.map(String.init) && input.allowedItemIDs.isEmpty)

        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, pointer: CGPoint(x: 0.81, y: 0.5),
                                  leftMouseDown: true, now: start.addingTimeInterval(0.2))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.9))
        #expect(store.heldIDs == [1048] && store.offeredIDs.isEmpty)
        #expect(store.heldSynergySignal(for: 1077) != nil)
        #expect(store.analysis?.itemRoutes.first?.itemIDs.first == 3031)
    }

    @Test @MainActor func skillSlotEmpowermentsStayOutOfOffersAndHeldSlots() throws {
        var catalog = sampleCatalog()
        for (id, name) in [(3170, "heavy"), (3171, "POWER"), (3172, "THRASH"), (3173, "DOOM"), (2111, "BONK!")] {
            catalog.augments[id] = MayhemAugment(id: id, name: name)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tiers = ARAMTierReports(fileURL: folder.appendingPathComponent("tiers.json"))
        try tiers.importTable(text: "BONK!\tA\nBlunt Force\tB\nErosion\tC", patch: "16.23", championKey: "jinx", catalog: catalog)
        let store = MayhemLiveStore(tierReports: tiers, metaPriors: .empty)
        store.data.catalog = catalog
        store.data.loaded = true
        store.isPreview = true
        store.context = .init(championKey: "jinx", championName: "Jinx")
        func offer(_ ids: [Int], at time: Date, clicking: Bool = false) {
            let cards = zip(ids, [0.26, 0.50, 0.74]).map { RecognizedCard(id: $0, anchor: .init(x: $1, y: 0.55)) }
            store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true, exactCardIDs: Set(ids),
                                      pointer: CGPoint(x: 0.5, y: 0.55), leftMouseDown: clicking, now: time)
        }
        let start = Date()
        offer([2111, 1007, 1028], at: start)
        #expect(store.cards.map(\.id) == [2111, 1007, 1028])
        #expect(Set(store.aegisRatings.keys) == [2111, 1007, 1028])

        offer([3170, 3171, 3172], at: start.addingTimeInterval(0.1), clicking: true)
        #expect(store.cards.isEmpty && store.offeredIDs.isEmpty && store.aegisRatings.isEmpty)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(1))
        #expect(store.heldIDs.isEmpty)

        let hud = [3170, 3171, 3172, 3173, 2111].enumerated().map {
            MayhemHeldSlotEvidence(slot: $0.offset, candidateIDs: [$0.element], confidence: 1, margin: 1)
        }
        let base = Date().addingTimeInterval(-1)
        for dt in [0.0, 0.35, 0.7] {
            store.observeHeldPanel(.init(epoch: store.heldRecognitionEpoch, capturedAt: base.addingTimeInterval(dt),
                                         selfPanelLocated: true, slots: hud))
        }
        #expect(store.heldIDs == [2111])

        catalog.augments[3171] = MayhemAugment(id: 3171, name: "Replacement augment")
        store.data.catalog = catalog
        offer([3171, 1007, 1028], at: start.addingTimeInterval(2))
        #expect(store.offeredIDs == [3171, 1007, 1028])
        #expect(store.cards.map(\.id) == store.offeredIDs)
    }

    @Test @MainActor func incompleteOfferKeepsTiersAndWithholdsBothDecisionCues() throws {
        let catalog = sampleCatalog()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tiers = ARAMTierReports(fileURL: folder.appendingPathComponent("tiers.json"))
        let store = MayhemLiveStore(tierReports: tiers, metaPriors: .empty)
        store.data.catalog = catalog
        store.data.loaded = true
        store.context = .init(championKey: "jinx", championName: "Jinx")
        let ids = [1028, 1007, 1034]
        let cards = zip(ids, [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: HintAnchor(x: $0.1, y: 0.55))
        }
        for topGrade in ["D", "S"] {
            try tiers.importTable(text: "Erosion\t" + topGrade + "\nBlunt Force\tD\nVeil of Warding\tD",
                                  patch: "16.23", championKey: "jinx", catalog: catalog)
            store.observeOfferedCards(cards, choiceVisible: true, exactTriple: true)
            store.reanalyze()
            let complete = try #require(store.analysis)
            #expect(store.shouldConsiderReroll == (topGrade == "D"))
            #expect(store.augmentPresentations[1028]?.suggested == (topGrade == "S"))
            func expectWithheld() {
                #expect(Set(store.aegisRatings.keys) == Set(ids))
                #expect(store.augmentPresentations.filter { $0.value.suggested }.isEmpty)
                #expect(!store.shouldConsiderReroll)
            }
            store.analysis = nil
            expectWithheld()
            store.analysis = complete
            store.analysis?.augmentAdvice[0].eligible = false
            expectWithheld()
            store.analysis = complete
            store.analysis?.augmentAdvice.removeLast()
            expectWithheld()
            store.analysis = complete
            store.observeOfferedCards(Array(cards.prefix(2)), choiceVisible: true, exactTriple: false)
            #expect(store.offeredIDs == ids && store.cards.count == 2)
            expectWithheld()
        }
        store.showRecommendedItems = false
        #expect(store.cachedOfferSnapshot.recommendations.isEmpty)
        store.showRecommendedItems = true
        #expect(store.cachedOfferSnapshot.recommendations[1028] != nil)
    }

    @Test @MainActor func capturedSurfaceMatchesOCRFrameOnlyForFreshForegroundCapture() throws {
        let store = MayhemLiveStore()
        let now = Date()
        var scan = ScannedHints(cards: [], skillAnchors: [:], summary: "", capturedAt: now,
                                windowFrame: CGRect(x: -1500, y: -120, width: 1280, height: 720), windowLayer: 7)
        store.recordCapturedGameFrame(scan, pid: 42, primaryScreenTop: 1080)
        let surface = try #require(store.capturedGameSurface(now: now.addingTimeInterval(1.99), frontmostPID: 42))
        #expect(surface.foreground && surface.layer == 7)
        #expect(surface.frame == CGRect(x: -1500, y: 480, width: 1280, height: 720))
        #expect(store.capturedGameSurface(now: now, frontmostPID: 9) == nil)
        #expect(store.capturedGameSurface(now: now.addingTimeInterval(2), frontmostPID: 42) == nil)
        scan.windowFrame = nil
        store.recordCapturedGameFrame(scan, pid: 42, primaryScreenTop: 1080)
        #expect(store.capturedGameSurface(now: now, frontmostPID: 42) == nil)
    }

    @Test func maestroPartialReadsUpgradeRemapAndResetOnDismissal() {
        let cards = [0.19, 0.39, 0.61, 0.81].enumerated().map {
            RecognizedCard(id: $0.offset, anchor: HintAnchor(x: $0.element, y: 0.55))
        }
        var stable = StableCards()
        // The outside two cards alone fit the ordinary layout.
        #expect(stable.observe([cards[0], cards[3]], choiceVisible: true, exactCardIDs: [0, 3]) == [cards[0], cards[3]])
        #expect(stable.laneCount == 3)
        // Reading both inner titles establishes four lanes. Keep the two previously seen anchors.
        #expect(stable.observe([cards[1], cards[2]], choiceVisible: true, exactCardIDs: [1, 2]) == cards)
        #expect(stable.laneCount == 4)
        let replacement = RecognizedCard(id: 4, anchor: cards[2].anchor)
        #expect(stable.observe([replacement], choiceVisible: true, exactCardIDs: [4]) == [cards[0], cards[1], replacement, cards[3]])
        #expect(stable.laneCount == 4)
        #expect(stable.observe([], choiceVisible: false, discardContradictedSlots: true).isEmpty)
        #expect(stable.laneCount == 3)
        #expect(stable.observe([5, 6, 7], exactTriple: true) == [5, 6, 7])
        #expect(stable.observe([5, 6, 7, 8], exactTriple: true) == [5, 6, 7, 8])
    }

    @Test @MainActor func maestroFlickClickUsesFourLaneBoundariesAfterPartialReroll() {
        let offer = [0.19, 0.39, 0.61, 0.81].enumerated().map {
            RecognizedCard(id: $0.offset + 1, anchor: HintAnchor(x: $0.element, y: 0.55))
        }
        for (pointerX, expectedHeld) in [(0.68, [5]), (0.068, [])] {
            let store = MayhemLiveStore()
            let start = Date()
            store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true, now: start)
            // Only the two outside cards and the replacement third card remain legible.
            let replacement = RecognizedCard(id: 5, anchor: offer[2].anchor)
            let partial = [offer[0], replacement, offer[3]]
            store.observeOfferedCards(partial, choiceVisible: true, exactTriple: true,
                                      exactCardIDs: [1, 5, 4], now: start.addingTimeInterval(0.1))
            #expect(store.offeredIDs == [1, 5, 4])
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false,
                                      pointer: CGPoint(x: pointerX, y: 0.5), leftMouseDown: true,
                                      now: start.addingTimeInterval(0.2))
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.9))
            #expect(store.heldIDs == expectedHeld)
        }
    }

    @Test @MainActor func dismissedSelectionActivatesSynergyAndBuildUntilSameOfferReopens() throws {
        let store = MayhemLiveStore()
        store.isPreview = true
        var catalog = sampleCatalog()
        catalog.augments[1048] = MayhemAugment(id: 1048, name: "Jeweled Gauntlet")
        store.data.catalog = catalog
        store.data.loaded = true
        store.context = MayhemContext(championKey: "jinx", championName: "Jinx", level: 11)
        let offer = zip([1048, 1054, 1007], [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: HintAnchor(x: $0.1, y: 0.55))
        }
        let start = Date()
        func frame(_ t: Double, visible: Bool = true, x: Double? = nil, down: Bool = false) {
            store.observeOfferedCards(visible ? offer : [], choiceVisible: visible, exactTriple: visible,
                pointer: x.map { CGPoint(x: $0, y: 0.5) }, leftMouseDown: down, now: start.addingTimeInterval(t))
        }
        frame(0, x: 0.26, down: true)
        let initialRoutes = try #require(store.analysis).itemRoutes
        frame(0.12, x: 0.50)
        frame(0.22, visible: false)
        frame(0.82, visible: false)
        #expect(store.heldIDs.isEmpty)
        frame(0.89, visible: false)
        #expect(store.heldIDs == [1048] && store.heldConfirmed)
        #expect(store.context?.heldAugmentCoverage == .partial)
        #expect(store.heldSynergySignal(for: 1077) != nil)
        #expect(store.overlayBuildConcept.contains("Jeweled Gauntlet"))
        #expect(store.analysis?.itemRoutes.first?.itemIDs.first == 3031)
        frame(2.4)
        #expect(store.heldIDs.isEmpty && !store.heldConfirmed)
        #expect(store.heldSynergySignal(for: 1077) == nil)
        #expect(!store.overlayBuildConcept.contains("Jeweled Gauntlet"))
        frame(2.6, x: 0.5)
        frame(2.7, visible: false)
        frame(3.36, visible: false)
        #expect(store.heldIDs.isEmpty && !store.heldConfirmed)
        #expect(store.analysis?.itemRoutes == initialRoutes)
        frame(3.5)
        frame(3.6, visible: false, x: 0.5, down: true)
        frame(4.3, visible: false)
        #expect(store.heldIDs == [1054])
        #expect(store.overlayBuildConcept.contains("Master of Duality"))

        // A complete direct HUD read supersedes the click inference.
        let base = Date().addingTimeInterval(-1)
        let slots = (0..<5).map { slot in
            MayhemHeldSlotEvidence(slot: slot, candidateIDs: slot == 0 ? [1007] : [],
                                   confidence: 1, margin: 1, isEmpty: slot != 0)
        }
        for dt in [0.0, 0.35, 0.7] {
            store.observeHeldPanel(.init(epoch: store.heldRecognitionEpoch, capturedAt: base.addingTimeInterval(dt),
                                         selfPanelLocated: true, slots: slots))
        }
        #expect(store.heldIDs == [1007] && store.context?.heldAugmentCoverage == .complete)
    }

    private func threeCardOffer(_ ids: [Int]) -> [RecognizedCard] {
        zip(ids, [0.26, 0.50, 0.74]).map { RecognizedCard(id: $0.0, anchor: .init(x: $0.1, y: 0.55)) }
    }

    @Test @MainActor func clickAndHoldSurvivesVisibleScansUntilRelease() {
        let offer = threeCardOffer([1, 2, 3])
        let start = Date()
        for release in [1.4, 1.8] {
            let store = MayhemLiveStore()
            store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.5, y: 0.5), now: start)
            for t in [0.3, 0.7, 1.2, release - 0.1] {
                store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true,
                    pointer: CGPoint(x: 0.5, y: 0.5), leftMouseDown: true, now: start.addingTimeInterval(t))
            }
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(release))
            #expect(store.heldIDs.isEmpty)
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(release + 0.7))
            #expect(store.heldIDs == [2])
        }
    }

    @Test @MainActor func backToBackRoundsCaptureUpgradeStormsurgeAndErosion() {
        let store = MayhemLiveStore()
        let stormsurge = 3150, erosion = 1028
        let start = Date()
        store.observeOfferedCards(threeCardOffer([1, stormsurge, 3]), choiceVisible: true, exactTriple: true, now: start)
        store.observePointerClick(normalizedPoint: CGPoint(x: 0.5, y: 0.5), now: start)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.1))
        #expect(store.heldIDs.isEmpty)
        store.observeOfferedCards(threeCardOffer([4, 5, erosion]), choiceVisible: true, exactTriple: true,
                                  now: start.addingTimeInterval(1))
        #expect(store.heldIDs == [stormsurge])
        store.observePointerClick(normalizedPoint: CGPoint(x: 0.74, y: 0.5), now: start.addingTimeInterval(1.1))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(1.2))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(1.9))
        #expect(store.heldIDs == [stormsurge, erosion])
    }

    @Test @MainActor func slowConfirmationMeasuresOfferFreshnessAtDismissal() {
        let offer = threeCardOffer([1, 2, 3])
        let start = Date()
        for (closed, confirmed, expected) in [(3.6, 5.6, [1]), (5.1, 5.8, []), (3.6, 13.7, [])] {
            let store = MayhemLiveStore()
            store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.26, y: 0.5), now: start.addingTimeInterval(2.4))
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(closed))
            store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(confirmed))
            #expect(store.heldIDs == expected)
        }
    }

    @Test @MainActor func disjointOfferRequiresARecentClickAndEvidenceOfATransition() {
        let first = threeCardOffer([1, 2, 3])
        let next = threeCardOffer([4, 5, 6])
        let start = Date()
        for (hadAbsence, nextAt, expected) in [(true, 0.2, [2]), (false, 0.2, []), (false, 0.4, [2]), (true, 6.1, [])] {
            let store = MayhemLiveStore()
            store.observeOfferedCards(first, choiceVisible: true, exactTriple: true, now: start)
            store.observePointerClick(normalizedPoint: CGPoint(x: 0.5, y: 0.5), now: start)
            if hadAbsence {
                store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.1))
            }
            store.observeOfferedCards(next, choiceVisible: true, exactTriple: true, now: start.addingTimeInterval(nextAt))
            #expect(store.heldIDs == expected)
        }
    }

    @Test @MainActor func rapidSecondClickDuringDismissalKeepsTheFirstPick() {
        let store = MayhemLiveStore()
        let start = Date()
        store.observeOfferedCards(threeCardOffer([1, 2, 3]), choiceVisible: true, exactTriple: true, now: start)
        store.observePointerClick(normalizedPoint: CGPoint(x: 0.50, y: 0.5), now: start)
        store.observePointerClick(normalizedPoint: CGPoint(x: 0.74, y: 0.5), now: start.addingTimeInterval(0.1))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.2))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.9))
        #expect(store.heldIDs == [2])
    }

    @Test @MainActor func partialReadOfSameRoundPreservesClickAfterBriefAbsence() {
        let store = MayhemLiveStore()
        let offer = threeCardOffer([1, 2, 3])
        let start = Date()
        store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true, now: start)
        store.observePointerClick(normalizedPoint: CGPoint(x: 0.5, y: 0.5), now: start)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.1))
        store.observeOfferedCards(Array(offer.suffix(2)), choiceVisible: true, exactTriple: false,
                                  exactCardIDs: [2, 3], now: start.addingTimeInterval(0.2))
        #expect(store.offeredIDs == [2, 3] && store.heldIDs.isEmpty)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.3))
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(1))
        #expect(store.heldIDs == [2])
    }

    @Test @MainActor func flickClickOnFirstAbsentFrameSelectsCardFromLastOffer() {
        let store = MayhemLiveStore()
        let offer = zip([1, 2, 3], [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: HintAnchor(x: $0.1, y: 0.55))
        }
        let start = Date()
        store.observeOfferedCards(offer, choiceVisible: true, exactTriple: true,
            pointer: CGPoint(x: 0.26, y: 0.5), leftMouseDown: true, now: start)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false,
            pointer: CGPoint(x: 0.78, y: 0.5), leftMouseDown: true, now: start.addingTimeInterval(0.15))
        #expect(store.heldIDs.isEmpty)
        store.observeOfferedCards([], choiceVisible: false, exactTriple: false, now: start.addingTimeInterval(0.85))
        #expect(store.heldIDs == [3])
    }

    @Test @MainActor func dismissedOfferIgnoresHideButtonAndExpiredPointerEvidence() {
        let store = MayhemLiveStore()
        let offer = zip([1, 2, 3], [0.26, 0.50, 0.74]).map {
            RecognizedCard(id: $0.0, anchor: HintAnchor(x: $0.1, y: 0.55))
        }
        let start = Date()
        func frame(_ t: Double, visible: Bool, point: CGPoint? = nil, down: Bool = false) {
            store.observeOfferedCards(visible ? offer : [], choiceVisible: visible, exactTriple: visible,
                pointer: point, leftMouseDown: down, now: start.addingTimeInterval(t))
        }
        frame(0, visible: true, point: CGPoint(x: 0.5, y: 0.4))
        frame(0.1, visible: true, point: CGPoint(x: 0.5, y: 0.12), down: true)
        frame(0.2, visible: false)
        frame(0.9, visible: false)
        #expect(store.heldIDs.isEmpty)
        frame(1, visible: true, point: CGPoint(x: 0.26, y: 0.5), down: true)
        frame(1.2, visible: true)
        frame(5.51, visible: false)
        frame(6.2, visible: false)
        #expect(store.heldIDs.isEmpty)

        frame(7, visible: true, point: CGPoint(x: 0.26, y: 0.5), down: true)
        frame(7.2, visible: true)
        frame(11.5, visible: false)
        frame(12.2, visible: false)
        #expect(store.heldIDs == [1])
    }

    @Test func cardItemsFollowOwnedBuildExclusiveGroupsGameClockAndEnemyDamage() throws {
        var catalog = sampleCatalog()
        catalog.champions["shyvana"] = .init(key: "shyvana", name: "Shyvana", tags: [.fighter, .tank])
        catalog.champions["kayle"] = .init(key: "kayle", name: "Kayle", tags: [.marksman, .mage])
        let extra: [(Int, String, [String: Double])] = [
            (3074, "Ravenous Hydra", ["FlatPhysicalDamageMod": 65]), (3003, "Archangel's Staff", ["FlatMagicDamageMod": 60]),
            (3084, "Heartsteel", ["FlatHPPoolMod": 800]), (6657, "Rod of Ages", ["FlatMagicDamageMod": 50]),
            (3110, "Frozen Heart", ["FlatArmorMod": 70]), (2504, "Kaenic Rookern", ["FlatSpellBlockMod": 80])
        ]
        for (id, name, stats) in extra {
            catalog.items[id] = .init(id: id, name: name, stats: stats, isMayhemShopVerified: true)
        }
        for id in [3003, 3004] { catalog.items[id]?.exclusiveGroup = "Tear" }
        let ids = [3074, 3004, 3003, 3084, 6657, 3110, 2504, 3089]
        let guide = MayhemAugmentItemGuide(entries: [1028: .init(id: 1028, name: "Erosion", items: ids,
            chooseOne: nil, source: "", avoid: nil, tip: nil)])
        func items(_ context: MayhemContext, planned: [Int] = []) throws -> Set<Int> {
            Set(try #require(guide.recommend(for: 1028, context: context, catalog: catalog, plannedItemIDs: planned, limit: ids.count)).items.map(\.id))
        }
        for key in ["shyvana", "kayle"] {
            let ap = MayhemContext(championKey: key, championName: key, ownedItemIDs: [3089])
            #expect(try !items(ap).contains(3074))
        }
        var context = MayhemContext(championKey: "jinx", championName: "Jinx", ownedItemIDs: [3004])
        let early = try items(context)
        #expect(early.contains(3004) && !early.contains(3003))
        #expect(early.contains(3084) && !early.contains(6657) && !early.contains(3074))
        context.heldAugmentIDs = [1134]
        context.heldSelectionConfirmed = true
        #expect(try items(context).contains(3074))
        context.gameTime = 840
        context.enemies = ["lux", "brand", "xerath", "ryze"].map { MayhemPlayer(championKey: $0, name: $0) }
        var late = try items(context)
        #expect(late.isDisjoint(with: [3084, 6657, 3110]) && late.contains(2504))
        #expect(try items(context, planned: [3110]).contains(3110))
        catalog.augments[1028]?.linkedItemIDs = [6657]
        #expect(try items(context).contains(6657))
        catalog.augments[1028]?.linkedItemIDs = []
        let allLate = MayhemAugmentItemGuide(entries: [1028: .init(id: 1028, name: "Erosion", items: [3084, 6657, 3119],
            chooseOne: nil, source: "", avoid: nil, tip: nil)])
        catalog.items[3119] = .init(id: 3119, name: "Winter's Approach", isMayhemShopVerified: true)
        let fallback = try #require(allLate.recommend(for: 1028, context: context, catalog: catalog))
        #expect(fallback.items.isEmpty && fallback.origin == .curated)
        context.gameTime = 540
        context.ownedItemIDs += [3031, 3085]
        late = try items(context)
        #expect(late.isDisjoint(with: [3084, 6657]))
    }

    @Test func shyvanaFourMeleeLobbyPrefersLowerWinRateRangedCarry() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = [
            "manifest.json": """
            {"source":"aggregate-v1","queueID":2400,"catalogPatch":"16.23","window":"recent7","startDay":"2026-11-18","endDay":"2026-11-24","augmentMap":{"7":{"gameID":1007,"name":"Blunt Force"}}}
            """,
            "champions_recent7.json": #"{"shyvana":{"games":100000,"wins":55500},"jinx":{"games":100000,"wins":52500}}"#,
            "augment_item_recent7.json": "{}", "augment_pairs_recent7.json": "{}", "champion_augment_recent7.json": "{}"
        ]
        for (file, data) in files { try Data(data.utf8).write(to: dir.appendingPathComponent(file)) }
        let champs: [(Int, String, [MechanicTag])] = [(102, "shyvana", [.fighter, .tank]), (799, "ambessa", [.fighter]),
            (111, "nautilus", [.tank, .support]), (53, "blitzcrank", [.tank, .support]),
            (147, "seraphine", [.mage, .support]), (222, "jinx", [.marksman])]
        var catalog = sampleCatalog()
        for (_, key, tags) in champs { catalog.champions[key] = .init(key: key, name: key.capitalized, tags: tags) }
        let keys = Dictionary(uniqueKeysWithValues: champs.map { ($0.0, $0.1) })
        let session = MayhemChampSelectSession(localChampionID: 102, allyChampionIDs: [799, 111, 53, 147],
            benchChampionIDs: [222], timeLeftSeconds: 20, queueLabel: "ARAM Mayhem")
        let result = MayhemChampSelectAdvisor.analyze(session: session, catalog: catalog, championKeyByID: { keys[$0] },
            canonicalIDForKey: { $0.capitalized }, matchStats: try MayhemLocalMatchStats.load(from: dir))
        #expect(result.teamSummary.needs.contains("Needs Ranged DPS"))
        #expect(result.shouldSwap && result.headline == "Swap to Jinx")
        #expect(result.bestPick?.fitTag == "+Ranged DPS")
    }
}

extension MayhemAugmentItemGuideTests {
    @Test func bundledPatchPriorsHaveCompleteCurvesAndCanonicalKeys() throws {
        let priors = MayhemMetaPriors.bundled
        #expect(priors.version == 1 && priors.patch == "16.23")
        #expect(priors.championWR.count == 173)
        #expect(priors.slotTiming.count >= 150 && priors.slotTiming.values.allSatisfy { $0.count == 4 })
        #expect(priors.empiricalPairs.count >= 800 && priors.empiricalPairs.values.allSatisfy { $0.count == 2 })
        #expect(priors.classCurves.count == 6 && priors.classCurves.values.allSatisfy { $0.count == 6 })
        #expect(priors.championBaseline(for: "Bel'Veth")?.wr == 56.9)
        #expect(abs(priors.marginalClassDelta(primaryClass: "Marksman", existingCount: 2) + 3.84) < 0.001)
        #expect(priors.marginalClassDelta(primaryClass: "Tank", existingCount: 5) == 0)
        #expect(priors.marginalClassDelta(primaryClass: "Unknown", existingCount: 0) == 0)
        #expect(priors.slotTimingSignal(for: 1002, slot: 3) == nil)
        #expect(priors.slotTimingSignal(for: 1002, slot: -1)?.slot == 1)
        #expect(priors.slotTimingSignal(for: 1002, slot: 5)?.slot == 4)
        let pair = try #require(priors.empiricalPair(firstID: 2123, secondID: 1311))
        #expect(pair.diff == 8.86 && pair.games == 1111)
    }

    @Test @MainActor func liveCardsReverseTimingBetweenOpeningAndFinalSlots() throws {
        let names = [3163: "Enchanting Butterflies", 1134: "Draw Your Sword", 1098: "With Haste",
                     1325: "Glass Cannon", 1002: "Apex Inventor"]
        var catalog = sampleCatalog()
        for (id, name) in names { catalog.augments[id] = .init(id: id, name: name) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tiers = ARAMTierReports(fileURL: folder.appendingPathComponent("tiers.json"))
        try tiers.importTable(text: names.values.map { "\($0)\tB" }.joined(separator: "\n"),
                              patch: "16.23", championKey: "jinx", catalog: catalog)
        let store = MayhemLiveStore(tierReports: tiers)
        store.data.catalog = catalog
        store.data.loaded = true
        store.context = .init(championKey: "jinx", championName: "Jinx")
        for (level, slot) in [(1, 1), (15, 4)] {
            store.context?.level = level
            #expect(store.currentAugmentSlot == slot)
            for id in names.keys {
                let spike = (id == 3163 || id == 1134) == (slot == 1)
                let signal = try #require(store.metaPriors.slotTimingSignal(for: id, slot: slot))
                let rating = try #require(store.aegisRating(for: id))
                #expect(signal.isWarning == !spike)
                #expect(rating.score == 60 + signal.scoreDelta)
                #expect(spike ? rating.score > 60 : rating.score < 60)
                #expect(rating.bonusTag == (slot == 1 ? "EARLY " : "LATE ") + (spike ? "SPIKE" : "TRAP"))
                #expect(rating.summary.contains(signal.summary))
            }
        }
        for (level, slot) in [(5, 1), (6, 2), (9, 2), (10, 3), (13, 3), (14, 4)] {
            store.context?.level = level
            #expect(store.currentAugmentSlot == slot)
        }
        store.context?.level = 1
        store.heldIDs = [1015, 1041]
        #expect(store.currentAugmentSlot == 3)
        let timing = try #require(store.metaPriors.slotTimingSignal(for: 1002, slot: 1))
        var input = MayhemAegisRating.Input(pairingChampionGrade: "B",
            compFit: .init(delta: -15, badgeTag: "CHAMP TRAP", reasons: []), slotTiming: timing)
        #expect(MayhemAegisRating.evaluate(input)?.bonusTag == "CHAMP TRAP")
        input.synergySignal = .init(delta: 8, badgeTag: "GOD COMBO", pillText: nil, isAntiSynergy: false, summary: nil)
        #expect(MayhemAegisRating.evaluate(input)?.bonusTag == "CHAMP TRAP")
        store.context = nil
        #expect(store.currentAugmentSlot == 1)
    }

    @Test @MainActor func bundledPairsSupplyCombosAndClashesWithoutLocalStats() throws {
        let store = MayhemLiveStore()
        var catalog = sampleCatalog()
        let pairs = [(1311, "Overflow", 2123, "Overloaded", 8),
                     (1015, "Circle of Death", 3163, "Enchanting Butterflies", -5),
                     (1041, "Goliath", 2129, "Terrain'd", -5)]
        store.heldConfirmed = true
        for (heldID, heldName, offerID, offerName, delta) in pairs {
            catalog.augments[heldID] = .init(id: heldID, name: heldName)
            catalog.augments[offerID] = .init(id: offerID, name: offerName)
            store.data.catalog = catalog
            store.heldIDs = [heldID]
            let signal = try #require(store.heldSynergySignal(for: offerID))
            #expect(signal.delta == delta && signal.isAntiSynergy == (delta < 0))
            #expect(signal.badgeTag == (delta > 0 ? "GOD COMBO" : "ANTI-SYNERGY"))
            #expect(signal.pillText?.contains(heldName) == true)
            #expect(store.heldSynergyPartner(for: offerID) == (delta > 0 ? heldName : nil))
        }
        store.heldIDs = [1015, 1002]
        #expect(store.heldSynergySignal(for: 3163)?.badgeTag == "ANTI-SYNERGY")
        store.isPreview = true
        store.context = .init(championKey: "sona", championName: "Sona", ownedItemIDs: [3190])
        #expect(store.heldSynergySignal(for: 3163)?.badgeTag == "STRONG COMBO")
        store.heldConfirmed = false
        #expect(store.heldSynergySignal(for: 3163) == nil)
    }

    @Test func primaryClassCliffsFavorComplementaryPicks() throws {
        let roster: [(Int, String, MechanicTag)] = [(1, "ashe", .marksman), (2, "jinx", .marksman),
            (3, "caitlyn", .marksman), (4, "brand", .mage), (5, "ahri", .mage), (6, "veigar", .mage),
            (7, "nautilus", .tank), (8, "leona", .tank), (9, "khazix", .assassin), (10, "zed", .assassin),
            (11, "darius", .fighter), (12, "poppy", .tank)]
        let keys = Dictionary(uniqueKeysWithValues: roster.map { ($0.0, $0.1) })
        var catalog = sampleCatalog()
        for (_, key, tag) in roster { catalog.champions[key] = .init(key: key, name: key, tags: [tag]) }
        func draft(_ pick: Int, allies: [Int]) -> MayhemChampSelectRecommendation {
            let session = MayhemChampSelectSession(localChampionID: pick, allyChampionIDs: allies,
                benchChampionIDs: [11], timeLeftSeconds: 20, queueLabel: "ARAM Mayhem")
            return MayhemChampSelectAdvisor.analyze(session: session, catalog: catalog,
                championKeyByID: { keys[$0] }, canonicalIDForKey: { $0 }, matchStats: nil)
        }
        for (pick, allies, need, tag, penalty) in [
            (3, [1, 2, 7, 4], "Too Many ADCs", "3+ ADCs", -2.4),
            (6, [4, 5, 7, 1], "Too Many Mages", "3+ Mages", -2.2),
            (10, [9, 7, 4, 1], "Too Many Assassins", "2+ Assassins", -1.8),
            (12, [7, 8, 4, 1], "Too Many Tanks", "3+ Tanks", -2.8)
        ] {
            let result = draft(pick, allies: allies)
            #expect(result.teamSummary.needs.contains(need))
            #expect(result.currentPick?.fitTag == tag && result.currentPick?.compDelta == penalty)
            #expect(result.bestPick?.championKey == "darius")
        }
        let secondTank = draft(8, allies: [7, 4, 1])
        #expect(secondTank.currentPick?.compDelta == -1.4 && secondTank.currentPick?.fitTag == "2nd Tank")
        #expect(secondTank.bestPick?.compDelta == 1.1 && secondTank.bestPick?.fitTag == "+Skirmisher")
    }

    @Test func patchChampionBlendIsOptInAndConsistentWithDisplayedTier() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try MayhemLocalMatchStatsTests.fixture(at: folder)
        try Data(#"{"jinx":{"games":9900,"wins":5544}}"#.utf8).write(to: folder.appendingPathComponent("champions_recent7.json"))
        let stats = try MayhemLocalMatchStats.load(from: folder)
        var catalog = sampleCatalog()
        func pick(blend: Bool, mayhem: Bool = true, matchStats: MayhemLocalMatchStats?) throws -> MayhemChampSelectRecommendation.Candidate {
            let session = MayhemChampSelectSession(localChampionID: 222, allyChampionIDs: [], benchChampionIDs: [],
                timeLeftSeconds: 15, queueLabel: mayhem ? "ARAM Mayhem" : "ARAM", isMayhemQueue: mayhem)
            return try #require(MayhemChampSelectAdvisor.analyze(session: session, catalog: catalog,
                championKeyByID: { _ in "jinx" }, canonicalIDForKey: { $0 }, matchStats: matchStats,
                blendChampionPriors: blend).currentPick)
        }
        let local = try #require(stats.championOverview(for: "jinx")?.winRate)
        #expect(stats.championBaselineWinRate(for: "Jinx") == 56)
        #expect(try pick(blend: false, matchStats: stats).winRate == local)
        let blended = try pick(blend: true, matchStats: stats)
        let expected = 50.67 * 0.55 + local * 0.45
        #expect(blended.winRate == expected && blended.compositeScore == expected)
        #expect(blended.tier == "S-" && blended.reason.contains("53.0% WR"))
        #expect(try pick(blend: true, matchStats: nil).winRate == 50.67)
        #expect(try pick(blend: true, mayhem: false, matchStats: stats).winRate == nil)
        catalog.patch = "16.24.1"
        let carryover = try pick(blend: true, matchStats: stats)
        #expect(carryover.winRate == 50.67 && carryover.reason.contains("Prior patch 16.23"))
        catalog.patch = "16.25.1"
        #expect(try pick(blend: true, matchStats: stats).winRate == nil)
    }
}
