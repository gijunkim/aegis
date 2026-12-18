import Foundation
import MayhemLiveCore

/// One short decision per topic. Persist numeric catalog references only.
/// The on-device record and outbound facts have separate schemas.
public struct MayhemPostGame: Codable, Equatable, Sendable, Identifiable {
    public typealias Kind = MayhemDebriefInput.Kind
    public struct Moment: Codable, Equatable, Sendable {
        public let event: Kind
        public internal(set) var second: Int = 0
        public internal(set) var magnitude: Int = 0
        public internal(set) var subject: Int? = nil
        public internal(set) var alternative: Int? = nil
        public internal(set) var duration: Int? = nil

        var priority: Int {
            switch event {
            case .pickGapPoints: return magnitude + 3
            case .rerollLossPoints: return magnitude + 4
            case .rerollGainPoints: return magnitude
            case .rerollUpsidePoints: return magnitude
            case .healingUncovered, .affordableCoreMissedGold: return 1000 + min(100, magnitude / 100)
            case .woundsBought, .shieldCutBought, .penetrationBought, .defenseBought: return 80
            case .differentCore: return 40
            case .staggerDeath: return 40
            case .bankedGold: return 60 + min(30, magnitude / 100)
            case .keptBest, .followedCore, .spentBeforeReturnGold: return 1
            default: return 0
            }
        }

        var fact: MayhemDebriefInput.Fact {
            .init(event: event, minute: min(180, max(0, second / 60)), magnitude: magnitude)
        }

        func takeaway(catalog: MayhemCatalog, team: Bool) -> Takeaway {
            func augment(_ id: Int?, _ unknown: String) -> String { id.flatMap { catalog.augments[$0]?.name } ?? unknown }
            let pick = augment(subject, "Your pick"), best = augment(alternative, "the top pick")
            let item = subject.flatMap { catalog.items[$0]?.name } ?? "the core item"
            let plan = alternative.flatMap { catalog.items[$0]?.name } ?? "the planned core"
            let observation: String
            let play: String
            switch event {
            case .pickGapPoints:
                observation = "\(pick) trailed \(best) by \(magnitude) pts."
                switch MayhemAugmentSemantics.verified(id: alternative, name: best) {
                case .marksmage:
                    play = team ? "Attack between spells while your frontline holds them." :
                        "Weave basic attacks between spells to convert AP into physical damage."
                case .etherealWeapon:
                    play = "Spread damaging spells across targets to apply on-hit effects."
                case .mysticPunch:
                    play = "Attack between casts to bring the next spell up sooner."
                case .masterOfDuality:
                    play = "Alternate attacks and damaging spells to build both stats."
                default:
                    play = team ? "Check which trigger you can land from behind your frontline." :
                        "Compare how often you can trigger both cards before giving up the lead."
                }
            case .keptBest:
                observation = "\(pick) matched the recommendation."
                play = team ? "Use the next pick to cover a missing team role." : "Keep clear leaders and save the reroll."
            case .rerollUpsidePoints:
                observation = "A redraw was worth an estimated +\(magnitude) pts."
                play = team ? "Keep \(best) while rolling for a missing team effect." : "Protect \(best) and roll a weaker lane."
            case .rerollLossPoints:
                observation = "Rolled away \(best). \(pick) finished \(magnitude) pts lower."
                play = team ? "Protect the card your team can use and reroll a weaker slot." :
                    "Keep the recommended card until a different lane beats it."
            case .rerollGainPoints:
                observation = "\(pick) beat the previous high by \(magnitude) pts after a reroll."
                play = team ? "Check that the new trigger still fits your team’s engage." :
                    "Protect the new leader if you have another roll."
            case .pickUnobserved:
                observation = "No confirmed pick comparison."
                play = "Keep the strongest usable card when rerolling."
            case .healingUncovered:
                observation = "No proactive Wounds at \(item)."
                play = team ? "Agree on one reliable applier before the next fight." :
                    "Check whether a Wounds component fits before finishing the next item."
            case .woundsBought:
                observation = "\(item) added Wounds."
                play = team ? "Tell allies who can apply it before they duplicate the buy." : "Tag the heal target before the burst."
            case .shieldCutBought:
                observation = "\(item) added shield reduction."
                play = team ? "Call the shielded target before the next burst." : "Hit the target before the next shield arrives."
            case .penetrationBought:
                observation = "\(item) added penetration."
                play = team ? "Focus the closest safe target together before switching to the backline." :
                    "Use the spike against the nearest safe target with stacked resists."
            case .defenseBought:
                observation = "\(item) added defense."
                play = team ? "Wait for your frontline before rejoining." : "Save your escape for the second engage."
            case .differentCore:
                observation = "Bought \(item) over \(plan)."
                play = team ? "Check which threat your team still needs to cover." : "Compare the next enemy spike with the cost of delaying the plan."
            case .followedCore:
                observation = "Finished \(item) on plan."
                play = team ? "Group for the item spike." : "Check enemy defenses again at the next shop."
            case .buildUnobserved:
                observation = "No clear purchase sequence."
                play = "Check enemy defenses after your first core."
            case .affordableCoreMissedGold:
                observation = "Returned with \(magnitude)g after \(item) was affordable."
                play = team ? "Finish shopping before regrouping." : "Complete the spike before leaving base."
            case .bankedGold:
                observation = "\(magnitude)g at death after \(duration ?? 0)s at or above 1,800g."
                play = team ? "Clear and stagger your reset with a teammate’s return." :
                    "Look for an earlier reset once the wave is clear and allies can cover."
            case .staggerDeath:
                observation = "Outnumbered before the death."
                play = team ? "Wait for the next group return." : "Give space and clear the wave from range."
            case .spentBeforeReturnGold:
                observation = "Gold fell by \(magnitude)g before respawn."
                play = team ? "Wait for the frontline at the gate." : "Buy first, then check the return timers."
            case .resetUnobserved:
                observation = "No paired death and return."
                play = "Check your gold after clearing the wave."
            }
            return .init(time: second > 0 ? String(format: "%d:%02d", second / 60, second % 60) : nil,
                         observation: observation, play: play)
        }
    }

