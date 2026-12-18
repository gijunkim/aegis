import Foundation
import MayhemLiveCore

/// Live ARAM / ARAM Mayhem champion select snapshot read from League Client's local loopback API.
public struct MayhemChampSelectSession: Equatable, Sendable {
    public struct PoolIdentity: Equatable, Sendable {
        public let localChampionID: Int
        public let allyChampionIDs: [Int]
        public let personalCardIDs: [Int]
        public let benchChampionIDs: [Int]
        public let queueLabel: String
        public let isMayhemQueue: Bool
    }

    public let localChampionID: Int
    public let allyChampionIDs: [Int]
    public let personalCardIDs: [Int]
    public let benchChampionIDs: [Int]
    public let timeLeftSeconds: Int?
    public let queueLabel: String
    public let isMayhemQueue: Bool

    public init(localChampionID: Int, allyChampionIDs: [Int], benchChampionIDs: [Int],
         personalCardIDs: [Int] = [], timeLeftSeconds: Int?, queueLabel: String,
         isMayhemQueue: Bool = true) {
        self.localChampionID = localChampionID
        self.allyChampionIDs = allyChampionIDs
        self.personalCardIDs = personalCardIDs
        self.benchChampionIDs = benchChampionIDs
        self.timeLeftSeconds = timeLeftSeconds
        self.queueLabel = queueLabel
        self.isMayhemQueue = isMayhemQueue
    }

    /// Pool identity excludes the 1-second countdown timer so timer ticks never re-rank or reload portraits.
    public var poolIdentity: PoolIdentity {
        PoolIdentity(
            localChampionID: localChampionID,
            allyChampionIDs: allyChampionIDs,
            personalCardIDs: personalCardIDs,
            benchChampionIDs: benchChampionIDs,
            queueLabel: queueLabel,
            isMayhemQueue: isMayhemQueue
        )
    }
}

/// Pure, sub-millisecond ARAM Mayhem team-comp pick advisor.
/// Re-evaluates every available champion (your active pick, opening personal cards, and bench)
/// whenever a teammate swaps, rerolls, or grabs from the bench.
public struct MayhemChampSelectRecommendation: Equatable, Sendable {
    public struct TeamSummary: Equatable, Sendable {
        public let allyKeys: [String]
        public let allyCanonicalIDs: [String]
        public let allyNames: [String]
        public let frontlineCount: Int
        public let apCount: Double
        public let adCount: Double
        public let enchanterCount: Int
        public let squishyCount: Int
        public let needs: [String]
        public let damageSplitLabel: String
    }

    public struct Candidate: Equatable, Sendable, Identifiable {
        public var id: Int { championID }
        public let championID: Int
        public let championKey: String
        public let canonicalID: String
        public let name: String
        public let isCurrentPick: Bool
        public let tier: String
        public let winRate: Double?
        public let games: Int
        public let compDelta: Double
        public internal(set) var compositeScore: Double?
        public let fitTag: String?
        public let fitPositive: Bool
        public let reason: String
        public let swapWarning: String?
        public let priorPatch: String?
        public internal(set) var personal: MayhemPersonalHistory.Signal? = nil
        public internal(set) var comfortPoints: Double = 0
        public var heroDetail: String {
            guard let swapWarning else { return reason }
            guard let priorPatch else { return swapWarning }
            return "Prior \(priorPatch) · \(swapWarning)"
        }

        // Compare the same scores the swap threshold uses. These include fit points.
        public internal(set) var swapDelta: Double?
        public var swapDeltaLabel: String? {
            guard let swapDelta, let hundredths = Int(exactly: (swapDelta * 100).rounded()) else { return nil }
            if hundredths == 0 { return "0.0 pts" }
            return String(format: hundredths.isMultiple(of: 10) ? "%+.1f pts" : "%+.2f pts", Double(hundredths) / 100)
        }
    }

