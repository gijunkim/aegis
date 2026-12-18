import Foundation
import CoreFoundation

/// Resolves only patch-local references and statically evaluable calculations.
/// Live counters, selected abilities, rank/level curves and conditional branches
/// remain explicit unknowns. No display name supplies a mechanic or number.
enum MayhemAugmentTextDecoder {
    struct Result {
        var effect: String
        var sourceSummary: String?
        var boundAbilitySlot: String?
        var requiresAbilityBinding: Bool
    }
    private struct Scalar { var value: Double; var percent: Bool = false }
    private static let limit = 20_000

    static func decode(tooltip: String, summary: String, record: [String: Any], spell: [String: Any],
                       constants: [String: Double], entries: MayhemStringTable) -> Result {
        let slot = boundSlot(tooltip: tooltip, record: record, spell: spell, constants: constants, entries: entries)
        let dynamicAbility = record["IsAbilityAugment"] as? Bool == true
            && (tooltip.contains("SpellName") || summary.contains("SpellName"))
        let calculations = spell["mSpellCalculations"] as? [String: [String: Any]] ?? [:]
        let resolver = Resolver(constants: constants, calculations: calculations.count <= 512 ? calculations : [:])

        func expand(_ raw: String, seen: Set<String> = [], depth: Int = 0) -> String {
            guard depth <= 8 else { return "[unknown text reference: recursion limit]" }
            var text = String(raw.prefix(limit))
            guard let regex = try? NSRegularExpression(pattern: #"\{\{([^{}]*)\}\}"#) else { return text }
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            guard matches.count <= 128 else { return "[unknown text reference: size limit]" }
            for match in matches.reversed() {
                guard let range = Range(match.range, in: text), let keyRange = Range(match.range(at: 1), in: text) else { continue }
                let key = text[keyRange].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let replacement: String
                if key == "spellname" || key == "spellnameonly" {
                    replacement = slot.map { "\($0) ability" } ?? "[unknown selected ability]"
                } else if key.contains("@") {
                    // Runtime-selected localization variants cannot be chosen by
                    // stripping their suffix or guessing a quest level.
                    replacement = "[unknown dynamic text reference]"
                } else if !seen.contains(key), !key.isEmpty, key.count <= 160, let value = entries[key] {
                    replacement = expand(value, seen: seen.union([key]), depth: depth + 1)
                } else { replacement = "[unknown text reference: \(key.prefix(100))]" }
                text.replaceSubrange(range, with: replacement)
                if text.count > limit { return String(text.prefix(limit)) + " [unknown text: size limit]" }
            }
            return text
        }
        func values(_ input: String) -> String {
            var text = expand(input)
            guard let regex = try? NSRegularExpression(pattern: "@([^@]+)@") else { return text }
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            guard matches.count <= 256 else { return "[unknown values: size limit]" }
            for match in matches.reversed() {
                guard let range = Range(match.range, in: text), let tokenRange = Range(match.range(at: 1), in: text) else { continue }
                let token = String(text[tokenRange]), key = token.lowercased()
                let replacement: String
                if key == "spellname" || key == "spellnameonly" {
                    replacement = slot.map { "\($0) ability" } ?? "[unknown selected ability]"
                } else if key.range(of: #"^f\d+(?:\.\d+)?(?:\*100)?$"#, options: .regularExpression) != nil {
                    replacement = "[unknown live counter: \(token.prefix(80))]"
                } else if key == "rangeincrease", let branches = resolver.attackRangeBranches() {
                    replacement = "\(format(branches.ranged)) (ranged) or \(format(branches.melee)) (melee)"
                } else {
                    let parts = key.split(separator: "*", omittingEmptySubsequences: false)
                    let multiplier: Double? = parts.count == 1 ? 1 : (parts.count == 2 && parts[1] == "100" ? 100 : nil)
                    if let multiplier, let name = parts.first, let scalar = resolver.value(String(name)),
                       (scalar.value * multiplier).isFinite {
                        let displayPercent = parts.count == 1 && scalar.percent
                        let number = scalar.value * multiplier * (displayPercent ? 100 : 1)
                        let percentAlreadyWritten = text[range.upperBound...].first == "%"
                        replacement = format(number) + (displayPercent && !percentAlreadyWritten ? "%" : "")
                    } else { replacement = "[unknown value: \(token.prefix(80))]" }
                }
                text.replaceSubrange(range, with: replacement)
            }
            // Riot's inline icons are presentation assets, not missing mechanics.
            text = text.replacingOccurrences(of: #"%i:[A-Za-z0-9_]+%"#, with: "", options: .regularExpression)
            return MayhemCatalogDecoder.plainText(text)
        }
        var resolved = values(tooltip.isEmpty ? summary : tooltip)
        let resolvedSummary = values(summary)
        if resolved == "[unknown dynamic text reference]", !resolvedSummary.isEmpty,
           !resolvedSummary.hasPrefix("[unknown text reference") {
            // The source summary states the rule, but does not identify the
            // runtime-selected quest phase. Keep that gap visible.
            resolved = resolvedSummary + " [unknown runtime tooltip phase]"
        }
        return .init(effect: String(resolved.prefix(limit)),
                     sourceSummary: resolvedSummary.isEmpty || resolvedSummary == resolved ? nil : resolvedSummary,
                     boundAbilitySlot: slot,
                     requiresAbilityBinding: dynamicAbility || resolved.contains("[unknown selected ability]"))
    }

    /// Same root must reference a slot-keybind tooltip AND the KIWI tooltip
    /// must reference the matching stable slot-specific parameter. The client
    /// template contributes only the slot, never another mode's numbers.
    private static func boundSlot(tooltip: String, record: [String: Any], spell: [String: Any],
                                  constants: [String: Double], entries: MayhemStringTable) -> String? {
        guard record["IsAbilityAugment"] as? Bool == true,
              let client = spell["mClientData"] as? [String: Any], let tooltipData = client["mTooltipData"] as? [String: Any],
              let keys = tooltipData["mLocKeys"] as? [String: String], let reference = keys["keySummary"],
              let linked = entries[reference.lowercased()]?.lowercased() else { return nil }
        let own = tooltip.lowercased()
        var candidates: [String] = []
        for (index, slot) in ["Q", "W", "E", "R"].enumerated() {
            let parameter = slot.lowercased() + "abilityhaste"
            if own.contains("@\(parameter)@"), linked.contains("@\(parameter)@"),
               linked.contains("@spell\(index + 1)keybind@"),
               let value = constants[parameter], value > 0, value <= 1_000 {
                candidates.append(slot)
            }
        }
        let bindCount = [1, 2, 3, 4].filter { linked.contains("@spell\($0)keybind@") }.count
        return candidates.count == 1 && bindCount == 1 ? candidates[0] : nil
    }

    private struct Resolver {
        let constants: [String: Double]
        let calculations: [String: [String: Any]]

        // Preserve both forms. The source pairs named constants with a
        // rounded ranged multiplier; a scalar here would misstate one form.
        func attackRangeBranches() -> (ranged: Double, melee: Double)? {
            let keys = calculations.keys.filter { $0.lowercased() == "rangeincrease" || $0.lowercased() == hashKey("rangeincrease") }
            guard keys.count == 1, constants["rangeincrease"] == nil, let key = keys.first,
                  let calc = calculations[key], calc["__type"] as? String == "{e9a3c91d}",
                  Set(calc.keys).isSubset(of: ["__type", "mFormulaParts", "mRangedMultiplier", "ResultModifier", "mSimpleTooltipCalculationDisplay", "mExpandedTooltipCalculationDisplay"]),
                  calc["ResultModifier"] == nil || number(calc["ResultModifier"]) == 2,
                  let parts = calc["mFormulaParts"] as? [[String: Any]], parts.count == 1,
                  let base = parts.first, base["__type"] as? String == "NumberCalculationPart",
                  let multiplier = calc["mRangedMultiplier"] as? [String: Any], multiplier["__type"] as? String == "NumberCalculationPart",
                  let factor = number(multiplier["mNumber"]), factor > 0,
                  let ranged = constants["rangedrangeincrease"], let melee = constants["meleerangeincrease"],
                  (1...1000).contains(ranged), (1...1000).contains(melee), number(base["mNumber"]) == melee,
                  (melee * factor).rounded() == ranged else { return nil }
            return (ranged, melee)
        }
        func value(_ name: String, seen: Set<String> = [], depth: Int = 0) -> Scalar? {
            guard depth <= 8, name.count <= 160, !seen.contains(name) else { return nil }
            let keys = calculations.keys.filter { $0.lowercased() == name.lowercased() || $0.lowercased() == hashKey(name) }
            // A named and hashed alias together are ambiguous; no precedence guess.
            guard keys.count <= 1 else { return nil }
            if let constant = constants[name.lowercased()] {
                guard keys.isEmpty, constant.isFinite else { return nil }
                return .init(value: constant)
            }
            guard let key = keys.first, let calculation = calculations[key],
                  calculation["__type"] as? String == "GameCalculation",
                  calculation["mRangedMultiplier"] == nil,
                  let parts = calculation["mFormulaParts"] as? [[String: Any]], !parts.isEmpty, parts.count <= 32 else { return nil }
            // Named data values carry no units. Do not add an untyped rate,
            // count and literal together (a real source tooltip does this).
            // Pure numeric sums and explicit product nodes remain evaluable.
            if parts.count > 1 && parts.contains(where: { containsNamedValue($0) }) { return nil }
            let visited = seen.union([name])
            var sum = 0.0
            for part in parts {
                guard let amount = partValue(part, seen: visited, depth: depth + 1) else { return nil }
                sum += amount
            }
            if let multiplier = calculation["mMultiplier"] as? [String: Any] {
                guard let amount = partValue(multiplier, seen: visited, depth: depth + 1) else { return nil }
                sum *= amount
            } else if calculation["mMultiplier"] != nil { return nil }
            guard sum.isFinite, abs(sum) <= 1_000_000 else { return nil }
            return .init(value: sum, percent: calculation["mDisplayAsPercent"] as? Bool == true)
        }
        private func partValue(_ part: [String: Any], seen: Set<String>, depth: Int) -> Double? {
            guard depth <= 8 else { return nil }
            switch part["__type"] as? String {
            case "NumberCalculationPart": return number(part["mNumber"])
            case "NamedDataValueCalculationPart":
                guard let name = part["mDataValue"] as? String else { return nil }
                return constants[name.lowercased()]
            case "ProductOfSubPartsCalculationPart":
                guard let left = part["mPart1"] as? [String: Any], let right = part["mPart2"] as? [String: Any],
                      let a = partValue(left, seen: seen, depth: depth + 1), let b = partValue(right, seen: seen, depth: depth + 1), (a * b).isFinite else { return nil }
                return a * b
            default: return nil // Level, resource, stat, live-counter and opaque terms.
            }
        }
        private func containsNamedValue(_ part: [String: Any], depth: Int = 0) -> Bool {
            guard depth <= 8 else { return true }
            if part["__type"] as? String == "NamedDataValueCalculationPart" { return true }
            if let left = part["mPart1"] as? [String: Any], containsNamedValue(left, depth: depth + 1) { return true }
            if let right = part["mPart2"] as? [String: Any], containsNamedValue(right, depth: depth + 1) { return true }
            return false
        }
    }
    private static func number(_ raw: Any?) -> Double? {
        guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite,
              abs(value.doubleValue) <= 1_000_000 else { return nil }
        return value.doubleValue
    }
    // CommunityDragon documents BIN identifier hashes as lowercase FNV-1a32:
    // https://github.com/CommunityDragon/Data#bin-hashes
    private static func hashKey(_ name: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in name.lowercased().utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return String(format: "{%08x}", hash)
    }
    private static func format(_ value: Double) -> String {
        let formatter = NumberFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.maximumFractionDigits = 4; formatter.minimumFractionDigits = 0; formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? "[unknown value]"
    }
}
