import Foundation

enum MayhemCriticalStrike {
    // Match a complete, unconditional grant in the versioned English effect.
    // Soul Siphon's lifesteal is crit-conditional, its listed chance is permanent.
    private static let grant = try! NSRegularExpression(
        pattern: #"(?:^|[.!?]\s*)gain\s+(\d+(?:\.\d+)?)%\s+(?:crit|critical strike) chance(?:\s+and\s+\d+(?:\.\d+)?%\s+lifesteal on critical strikes)?\s*(?:[.!?]|$)"#,
        options: [.caseInsensitive])

    static func grantedChance(_ augment: MayhemAugment) -> Double {
        guard augment.evidence != .unknown, augment.effect.utf8.count <= 8_192 else { return 0 }
        let text = augment.effect as NSString
        guard let match = grant.firstMatch(in: augment.effect, range: NSRange(location: 0, length: text.length)),
              let percent = Double(text.substring(with: match.range(at: 1))), (0...100).contains(percent) else { return 0 }
        return percent / 100
    }

    // An ordinal attack-carry fit. Only award the usable part of a chance
    // purchase. A crit-damage purchase scales with the resulting chance and
    // existing crit damage makes additional chance more useful. Unknown stacks,
    // runes, champion-specific overcap rules and proc damage are excluded.
    static func fit(chance: Double, bonusDamage: Double, addedChance: Double,
                    addedDamage: Double, rewardsCriticalAttacks: Bool) -> Double {
        let before = min(1, max(0, chance))
        let after = min(1, max(0, chance + addedChance))
        let gain = after - before
        return gain * (16 + (rewardsCriticalAttacks ? 6 : 0))
            + 28 * (gain * bonusDamage + after * addedDamage)
    }
}