    public let queueLabel: String
    public let isMayhemQueue: Bool
    public let timeLeftSeconds: Int?
    public let teamSummary: TeamSummary
    public let candidates: [Candidate]
    public let bestPick: Candidate?
    public let currentPick: Candidate?
    public let shouldSwap: Bool
    public let headline: String
    public let winCondition: String?

    public var bestBench: Candidate? {
        guard currentPick != nil else { return nil }
        return candidates.first { !$0.isCurrentPick }
    }

    /// The single actionable candidate displayed in the hero card so portrait, tier, WR, and headline always match.
    public var featuredPick: Candidate? {
        shouldSwap ? bestPick : (currentPick ?? bestPick)
    }

    public func updatingTimeLeft(_ seconds: Int?) -> Self {
        Self(queueLabel: queueLabel, isMayhemQueue: isMayhemQueue, timeLeftSeconds: seconds,
             teamSummary: teamSummary, candidates: candidates, bestPick: bestPick,
             currentPick: currentPick, shouldSwap: shouldSwap, headline: headline, winCondition: winCondition)
    }
}

public enum MayhemChampSelectAdvisor {
    /// Evaluates your current champion + opening personal cards + shared bench against your 4 live teammates.
    public static func analyze(
        session: MayhemChampSelectSession,
        catalog: MayhemCatalog,
        championKeyByID: (Int) -> String?,
        canonicalIDForKey: (String) -> String?,
        matchStats: MayhemLocalMatchStats?,
        priors: MayhemMetaPriors = .bundled,
        blendChampionPriors: Bool = false,
        personal: MayhemPersonalHistory = .init()
    ) -> MayhemChampSelectRecommendation {
        func resolve(_ numericID: Int) -> DraftChampion? {
            guard numericID > 0, let key = championKeyByID(numericID) else { return nil }
            let champ = catalog.champions[key]
            let canonical = canonicalIDForKey(key) ?? champ?.name.replacingOccurrences(of: " ", with: "") ?? key.capitalized
            return (key, canonical, champ?.name ?? key.capitalized, champ?.tags ?? [])
        }

        let usePriors = session.isMayhemQueue && priors.matches(patch: catalog.patch)
        let carryover = usePriors && priors.isCarryover(for: catalog.patch)
        func primaryClass(_ key: String, tags: [MechanicTag]) -> String? {
            guard usePriors else { return nil }
            if let baseline = priors.championBaseline(for: key) { return baseline.primaryClass }
            guard let first = tags.first else { return nil }
            switch first {
            case .fighter, .tank, .mage, .marksman, .support, .assassin: return first.rawValue.capitalized
            default: return nil
            }
        }

        let team = Composition(session: session, catalog: catalog, resolve: resolve, primaryClass: primaryClass)
        let allies = team.allies

        // Combine your active pick, opening personal Champion Cards, and shared bench without duplicates.
        var poolIDs: [Int] = []
        let allyIDs = Set(session.allyChampionIDs)
        let opening = session.localChampionID == 0 ? session.personalCardIDs : [session.localChampionID]
        for id in opening + session.benchChampionIDs where id > 0 && !allyIDs.contains(id) && !poolIDs.contains(id) {
            poolIDs.append(id)
        }

        // Dampen comp adjustments when teammates are still unresolved.
        let compWeight: Double = allies.keys.count >= 3 ? 1.0 : (allies.keys.count == 2 ? 0.5 : 0.0)

        // Cap the measured change at the first affected count. Later counts have smaller samples.
        func classFactor(for role: String, sustained: Bool) -> (points: Double, tag: String, detail: String)? {
            let rule: (count: Int, cap: Double, tag: String, detail: String)
            switch (role, allies.classCounts[role, default: 0]) {
            case ("Marksman", 2...): rule = (2, -2.4, "3+ ADCs", "Too many Marksmen")
            case ("Mage", 2...): rule = (2, -2.2, "3+ Mages", "Too many Mages")
            case ("Tank", 1): rule = (1, -1.4, "2nd Tank", "A second tank reduces team damage")
            case ("Tank", 2...): rule = (2, -2.8, "3+ Tanks", "Heavy tank stacking hurts damage")
            case ("Assassin", 1...): rule = (1, -1.8, "2+ Assassins", "Multiple Assassins struggle in ARAM")
            case ("Fighter", 0) where allies.frontline > 0:
                rule = (0, 1.1, "+Skirmisher", "Adds durable fighter damage")
            case ("Marksman", 0) where allies.rangedCarries > 0 && sustained:
                rule = (0, 1.1, "+Marksman", "Adds sustained tower & tank DPS")
            default: return nil
            }
            let marginal = priors.marginalClassDelta(primaryClass: role, existingCount: rule.count)
            let points = rule.cap < 0 ? max(rule.cap, min(0, marginal)) : min(rule.cap, max(0, marginal))
            return points == 0 ? nil : (points, rule.tag, rule.detail)
        }

        var candidates: [MayhemChampSelectRecommendation.Candidate] = []
        for cid in poolIDs {
            guard let info = resolve(cid) else { continue }
            // Gate ARAM Mayhem champion WR strictly on confirmed Mayhem queue (KIWI / queue 2400).
            let overview = session.isMayhemQueue
                ? matchStats?.championOverview(for: info.key, catalogPatch: catalog.patch)
                : nil
            let baseline = usePriors && blendChampionPriors ? priors.championBaseline(for: info.key) : nil
            let winRate: Double?
            if let baseline, let overview {
                winRate = 0.55 * baseline.wr + 0.45 * overview.winRate
            } else {
                winRate = baseline?.wr ?? overview?.winRate
            }
            let tier = winRate.map(MayhemLocalMatchStats.championTier(for:)) ?? "—"
            // Samples may overlap. Keep the reported count tied to the primary baseline.
            let games = baseline?.games ?? overview?.games ?? 0
            let role = primaryClass(info.key, tags: info.tags)

            let front = isFrontline(key: info.key, tags: info.tags)
            let ench = isEnchanter(key: info.key)
            let dmg = draftDamage(key: info.key, tags: info.tags)

            var compDelta = 0.0
            var tagsFound: [(delta: Double, tag: String, detail: String)] = []

            if compWeight > 0 {
                let sustained = sustainedRangedDamage(key: info.key, tags: info.tags)
                var classAdjustment = role.flatMap { classFactor(for: $0, sustained: sustained) }
                if allies.frontline == 0 {
                    if front {
                        let d = 2.4 * compWeight
                        compDelta += d
                        tagsFound.append((d, "+Frontline", "Fixes 0 frontline"))
                    } else if allies.squishy >= 3 && isSquishy(key: info.key, tags: info.tags) {
                        let d = -1.6 * compWeight
                        compDelta += d
                        tagsFound.append((d, "No frontline", "Adds 4th squishy with no frontline"))
                    }
                } else if allies.frontline >= 3 && front {
                    // A tank stack and an overloaded frontline describe the same lost damage slot.
                    if role == "Tank" {
                        if (classAdjustment?.points ?? 0) > -2.6 {
                            classAdjustment = (-2.6, "4+ frontline", "Team already overloaded on frontline")
                        }
                    } else {
                        let d = -2.6 * compWeight
                        compDelta += d
                        tagsFound.append((d, "4+ frontline", "Team already overloaded on frontline"))
                    }
                }

                // Replace the generic first-marksman credit, never stack it
                // with another bonus for filling the same role.
                if allies.rangedCarries > 0, !allies.sustainedRange, allies.frontline >= 2 || allies.enchanters > 0,
                   sustained, (classAdjustment?.points ?? 0) >= 0 {
                    classAdjustment = (1.6, "+Sustained DPS", "Adds sustained damage behind your team")
                }

                if let adjustment = classAdjustment {
                    let d = adjustment.points * compWeight
                    compDelta += d
                    tagsFound.append((d, adjustment.tag, adjustment.detail))
                }

                if allies.rangedCarries == 0 {
                    if isRangedCarry(key: info.key, tags: info.tags) {
                        if allies.lowDamage >= 2 {
                            let d = 2.8 * compWeight
                            compDelta += d
                            tagsFound.append((d, "+Ranged DPS", "Gives your frontline a real ranged carry"))
                        } else if allies.frontline >= 2 {
                            let d = 1.6 * compWeight
                            compDelta += d
                            tagsFound.append((d, "+Ranged DPS", "Adds ranged damage behind your frontline"))
                        }
                    } else if allies.lowDamage >= 2 && isLowDamageUtility(key: info.key, tags: info.tags) {
                        let d = (allies.lowDamage >= 3 ? -3.2 : -1.8) * compWeight
                        compDelta += d
                        tagsFound.append((d, "Low damage", allies.lowDamage >= 3 ? "Too many tanks/supports — team lacks damage" :
                                            "Team already has 2 utility/tanks and no ranged carry"))
                    }
                    if allies.melee >= 3 && isMelee(key: info.key, tags: info.tags) {
                        let d = -1.4 * compWeight
                        compDelta += d
                        tagsFound.append((d, "4+ melee", "All-melee comp gets kited in ARAM"))
                    }
                }

                if allies.ap < 0.5 && allies.ad >= 2.0 {
                    if dmg == .ap || dmg == .hybrid {
                        let d = (dmg == .hybrid ? 1.0 : 2.0) * compWeight
                        compDelta += d
                        tagsFound.append((d, "+AP damage", dmg == .hybrid ? "Can add magic damage" : "Prevents all-AD comp"))
                    } else if dmg == .ad {
                        let d = -1.4 * compWeight
                        compDelta += d
                        tagsFound.append((d, "All-AD", "Stacks full physical damage"))
                    }
                } else if allies.ad < 0.5 && allies.ap >= 2.0 {
                    if dmg == .ad || dmg == .hybrid {
                        let d = (dmg == .hybrid ? 1.0 : 2.0) * compWeight
                        compDelta += d
                        tagsFound.append((d, "+AD damage", dmg == .hybrid ? "Can add physical damage" : "Prevents all-AP comp"))
                    } else if dmg == .ap {
                        let d = -1.4 * compWeight
                        compDelta += d
                        tagsFound.append((d, "All-AP", "Stacks full magic damage"))
                    }
                }

                if ench {
                    if allies.enchanters == 0 && (allies.sustainedRange || allies.ad >= 2.0) {
                        let d = 1.5 * compWeight
                        compDelta += d
                        tagsFound.append((d, "+Sustain", "Amplifies carries & fights"))
                    } else if allies.enchanters >= 2 {
                        let d = -2.2 * compWeight
                        compDelta += d
                        tagsFound.append((d, "3+ supports", "Too little team damage"))
                    }
                }
            }

            let primaryFactor = tagsFound.max { abs($0.delta) < abs($1.delta) }
            let fitTag: String?
            let fitPositive: Bool
            if let primaryFactor {
                fitTag = primaryFactor.tag
                fitPositive = primaryFactor.delta > 0
            } else if compWeight > 0 {
                fitTag = "Balanced"
                fitPositive = true
            } else {
                fitTag = nil
                fitPositive = true
            }

            // Never fabricate a 50.0% win rate when real champion stats are missing.
            let compositeScore: Double? = winRate.map { $0 + compDelta }
            let priorLabel = carryover && baseline != nil && primaryFactor != nil ? " (prior \(priors.patch))" : ""
            let wrText = winRate.map { String(format: "%.1f%% WR", $0) + priorLabel }
                ?? (session.isMayhemQueue ? "WR unavailable" : "Classic ARAM")
            let reason: String
            if let factor = primaryFactor { reason = "\(wrText) · \(factor.detail)" }
            else if baseline != nil && overview != nil { reason = "\(wrText) · Blended patch estimate" }
            else if baseline != nil && carryover { reason = "\(wrText) · Prior patch \(priors.patch) estimate" }
            else if winRate != nil { reason = "\(wrText) (\(games.formatted()) games)" }
            else { reason = "\(wrText) · Fits comp" }

            candidates.append(.init(
                championID: cid,
                championKey: info.key,
                canonicalID: info.canonical,
                name: info.name,
                isCurrentPick: cid == session.localChampionID,
                tier: tier,
                winRate: winRate,
                games: games,
                compDelta: compDelta,
                compositeScore: compositeScore,
                fitTag: fitTag,
                fitPositive: fitPositive,
                reason: reason,
                swapWarning: team.swapWarning(id: cid, key: info.key, tags: info.tags, front: front, damage: dmg),
                priorPatch: carryover && baseline != nil ? priors.patch : nil
            ))
        }

        if session.isMayhemQueue && !personal.games.isEmpty {
            let original = candidates
            for i in original.indices {
                let candidate = original[i]
                guard let signal = personal.signal(for: candidate.championKey) else { continue }
                candidates[i].personal = signal
                guard let score = candidate.compositeScore, let rate = candidate.winRate else { continue }
                // Decide all adjustments against the same immutable scores.
                // Protect the existing swap threshold and any material WR gap
                // even when composition would make two champions look tied.
                let peers = original.filter {
                    $0.id != candidate.id && $0.compositeScore.map { abs($0 - score) <= 0.5 } == true
                }
                guard !peers.isEmpty, peers.allSatisfy({ abs(($0.winRate ?? rate) - rate) <= 1 }),
                      !original.contains(where: { peer in
                          guard peer.isCurrentPick != candidate.isCurrentPick, let other = peer.compositeScore else { return false }
                          return abs(abs(other - score) - 1.4) <= 0.5
                      }) else { continue }
                candidates[i].compositeScore = score + signal.points
                candidates[i].comfortPoints = signal.points
            }
        }
        if let currentScore = candidates.first(where: { $0.isCurrentPick })?.compositeScore {
            for index in candidates.indices where !candidates[index].isCurrentPick {
                candidates[index].swapDelta = candidates[index].compositeScore.map { $0 - currentScore }
            }
        }

        // Strict, transitive deterministic sort: scored candidates first (by compositeScore),
        // then unscored candidates (by compDelta), breaking ties by currentPick and championID.
        candidates.sort { lhs, rhs in
            switch (lhs.compositeScore, rhs.compositeScore) {
            case let (l?, r?):
                if l != r { return l > r }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                if lhs.compDelta != rhs.compDelta { return lhs.compDelta > rhs.compDelta }
            }
            if lhs.isCurrentPick != rhs.isCurrentPick { return lhs.isCurrentPick }
            return lhs.championID < rhs.championID
        }

        let current = candidates.first { $0.isCurrentPick }
        let best = candidates.first
        let shouldSwap: Bool
        if let best, let current, !best.isCurrentPick {
            if let bestScore = best.compositeScore, let currentScore = current.compositeScore {
                shouldSwap = bestScore >= currentScore + 1.4
            } else if best.compositeScore == nil && current.compositeScore == nil {
                shouldSwap = (best.compDelta - current.compDelta) >= 2.0
            } else {
                // Never recommend swapping from/to a champion with missing WR stats on fabricated numbers.
                shouldSwap = false
            }
        } else {
            shouldSwap = false
        }

        let headline: String
        if let best, shouldSwap {
            headline = "Swap to \(best.name)"
        } else if let current {
            headline = "Keep \(current.name)"
        } else if let best {
            headline = "Pick \(best.name)"
        } else {
            headline = "Waiting for picks"
        }

        let featured = shouldSwap ? best : current ?? best
        return MayhemChampSelectRecommendation(
            queueLabel: session.queueLabel,
            isMayhemQueue: session.isMayhemQueue,
            timeLeftSeconds: session.timeLeftSeconds,
            teamSummary: team.summary,
            candidates: candidates,
            bestPick: best,
            currentPick: current,
            shouldSwap: shouldSwap,
            headline: headline,
            winCondition: featured.flatMap { winCondition(keys: allies.keys + [$0.championKey], catalog: catalog) }
        )
    }
}
