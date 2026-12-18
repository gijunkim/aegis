import Foundation
import CoreFoundation

public enum MayhemCatalogError: Error, LocalizedError {
    case invalid(String)
    public var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}

/// Decodes externally fetched game catalogs. This module never performs I/O.
/// Stats and source class labels are retained separately from text inferences.
public enum MayhemCatalogDecoder {
    public static let maximumBytes = 20 * 1_024 * 1_024

    public static func items(from data: Data) throws -> [Int: MayhemItem] {
        let root = try object(data)
        guard let records = root["data"] as? [String: Any], records.count <= 5_000 else {
            throw MayhemCatalogError.invalid("Expected a bounded item catalog.")
        }
        var exclusiveGroups = Set<String>()
        for group in root["groups"] as? [[String: Any]] ?? [] {
            let maximum = (group["MaxGroupOwnable"] as? String).flatMap(Int.init) ?? integer(group["MaxGroupOwnable"])
            if maximum == 1, let id = group["id"] as? String { exclusiveGroups.insert(id) }
        }
        var result: [Int: MayhemItem] = [:]
        for (key, value) in records {
            guard let id = Int(key), id > 0, let item = value as? [String: Any],
                  let name = item["name"] as? String, !name.isEmpty else { continue }
            let rawTags = item["tags"] as? [String] ?? []
            var tags = Set<MechanicTag>()
            for raw in rawTags { if let tag = itemTagMap[raw] { tags.insert(tag) } }
            var stats: [String: Double] = [:]
            for (key, value) in item["stats"] as? [String: Any] ?? [:] {
                guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite else { continue }
                stats[key] = number.doubleValue
                if number.doubleValue > 0, let tag = statTagMap[key] { tags.insert(tag) }
            }
            let gold = item["gold"] as? [String: Any] ?? [:]
            let total = integer(gold["total"]) ?? 0
            let components = (item["from"] as? [String] ?? []).compactMap(Int.init)
            let into = item["into"] as? [String] ?? []
            let maps = (item["maps"] as? [String: Bool] ?? [:]).filter(\.value).compactMap { Int($0.key) }.sorted()
            let rawGroup = item["group"] as? String
            // Boots are one inventory category even when Data Dragon omits the
            // per-item group field. Keeping them together prevents two pairs.
            let group = rawTags.contains("Boots") ? "Boots" : rawGroup.flatMap { exclusiveGroups.contains($0) ? $0 : nil }
            let purchasable = (gold["purchasable"] as? Bool ?? false) && (item["inStore"] as? Bool ?? true)
                && !(item["hideFromAll"] as? Bool ?? false) && total > 0
                && !(item["consumed"] as? Bool ?? false) && !rawTags.contains("Consumable")
                && integer(item["specialRecipe"]) == nil
            let depth = integer(item["depth"]) ?? 0
            result[id] = MayhemItem(id: id, name: String(name.prefix(160)),
                effect: plainText(item["description"] as? String ?? item["plaintext"] as? String ?? ""),
                tags: tags.sorted { $0.rawValue < $1.rawValue }, evidence: .source, totalCost: max(0, min(total, 100_000)),
                componentIDs: Array(components.prefix(10)), exclusiveGroup: group, purchasable: purchasable,
                maps: maps, isFinished: id != MayhemItemID.shatteredArmguard && (into.isEmpty || depth >= 3 || (rawTags.contains("Boots") && !components.isEmpty)),
                requiredChampion: item["requiredChampion"] as? String, stats: stats,
                occupiesBuildSlot: !rawTags.contains("Consumable") && !rawTags.contains("Trinket")
                    && !(item["consumed"] as? Bool ?? false), occupiesInventorySlot: !rawTags.contains("Trinket"))
        }
        guard !result.isEmpty else { throw MayhemCatalogError.invalid("Item catalog contained no readable records.") }
        return result
    }

