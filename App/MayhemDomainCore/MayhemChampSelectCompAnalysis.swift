import Foundation
import MayhemLiveCore

/// The same role and damage rules describe the four teammates and the current five.
extension MayhemChampSelectAdvisor {
    enum DamageProfile: Sendable { case ap, ad, hybrid, tank, support }

    static func isRangedCarry(key: String, tags: [MechanicTag]) -> Bool {
        let traits = MayhemChampionTraits[key]
        if traits.has(.rangedCarry) { return true }
        if traits.has(.melee) || traits.has(.utility) { return false }
        if tags.contains(.marksman) { return true }
        return tags.contains(.mage) && !traits.has(.frontlineFighter) && !traits.has(.enchanter) &&
            !traits.has(.supportDamage) && !traits.has(.shortRangeMage) && !isMelee(key: key, tags: tags)
    }

    // Repeated area damage through a wave from outside melee range.
    static let rangedWaveclear = MayhemChampionTraits.keys(with: .waveclear)

    // A ranged spell rotation can clear waves without supplying continuous
    // damage into a frontline. Count only reliable ranged damage engines here.
    static func sustainedRangedDamage(key: String, tags: [MechanicTag]) -> Bool {
        let traits = MayhemChampionTraits[key]
        if traits.has(.sustainedRanged) { return true }
        return tags.contains(.marksman) && isRangedCarry(key: key, tags: tags) &&
            !traits.has(.limitedSustainedDamage)
    }

    static func isLowDamageUtility(key: String, tags: [MechanicTag]) -> Bool {
        let traits = MayhemChampionTraits[key]
        guard !isRangedCarry(key: key, tags: tags) else { return false }
        return traits.has(.utility) || traits.has(.supportDamage) ||
            traits.has(.enchanter) || tags.contains(.support) ||
            (tags.contains(.tank) && !tags.contains(.fighter) && !tags.contains(.assassin))
    }

    static func isMelee(key: String, tags: [MechanicTag]) -> Bool {
        let traits = MayhemChampionTraits[key]
        if traits.has(.melee) { return true }
        if traits.has(.rangedException) || traits.has(.rangedCarry) || tags.contains(.marksman) { return false }
        return tags.contains(.fighter) || tags.contains(.tank) || traits.has(.frontlineFighter)
    }

    static func damageProfile(for key: String, tags: [MechanicTag]) -> DamageProfile {
        let traits = MayhemChampionTraits[key]
        if traits.has(.supportDamage) { return .support }
        if traits.has(.hybridDamage) { return .hybrid }
        if traits.has(.magicDamage) { return .ap }
        let set = Set(tags)
        if set.contains(.marksman) || set.contains(.assassin) || set.contains(.fighter) { return .ad }
        if set.contains(.mage) { return .ap }
        if set.contains(.support) { return .support }
        if set.contains(.tank) { return .tank }
        return .ad
    }

    // Count primary threats for draft balance. A tank's secondary Fighter
    // tag or a utility support's damage cannot fill a missing carry slot.
    static func draftDamage(key: String, tags: [MechanicTag]) -> DamageProfile {
        if tags.isEmpty || isLowDamageUtility(key: key, tags: tags) { return .support }
        return damageProfile(for: key, tags: tags)
    }

    static func isFrontline(key: String, tags: [MechanicTag]) -> Bool {
        tags.contains(.tank) || MayhemChampionTraits[key].has(.frontlineFighter)
    }

    static func isSquishy(key: String, tags: [MechanicTag]) -> Bool {
        !isFrontline(key: key, tags: tags) && !isEnchanter(key: key) && !(tags.contains(.fighter) && isMelee(key: key, tags: tags))
    }

    static func isEnchanter(key: String) -> Bool {
        MayhemChampionTraits[key].has(.enchanter)
    }

    // Project the featured lineup, so the call changes immediately when a
    // recommended swap creates a different way to win the next fight.
    static func winCondition(keys: [String], catalog: MayhemCatalog) -> String? {
        guard keys.count >= 4, keys.allSatisfy({ catalog.champions[$0]?.tags.isEmpty == false }) else { return nil }
        let poke = keys.filter { MayhemChampionTraits[$0].has(.poke) }.count
        let dive = keys.filter { MayhemChampionTraits[$0].has(.diveEngage) }.count
        let front = keys.filter { isFrontline(key: $0, tags: catalog.champions[$0]?.tags ?? []) }.count
        let sustained = keys.contains { sustainedRangedDamage(key: $0, tags: catalog.champions[$0]?.tags ?? []) }
        if dive >= 3 { return "Dive together" }
        if poke >= 2 && front < 2 { return "Poke & siege" }
        if sustained && front > 0 { return "Front to back" }
        if sustained && keys.contains(where: isEnchanter) { return "Peel for DPS" }
        if poke >= 2 { return "Poke & siege" }
        if dive >= 2 && front > 0 { return "Dive together" }
        if keys.filter({ MayhemChampionTraits[$0].has(.heavyCC) }).count >= 2 { return "Chain CC" }
        return nil
    }

    typealias DraftChampion = (key: String, canonical: String, name: String, tags: [MechanicTag])

    struct Lineup {
        var keys: [String] = []
        var canonicalIDs: [String] = []
        var names: [String] = []
        var classCounts: [String: Int] = [:]
        var frontline = 0, enchanters = 0, squishy = 0
        var rangedCarries = 0, lowDamage = 0, melee = 0
        var sustainedRange = false
        var ap = 0.0, ad = 0.0

