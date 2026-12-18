import Foundation
import MayhemLiveCore

public typealias MayhemReviewFields = [String: (any Sendable)?]

/// Signals from observed transitions only. The first mid-death poll, a stale
/// feed and a disconnected return cannot establish a shopping opportunity.
public struct MayhemResetTracker {
    public init() {}

    private var last: (time: Double, dead: Bool)?
    private var pending: (time: Int, expected: Double)?
    private var highBankSince: Double?

    public mutating func observe(_ c: MayhemContext, clock: MayhemFightClock?, next: Int?,
                          catalog: MayhemCatalog) -> MayhemReviewFields? {
        guard let clock, (0...86_400).contains(c.gameTime), (0...1_000_000).contains(c.gold) else {
            self = .init()
            return nil
        }
        let dead = clock.order == .shop
        let second = Int(c.gameTime)
        defer { last = (c.gameTime, dead) }
        guard let last, (0...4).contains(c.gameTime - last.time) else {
            highBankSince = nil
            pending = nil
            return nil
        }
        if !dead && !last.dead {
            highBankSince = c.gold >= 1800 ? highBankSince ?? c.gameTime : nil
        }
        guard dead != last.dead else { return nil }
        var fields: MayhemReviewFields = [
            "gameTime": c.gameTime, "gold": Int(c.gold), "ownedItemIDs": c.ownedItemIDs,
            "us": clock.now.us, "them": clock.now.them,
            "phase": dead ? "death" : "return"
        ]
        if dead {
            let banked = c.gold >= 1800 ? highBankSince.map { max(0, second - Int($0)) } ?? 0 : 0
            highBankSince = nil
            pending = (second, c.gameTime + Double(clock.deadline))
            fields["bankedSeconds"] = banked
            fields["timer"] = clock.deadline
            if let next, let item = catalog.items[next], item.isFinished, !item.isBoot,
               !c.ownedItemIDs.contains(next),
               let cost = MayhemCoachEngine.completionCost(item: item, owned: c.ownedItemIDs, catalog: catalog),
               cost > 0, cost <= Int(c.gold),
               MayhemCoachEngine.inventoryAfterPurchase(item, inventory: c.ownedItemIDs, catalog: catalog) != nil {
                fields["affordableCore"] = next
            }
        } else {
            guard let entry = pending, abs(c.gameTime - entry.expected) <= 5 else { pending = nil; return nil }
            pending = nil
            fields["deathSecond"] = entry.time
        }
        return fields
    }
}

public struct MayhemReviewEvidence: Sendable {
    typealias Moment = MayhemPostGame.Moment

    struct Build: Sendable {
        let second: Int
        let owned, plan: [Int]
        let uncovered: Bool
        var gold: Int? = nil
    }

    public struct Poll: Sendable {
        public let second, gold: Int
        public let deathSecond: Int?
        public let core: Int?
        public let items: [Int]
        public let banked: Int
        public let stagger: Bool

        init?(_ row: [String: Any], second: Int) {
            guard (0...86_400).contains(second),
                  let phase = row["phase"] as? String, ["death", "return"].contains(phase),
                  let gold = row["gold"] as? Int, (0...100_000).contains(gold),
                  let owned = row["ownedItemIDs"] as? [Int], owned.count <= 12 else { return nil }
            self.second = second
            self.gold = gold
            self.items = owned
            if phase == "return" {
                guard let death = row["deathSecond"] as? Int, (0...second).contains(death), second - death <= 185 else { return nil }
                deathSecond = death
            } else { deathSecond = nil }
            core = (row["affordableCore"] as? Int).flatMap { (1...1_000_000).contains($0) ? $0 : nil }
            banked = min(second, max(0, row["bankedSeconds"] as? Int ?? 0))
            if let us = row["us"] as? Int, let them = row["them"] as? Int, (0...4).contains(us), (0...5).contains(them) {
                stagger = us + 1 < them
            } else { stagger = false }
        }
    }

    public struct Reset: Sendable {
        public let death, back: Poll
        public var netSpend: Int { max(0, death.gold - back.gold) }
        // Retain the actual return snapshot for gold and pre-respawn spending.
        public internal(set) var fountainBuys: Set<Int> = []
        public var finished: Bool? { death.core.map { back.items.contains($0) || fountainBuys.contains($0) } }
    }

    var builds: [Build] = []
    var polls: [Poll] = []

    var resets: [Reset] {
        var result: [Reset] = []
        var active: Poll?
        for (index, poll) in polls.enumerated() {
            if poll.deathSecond == nil { active = poll; continue }
            if let entry = active, entry.second == poll.deathSecond {
                var reset = Reset(death: entry, back: poll)
                // The picker can outlast a short death timer. Count only new
                // inventory accompanied by spending, up to the next death.
                let nextDeath = polls.dropFirst(index + 1).first?.second ?? Int.max
                for build in builds where (poll.second...poll.second + 12).contains(build.second) &&
                    build.second < nextDeath {
                    guard let gold = build.gold, gold < poll.gold else { continue }
                    reset.fountainBuys.formUnion(Set(build.owned).subtracting(poll.items))
                }
                result.append(reset)
            }
            active = nil
        }
        return result
    }

    func purchases(catalog: MayhemCatalog) -> [Moment] {
        func core(_ id: Int) -> Bool {
            guard let item = catalog.items[id] else { return false }
            return item.isFinishedCore
        }
        let wounds: Set<Int> = MayhemItemTaxonomy.proactiveWounds.ids
        var results: [Moment] = []
        // Compare against the last recommendation BEFORE the inventory
        // change. More than one finished item or a sale is order-ambiguous.
        for (prev, next) in zip(builds, builds.dropFirst()) {
            guard (0...240).contains(next.second - prev.second) else { continue }
            let before = Set(prev.owned.filter(core)), after = Set(next.owned.filter(core))
            let added = after.subtracting(before)
            guard before.isSubset(of: after), added.count == 1, let bought = added.first,
                  let intended = prev.plan.first(where: core), !prev.owned.contains(intended) else { continue }
            let kind: MayhemDebriefInput.Kind
            if wounds.contains(bought) { kind = .woundsBought }
            else if MayhemItemTaxonomy.shieldCut.contains(bought) { kind = .shieldCutBought }
            else if MayhemItemTaxonomy.penetrationPurchases.contains(bought) { kind = .penetrationBought }
            else if MayhemItemTaxonomy.defensivePurchases.contains(bought) { kind = .defenseBought }
            else if prev.uncovered && next.uncovered && !before.isEmpty && wounds.isDisjoint(with: next.owned) {
                kind = .healingUncovered
            } else { kind = bought == intended ? .followedCore : .differentCore }
            results.append(.init(event: kind, second: next.second, subject: bought, alternative: intended))
        }
        return results
    }

    var tempo: [Moment] {
        var result: [Moment] = []
        for reset in resets {
            let death = reset.death
            if reset.finished == false && reset.fountainBuys.isEmpty && reset.back.gold >= 750 && reset.netSpend < 350 &&
                death.items.sorted() == reset.back.items.sorted() {
                result.append(.init(event: .affordableCoreMissedGold, second: death.second,
                                    magnitude: reset.back.gold, subject: death.core))
            } else if death.banked >= 15 && death.gold >= 1800 {
                result.append(.init(event: .bankedGold, second: death.second, magnitude: death.gold,
                                    duration: death.banked))
            } else if reset.netSpend >= 350 {
                result.append(.init(event: .spentBeforeReturnGold, second: death.second, magnitude: reset.netSpend))
            }
            if death.stagger {
                result.append(.init(event: .staggerDeath, second: death.second))
            }
        }
        return result
    }
}
