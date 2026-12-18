import Foundation
import CoreFoundation

extension MayhemCatalogDecoder {
    /// `spellIDs` must be the exact four Q/W/E/R IDs from the matching version's
    /// Data Dragon champion details. No name similarity or hidden spell lookup.
    public static func championSpellScalings(gameData: Data, spellIDs: [String]) throws -> [MayhemSpellScaling] {
        guard gameData.count <= maximumBytes, spellIDs.count == 4,
              Set(spellIDs).count == 4, spellIDs.allSatisfy({
                  !$0.isEmpty && $0.count <= 100 && $0.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil
              }), let root = try JSONSerialization.jsonObject(with: gameData) as? [String: Any], root.count <= 50_000 else {
            throw MayhemCatalogError.invalid("Expected bounded champion spell data and four exact Q/W/E/R spell IDs.")
        }
        func number(_ value: Any?) -> Double? {
            guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite else { return nil }
            return value.doubleValue
        }
        func enumValue(_ value: Any?) -> Int? {
            guard let value else { return 0 }
            guard let raw = number(value), raw.rounded() == raw, (-100...100).contains(raw) else { return nil }
            return Int(raw)
        }
        let labels = ["Q", "W", "E", "R"]
        var output: [MayhemSpellScaling] = []
        for (index, spellID) in spellIDs.enumerated() {
            let matches = root.values.compactMap { $0 as? [String: Any] }.filter {
                $0["__type"] as? String == "SpellObject" && $0["ObjectName"] as? String == spellID && $0["mScriptName"] as? String == spellID
            }
            guard matches.count == 1, let spell = matches[0]["mSpell"] as? [String: Any],
                  let calculations = spell["mSpellCalculations"] as? [String: [String: Any]], calculations.count <= 256 else { continue }
            let dataValues = spell["DataValues"] as? [[String: Any]] ?? []
            guard dataValues.count <= 512 else { continue }
            var constants: [String: Double] = [:]
            var seen = Set<String>(), duplicates = Set<String>()
            for entry in dataValues {
                guard let name = entry["name"] as? String else { continue }
                if !seen.insert(name).inserted { duplicates.insert(name) }
                guard let values = entry["values"] as? [Any], !values.isEmpty, values.count <= 32 else { continue }
                let numbers = values.compactMap(number)
                guard numbers.count == values.count, let first = numbers.first,
                      numbers.allSatisfy({ abs($0 - first) <= 0.000_001 }) else { continue }
                constants[name] = first
            }
            for name in duplicates { constants.removeValue(forKey: name) }
            for name in calculations.keys.sorted() {
                guard name.range(of: "^[A-Za-z][A-Za-z0-9_]{0,127}$", options: .regularExpression) != nil,
                      let calculation = calculations[name], calculation["__type"] as? String == "GameCalculation",
                      calculation["mMultiplier"] == nil,
                      let parts = calculation["mFormulaParts"] as? [[String: Any]], parts.count <= 128 else { continue }
                for part in parts {
                    let coefficient: Double?
                    switch part["__type"] as? String {
                    case "StatByCoefficientCalculationPart": coefficient = number(part["mCoefficient"])
                    case "StatByNamedDataValueCalculationPart": coefficient = (part["mDataValue"] as? String).flatMap { constants[$0] }
                    default: continue
                    }
                    guard let coefficient, coefficient > 0, coefficient <= 10_000,
                          let stat = enumValue(part["mStat"]), let formula = enumValue(part["mStatFormula"]) else { continue }
                    let scaling: MayhemScalingStat
                    switch (stat, formula) {
                    case (0, 0): scaling = .abilityPower
                    case (2, 0): scaling = .totalAD
                    case (2, 1): scaling = .baseAD
                    case (2, 2): scaling = .bonusAD
                    default: continue
                    }
                    output.append(MayhemSpellScaling(ability: labels[index], spellID: spellID,
                        calculation: name, stat: scaling, coefficient: coefficient))
                }
            }
        }
        return output
    }
}