    /// Data Dragon map 12 includes other ARAM variants and conditional unlocks.
    /// Intersect the actual KIWI item lists with shop availability and explicit
    /// purchase requirements in the matching client item data. Keep all records
    /// for inventory facts, but fail closed for recommendation eligibility.
    public static func applyingKiwiShop(items: [Int: MayhemItem], mapData: Data,
                                        itemData: Data) throws -> [Int: MayhemItem] {
        let map = try object(mapData), definitions = try object(itemData)
        guard let mode = map["Maps/Shipping/Map12/Modes/KIWI"] as? [String: Any],
              let references = mode["itemLists"] as? [String], !references.isEmpty, references.count <= 100 else {
            throw MayhemCatalogError.invalid("Current KIWI shop lists are unavailable.")
        }
        var modeItems = Set<Int>()
        for reference in references {
            guard let list = map[reference] as? [String: Any], list["__type"] as? String == "GameModeItemList",
                  let values = list["mItems"] as? [String], values.count <= 2_000 else {
                throw MayhemCatalogError.invalid("A KIWI shop item list is missing or malformed.")
            }
            for value in values {
                guard value.hasPrefix("Items/"), let id = Int(value.dropFirst(6)), id > 0 else {
                    throw MayhemCatalogError.invalid("Malformed KIWI item reference.")
                }
                modeItems.insert(id)
            }
        }
        guard !modeItems.isEmpty else { throw MayhemCatalogError.invalid("The KIWI shop pool is empty.") }
        var result = items
        for (id, var item) in items {
            item.purchaseFormID = nil
            item.requiredAttackForm = nil
            item.isMayhemShopVerified = false
            guard let definition = definitions["Items/\(id)"] as? [String: Any], definition["__type"] as? String == "ItemData" else {
                item.purchasable = false; result[id] = item; continue
            }
            let availability = definition["mItemDataAvailability"] as? [String: Any]
            item.passiveScalingStats = passiveScalingStats(definition)
            if let penetration = definition["mFlatMagicPenetrationMod"] as? NSNumber,
               CFGetTypeID(penetration) != CFBooleanGetTypeID(), penetration.doubleValue.isFinite,
               penetration.doubleValue > 0, penetration.doubleValue <= 100 {
                item.stats["FlatMagicPenetration"] = penetration.doubleValue
            }
            if let lethality = definition["PhysicalLethality"] as? NSNumber,
               CFGetTypeID(lethality) != CFBooleanGetTypeID(), lethality.doubleValue.isFinite,
               lethality.doubleValue > 0, lethality.doubleValue <= 100 {
                item.stats["Lethality"] = lethality.doubleValue
            }
            for (key, name) in [("mPercentMagicPenetrationMod", "MagicPenetrationFraction"),
                                ("mPercentArmorPenetrationMod", "ArmorPenetrationFraction"),
                                ("mFlatCritDamageMod", "FlatCritDamageMod")] {
                if let number = definition[key] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                   number.doubleValue.isFinite, number.doubleValue > 0, number.doubleValue <= 1 {
                    item.stats[name] = number.doubleValue
                }
            }
            // Cross-check the target and threshold in the patch tooltip before
            // using named constants that may mean something else on another item.
            let effect = item.effect.lowercased()
            if effect.contains("bonus damage against champions based on their bonus health"),
               effect.contains("maximum damage bonus reached at"),
               let values = definition["mDataValues"] as? [[String: Any]] {
                func constant(_ name: String) -> Double? {
                    let entries = values.filter { $0["mName"] as? String == name }
                    guard entries.count == 1, let value = entries[0]["mValue"] as? NSNumber,
                          CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite else { return nil }
                    return value.doubleValue
                }
                if let cap = constant("MaxBonusHealth"), cap > 0, cap <= 100_000,
                   let bonus = constant("MaxBonusDamagePercent"), bonus > 0, bonus <= 1 {
                    item.stats["TargetBonusHealthThreshold"] = cap
                    item.stats["MaxBonusDamageVsHealth"] = bonus
                }
            }
            if let haste = definition["mAbilityHasteMod"] as? NSNumber,
               CFGetTypeID(haste) != CFBooleanGetTypeID(), haste.doubleValue.isFinite,
               (0...1_000).contains(haste.doubleValue) {
                item.stats["AbilityHaste"] = haste.doubleValue
                if haste.doubleValue > 0 && !item.tags.contains(.haste) { item.tags.append(.haste) }
            }
            item.isMayhemShopVerified = modeItems.contains(id) && availability?["mInStore"] as? Bool == true
            item.sourceCooldownSeconds = item.isMayhemShopVerified ? listedItemCooldown(definition) : nil
            if let forms = definition["mRequiredPurchaseIdentities"] as? [String], forms.count == 1 {
                item.requiredAttackForm = .init(rawValue: forms[0])
            }
            let positiveRequirementKeys = ["mRequiredSpellName", "mRequiredBuffCurrencyName", "mRequiredBuffCurrencyCost",
                                           "mRequiredPurchaseIdentities", "requiredItemLinks"]
            let hasUnknownRequirement = positiveRequirementKeys.contains { key in
                if key == "mRequiredPurchaseIdentities", item.requiredAttackForm != nil { return false }
                guard let value = definition[key] else { return false }
                if let text = value as? String { return !text.isEmpty }
                if let array = value as? [Any] { return !array.isEmpty }
                return true
            }
            let consumed = (definition["consumed"] as? Bool ?? false) || (definition["consumeOnAcquire"] as? Bool ?? false)
            item.purchasable = item.purchasable && item.isMayhemShopVerified && !consumed && !hasUnknownRequirement
            item.minimumLevel = integer(definition["mRequiredLevel"]) ?? 0
            if let champion = definition["mRequiredChampion"] as? String, !champion.isEmpty { item.requiredChampion = champion }
            var groups = Set<String>()
            var groupDataComplete = true
            for reference in definition["mItemGroups"] as? [String] ?? [] {
                guard let group = definitions[reference] as? [String: Any], group["__type"] as? String == "ItemGroup" else {
                    groupDataComplete = false; continue
                }
                // A Poro-Snax row lacks Data Dragon's Trinket tag. The KIWI
                // group fixes its slot at 6; role quest groups can use slot 8.
                if let first = integer(group["mInventorySlotMin"]), first >= 6,
                   let last = integer(group["mInventorySlotMax"]), last >= first {
                    item.occupiesInventorySlot = false
                    item.occupiesBuildSlot = false
                }
                if integer(group["mMaxGroupOwnable"]) == 1 { groups.insert(reference) }
            }
            item.exclusiveGroups = groups.sorted()
            // Avoid mixing the Data Dragon category name with the authoritative
            // group reference; exact references are used consistently for all.
            item.exclusiveGroup = nil
            if !groupDataComplete { item.purchasable = false }
            result[id] = item
        }
        // Guide slots record an equipped Tear evolution. Validate its shop
        // purchase only after both sides have passed the mode-specific checks.
        for id in modeItems {
            guard let evolved = result[id], !evolved.isMayhemShopVerified, !evolved.purchasable,
                  evolved.isFinished, evolved.maps.contains(12),
                  let definition = definitions["Items/\(id)"] as? [String: Any],
                  definition["__type"] as? String == "ItemData",
                  let purchaseID = integer(definition["specialRecipe"]), let purchase = result[purchaseID],
                  purchase.isMayhemShopVerified, purchase.purchasable, purchase.isFinished, purchase.maps.contains(12),
                  purchase.componentIDs.contains(MayhemItemID.tearOfTheGoddess), purchase.allExclusiveGroups.contains("Items/ItemGroups/TearItems") else { continue }
            result[id]?.purchaseFormID = purchaseID
        }
        return result
    }

