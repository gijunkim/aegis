import Foundation

/// The entire post-game wire vocabulary. Local catalog names, IDs, files,
/// wall-clock dates and free-form telemetry never enter this type.
public struct MayhemDebriefInput: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case pickGapPoints, keptBest, rerollUpsidePoints, rerollGainPoints, rerollLossPoints, pickUnobserved
        case healingUncovered, woundsBought, shieldCutBought, penetrationBought, defenseBought
        case differentCore, followedCore, buildUnobserved
        case affordableCoreMissedGold, bankedGold, staggerDeath, spentBeforeReturnGold, resetUnobserved

        public var section: Int {
            switch self {
            case .pickGapPoints, .keptBest, .rerollUpsidePoints, .rerollGainPoints, .rerollLossPoints, .pickUnobserved: return 0
            case .healingUncovered, .woundsBought, .shieldCutBought, .penetrationBought, .defenseBought,
                 .differentCore, .followedCore, .buildUnobserved: return 1
            default: return 2
            }
        }

        public var missing: Bool { [.pickUnobserved, .buildUnobserved, .resetUnobserved].contains(self) }
    }

    public struct Fact: Codable, Equatable, Sendable {
        public let event: Kind
        public let minute, magnitude: Int
        public init(event: Kind, minute: Int, magnitude: Int) {
            self.event = event
            self.minute = minute
            self.magnitude = magnitude
        }
    }

    public let augment, build, tempo: [Fact]
    public init(augment: [Fact], build: [Fact], tempo: [Fact]) {
        self.augment = augment
        self.build = build
        self.tempo = tempo
    }
    public var sections: [[Fact]] { [augment, build, tempo] }

    public var valid: Bool {
        sections.enumerated().allSatisfy { i, facts in
            (1...4).contains(facts.count) && facts.allSatisfy {
                $0.event.section == i && (0...180).contains($0.minute) &&
                (0...(i == 2 ? 100_000 : 100)).contains($0.magnitude) &&
                (!$0.event.missing || facts.count == 1)
            }
        }
    }
}

/// Astra selects the most teachable event and coaching emphasis for each
/// section. Rendering from a local vocabulary prevents unsupported claims.
public struct MayhemDebrief: Codable, Equatable, Sendable {
    public struct Choice: Codable, Equatable, Sendable {
        public let index: Int
        public let team: Bool
        public init(index: Int, team: Bool) { self.index = index; self.team = team }
    }
    public let choices: [Choice]
    public init(choices: [Choice]) { self.choices = choices }

    public func matches(_ input: MayhemDebriefInput) -> Bool {
        input.valid && choices.count == 3 && zip(input.sections, choices).allSatisfy { facts, choice in
            facts.indices.contains(choice.index) && (!facts[choice.index].event.missing || !choice.team)
        }
    }
}
