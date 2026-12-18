import Foundation
import MayhemLiveCore

/// Resolve offered-card verdicts without depending on a view or a network session.
public struct MayhemAugmentPresentation: Equatable, Sendable {
    public init(source: String, label: String, detail: String, suggested: Bool = false) {
        self.source = source
        self.label = label
        self.detail = detail
        self.suggested = suggested
    }

    public let source: String
    public let label: String
    public let detail: String
    public var suggested = false
    public static let waiting = Self(source: "Local", label: "Reading card", detail: "Waiting for the card data.")

    public static func localCard(_ entry: MayhemAugmentAdvice) -> Self {
        guard entry.eligible else {
            return Self(source: "Local", label: "Verify offer", detail: entry.reasons.first { !$0.hasPrefix("Effect:") } ?? "Waiting for a stable reading.")
        }
        if entry.fitLabel == "Mechanics unavailable" {
            return Self(source: "Local", label: "No effect data", detail: "Check the in-game tooltip for this card.")
        }
        if let reason = entry.reasons.first(where: { !$0.hasPrefix("Effect:") }) {
            let label = entry.fitLabel == "Needs review" ? "Conditional" : entry.fitLabel
            let detail = reason.replacingOccurrences(of: "Your the assigned spell", with: "Your assigned spell")
                .replacingOccurrences(of: "your the assigned spell", with: "your assigned spell")
                .replacingOccurrences(of: " .", with: ".")
            return Self(source: "Local", label: label, detail: detail)
        }
        if let line = entry.reasons.first(where: { $0.hasPrefix("Effect: ") }) {
            let effect = String(line.dropFirst("Effect: ".count))
                .replacingOccurrences(of: #"(?:[Yy]our )?\[unknown selected ability\]"#, with: "the assigned ability", options: .regularExpression)
                .replacingOccurrences(of: #"\[unknown[^\]]*\]"#, with: "?", options: .regularExpression)
                .replacingOccurrences(of: " .", with: ".")
            if !effect.isEmpty && effect != "?" {
                return Self(source: "Local", label: entry.isLocallyAssessed ? entry.fitLabel : "Effect only", detail: effect)
            }
        }
        return Self(source: "Local", label: "No effect data", detail: "Check the in-game tooltip for this card.")
    }

    public static func make(offeredIDs: [Int], advice: [MayhemAugmentAdvice], review: MayhemCoachReview?,
                     aiComparisonIncomplete: Bool = false, championGrades: [Int: String] = [:],
                     championName: String? = nil, championPicks: [Int: Int] = [:],
                     championRarities: [Int: String] = [:], publisherOverallGrades: [Int: String] = [:],
                     pairingOverallGrades: [Int: String] = [:],
                     mayhemChampionGrades: [Int: String] = [:],
                     championMayhemDeltas: [Int: (games: Int, delta: Double)] = [:],
                     championWinRates: [Int: (games: Int, winRate: Double)] = [:],
                     heldPairPartners: [Int: String] = [:],
                     freshCompleteRead: Bool = true) -> [Int: Self] {
        let offered = Set(offeredIDs)
        let rows = advice.filter { offered.contains($0.id) }
        var cards = Dictionary(uniqueKeysWithValues: offered.map { ($0, Self.waiting) })
        for row in rows { cards[row.id] = localCard(row) }
        let validOffer = (3...4).contains(offeredIDs.count) && offered.count == offeredIDs.count && rows.count == offeredIDs.count &&
            Set(rows.map(\.id)) == offered && rows.allSatisfy(\.eligible)

        let entries = review?.alternatives ?? []
        let complete = (3...4).contains(offeredIDs.count) && entries.count == offeredIDs.count &&
            Set(entries.map(\.choiceID)) == Set(offeredIDs.map(String.init))
        let preferred = entries.filter { $0.assessment == .preferred }
        let aiWinner = validOffer && freshCompleteRead && complete && preferred.count == 1 &&
            !entries.contains { $0.assessment == .uncertain } && !aiComparisonIncomplete
            ? rows.first { String($0.id) == preferred[0].choiceID && $0.triggerBlocked != true }?.id : nil

        for entry in entries {
            guard let id = Int(entry.choiceID), offered.contains(id),
                  let row = rows.first(where: { $0.id == id }), row.eligible && row.triggerBlocked != true else { continue }
            let label: String
            if !complete { label = "Partial review" }
            else if aiWinner == id { label = "Suggested" }
            else if entry.assessment == .uncertain { label = "Uncertain" }
            else { label = aiWinner == nil ? "Compared" : "Alternative" }
            cards[id] = Self(source: "AI", label: label, detail: entry.explanation + " " + entry.tradeoff,
                             suggested: aiWinner == id)
        }
        guard aiWinner == nil, validOffer, freshCompleteRead else { return cards }

        let usable = rows.filter { $0.triggerBlocked != true }
        let rated = usable.filter(\.isLocallyAssessed)
        let highest = rated.map(\.score).max() ?? 0
        let leaders = rated.filter { highest > 0 && $0.score == highest }

        let hasChampionEvidence = championName != nil && !(championName ?? "").isEmpty &&
            (!championGrades.isEmpty || !mayhemChampionGrades.isEmpty || !championMayhemDeltas.isEmpty || !championWinRates.isEmpty)
        let strongLocalLeader: Bool = {
            guard leaders.count == 1, let leader = leaders.first else { return false }
            // Strong contextual fit (verified mechanics/conversion/owned synergy) or complete moderate-confidence local comparison.
            if leader.confidence == "Moderate" && (leader.score >= 6 || rated.count == usable.count) {
                return true
            }
            if leader.score >= 6 && rated.count == usable.count {
                return true
            }
            // Weak inferred local scores ("Possible fit", Low confidence) never override champion-specific stats or unrated OP picks.
            return !hasChampionEvidence && rated.count == usable.count
        }()
        if strongLocalLeader, let leader = leaders.first {
            let unassessed = usable.count - rated.count
            let label = unassessed == 0 ? "Suggested" : "Suggested · \(rated.count) rated"
            var detail = localCard(leader).detail
            if unassessed > 0 {
                detail += unassessed == 1 ? " One alternative is unrated." : " \(unassessed) alternatives are unrated."
            }
            if aiComparisonIncomplete || review != nil { detail += " The local comparison supplies this pick." }
            cards[leader.id] = Self(source: "Local", label: label, detail: detail, suggested: true)
            return cards
        }

        // Break a strong contextual tie among its leaders; otherwise compare all usable options
        // so weak inferred tag hits never exclude stronger champion-specific augments.
        let strongLocalTie = leaders.count > 1 && leaders.allSatisfy { $0.confidence == "Moderate" || $0.score >= 6 }
        var candidates = strongLocalTie ? leaders : usable.filter { !$0.isLocallyAssessed || $0.score >= 0 }
        candidates.removeAll { $0.fitLabel == "Mechanics unavailable" }

        // 1. Champion-specific grades (reliable sample).
        if let championName, !championName.isEmpty,
           candidates.allSatisfy({ championGrades[$0.id].map(MayhemPairingGuide.championGrades.contains) == true }),
           let grade = MayhemPairingGuide.championGrades.first(where: { grade in candidates.contains { championGrades[$0.id] == grade } }) {
            candidates = candidates.filter { championGrades[$0.id] == grade }
            if candidates.count == 1, let leader = candidates.first {
                let rationale = strongLocalTie ? "Breaks the local tie" : "Champion baseline"
                cards[leader.id] = Self(source: "Champion guide", label: "Guide pick · " + grade,
                    detail: "\(rationale) on \(championName). " + localCard(leader).detail, suggested: true)
                return cards
            }
        }

        let mayhemGradeOrder = ["OP", "S", "A", "B", "C", "D"]
        let overallOrder = ["S", "A", "B", "C", "D"]
        // 2. Champion-specific ARAM Mayhem grades (7.8M-game local stats or imported champion report).
        if let championName, !championName.isEmpty, candidates.count > 1,
           candidates.allSatisfy({ mayhemChampionGrades[$0.id].map(mayhemGradeOrder.contains) == true }),
           let grade = mayhemGradeOrder.first(where: { grade in candidates.contains { mayhemChampionGrades[$0.id] == grade } }) {
            candidates = candidates.filter { mayhemChampionGrades[$0.id] == grade }
            if candidates.count == 1, let leader = candidates.first {
                let rationale = strongLocalTie ? "Breaks the local tie" : "Champion match tier \(grade)"
                cards[leader.id] = Self(source: "Match stats", label: "Guide pick · " + grade,
                    detail: "\(rationale) on \(championName). " + localCard(leader).detail, suggested: true)
                return cards
            }
        }

        // 3. Champion-specific Bayesian-shrunk ARAM Mayhem delta (preferred) or win rate.
        if let championName, !championName.isEmpty, candidates.count >= 2 {
            if candidates.allSatisfy({ (championMayhemDeltas[$0.id]?.games ?? 0) >= 40 }) {
                // championAugmentGrade already shrinks each delta toward the champion baseline.
                func delta(_ id: Int) -> Double { championMayhemDeltas[id]?.delta ?? 0 }
                let byDelta = candidates.sorted { delta($0.id) > delta($1.id) }
                if delta(byDelta[0].id) - delta(byDelta[1].id) >= 1.5 {
                    let leader = byDelta[0]
                    cards[leader.id] = Self(source: "Match stats", label: "Strong pick",
                        detail: "Stronger match performance on \(championName) across recent patch games. " + localCard(leader).detail,
                        suggested: true)
                    return cards
                }
            } else if candidates.allSatisfy({ (championWinRates[$0.id]?.games ?? 0) >= 40 }) {
                func shrunk(_ id: Int) -> Double {
                    guard let stat = championWinRates[id] else { return 50 }
                    return (stat.winRate * Double(stat.games) + 50.0 * 40.0) / Double(stat.games + 40)
                }
                let byStat = candidates.sorted { shrunk($0.id) > shrunk($1.id) }
                if shrunk(byStat[0].id) - shrunk(byStat[1].id) >= 1.5 {
                    let leader = byStat[0]
                    cards[leader.id] = Self(source: "Match stats", label: "Strong pick",
                        detail: "Stronger match performance on \(championName) across recent patch games. " + localCard(leader).detail,
                        suggested: true)
                    return cards
                }
            }
        }

        // 4. Overall all-champion publisher grades (only when champion-specific stats did not separate).
        if candidates.count > 1,
           candidates.allSatisfy({ publisherOverallGrades[$0.id].map(overallOrder.contains) == true }),
           let grade = overallOrder.first(where: { grade in candidates.contains { publisherOverallGrades[$0.id] == grade } }) {
            candidates = candidates.filter { publisherOverallGrades[$0.id] == grade }
            if candidates.count == 1, let leader = candidates.first {
                cards[leader.id] = Self(source: "Match stats", label: "Guide pick",
                    detail: "The overall \(grade) grade breaks the tie. " + localCard(leader).detail, suggested: true)
                return cards
            }
        }
        if candidates.count > 1,
           candidates.allSatisfy({ pairingOverallGrades[$0.id].map(MayhemPairingGuide.championGrades.contains) == true }),
           let grade = MayhemPairingGuide.championGrades.first(where: { grade in candidates.contains { pairingOverallGrades[$0.id] == grade } }) {
            candidates = candidates.filter { pairingOverallGrades[$0.id] == grade }
            if candidates.count == 1, let leader = candidates.first {
                cards[leader.id] = Self(source: "Champion guide", label: "Guide pick · " + grade,
                    detail: "The overall \(grade) grade breaks the tie. " + localCard(leader).detail, suggested: true)
                return cards
            }
        }

        // 5. Confirmed held-pair synergy (demoted below champion-specific stats so pooled pairs never override champion WR).
        if candidates.count > 1 {
            let paired = candidates.filter { heldPairPartners[$0.id] != nil }
            if paired.count == 1, let leader = paired.first, let partner = heldPairPartners[leader.id] {
                cards[leader.id] = Self(source: "Synergy", label: "Synergy pick",
                    detail: "Pairs strongly with your held \(partner). " + localCard(leader).detail, suggested: true)
                return cards
            }
        }

        // Require readable effect text before popularity tiebreak.
        func hasEffect(_ row: MayhemAugmentAdvice) -> Bool {
            row.reasons.contains { reason in
                guard reason.hasPrefix("Effect: ") else { return false }
                let text = String(reason.dropFirst("Effect: ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return text.count > 2 && !text.hasPrefix("[unknown") && !text.contains("[unknown text reference")
            }
        }
        candidates = candidates.filter { $0.isLocallyAssessed || hasEffect($0) }
        guard !candidates.isEmpty else { return cards }

        // 6. Well-sampled champion pick popularity breaks a remaining tie between comparable cards.
        if let championName, !championName.isEmpty, candidates.count >= 2,
           let rarity = championRarities[candidates[0].id], MayhemPairingGuide.rarities.contains(rarity),
           candidates.allSatisfy({ championRarities[$0.id] == rarity && (championPicks[$0.id] ?? 0) > 0 }) {
            let byPicks = candidates.sorted { championPicks[$0.id, default: 0] > championPicks[$1.id, default: 0] }
            let leader = byPicks[0]
            let count = championPicks[leader.id, default: 0], runnerUp = championPicks[byPicks[1].id, default: 0]
            if count >= 30 && count / 2 >= runnerUp {
                cards[leader.id] = Self(source: "Champion guide", label: "Common pick",
                    detail: "\(count.formatted()) \(rarity.lowercased()) picks on \(championName), vs \(runnerUp.formatted()) for the next option. " + localCard(leader).detail,
                    suggested: true)
                return cards
            }
        }

        // True tie or insufficient comparative evidence: abstain honestly rather than awarding a fake BEST PICK star.
        return cards
    }
}