    private static func passiveScalingStats(_ definition: [String: Any]) -> [MayhemScalingStat]? {
        let calculations = definition["mItemCalculations"] as? [String: [String: Any]] ?? [:]
        let coefficients = definition["mDataValues"] as? [[String: Any]] ?? []
        var stats = Set<MayhemScalingStat>()
        for calculation in calculations.values {
            for part in calculation["mFormulaParts"] as? [[String: Any]] ?? [] {
                let coefficient: Double?
                switch part["__type"] as? String {
                case "StatByCoefficientCalculationPart":
                    coefficient = part["mCoefficient"] as? Double
                case "StatByNamedDataValueCalculationPart":
                    guard let name = part["mDataValue"] as? String else { continue }
                    coefficient = coefficients.first { $0["mName"] as? String == name }?["mValue"] as? Double
                default: continue
                }
                guard let coefficient, coefficient.isFinite, coefficient > 0 else { continue }
                // Riot client stat enums: AP and total are zero-valued defaults.
                switch (part["mStat"] as? Int ?? 0, part["mStatFormula"] as? Int ?? 0) {
                case (0, 0): stats.insert(.abilityPower)
                case (2, 0): stats.insert(.totalAD)
                case (2, 1): stats.insert(.baseAD)
                case (2, 2): stats.insert(.bonusAD)
                default: continue
                }
            }
        }
        return stats.isEmpty ? nil : stats.sorted { $0.rawValue < $1.rawValue }
    }

