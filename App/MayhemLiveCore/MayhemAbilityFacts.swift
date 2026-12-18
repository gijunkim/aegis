import Foundation
import CoreFoundation

extension MayhemCatalogDecoder {
    public static func applyBasicAbilities(from spells: [[String: Any]], to champion: inout MayhemChampion) {
        champion.basicAbilities = nil
        champion.spellDamageTypes = nil
        champion.hasReducibleSpellCC = nil
        guard spells.count == 4 else { return }
        let tooltips = spells.compactMap { $0["tooltip"] as? String }.map { $0.prefix(20_000).lowercased() }
        if !tooltips.isEmpty {
            champion.spellDamageTypes = [("magic", MechanicTag.magicDamage), ("physical", .physicalDamage)].compactMap { kind, tag in
                let marker = "<" + kind + "damage>"
                return tooltips.contains { $0.contains(marker) && $0.contains(kind + " damage</" + kind + "damage>") } ? tag : nil
            }
            // Active control verbs omit knockups, displacements, self-slows and suppression.
            let reducible = #"<status>(?:stun|stuns|stunning|root|roots|rooting|snare|snares|snaring|charm|charms|charming|fear|fears|fearing|taunt|taunts|taunting|silence|silences|silencing)</status>"#
            champion.hasReducibleSpellCC = tooltips.contains { $0.range(of: reducible, options: .regularExpression) != nil }
        }
        var result: [String: MayhemBasicAbility] = [:]
        for (index, slot) in ["Q", "W", "E"].enumerated() {
            let spell = spells[index]
            let name = plainText(spell["name"] as? String ?? "")
            let description = plainText(spell["description"] as? String ?? "")
            guard !name.isEmpty, !description.isEmpty else { continue }
            let raw = spell["cooldown"] as? [NSNumber] ?? []
            let known = (1...6).contains(raw.count) && raw.allSatisfy {
                CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite && (0.1...600).contains($0.doubleValue)
            }
            result[slot] = MayhemBasicAbility(name: name, description: description, baseCooldownSecondsByRank: known ? raw.map(\.doubleValue) : nil)
        }
        if !result.isEmpty { champion.basicAbilities = result }
    }

    static func listedItemCooldown(_ definition: [String: Any]) -> Double? {
        let records = (definition["mDataValues"] as? [[String: Any]] ?? []).filter { $0["mName"] as? String == "Cooldown" }
        guard records.count == 1, let number = records[0]["mValue"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
              (0.1...1200).contains(number.doubleValue) else { return nil }
        return number.doubleValue
    }
}
