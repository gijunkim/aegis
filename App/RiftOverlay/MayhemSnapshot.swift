import AppKit
import MayhemDomainCore
import MayhemLiveCore
import MayhemSubscriptionAI
import SwiftUI

struct MayhemHuntStrip: View {
    let targets: [MayhemPivots.Target]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("HUNT NEXT").tracking(1.1)
                Rectangle().fill(synergyViolet.opacity(0.26)).frame(height: 1)
            }.font(.system(size: 9, weight: .bold)).foregroundStyle(synergyViolet)
            ForEach(0..<min(2, (targets.count + 1) / 2), id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(targets.dropFirst(row * 2).prefix(2)) { target in
                        Text(target.compactName)
                            .accessibilityLabel(target.name)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(ivoryText).lineLimit(1).minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityHint(target.reason)
                    }
                }
            }
        }
    }
}

struct MayhemReturnTimeline: View {
    let clock: MayhemFightClock
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("FIGHT CLOCK").tracking(1.1)
                Spacer()
                if let badge = clock.waveBadge { Text(badge).monospacedDigit() }
            }.font(.system(size: 11, weight: .bold)).foregroundStyle(goldAccent)
            HStack(spacing: 4) {
                ForEach(clock.timeline, id: \.second) { wave in
                    let tint = wave.us == wave.them ? goldSoft : wave.us > wave.them ? emeraldOwned : amberWarn
                    VStack(alignment: .leading, spacing: 5) {
                        Text(wave.second == 0 ? "NOW" : (wave == clock.returnStep ? "YOU +\(wave.second)s" : "+\(wave.second)s"))
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(subtleText)
                            .lineLimit(1).minimumScaleFactor(0.78)
                        Text(wave.score)
                            .font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(tint)
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Capsule().fill(tint.opacity(0.6)).frame(height: 3)
                    }
                }
            }.monospacedDigit()
            if let timers = clock.wave?.relicSeconds, !timers.isEmpty {
                HStack(spacing: 10) {
                    Label("Relics", systemImage: "cross.case.fill")
                    ForEach(timers.keys.sorted(), id: \.self) { slot in
                        Text("\(slot) · \(timers[slot] ?? 0)s")
                    }
                }.font(.system(size: 11, weight: .semibold)).foregroundStyle(emeraldOwned).monospacedDigit()
            }
            if let detail = clock.signal.detail {
                Text(detail).font(.system(size: 12, weight: .medium)).foregroundStyle(ivoryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let macro = clock.macro {
                Text(macro).font(.system(size: 14, weight: .bold)).foregroundStyle(goldSoft)
                if let guidance = clock.guidance, guidance != macro {
                    Text(guidance).font(.system(size: 12)).foregroundStyle(ivoryText.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Deterministic showcase inputs. No polling, sign-in, history or network prerequisite.
@MainActor enum MayhemSnapshot {
    static let patch = "16.24.1"
    static let itemNames = [MayhemItemID.berserkersGreaves: "Berserker's Greaves", MayhemItemID.statikkShiv: "Statikk Shiv", MayhemItemID.nashorsTooth: "Nashor's Tooth",
        MayhemItemID.rabadonsDeathcap: "Rabadon's Deathcap", MayhemItemID.duskAndDawn: "Dusk and Dawn", MayhemItemID.bladeOfTheRuinedKing: "Blade of the Ruined King",
        MayhemItemID.mortalReminder: "Mortal Reminder", MayhemItemID.guinsoosRageblade: "Guinsoo's Rageblade", MayhemItemID.rapidFirecannon: "Rapid Firecannon",
        MayhemItemID.runaansHurricane: "Runaan's Hurricane", MayhemItemID.krakenSlayer: "Kraken Slayer"]
    static let shop: [Int: (cost: Int, tags: [MechanicTag])] = [
        MayhemItemID.berserkersGreaves: (1100, [.attackSpeed, .movementSpeed]),
        MayhemItemID.statikkShiv: (3000, [.abilityPower, .attackDamage, .attackSpeed, .movementSpeed]),
        MayhemItemID.nashorsTooth: (2900, [.abilityPower, .attackSpeed, .haste]),
        MayhemItemID.rabadonsDeathcap: (3500, [.abilityPower]),
        MayhemItemID.duskAndDawn: (3100, [.abilityPower, .attackSpeed, .haste, .health]),
        MayhemItemID.bladeOfTheRuinedKing: (3200, [.attackDamage, .attackSpeed, .lifesteal]),
        MayhemItemID.mortalReminder: (3000, [.armorPenetration, .attackDamage, .criticalStrike]),
        MayhemItemID.guinsoosRageblade: (3000, [.abilityPower, .attackDamage, .attackSpeed]),
        MayhemItemID.rapidFirecannon: (2650, [.attackSpeed, .criticalStrike, .movementSpeed]),
        MayhemItemID.runaansHurricane: (2650, [.attackSpeed, .criticalStrike, .movementSpeed]),
        MayhemItemID.krakenSlayer: (3000, [.attackDamage, .attackSpeed, .movementSpeed]),
    ]
    static let draftNames = ["Jinx", "Leona", "Braum", "Ahri", "Orianna", "Teemo", "Jhin", "Ashe", "Vayne", "Kayle"]

    static var draftPlan: MayhemPlanStrip {
        .init(options: MayhemBuildIntent.availableIntents(for: "jinx", catalog: .init()), selected: .crit,
              gameplan: .init(champion: "Jinx", intent: .crit, patch: patch, core: [
                .init(id: MayhemItemID.yunTalWildarrows, name: "Yun Tal Wildarrows"), .init(id: MayhemItemID.theCollector, name: "The Collector"),
                .init(id: MayhemItemID.infinityEdge, name: "Infinity Edge")
              ], hunt: [
                .init(id: MayhemAugmentID.dualWield, name: MayhemAugmentEffect.dualWield.rawValue, rarity: "Prismatic", icon: nil),
                .init(id: MayhemAugmentID.scopierWeapons, name: MayhemAugmentEffect.scopierWeapons.rawValue, rarity: "Gold", icon: nil),
                .init(id: MayhemAugmentID.tapDancer, name: MayhemAugmentEffect.tapDancer.rawValue, rarity: "Prismatic", icon: nil),
                .init(id: MayhemAugmentID.bluntForce, name: MayhemAugmentEffect.bluntForce.rawValue, rarity: "Silver", icon: nil)
              ])) { _ in }
    }

    static func draft() -> MayhemChampSelectRecommendation {
        let keys = draftNames.map { $0.lowercased() }
        let tags: [[MechanicTag]] = [[.marksman], [.tank,.support], [.tank,.support], [.mage,.assassin],
            [.mage,.support], [.marksman,.mage], [.marksman,.mage], [.marksman,.support], [.marksman,.assassin], [.marksman,.mage]]
        let champs = keys.indices.map { MayhemChampion(key: keys[$0], name: draftNames[$0], tags: tags[$0]) }
        let catalog = MayhemCatalog(champions: Dictionary(uniqueKeysWithValues: champs.map { ($0.key, $0) }), patch: patch)
        let history = MayhemPersonalHistory(games: ["kayle", "jinx", "vayne", "ashe", "jhin"].flatMap { key in
            (0..<3).map { game in
                MayhemPersonalHistory.Game(key: key, role: "Marksman",
                    won: key == "kayle" || game < (key == "vayne" ? 1 : 2),
                    deaths: (key == "vayne" ? 12 : 6) + game, seconds: 960)
            }
        })
        return MayhemChampSelectAdvisor.analyze(session: .init(localChampionID: 1, allyChampionIDs: [2, 3, 4, 5],
            benchChampionIDs: [6, 7, 8, 9, 10], timeLeftSeconds: 24, queueLabel: "ARAM Mayhem"), catalog: catalog,
            championKeyByID: { keys[$0 - 1] }, canonicalIDForKey: { $0.capitalized }, matchStats: nil,
            blendChampionPriors: true, personal: history)
    }

    nonisolated static let readyTeam = MayhemSquadHealth(allyHPFractions: [0.97, 0.61, 0.73, 0.48],
                                             ready: [true, false, true, true], confidence: .confirmed)
    nonisolated static let depletedTeam = MayhemSquadHealth(allyHPFractions: [0.22, 0.29, 0.71, 0.18],
                                                ready: [false, true, false, false], confidence: .confirmed)
    enum Scenario { case reset, death, tactical }

    static func prepare(_ store: MayhemLiveStore, scenario: Scenario = .reset) {
        store.isPreview = true
        let roster = ["Kayle", scenario == .tactical ? "Jinx" : "Taric", "Volibear", "Malphite", "Sett", "Kassadin"]
        let allies = ["Leona", "Ashe", "Ahri", "Braum"]
        let champions = (roster + allies).map {
            MayhemChampion(key: $0.lowercased(), name: $0,
                tags: $0 == "Kayle" ? [.marksman, .mage, .attackSpeed, .onHit] : ($0 == "Jinx" ? [.marksman] : []))
        }
        let items = itemNames
        var catalog = MayhemCatalog(champions: Dictionary(uniqueKeysWithValues: champions.map { ($0.key, $0) }), patch: patch)
        for (id, name) in items {
            guard let item = shop[id] else { continue }
            catalog.items[id] = .init(id: id, name: name, effect: name, tags: item.tags, evidence: .curated,
                totalCost: item.cost, exclusiveGroup: id == MayhemItemID.berserkersGreaves ? "Boots" : nil, isMayhemShopVerified: true)
        }
        for (id, name, cost) in [(MayhemItemID.blastingWand, "Blasting Wand", 850), (MayhemItemID.recurveBow, "Recurve Bow", 700), (MayhemItemID.fiendishCodex, "Fiendish Codex", 850)] {
            catalog.items[id] = .init(id: id, name: name, totalCost: cost, isFinished: false, isMayhemShopVerified: true)
        }
        catalog.items[MayhemItemID.nashorsTooth]?.componentIDs = [MayhemItemID.recurveBow, MayhemItemID.blastingWand, MayhemItemID.fiendishCodex]
        catalog.items[MayhemItemID.duskAndDawn]?.componentIDs = [MayhemItemID.sheen, MayhemItemID.blastingWand, MayhemItemID.kindlegem, MayhemItemID.dagger]
        catalog.augments = [
            MayhemAugmentID.blueBarrier: .init(id: MayhemAugmentID.blueBarrier, name: MayhemAugmentEffect.blueBarrier.rawValue, tags: [.shielding], evidence: .source),
            MayhemAugmentID.armoredImpact: .init(id: MayhemAugmentID.armoredImpact, name: MayhemAugmentEffect.armoredImpact.rawValue, tags: [.armor], evidence: .source),
            MayhemAugmentID.masterOfDuality: .init(id: MayhemAugmentID.masterOfDuality, name: MayhemAugmentEffect.masterOfDuality.rawValue, effect: "Attacks grant AP and damaging spells grant AD.", tags: [.attack, .spell], evidence: .curated),
            MayhemAugmentID.etherealWeapon: .init(id: MayhemAugmentID.etherealWeapon, name: MayhemAugmentEffect.etherealWeapon.rawValue, effect: "Abilities apply on-hit effects once per second per target.", tags: [.onHit, .spell], evidence: .curated),
            MayhemAugmentID.scopierWeapons: .init(id: MayhemAugmentID.scopierWeapons, name: MayhemAugmentEffect.scopierWeapons.rawValue, effect: "Gain attack range.", tags: [.attack], evidence: .curated),
            MayhemAugmentID.typhoon: .init(id: MayhemAugmentID.typhoon, name: MayhemAugmentEffect.typhoon.rawValue, effect: "Attacks fire a second missile that applies on-hit effects.", tags: [.attack, .onHit], evidence: .curated)
        ]
        store.data.catalog = catalog
        store.data.loaded = true
        var sample = MayhemContext(championKey: "kayle", championName: "Kayle", gold: 3_065, level: 15, gameTime: 938,
            allies: allies.map { MayhemPlayer(championKey: $0.lowercased(), name: $0, level: 15) },
            enemies: roster.dropFirst().map { MayhemPlayer(championKey: $0.lowercased(), name: $0, level: 15,
                kills: $0 == "Volibear" ? 18 : 4) }, ownedItemIDs: [MayhemItemID.berserkersGreaves, MayhemItemID.statikkShiv], heldAugmentIDs: [MayhemAugmentID.masterOfDuality], offeredAugmentIDs: [MayhemAugmentID.etherealWeapon,MayhemAugmentID.scopierWeapons,MayhemAugmentID.typhoon],
            heldSelectionConfirmed: true)
        for index in sample.enemies.indices {
            sample.enemies[index].isDead = scenario == .death ? index == 3 : (index == 2 || index == 3)
        }
        if scenario == .death { sample.gold = 1550 }
        if scenario == .tactical {
            sample.ownedItemIDs.append(MayhemItemID.recurveBow)
            sample.gold = 1465
            sample.enemies[0].items = [MayhemItemID.krakenSlayer, MayhemItemID.rapidFirecannon, MayhemItemID.runaansHurricane]
            sample.enemies[0].kills = 11
            sample.enemies[0].deaths = 3
        }
        if scenario != .reset {
            sample.buildIntent = .onHit
            sample.enemies[2].augments = [MayhemAugmentID.armoredImpact]
            sample.enemies[4].augments = [MayhemAugmentID.blueBarrier]
            for i in 0...2 { sample.enemies[i].summonerSpells = ["Flash", "Mark"] }
            sample.enemies[4].keystone = "Electrocute"
            sample.momentum = .init(hotEnemyChampionKey: "kassadin", hotEnemyRecentKills: 3,
                lastAceTeam: scenario == .death ? "enemy" : nil, secondsSinceLastAce: scenario == .death ? 6 : nil,
                recentTeamKillDelta: -3)
            sample.liveStats = .init(abilityHaste: 35, abilityPower: 180, armor: 91, attackDamage: 115,
                attackSpeed: 1.84, critChance: 0.25, critDamage: 2, magicResist: 46, maxHealth: 2240)
        }
        store.observeTactics(sample, clock: nil, crit: nil)
        sample.gameTime += 1
        sample.enemies[4].level = 16
        let bridge = MayhemBridgeState(firstWaveSpawnTime: 45, enemyTurretsDown: 2, allyTurretsDown: 1, momentum: sample.momentum)
        let wave = MayhemWaveClock(gameTime: sample.gameTime, firstWaveSpawnTime: bridge.firstWaveSpawnTime, mode: .kiwi)
        let clock = scenario == .death
            ? MayhemFightClock.project(selfTimer: 14, team: [8, 14, 20, 24, 31], enemies: [12], wave: wave)
            : MayhemFightClock.project(selfTimer: 0, team: [], enemies: scenario == .tactical ? [14, 22] : [7, 14], wave: wave,
                healthFraction: scenario == .tactical ? 0.87 : nil, squad: scenario == .tactical ? Self.readyTeam : nil)
        store.observeTactics(sample, clock: clock, crit: sample.liveStats?.critChance, bridge: bridge)
        let path = [MayhemItemID.nashorsTooth, MayhemItemID.guinsoosRageblade, MayhemItemID.rabadonsDeathcap, MayhemItemID.bladeOfTheRuinedKing]
        let diff = MayhemPivots.Diff.compare(path, [MayhemItemID.duskAndDawn, MayhemItemID.nashorsTooth, MayhemItemID.rabadonsDeathcap, MayhemItemID.bladeOfTheRuinedKing], catalog: catalog, owned: sample.ownedItemIDs)
        let targets: [MayhemPivots.Target] = [
            .init(id: MayhemAugmentID.mysticPunch, name: MayhemAugmentEffect.mysticPunch.rawValue, reason: "On-hit cooldowns"),
            .init(id: MayhemAugmentID.jeweledGauntlet, name: MayhemAugmentEffect.jeweledGauntlet.rawValue, reason: "Spell crit"),
            .init(id: MayhemAugmentID.vulnerability, name: MayhemAugmentEffect.vulnerability.rawValue, reason: "Item crit"),
            .init(id: MayhemAugmentID.dualWield, name: MayhemAugmentEffect.dualWield.rawValue, reason: "On-hit delivery")
        ]
        let tip = scenario == .death
            ? SubscriptionLiveTip(category: .reset, urgency: .alert, headline: "Kassadin has Blue Barrier",
                tip: "Buy Wand and Recurve. Clear behind Leona and wait out Kassadin’s shield.",
                focus: "Hold R for the second blink")
            : SubscriptionLiveTip(category: .reset, urgency: .action, headline: "Cut the wave before you shop",
            tip: "Let Leona cover the gate. Sweep the spawn with Q and reset for Nashor’s.",
            focus: "Save R for Kassadin’s blink")
        store.setTacticalPreview(sample, future: path, pivots: .init(diffs: diff.map { [MayhemAugmentID.etherealWeapon: $0] } ?? [:], hunt: targets),
                                 tip: scenario == .tactical ? nil : tip)
    }
}

struct MayhemTacticalCanvas: View {
    @ObservedObject var store: MayhemLiveStore
    private struct Card: Identifiable {
        let id: Int
        let name: String
        let symbol: String
        let rarity: String
        let text: String
    }
    private let cards = [
        Card(id: MayhemAugmentID.etherealWeapon, name: MayhemAugmentEffect.etherealWeapon.rawValue, symbol: "wand.and.stars", rarity: "Gold", text: "Apply on-hit effects with damaging abilities."),
        Card(id: MayhemAugmentID.scopierWeapons, name: MayhemAugmentEffect.scopierWeapons.rawValue, symbol: "scope", rarity: "Gold", text: "Extend your attack range to hit from a safer position."),
        Card(id: MayhemAugmentID.typhoon, name: MayhemAugmentEffect.typhoon.rawValue, symbol: "wind", rarity: "Silver", text: "Fire an extra bolt at a nearby enemy on attack.")
    ]

    var body: some View {
        let ratings = store.aegisRatings
        let decision = store.cachedOfferSnapshot.reroll
        VStack(spacing: 26) {
            HStack(alignment: .center, spacing: 48) {
                CompactAdvice(store: store, interactive: true)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(goldAccent.opacity(0.42)))
                VStack(alignment: .leading, spacing: 14) {
                    Text("AEGIS    /    IN-GAME HUD").tracking(1.9).foregroundStyle(goldAccent)
                        .font(.system(size: 11, weight: .bold))
                    Text("Select an augment").font(.system(size: 28, weight: .bold)).lineLimit(1).minimumScaleFactor(0.88)
                    HStack(spacing: 10) {
                        MayhemCachedChampionIcon(canonicalID: "Kayle", name: "Kayle", patch: MayhemSnapshot.patch, size: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Kayle  ·  Lv 15").font(.system(size: 15, weight: .semibold))
                            Text("Holding Master of Duality").foregroundStyle(synergyViolet)
                        }
                    }
                    Label(store.teamWarnings.joined(separator: "  /  "), systemImage: "scope")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(amberWarn)
                    Text((store.teamSignals + ["Hold R for the dive"]).joined(separator: "  ·  "))
                        .font(.callout).foregroundStyle(subtleText)
                }
                Spacer(minLength: 0)
                if let clock = store.fightClock {
                    MayhemReturnTimeline(clock: clock).frame(width: 270)
                }
            }
            Rectangle().fill(goldAccent.opacity(0.29)).frame(height: 1)
            HStack(alignment: .bottom, spacing: 26) {
                ForEach(cards) { card in
                    column(card, rating: ratings[card.id], cue: decision.cue(for: card.id))
                }
            }
        }
        .frame(width: 1030)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(ivoryText)
        .background(RadialGradient(colors: [Color(red: 0.15, green: 0.13, blue: 0.16), obsidianBg],
                                   center: .topLeading, startRadius: 0, endRadius: 820))
    }

    private func column(_ card: Card, rating: MayhemAegisRating?, cue: String?) -> some View {
        let tint = card.rarity == "Prismatic" ? synergyViolet : card.rarity == "Gold" ? goldSoft : ivoryText
        let strip = store.cachedOfferSnapshot.recommendations[card.id]
        return VStack(spacing: 14) {
            MayhemAugmentBadge(name: card.name, presentation: store.augmentPresentations[card.id] ?? .waiting, aegisRating: rating, decisionCue: cue,
                pivot: store.pivots.diffs[card.id]?.itemLabel(intent: store.buildIntent), recommendation: strip,
                heldPartner: store.cachedOfferSnapshot.heldPartners[card.id], patch: MayhemSnapshot.patch)
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            VStack(spacing: 12) {
                Image(systemName: card.symbol).font(.system(size: 33, weight: .medium))
                    .frame(width: 74, height: 74).foregroundStyle(tint)
                    .background(tint.opacity(0.08), in: Circle())
                    .overlay(Circle().strokeBorder(tint.opacity(0.3)))
                Text(card.rarity.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(tint)
                Text(card.name).font(.system(size: 21, weight: .semibold))
                Text(card.text).font(.system(size: 14)).foregroundStyle(ivoryText.opacity(0.7))
                    .multilineTextAlignment(.center).frame(width: 252, height: 38)
            }
            .frame(width: 326, height: 234)
            .background(LinearGradient(colors: [tint.opacity(0.12), .white.opacity(0.02)],
                 startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(tint.opacity(0.3)))
        }
    }
}

struct MayhemFightClockCanvas: View {
    // The observed 8:25 wave puts the next two spawns at 8:50 and 9:15.
    static func scenario(_ time: Double, defending: Bool = false) -> MayhemFightClock? {
        let wave = MayhemWaveClock(gameTime: time, firstWaveSpawnTime: 505 - 18 * 25, mode: .kiwi)
        return .project(selfTimer: 0, team: defending ? [4.1, 9.6] : [], enemies: defending ? [] : [12.0, 21.0].map { $0 - (time - 548) }.filter { $0 > 0 },
                        wave: wave, bridge: .init(enemyTurretsDown: 2, enemyInhibDown: !defending, allyInhibDown: defending), gold: 2300,
                        healthFraction: defending ? 0.53 : 0.79,
                        squad: defending ? .init(allyHPFractions: [0.27, 0.62], ready: [false, true], confidence: .confirmed) : MayhemSnapshot.readyTeam)
    }
    private let examples: [(MayhemFightClock?, String, String)] = [
        (Self.scenario(548), "9:08  ·  Ease off", "Hold your clear for seven seconds. Leave room to exit before the first defender returns."),
        (Self.scenario(556), "9:16  ·  Sweep the spawn", "Catch the last minion by 9:19. Their next wave spawns at 9:40."),
        (Self.scenario(548, defending: true), "9:08  ·  Defend", "Down two allies, give up space. Save ranged damage for their wave.")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("AEGIS    /    LIVE TACTICS").font(.system(size: 11, weight: .bold)).tracking(2).foregroundStyle(goldAccent)
            Text("Fight Clock   /   Wave at 9:15").font(.system(size: 36, weight: .bold))
            Text("HOLD 7s → CUT WAVE & RESET · DENIES ~\(MayhemWaveClock(gameTime: 548).waveDenialSeconds)s").font(.system(size: 19)).foregroundStyle(ivoryText.opacity(0.72))
            HStack(spacing: 22) {
                ForEach(examples.indices, id: \.self) { index in
                    if let clock = examples[index].0 {
                        VStack(alignment: .leading, spacing: 13) {
                            MayhemClockStrip(clock: clock)
                            MayhemReturnTimeline(clock: clock).frame(height: 139, alignment: .top)
                            Divider()
                            Text(examples[index].1).font(.system(size: 20, weight: .semibold))
                            Text(examples[index].2).font(.system(size: 14)).foregroundStyle(ivoryText.opacity(0.78))
                                .lineSpacing(3).frame(height: 62, alignment: .top)
                        }
                        .padding(20).frame(width: 328, height: 358, alignment: .topLeading)
                        .background(surfaceCard, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(goldAccent.opacity(0.22)))
                    }
                }
            }
            Text("Sample wave observed at 8:25. Push denial assumes a full clear and about 21s of travel to the turret.")
                .font(.callout).foregroundStyle(subtleText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(ivoryText).background(obsidianBg)
    }
}

struct MayhemReturnCanvas: View {
    static func scenario(_ index: Int) -> MayhemFightClock? {
        let wave = MayhemWaveClock(gameTime: 828, firstWaveSpawnTime: 45, mode: .kiwi)
        return .project(selfTimer: 7.1, team: [7.1, 15.4, 20],
                        enemies: index == 1 ? [13.0, 18.0] : [9.8, 18],
                        wave: wave, bridge: .init(allyInhibDown: index == 2), gold: 1950)
    }
    private let examples = [
        ("A brief tie", "An enemy respawns one second after you. Wait for your fifth player before committing."),
        ("A longer window", "Both sides have three alive when you return. Check vision at the exit before following your tank."),
        ("Base under threat", "Your inhibitor is down. Use the shop window, then clear the super minions before you leave.")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("AEGIS    /    DEATH SCREEN").font(.system(size: 11, weight: .bold)).tracking(2).foregroundStyle(goldAccent)
            Text("Fight Clock   /   When to take the gate").font(.system(size: 34, weight: .bold))
            HStack(spacing: 22) {
                ForEach(examples.indices, id: \.self) { index in
                    if let clock = Self.scenario(index) {
                        VStack(alignment: .leading, spacing: 14) {
                            MayhemClockStrip(clock: clock)
                            MayhemReturnTimeline(clock: clock).frame(height: 152, alignment: .top)
                            Divider()
                            Text(examples[index].0).font(.system(size: 19, weight: .semibold))
                            Text(examples[index].1).font(.system(size: 14)).foregroundStyle(ivoryText.opacity(0.78))
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(20).frame(width: 328, height: 390, alignment: .topLeading)
                        .background(surfaceCard, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(goldAccent.opacity(0.22)))
                    }
                }
            }
            Text("Counts show players alive at each return. Travel time and positions are unknown.")
                .font(.callout).foregroundStyle(subtleText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(ivoryText).background(obsidianBg)
    }
}

struct MayhemBuyBanner: View {
    let buy: MayhemBuyPoint?
    var fallback = "Waiting for a route"
    var shopping = false
    var resetWindow = false
    var intent: MayhemBuildIntent = .auto
    var tag: (text: String, color: Color)?

    var heading: String {
        guard let buy else { return "BUILD" }
        if shopping && buy.state == .ready { return "BUY NOW" }
        if !resetWindow && buy.state == .ready { return "CAN AFFORD" }
        if shopping && buy.state == .hold { return "NEXT CORE" }
        return buy.title
    }

    var body: some View {
        let tint = buy?.gap == 0 ? emeraldOwned : buy?.state == .hold ? amberWarn : goldAccent
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: buy?.gap == 0 ? "checkmark.diamond.fill" : "diamond")
                Text(heading).tracking(1.0)
                if intent != .auto {
                    Text(intent.title.uppercased()).tracking(0.35).foregroundStyle(goldSoft)
                        .padding(.horizontal, 5).background(goldAccent.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 2)
                if let tag { Text(tag.text).foregroundStyle(tag.color) }
            }.font(.system(size: 9.5, weight: .bold)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(buy?.detail ?? fallback)
                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.74)
                .foregroundStyle(buy?.gap == 0 ? emeraldOwned : .white)
        }.frame(height: 30)
    }
}

struct MayhemMaestroCanvas: View {
    private let names = [MayhemAugmentEffect.goliath.rawValue, MayhemAugmentEffect.tankEngine.rawValue, MayhemAugmentEffect.heavyHitter.rawValue, MayhemAugmentEffect.steelYourHeart.rawValue]
    private let row = [MayhemAugmentID.goliath, MayhemAugmentID.tankEngine, MayhemAugmentID.heavyHitter, MayhemAugmentID.steelYourHeart]
    private let rarities = [MayhemAugmentID.goliath: "Prismatic", MayhemAugmentID.tankEngine: "Gold", MayhemAugmentID.heavyHitter: "Silver", MayhemAugmentID.steelYourHeart: "Gold"]

    private func breakpoint(gold: Int, full: Bool) -> some View {
        let gear = [MayhemItemID.berserkersGreaves, MayhemItemID.nashorsTooth, MayhemItemID.rabadonsDeathcap, MayhemItemID.duskAndDawn, MayhemItemID.guinsoosRageblade, MayhemItemID.bladeOfTheRuinedKing]
        var catalog = MayhemCatalog(champions: ["kayle": .init(key: "kayle", name: "Kayle", tags: [.mage, .marksman])])
        for id in gear {
            catalog.items[id] = .init(id: id, name: MayhemSnapshot.itemNames[id] ?? "", totalCost: MayhemSnapshot.shop[id]?.cost ?? 0,
                                      exclusiveGroup: id == MayhemItemID.berserkersGreaves ? "Boots" : nil)
        }
        catalog.items[MayhemItemID.blastingWand] = .init(id: MayhemItemID.blastingWand, name: "Blasting Wand", totalCost: 850, isFinished: false)
        catalog.items[MayhemItemID.nashorsTooth]?.componentIDs = [MayhemItemID.blastingWand]
        let sample = MayhemContext(championKey: "kayle", championName: "Kayle", gold: Double(gold), level: full ? 18 : 9,
                                   ownedItemIDs: full ? gear : [MayhemItemID.blastingWand])
        let point = MayhemBuyPoint.make(context: sample, future: full ? [] : [MayhemItemID.nashorsTooth,MayhemItemID.berserkersGreaves], catalog: catalog)
        return VStack(alignment: .leading, spacing: 13) {
            Text("\(gold)g on hand").font(.system(size: 13, weight: .medium)).foregroundStyle(subtleText)
            MayhemBuyBanner(buy: point)
        }.padding(12).frame(width: 248).background(surfaceCard, in: RoundedRectangle(cornerRadius: 12))
    }

    var body: some View {
        let inputs = zip(row, [66,68,61,58]).map { id, score in
            (id, MayhemAegisRating.preview(score: score))
        }
        let ratings = MayhemMixedTier.calibrate(Dictionary(uniqueKeysWithValues: inputs), offered: row, rarities: rarities)
        let winner = row.max { (ratings[$0]?.score ?? 0) < (ratings[$1]?.score ?? 0) }
        let shop = MayhemCatalog(items: [MayhemItemID.overlordsBloodmail: .init(id: MayhemItemID.overlordsBloodmail, name: "Overlord's Bloodmail", isMayhemShopVerified: true)])
        let change = MayhemPivots.Diff.compare([MayhemItemID.heartsteel, MayhemItemID.spiritVisage, MayhemItemID.thornmail], [MayhemItemID.heartsteel, MayhemItemID.overlordsBloodmail, MayhemItemID.thornmail], catalog: shop)
        return VStack(alignment: .leading, spacing: 24) {
            Text("AEGIS    /    SAMPLE DECISIONS").tracking(2).font(.system(size: 11, weight: .bold)).foregroundStyle(goldAccent)
            HStack {
                Text("Maestro Jhin").font(.system(size: 32, weight: .bold))
                Spacer()
                Label("4 of 4 ranked", systemImage: "checkmark.circle.fill").foregroundStyle(emeraldOwned)
            }
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(row.indices, id: \.self) { index in
                    let id = row[index]
                    let selected = id == winner
                    let card = MayhemAugmentPresentation(source: "Aegis", label: "", detail: "", suggested: selected)
                    VStack(spacing: 12) {
                        MayhemAugmentBadge(name: names[index], presentation: card, aegisRating: ratings[id],
                            pivot: selected ? change?.label : nil)
                        VStack(spacing: 7) {
                            Text(names[index]).font(.system(size: 18, weight: .semibold))
                            Text("\(rarities[id] ?? "")  ·  \(ratings[id]?.score ?? 0) pts")
                                .font(.system(size: 13, weight: .medium)).foregroundStyle(goldSoft)
                        }.frame(width: 248, height: 78)
                            .background(selected ? goldAccent.opacity(0.14) : surfaceCard, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            Rectangle().fill(goldAccent.opacity(0.28)).frame(height: 1)
            Text("Kayle · Buy breakpoints").font(.system(size: 24, weight: .semibold))
            HStack(spacing: 12) {
                breakpoint(gold: 2130, full: false)
                breakpoint(gold: 3250, full: false)
                breakpoint(gold: 500, full: true)
                breakpoint(gold: 750, full: true)
            }
            Text("First two examples include 850g of component credit. The last two show six completed slots.")
                .foregroundStyle(subtleText)
        }
        .frame(width: 1028).frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(ivoryText).background(obsidianBg)
    }
}

extension MayhemSnapshot {
    /// Frozen examples from the catalog audit. The live plan continues to
    /// use the current lock, intent, catalog and opening recommendations.
    static var bearPlans: [MayhemDraftGameplan] {
        func plan(_ intent: MayhemBuildIntent, _ items: [(Int, String)],
                  _ chase: [(Int, String, String)]) -> MayhemDraftGameplan {
            .init(champion: "Volibear", intent: intent, patch: patch,
                  core: items.map { .init(id: $0.0, name: $0.1) },
                  hunt: chase.map { .init(id: $0.0, name: $0.1, rarity: $0.2, icon: nil) })
        }
        return [
            plan(.tank, [(MayhemItemID.heartsteel, "Heartsteel"), (MayhemItemID.unendingDespair, "Unending Despair"), (MayhemItemID.spiritVisage, "Spirit Visage")],
                 [(MayhemAugmentID.steelYourHeart, MayhemAugmentEffect.steelYourHeart.rawValue, "Gold"), (MayhemAugmentID.titansResolve, MayhemAugmentEffect.titansResolve.rawValue, "Prismatic"),
                  (MayhemAugmentID.tankEngine, MayhemAugmentEffect.tankEngine.rawValue, "Gold"), (MayhemAugmentID.backToBasics, MayhemAugmentEffect.backToBasics.rawValue, "Prismatic")]),
            plan(.bruiser, [(MayhemItemID.trinityForce, "Trinity Force"), (MayhemItemID.sunderedSky, "Sundered Sky"), (MayhemItemID.blackCleaver, "Black Cleaver")],
                 [(MayhemAugmentID.backToBasics, MayhemAugmentEffect.backToBasics.rawValue, "Prismatic"), (MayhemAugmentID.heavyHitter, MayhemAugmentEffect.heavyHitter.rawValue, "Silver"),
                  (MayhemAugmentID.bladeWaltz, MayhemAugmentEffect.bladeWaltz.rawValue, "Prismatic"), (MayhemAugmentID.goredrink, MayhemAugmentEffect.goredrink.rawValue, "Silver")]),
            plan(.onHit, [(MayhemItemID.nashorsTooth, "Nashor's Tooth"), (MayhemItemID.riftmaker, "Riftmaker"), (MayhemItemID.guinsoosRageblade, "Guinsoo's Rageblade")],
                 [(MayhemAugmentID.bees, MayhemAugmentEffect.bees.rawValue, "Gold"), (MayhemAugmentID.typhoon, MayhemAugmentEffect.typhoon.rawValue, "Silver"),
                  (MayhemAugmentID.etherealWeapon, MayhemAugmentEffect.etherealWeapon.rawValue, "Gold"), (MayhemAugmentID.dualWield, MayhemAugmentEffect.dualWield.rawValue, "Prismatic")])
        ]
    }
}

struct MayhemPlanCanvas: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("AEGIS    /    CHAMP SELECT").font(.system(size: 11, weight: .bold)).tracking(2).foregroundStyle(goldAccent)
            HStack(spacing: 16) {
                MayhemCachedChampionIcon(canonicalID: "Volibear", name: "Volibear", patch: MayhemSnapshot.patch, size: 56, cornerRadius: 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Volibear   /   Pick a plan").font(.system(size: 32, weight: .bold))
                    Text("Choosing a role changes the first three buys and the augments worth chasing.")
                        .font(.system(size: 15)).foregroundStyle(ivoryText.opacity(0.76))
                }
            }
            HStack(spacing: 18) {
                ForEach(MayhemSnapshot.bearPlans, id: \.intent) { plan in
                    VStack(alignment: .leading, spacing: 10) {
                        MayhemPlanStrip(options: [.auto, .tank, .bruiser, .onHit], selected: plan.intent,
                                        gameplan: plan, choose: { _ in })
                        MayhemGameplanIcons(plan: plan)
                        Divider().padding(.vertical, 4)
                        Text("CORE ITEMS").foregroundStyle(goldSoft).tracking(1.2)
                            .font(.system(size: 10, weight: .bold))
                        ForEach(plan.core) { item in
                            HStack(spacing: 10) {
                                MayhemCachedItemIcon(id: item.id, name: item.name, patch: plan.patch, size: 23)
                                Text(item.name).font(.system(size: 14, weight: .medium))
                            }
                        }
                        Text("HUNT").foregroundStyle(synergyViolet).tracking(1.2)
                            .font(.system(size: 10, weight: .bold)).padding(.top, 6)
                        ForEach(plan.hunt) { card in
                            HStack(spacing: 10) {
                                MayhemCachedAugmentIcon(name: card.name, rarity: card.rarity, url: nil, size: 23)
                                Text(card.name).font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text(card.rarity ?? "").font(.system(size: 11)).foregroundStyle(subtleText)
                            }
                        }
                    }
                    .padding(18).frame(width: 336, height: 402, alignment: .topLeading)
                    .background(surfaceCard, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(goldAccent.opacity(0.2)))
                }
            }
            Text("Offline preview uses rarity-colored emblems. In Champ Select, hover over the icons to see their names.")
                .font(.callout).foregroundStyle(subtleText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(ivoryText).background(obsidianBg)
    }
}

struct MayhemSquadCanvas: View {
    @ObservedObject var store: MayhemLiveStore
    private let roles: [(String, MayhemBuildIntent)] = [("Kayle", .onHit), ("Volibear", .tank), ("Sona", .enchanter)]
    private let examples = ["Even counts, healthy team", "A weak frontline", "A safe time to shop",
                            "Two-player advantage", "Ready to engage", "Follow the wave"]

    private func priorities(_ i: Int) -> MayhemTargetPriority.Selection? {
        guard var context = store.context else { return nil }
        context.buildIntent = roles[i].1
        context.championName = roles[i].0
        context.championKey = roles[i].0.lowercased()
        return MayhemTargetPriority.rank(context: context, catalog: store.data.catalog)
    }

    static func example(_ index: Int) -> MayhemFightClock? {
        let wave = MayhemWaveClock(gameTime: 537, firstWaveSpawnTime: 55, mode: .kiwi)
        let partial = MayhemSquadHealth(allyHPFractions: [0.91, 0.85, 0.48, 0.77],
                                        ready: [false, false, true, false], confidence: .confirmed)
        let enemyLow = MayhemEnemyBarSummary(visibleEnemyBars: 3, lowHealthEnemies: 2, averageEnemyHP: 0.38, confidence: .confirmed)
        let enemyFull = MayhemEnemyBarSummary(visibleEnemyBars: 3, lowHealthEnemies: 0, averageEnemyHP: 0.81, confidence: .confirmed)
        let timers: [Double] = index == 5 ? [14, 17, 21, 24, 25] : (index >= 3 ? [14, 21] : [])
        let squad = index == 1 ? MayhemSnapshot.depletedTeam : index == 3 ? partial : MayhemSnapshot.readyTeam
        return .project(selfTimer: 0, team: [], enemies: timers, wave: wave,
                        bridge: .init(enemyInhibDown: index == 5), gold: index == 2 ? 1570 : 760,
                        healthFraction: index == 2 ? 0.32 : 0.81, squad: squad,
                        enemyBars: index == 0 ? enemyLow : index == 5 ? nil : enemyFull)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            Text("AEGIS    /    LIVE TACTICS").font(.system(size: 11, weight: .bold)).tracking(2).foregroundStyle(goldAccent)
            Text("Who to watch, when to fight").font(.system(size: 34, weight: .bold))
            HStack(spacing: 18) {
                ForEach(roles.indices, id: \.self) { i in
                    if let selection = priorities(i) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("\(roles[i].0)  ·  \(roles[i].1.title)").font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(goldSoft)
                            MayhemFocusStrip(selection: selection, patch: MayhemSnapshot.patch) { $0.name }
                        }
                        .padding(16).frame(width: 336, alignment: .leading)
                        .background(surfaceCard, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(goldAccent.opacity(0.2)))
                    }
                }
            }
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 18) {
                    ForEach(0..<3, id: \.self) { column in
                        let i = row * 3 + column
                        if let clock = Self.example(i) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(examples[i]).font(.system(size: 15, weight: .semibold))
                                MayhemClockStrip(clock: clock)
                                Text(clock.signal.detail ?? clock.guidance ?? clock.caption)
                                    .font(.system(size: 13)).lineSpacing(2).foregroundStyle(ivoryText.opacity(0.78))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(16).frame(width: 336, height: 180, alignment: .topLeading)
                            .background(surfaceCard, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(goldAccent.opacity(0.2)))
                        }
                    }
                }
            }
            HStack(spacing: 24) {
                Label("Ally fill shows health", systemImage: "heart.fill").foregroundStyle(emeraldOwned)
                Label("Green dot means ultimate ready", systemImage: "circle.fill").foregroundStyle(Color(red: 0.62, green: 1, blue: 0.26))
                Label("Hollow pip means down", systemImage: "square").foregroundStyle(subtleText)
            }.font(.system(size: 12, weight: .medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(ivoryText).background(obsidianBg)
    }
}

/// Show the actual 246 pt combat layout, after the opening click window.
@MainActor struct MayhemCombatCanvas: View {
    let stages: [MayhemLiveStore]
    private let headers = ["Three opponents alive", "Jinx goes down", "The last two fall"]
    private let labels = ["FOCUS + WATCH", "NEXT PRIORITY", "ALL DOWN"]

    static func samples() -> [MayhemLiveStore] {
        let times: [[Double]] = [[18, 24], [16, 22, 29], [13, 19, 26, 27, 30]]
        return times.indices.map { index in
            let store = MayhemLiveStore()
            MayhemSnapshot.prepare(store, scenario: .tactical)
            guard var sample = store.context else { return store }
            sample.gameTime += [0.0, 2.0, 5.0][index]
            if index > 0 { sample.enemies[0].isDead = true }
            if index == 2 {
                for i in sample.enemies.indices { sample.enemies[i].isDead = true }
            }
            store.context = sample
            let bridge = MayhemBridgeState(firstWaveSpawnTime: 45, enemyTurretsDown: 2, enemyInhibDown: true)
            let wave = MayhemWaveClock(gameTime: sample.gameTime, firstWaveSpawnTime: 45, mode: .kiwi)
            let clock = MayhemFightClock.project(selfTimer: 0, team: [], enemies: times[index], wave: wave,
                                                healthFraction: 0.84, squad: MayhemSnapshot.readyTeam)
            store.observeTactics(sample, clock: clock, crit: nil, bridge: bridge)
            return store
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("AEGIS    /    COMBAT HUD").font(.system(size: 11, weight: .bold)).tracking(2).foregroundStyle(goldAccent)
            Text("Focus follows the fight").font(.system(size: 34, weight: .bold))
            HStack(alignment: .top, spacing: 44) {
                ForEach(stages.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(labels[i]).font(.system(size: 10, weight: .bold)).tracking(1.3).foregroundStyle(goldSoft)
                        Text(headers[i]).font(.system(size: 17, weight: .semibold))
                        CompactAdvice(store: stages[i])
                    }
                }
            }
            Text("Combat panels pass clicks through to the game. Use ⌥⌘B to cycle the build plan.")
                .font(.callout).foregroundStyle(subtleText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(ivoryText).background(obsidianBg)
    }
}