    public static func champions(from data: Data) throws -> [String: MayhemChampion] {
        let root = try object(data)
        guard let records = root["data"] as? [String: Any], records.count <= 1_000 else {
            throw MayhemCatalogError.invalid("Expected a bounded champion catalog.")
        }
        var result: [String: MayhemChampion] = [:]
        for (key, value) in records {
            guard let champion = value as? [String: Any], let name = champion["name"] as? String else { continue }
            let classes = champion["tags"] as? [String] ?? []
            let tags = classes.compactMap { championClassMap[$0] }
            let normalized = normalizeChampionKey(champion["id"] as? String ?? key)
            guard !normalized.isEmpty else { continue }
            result[normalized] = MayhemChampion(key: normalized, name: String(name.prefix(160)),
                effect: "Source classes: " + classes.joined(separator: ", "), tags: tags, evidence: .source)
            if let stats = champion["stats"] as? [String: Any] {
                func number(_ key: String, _ range: ClosedRange<Double>) -> Double? {
                    guard let n = stats[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                          range.contains(n.doubleValue) else { return nil }
                    return n.doubleValue
                }
                if let armor = number("armor", 0...300), let armorGrowth = number("armorperlevel", 0...30),
                   let mr = number("spellblock", 0...300), let mrGrowth = number("spellblockperlevel", 0...30) {
                    result[normalized]?.defenseStats = .init(armor: armor, armorGrowth: armorGrowth,
                        mr: mr, mrGrowth: mrGrowth, health: number("hp", 1...5000), healthGrowth: number("hpperlevel", 0...500))
                }
                result[normalized]?.baseAttackSpeed = number("attackspeed", 0.1...3)
                result[normalized]?.baseAttackRange = number("attackrange", 50...1_000)
                result[normalized]?.attackSpeedRatio = number("attackspeedratio", 0.1...3)
            }
            if let resource = champion["partype"] as? String, !resource.isEmpty, resource.utf8.count <= 64 {
                result[normalized]?.resourceType = resource
            }
        }
        guard !result.isEmpty else { throw MayhemCatalogError.invalid("Champion catalog contained no readable records.") }
        return result
    }

    /// The public augment index often has names but no mechanic
    /// descriptions. In that case the ID/name remain usable for recognition,
    /// while the effect and tags stay unknown. No name-based kit guessing.
    public static func augments(from data: Data) throws -> [Int: MayhemAugment] {
        guard !data.isEmpty, data.count <= maximumBytes else { throw MayhemCatalogError.invalid("Augment catalog size is invalid.") }
        let value = try JSONSerialization.jsonObject(with: data)
        let records: [[String: Any]]
        if let array = value as? [[String: Any]] { records = array }
        else if let root = value as? [String: Any], let array = root["augments"] as? [[String: Any]] { records = array }
        else { throw MayhemCatalogError.invalid("Expected a game augment array.") }
        guard records.count <= 10_000 else { throw MayhemCatalogError.invalid("Too many augment records.") }
        var result: [Int: MayhemAugment] = [:]
        for record in records {
            guard let id = integer(record["id"]), id > 0,
                  let name = (record["nameTRA"] as? String) ?? (record["name"] as? String), !name.isEmpty else { continue }
            let effect = ["description", "descriptionTRA", "summaryDescription", "tooltip"]
                .compactMap { record[$0] as? String }.map(plainText).first { !$0.isEmpty } ?? ""
            let tags = inferredTags(from: effect)
            result[id] = MayhemAugment(id: id, name: String(name.prefix(160)), effect: effect,
                tags: tags, evidence: effect.isEmpty ? .unknown : .inferred)
        }
        return result
    }

    /// Resolves the actual KIWI pool and localized spell effects, rather than
    /// assuming the shared Arena augment index contains current Mayhem mechanics.
    public static func kiwiAugments(gameData: Data, strings: Data) throws -> [Int: MayhemAugment] {
        let game = try object(gameData)
        guard !strings.isEmpty, strings.count <= 64 * 1_024 * 1_024,
              let stringRoot = try JSONSerialization.jsonObject(with: strings) as? [String: Any],
              let entries = stringRoot["entries"] as? [String: String] else {
            throw MayhemCatalogError.invalid("Expected a bounded game string table.")
        }
        let lists = game.values.compactMap { ($0 as? [String: Any])?["AugmentList"] as? [String] }
        guard lists.count == 1, let list = lists.first, list.count <= 1_000 else {
            throw MayhemCatalogError.invalid("Expected one unambiguous KIWI augment pool.")
        }
        let table = MayhemStringTable(entries: entries)
        func localized(_ key: Any?) -> String? {
            guard let key = key as? String, let value = table[key], !value.isEmpty else { return nil }
            return value
        }
        var result: [Int: MayhemAugment] = [:]
        for reference in list {
            guard let record = game[reference] as? [String: Any], record["__type"] as? String == "AugmentData",
                  record["Enabled"] as? Bool != false, let id = integer(record["AugmentPlatformId"]), id > 0,
                  let name = localized(record["NameTra"]) else { continue }
            var constants: [String: Double] = [:]
            var sourceSpell: [String: Any] = [:]
            if let rootName = record["RootSpell"] as? String,
               let root = game[rootName] as? [String: Any], let spell = root["mSpell"] as? [String: Any] {
                sourceSpell = spell
                var seenConstants = Set<String>(), duplicateConstants = Set<String>()
                for entry in spell["DataValues"] as? [[String: Any]] ?? [] {
                    guard let key = entry["name"] as? String else { continue }
                    let normalized = key.lowercased()
                    if !seenConstants.insert(normalized).inserted { duplicateConstants.insert(normalized) }
                    guard let values = entry["values"] as? [NSNumber], !values.isEmpty, values.count <= 32,
                          values.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite }),
                          let value = values.first?.doubleValue,
                          values.allSatisfy({ abs($0.doubleValue - value) < 0.0000001 }) else { continue }
                    constants[normalized] = value
                }
                for key in duplicateConstants { constants.removeValue(forKey: key) }
            }
            let raw = localized(record["AugmentTooltipTra"]) ?? localized(record["DescriptionTra"]) ?? ""
            let recovered = MayhemAugmentTextDecoder.decode(tooltip: raw,
                summary: localized(record["DescriptionTra"]) ?? "", record: record,
                spell: sourceSpell, constants: constants, entries: table)
            let effect = recovered.effect
            let tags = inferredTags(from: effect)
            let conversion = MayhemAugmentSemantics.statConversion(record: record, tags: tags, constants: constants)
            guard result[id] == nil else { throw MayhemCatalogError.invalid("Duplicate enabled KIWI augment ID.") }
            var augment = MayhemAugment(id: id, name: plainText(name), effect: effect,
                tags: tags, evidence: effect.isEmpty ? .unknown : .inferred, statConversion: conversion)
            // Zero is omitted in the game serialization. A malformed field is
            // different from an omitted default. Unknown tiers stay unscored.
            let rarity = record["rarity"] == nil ? 0 : integer(record["rarity"])
            if let rarity { augment.rarity = [0: "Silver", 1: "Gold", 2: "Prismatic"][rarity] }
            augment.boundAbilitySlot = recovered.boundAbilitySlot
            augment.requiresAbilityBinding = recovered.requiresAbilityBinding
            augment.sourceSummary = recovered.sourceSummary
            augment.linkedItemIDs = MayhemAugmentSemantics.linkedItemIDs(ruleID: record["AugmentNameId"] as? String, effect: effect)
            augment.statRules = MayhemAugmentSemantics.derivedStatRules(record: record,
                summary: plainText(localized(record["DescriptionTra"]) ?? ""), tooltip: plainText(raw),
                constants: constants, spell: sourceSpell)
            augment.attackAPRatio = MayhemAugmentSemantics.attackAPRatio(record: record,
                summary: plainText(localized(record["DescriptionTra"]) ?? ""), constants: constants, spell: sourceSpell)
            result[id] = augment
        }
        guard !result.isEmpty else { throw MayhemCatalogError.invalid("No enabled KIWI augment effects could be resolved.") }
        return result
    }

    // Kit and item descriptions are revisited by every candidate and guide.
    // Cache only literal catalog text, never a player's build or match state.
    // Using the complete text as the key keeps patched effects independent.
    private final class InferredTags {
        let value: [MechanicTag]
        init(_ value: [MechanicTag]) { self.value = value }
    }
    private static let tagCache: NSCache<NSString, InferredTags> = {
        let cache = NSCache<NSString, InferredTags>()
        cache.countLimit = 1_024
        cache.totalCostLimit = 2 * 1_024 * 1_024
        return cache
    }()

    public static func inferredTags(from description: String) -> [MechanicTag] {
        guard !description.isEmpty else { return [] }
        guard description.utf8.count <= 8_192 else { return parseTags(from: description) }
        let key = description as NSString
        if let tags = tagCache.object(forKey: key) { return tags.value }
        let tags = parseTags(from: description)
        tagCache.setObject(InferredTags(tags), forKey: key, cost: description.utf8.count)
        return tags
    }

    /// Conservative literal text signals. These are explicitly inferred, not a
    /// claim that the description fully specifies a champion or augment mechanic.
    private static func parseTags(from description: String) -> [MechanicTag] {
        let text = plainText(description).lowercased()
        let rules: [(String, MechanicTag)] = [
            ("critical strike", .criticalStrike), ("critically strike", .criticalStrike),
            ("armor penetration", .armorPenetration),
            ("magic penetration", .magicPenetration), ("grievous wounds", .antiHeal),
            ("wounds", .antiHeal), ("life steal", .lifesteal), ("lifesteal", .lifesteal),
            ("physical damage", .physicalDamage), ("magic damage", .magicDamage), ("true damage", .trueDamage),
            ("maximum health", .health), ("max health", .health), ("your abilities", .spell),
            ("your attacks", .attack), ("basic attacks", .attack), ("shield", .shielding),
            ("healing", .healing), ("heal you", .healing), ("tenacity", .tenacity)
        ]
        var result = Set<MechanicTag>()
        for (phrase, tag) in rules where text.contains(phrase) { result.insert(tag) }
        // A substring search for "on hit" also matches "champion hit".
        // Require the complete mechanic phrase, not the end of another word.
        let hitText = text.contains("missile splits") ? text.replacingOccurrences(of: "missile splits into two on hit", with: "missile splits") : text
        if hitText.contains("hit"), hitText.range(of: #"\bon(?:-|\s+)hit\b"#, options: .regularExpression) != nil { result.insert(.onHit) }
        let statPhrases: [(String, MechanicTag)] = [
            ("attack speed", .attackSpeed), ("attack damage", .attackDamage), ("ability power", .abilityPower),
            ("ability haste", .haste), ("magic resist", .magicResist), ("armor", .armor), ("movement speed", .movementSpeed)
        ]
        for (phrase, tag) in statPhrases where text.contains(phrase) {
            let pattern = #"\b(gain|grants?|giving|increases?|increased|bonus|additional|have)\b[^.]{0,60}\b"# + NSRegularExpression.escapedPattern(for: phrase) + #"\b"#
            if text.range(of: pattern, options: .regularExpression) != nil { result.insert(tag) }
        }
        if text.contains("convert"), text.range(of: #"convert[^.]{0,100}attack damage[^.]{0,40} to [^.]{0,60}ability power"#, options: .regularExpression) != nil {
            result.insert(.convertsADToAP)
        }
        if text.contains("convert"), text.range(of: #"convert[^.]{0,100}ability power[^.]{0,40} to [^.]{0,60}attack damage"#, options: .regularExpression) != nil {
            result.insert(.convertsAPToAD)
        }
        if result.contains(.health), text.range(of: #"\breduce (?:your )?max(?:imum)? health by\b"#, options: .regularExpression) != nil { result.remove(.health) }
        // A debuff or penetration effect is not a grant of a defensive stat.
        if result.contains(.attackSpeed), text.range(of: #"(reduce|reduces|reducing|steal|steals)[^.]{0,45}attack speed"#, options: .regularExpression) != nil { result.remove(.attackSpeed) }
        if text.contains("armor penetration") && !text.contains("bonus armor") { result.remove(.armor) }
        return result.sorted { $0.rawValue < $1.rawValue }
    }

    public static func normalizeChampionKey(_ key: String) -> String {
        let value = key.replacingOccurrences(of: "game_character_displayname_", with: "").lowercased().filter { $0.isLetter || $0.isNumber }
        return value == "monkeyking" ? "wukong" : value
    }

    /// Data Dragon orders a champion's four abilities Q/W/E/R. Preserve the
    /// slot even when an earlier spell lacks localized text.
    public static func applyUltimate(from spells: [[String: Any]], to champion: inout MayhemChampion) {
        champion.ultimateDescription = nil
        champion.ultimateBaseCooldownSecondsByRank = nil
        guard spells.count == 4 else { return }
        let ultimate = spells[3]
        let description = plainText(ultimate["description"] as? String ?? "")
        if !description.isEmpty {
            let name = plainText(ultimate["name"] as? String ?? "")
            champion.ultimateDescription = name.isEmpty ? description : name + ": " + description
        }
        // Rank arrays can differ for transforms. Zero/placeholder values carry
        // no reliable cooldown information. Never substitute cast range here.
        if let cooldowns = ultimate["cooldown"] as? [NSNumber], (1...6).contains(cooldowns.count),
           cooldowns.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite && $0.doubleValue > 0 && $0.doubleValue < 1000 }) {
            champion.ultimateBaseCooldownSecondsByRank = cooldowns.map(\.doubleValue)
        }
    }

    public static func plainText(_ html: String) -> String {
        String(html.prefix(20_000))
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty, data.count <= maximumBytes else { throw MayhemCatalogError.invalid("Catalog size is invalid.") }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MayhemCatalogError.invalid("Expected a catalog object.")
        }
        return root
    }
    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              (0...1_000_000).contains(number.doubleValue) else { return nil }
        return number.intValue
    }
    private static let championClassMap: [String: MechanicTag] = [
        "Mage": .mage, "Marksman": .marksman, "Tank": .tank, "Support": .support, "Fighter": .fighter, "Assassin": .assassin
    ]
    private static let itemTagMap: [String: MechanicTag] = [
        "Damage": .attackDamage, "SpellDamage": .abilityPower, "AttackSpeed": .attackSpeed,
        "CriticalStrike": .criticalStrike, "Armor": .armor, "SpellBlock": .magicResist,
        "Health": .health, "Mana": .mana, "CooldownReduction": .haste, "AbilityHaste": .haste,
        "LifeSteal": .lifesteal, "HealthRegen": .regeneration, "MagicPenetration": .magicPenetration,
        "ArmorPenetration": .armorPenetration, "NonbootsMovement": .movementSpeed, "Tenacity": .tenacity
    ]
    private static let statTagMap: [String: MechanicTag] = [
        "FlatPhysicalDamageMod": .attackDamage, "FlatMagicDamageMod": .abilityPower,
        "PercentAttackSpeedMod": .attackSpeed, "FlatCritChanceMod": .criticalStrike,
        "FlatArmorMod": .armor, "FlatSpellBlockMod": .magicResist, "FlatHPPoolMod": .health,
        "FlatMPPoolMod": .mana, "PercentLifeStealMod": .lifesteal, "FlatHPRegenMod": .regeneration,
        "FlatMovementSpeedMod": .movementSpeed, "PercentMovementSpeedMod": .movementSpeed
    ]
}