        mutating func add(_ info: DraftChampion, role: String?) {
            keys.append(info.key)
            canonicalIDs.append(info.canonical)
            names.append(info.name)
            if let role { classCounts[role, default: 0] += 1 }
            if sustainedRangedDamage(key: info.key, tags: info.tags) { sustainedRange = true }
            if isRangedCarry(key: info.key, tags: info.tags) { rangedCarries += 1 }
            if isLowDamageUtility(key: info.key, tags: info.tags) { lowDamage += 1 }
            if isMelee(key: info.key, tags: info.tags) { melee += 1 }
            let front = isFrontline(key: info.key, tags: info.tags)
            let ench = isEnchanter(key: info.key)
            if front { frontline += 1 }
            if ench { enchanters += 1 }
            if isSquishy(key: info.key, tags: info.tags) { squishy += 1 }
            switch draftDamage(key: info.key, tags: info.tags) {
            case .ap: ap += 1.0
            case .ad: ad += 1.0
            case .hybrid: ap += 0.5; ad += 0.5
            case .tank, .support: break
            }
        }
    }

    struct Composition {
        let allies: Lineup
        let full: Lineup
        let currentID: Int
        let knownTeam: Bool
        let soleWaveclear: Bool

        init(session: MayhemChampSelectSession, catalog: MayhemCatalog,
             resolve: (Int) -> DraftChampion?, primaryClass: (String, [MechanicTag]) -> String?) {
            var allies = Lineup()
            for id in session.allyChampionIDs {
                guard let info = resolve(id) else { continue }
                allies.add(info, role: primaryClass(info.key, info.tags))
            }
            self.allies = allies
            var full = allies
            currentID = session.localChampionID
            let localChampion = resolve(session.localChampionID)
            if let mine = localChampion {
                full.add(mine, role: primaryClass(mine.key, mine.tags))
            }
            self.full = full
            // Wait for all five players before claiming an irreplaceable role.
            // Compare each possible replacement to the actual current pick, even
            // when it is far above or below the threshold for a recommended swap.
            knownTeam = Set(allies.keys).count == 4 &&
                allies.keys.allSatisfy { catalog.champions[$0]?.tags.isEmpty == false } &&
                localChampion?.tags.isEmpty == false
            soleWaveclear = localChampion.map { rangedWaveclear.contains($0.key) } == true &&
                rangedWaveclear.isDisjoint(with: allies.keys)
        }

        var summary: MayhemChampSelectRecommendation.TeamSummary {
            var needs: [String] = []
            if allies.keys.count >= 2 {
                if full.classCounts["Marksman", default: 0] >= 3 { needs.append("Too Many ADCs") }
                if full.classCounts["Mage", default: 0] >= 3 { needs.append("Too Many Mages") }
                if full.classCounts["Tank", default: 0] >= 3 { needs.append("Too Many Tanks") }
                if full.classCounts["Assassin", default: 0] >= 2 { needs.append("Too Many Assassins") }
                if full.frontline == 0 { needs.append("Needs Frontline") }
                if full.ap < 0.5 && full.ad >= 2.5 { needs.append("Needs AP") }
                if full.ad < 0.5 && full.ap >= 2.5 { needs.append("Needs AD") }
                if full.rangedCarries == 0 && full.melee >= 3 { needs.append("Needs Ranged DPS") }
                else if full.lowDamage >= 3 { needs.append("Needs Damage") }
                else if allies.keys.count == 4, full.frontline >= 2, !full.sustainedRange { needs.append("Needs Sustained DPS") }
                if needs.isEmpty { needs.append("Balanced Comp") }
            }
            let apText = full.ap.rounded() == full.ap ? "\(Int(full.ap))" : String(format: "%.1f", full.ap)
            let adText = full.ad.rounded() == full.ad ? "\(Int(full.ad))" : String(format: "%.1f", full.ad)
            let damageSplit = "\(apText) AP · \(adText) AD" + (full.frontline > 0 ? " · \(full.frontline) Front" : "")
            return .init(allyKeys: allies.keys, allyCanonicalIDs: allies.canonicalIDs, allyNames: allies.names,
                         frontlineCount: full.frontline, apCount: full.ap, adCount: full.ad,
                         enchanterCount: full.enchanters, squishyCount: full.squishy,
                         needs: needs, damageSplitLabel: damageSplit)
        }

        func swapWarning(id: Int, key: String, tags: [MechanicTag], front: Bool, damage: DamageProfile) -> String? {
            guard knownTeam, id != currentID, !tags.isEmpty else { return nil }
            var losses: [String] = []
            if soleWaveclear && !MayhemChampionTraits[key].has(.waveclear) { losses.append("waveclear") }
            if full.frontline == 1 && allies.frontline == 0 && !front { losses.append("frontline") }
            if full.sustainedRange && !allies.sustainedRange && !sustainedRangedDamage(key: key, tags: tags) {
                losses.append("DPS")
            }
            if allies.ap == 0 && full.ap == 1 && allies.ad >= 1 && damage != .ap && damage != .hybrid {
                losses.append("AP")
            }
            if allies.ad == 0 && full.ad == 1 && allies.ap >= 1 && damage != .ad && damage != .hybrid {
                losses.append("AD")
            }
            if losses == ["DPS"] { return "Lose sustained DPS" }
            return losses.isEmpty ? nil : "Lose " + losses.joined(separator: " + ")
        }
    }
}
