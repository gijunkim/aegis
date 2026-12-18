import AppKit
import MayhemLiveCore
import SwiftUI
import Testing
@testable import Aegis
@testable import MayhemDomainCore

struct DraftGameplanTests {
    private let priors = MayhemMetaPriors.bundled

    // Normal checks use every calibrated card ID/name plus the bundled shop.
    // A frozen game catalog additionally exercises live effects, triggers and rarity.
    private func catalog() throws -> MayhemCatalog {
        var shop = try OfflineDecisionAuditTests.catalog()
        if getenv("AEGIS_CATALOG") == nil {
            for id in Set(priors.championAugments.values.flatMap { $0.keys.compactMap(Int.init) }) {
                if shop.augments[id] == nil, let name = priors.name(for: id) {
                    shop.augments[id] = .init(id: id, name: name)
                }
            }
        }
        return shop
    }

    private func draft(_ key: String, _ shop: MayhemCatalog, mayhem: Bool = true, rows: Int = 8) -> MayhemChampSelectRecommendation {
        let names = [key] + ["leona", "ahri", "braum", "jinx", "vayne", "missfortune", "aurelionsol",
            "twistedfate", "renata", "kayle", "blitzcrank", "drmundo"].filter { $0 != key }
        let session = MayhemChampSelectSession(localChampionID: 1, allyChampionIDs: [2, 3, 4, 5],
            benchChampionIDs: Array(6..<(5 + rows)), timeLeftSeconds: 10, queueLabel: "ARAM Mayhem", isMayhemQueue: mayhem)
        return MayhemChampSelectAdvisor.analyze(session: session, catalog: shop, championKeyByID: { names[$0 - 1] },
            canonicalIDForKey: { $0 }, matchStats: nil, priors: priors, blendChampionPriors: true)
    }

    @MainActor @Test func switchingPlansAndLocksChangesBothRowsAndKeepsQueueGates() throws {
        let shop = try catalog()
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = shop
        store.data.loaded = true
        let volibear = draft("volibear", shop)
        store.champSelectAdvice = volibear
        store.updateDraftChampion("volibear")
        var hunts = Set<[Int]>()
        for (intent, expected) in [(MayhemBuildIntent.tank, [3084, 2502, 3065]), (.bruiser, [3078, 6610, 3071]),
                                   (.onHit, [3115, 4633, 3124])] {
            try #require(MayhemPlanStrip.draft(store)).choose(intent)
            let plan = try #require(MayhemPlanStrip.draft(store)?.gameplan)
            #expect(plan.champion == "Volibear" && plan.intent == intent)
            #expect(plan.core.map(\.id) == expected)
            #expect(plan.hunt.count == 4)
            hunts.insert(plan.hunt.map(\.id))
            #expect(store.gameplan(for: volibear.updatingTimeLeft(1), intent: intent) == plan)
            let names = plan.hunt.map { "\($0.id) \($0.name) \($0.rarity ?? "")" }
            print("AEGIS25 draft \(intent.rawValue) \(plan.core.map(\.id)) \(names)")
        }
        #expect(hunts.count == 3)
        let stale = try #require(MayhemPlanStrip.draft(store))
        store.champSelectAdvice = draft("sona", shop)
        store.updateDraftChampion("sona")
        stale.choose(.tank)
        let swapped = try #require(MayhemPlanStrip.draft(store)?.gameplan)
        #expect(swapped.intent == .auto && swapped.champion == "Sona")
        #expect(!hunts.contains(swapped.hunt.map(\.id)))
        #expect(store.gameplan(for: draft("sona", shop, mayhem: false), intent: .auto) == nil)
    }