    public struct Takeaway: Equatable, Sendable {
        public let time: String?
        public let observation: String
        public let play: String
    }

    public let id: Date
    public let champion: String
    public let options: [[Moment]]
    public var selection: MayhemDebrief?
    public var inferredPicks: [Int]?
    public var input: MayhemDebriefInput {
        func section(_ i: Int) -> [MayhemDebriefInput.Fact] {
            options.indices.contains(i) ? options[i].map(\.fact) : []
        }
        return .init(augment: section(0), build: section(1), tempo: section(2))
    }
    public var valid: Bool {
        options.count == 3 && input.valid && (selection?.matches(input) ?? true) &&
            (inferredPicks?.count ?? 0) <= 6 && (inferredPicks ?? []).allSatisfy { (1...1_000_000).contains($0) } &&
            (1...48).contains(champion.utf8.count) && champion.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } &&
            options.joined().allSatisfy { moment in
                (0...86_400).contains(moment.second) && (0...86_400).contains(moment.duration ?? 0) &&
                    [moment.subject, moment.alternative].compactMap { $0 }.allSatisfy { (1...1_000_000).contains($0) }
            }
    }

    public init(id: Date, champion: String, moments: [Moment]) {
        self.id = id
        self.champion = champion
        let missing: [Kind] = [.pickUnobserved, .buildUnobserved, .resetUnobserved]
        options = missing.indices.map { section in
            let ranked = moments.filter { $0.event.section == section && !$0.event.missing }
                .sorted { lhs, rhs in
                    if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                    if lhs.second != rhs.second { return lhs.second < rhs.second }
                    return (lhs.subject ?? 0) < (rhs.subject ?? 0)
                }
            var seen = Set<Kind>()
            let unique = ranked.filter { seen.insert($0.event).inserted }
            return unique.isEmpty ? [Moment(event: missing[section])] : Array(unique.prefix(4))
        }
    }

    /// Reuse a saved choice only when the replay agrees with every candidate.
    /// The confidence comes from the replay, never from the archived click.
    public func restoringSelection(from saved: [Self]) -> Self {
        guard let record = saved.first(where: { $0.id == id && $0.champion == champion && $0.options == options }),
              let choice = record.selection, choice.matches(input) else { return self }
        var result = self
        result.selection = choice
        return result
    }

    public func takeaways(catalog: MayhemCatalog) -> [Takeaway] {
        guard valid else { return [] }
        return options.enumerated().map { i, events in
            let choice = selection?.choices[i]
            let event = events[choice?.index ?? 0]
            let line = event.takeaway(catalog: catalog, team: choice?.team == true)
            if i == 0, let id = event.subject, inferredPicks?.contains(id) == true {
                return Takeaway(time: line.time, observation: "Inferred pick · " + line.observation, play: line.play)
            }
            return line
        }
    }

    public func lines(catalog: MayhemCatalog) -> [String] {
        takeaways(catalog: catalog).map { [$0.time, $0.observation, $0.play].compactMap { $0 }.joined(separator: " ") }
    }
}