    @MainActor @Test func rosterAndRetinaPlans() async throws {
        let shop = try catalog()
        #expect(shop.champions.count == 173)
        let store = MayhemLiveStore()
        store.isPreview = true
        store.data.catalog = shop
        store.data.loaded = true
        let audit = getenv("AEGIS_RETINA_AUDIT") != nil
        let stress = getenv("AEGIS_ALL_INTENTS") != nil
        var knownIcons: [Int: URL] = [:]
        if let raw = getenv("AEGIS_CATALOG") {
            let url = URL(fileURLWithPath: String(cString: raw)).appendingPathComponent("kiwi_16.23.json")
            let art = try MayhemAugmentIconCatalog.decode(kiwiData: Data(contentsOf: url), patch: "16.23")
            for entry in art where MayhemHeldAugmentDetector.validIconURL(entry.url) {
                knownIcons[entry.id] = entry.url
            }
            store.data.augmentIcons = art
            store.isPreview = false
            #expect(!knownIcons.isEmpty)
        }
        var iconChecks = 0, exposed = 0
        var lengths = Set<[MayhemBuildIntent]>()
        var plans = 0, renders = 0, widest = 0, tallest = 0
        var latency: [Double] = []
        for key in shop.champions.keys.sorted() {
            await Task.yield()
            let advice = draft(key, shop)
            let options = store.intentOptions(for: key)
            for intent in (stress ? MayhemBuildIntent.allCases : options) {
                let start = ProcessInfo.processInfo.systemUptime
                let plan = try #require(store.gameplan(for: advice, intent: intent), "\(key) \(intent)")
                latency.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
                #expect(Set(plan.core.map(\.id)).count == 3, "\(key) \(intent) \(plan.core)")
                if intent == .auto, ["pyke", "zilean"].contains(key) {
                    let stat = key == "pyke" ? "FlatPhysicalDamageMod" : "FlatMagicDamageMod"
                    #expect(plan.core.allSatisfy { (shop.items[$0.id]?.stats[stat] ?? 0) > 0 })
                }
                #expect((3...4).contains(Set(plan.hunt.map(\.id)).count), "\(key) \(intent)")
                #expect(plan.hunt.allSatisfy { target in
                    guard let card = shop.augments[target.id] else { return false }
                    return priors.canHunt(card, championKey: key, slot: 1)
                        && MayhemCompAugmentFit.championWarning(card, championKey: key) == nil
                })
                plans += 1
                if !knownIcons.isEmpty {
                    #expect(plan.hunt.allSatisfy { $0.icon != nil && $0.icon == knownIcons[$0.id] })
                    iconChecks += plan.hunt.count
                }
                if options.contains(intent) { exposed += 1 }
                guard audit || lengths.insert(options).inserted else { continue }
                // Exercise every hidden intent in the same number of slots,
                // without changing the choices offered in the live client.
                let shown = options.contains(intent) ? options : Array(options.dropLast()) + [intent]
                try autoreleasepool {
                    // Validate the actual bindings above, then deliberately render
                    // the offline path so a sweep can never fetch remote assets.
                    let offline = MayhemDraftGameplan(champion: plan.champion, intent: intent, patch: nil,
                        core: plan.core, hunt: plan.hunt.map { .init(id: $0.id, name: $0.name, rarity: $0.rarity, icon: nil) })
                    let strip = MayhemPlanStrip(options: shown, selected: intent, gameplan: offline) { _ in }
                    let row = ImageRenderer(content: strip.fixedSize())
                    row.scale = 2
                    let pills = try #require(row.cgImage)
                    #expect(pills.width + 52 <= 620, "\(key) \(pills.width)")
                    let tiles = ImageRenderer(content: MayhemGameplanIcons(plan: offline))
                    tiles.scale = 2
                    let icons = try #require(tiles.cgImage)
                    #expect(icons.width <= 620 && icons.height == 52)
                    widest = max(widest, pills.width + 52, icons.width)
                    let overlay = MayhemChampSelectOverlayView(advice: advice, patch: nil, plan: strip)
                    let native = ImageRenderer(content: overlay.environment(\.displayScale, 2))
                    native.scale = 2
                    let image = try #require(native.cgImage)
                    let height = MayhemChampSelectOverlayView.preferredHeight(candidateCount: advice.candidates.count)
                    #expect(image.width == 672 && image.height <= Int(height * 2), "\(key) \(intent) \(image.height)")
                    tallest = max(tallest, image.height)
                    renders += 1
                }
            }
        }
        latency.sort()
        print("AEGIS25 draft plans=\(plans) exposed=\(exposed) iconChecks=\(iconChecks) renders=\(renders) rowPx=\(widest) panelPx=\(tallest) p50ms=\(latency[plans / 2]) p95ms=\(latency[plans * 95 / 100])")
    }

    @MainActor @Test func gameplanUsesOnlyMatchingFamilyIcons() throws {
        let store = MayhemLiveStore()
        let shop = try catalog()
        store.data.catalog = shop
        store.data.loaded = true
        let advice = draft("jinx", shop, rows: 1)
        let url = try #require(URL(string: "https://raw.communitydragon.org/16.23/game/assets/ux/cards/test.png"))
        store.data.augmentIcons = shop.augments.keys.map { .init(id: $0, url: url, sharedIconIDs: []) }
        let plan = try #require(store.gameplan(for: advice, intent: .crit))
        #expect(plan.hunt.count == 4 && plan.hunt.allSatisfy { $0.icon == url })
        store.data.catalog.patch = "16.24.1"
        store.data.revision += 1
        let other = try #require(store.gameplan(for: advice, intent: .crit))
        #expect(!other.hunt.isEmpty && other.hunt.allSatisfy { $0.icon == nil })
        let strip = MayhemPlanStrip(options: store.intentOptions(for: "jinx"), selected: .crit, gameplan: other) { _ in }
        let native = ImageRenderer(content: MayhemChampSelectOverlayView(advice: advice, patch: nil, plan: strip))
        native.scale = 2
        let image = try #require(native.cgImage)
        #expect(image.height <= Int(MayhemChampSelectOverlayView.preferredHeight(candidateCount: 1) * 2))
    }

    private actor Fetches {
        var count = 0
        func record() { count += 1 }
    }

    @MainActor @Test func augmentArtworkIsBoundedDeduplicatedAndVersioned() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 24,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let data = try #require(rep.representation(using: .png, properties: [:]))
        let requests = Fetches()
        let cache = MayhemItemIconCache(diskDirectory: dir) { _ in await requests.record(); return data }
        let url = try #require(URL(string: "https://raw.communitydragon.org/16.23/game/assets/ux/cards/test.png"))
        for bad in ["https://example.org/16.23/game/assets/ux/test.png", url.absoluteString + "?key=test",
                    url.absoluteString.replacingOccurrences(of: "16.23", with: "latest"),
                    url.absoluteString.replacingOccurrences(of: "https:", with: "http:")] {
            let result = await cache.augmentImage(url: try #require(URL(string: bad)))
            #expect(result == nil)
        }
        async let left = cache.augmentImage(url: url) != nil
        async let right = cache.augmentImage(url: url) != nil
        let pair = await (left, right)
        #expect(pair.0 && pair.1)
        #expect(await requests.count == 1)
        #expect(cache.cachedAugmentImage(url: url) != nil)
        let cold = MayhemItemIconCache(diskDirectory: dir) { _ in await requests.record(); return Data(count: 262_145) }
        #expect(await cold.augmentImage(url: url) != nil)
        #expect(await requests.count == 1)
        let next = try #require(URL(string: url.absoluteString.replacingOccurrences(of: "16.23", with: "16.24")))
        #expect(await cold.augmentImage(url: next) == nil)
        #expect(await requests.count == 2)
        #expect(cold.cachedAugmentImage(url: next) == nil)
    }
}
