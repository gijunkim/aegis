import Foundation

public enum Freshness: String, Codable, CaseIterable, Sendable {
    case illustrative, current, stale, unknown
}

public enum DamageType: String, Codable, CaseIterable, Sendable {
    case physical, magic, mixed, unknown
}

public enum Confidence: String, Codable, Sendable { case low, medium }

public struct Combatant: Codable, Equatable, Sendable {
    public var champion: String
    public var role: String
    public var damage: DamageType
    public var tags: [String]
    public var visibleItemTags: [String]
    public init(champion: String, role: String = "unspecified", damage: DamageType = .unknown,
                tags: [String] = [], visibleItemTags: [String] = []) {
        self.champion = champion; self.role = role; self.damage = damage
        self.tags = tags; self.visibleItemTags = visibleItemTags
    }
}

public struct Augment: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var effect: String
    public var tags: [String]
    public init(id: String, name: String, effect: String, tags: [String] = []) {
        self.id = id; self.name = name; self.effect = effect; self.tags = tags
    }
}

public struct Component: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var cost: Int
    public init(id: String, name: String, cost: Int) { self.id = id; self.name = name; self.cost = cost }
}

public struct Item: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var cost: Int
    public var effect: String
    public var tags: [String]
    public var components: [Component]
    public var exclusiveGroup: String?
    public init(id: String, name: String, cost: Int, effect: String, tags: [String] = [],
                components: [Component] = [], exclusiveGroup: String? = nil) {
        self.id = id; self.name = name; self.cost = cost; self.effect = effect; self.tags = tags
        self.components = components; self.exclusiveGroup = exclusiveGroup
    }
}

/// An explicitly authored, offline example. No player identifiers, client handles,
/// credentials, images, inferred selections, or live-client data belong in this schema.
public struct Scenario: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var title: String
    public var patch: String
    public var sourceLabel: String
    public var freshness: Freshness
    public var champion: String
    public var selfTags: [String]
    public var gold: Int
    public var ownedItemIDs: [String]
    public var allies: [Combatant]
    public var enemies: [Combatant]
    public var heldAugments: [Augment]
    public var offeredAugments: [Augment]
    public var items: [Item]

    public init(schemaVersion: Int = 1, title: String, patch: String, sourceLabel: String,
                freshness: Freshness = .unknown, champion: String, selfTags: [String] = [],
                gold: Int = 0, ownedItemIDs: [String] = [], allies: [Combatant] = [],
                enemies: [Combatant] = [], heldAugments: [Augment] = [],
                offeredAugments: [Augment] = [], items: [Item] = []) {
        self.schemaVersion = schemaVersion; self.title = title; self.patch = patch
        self.sourceLabel = sourceLabel; self.freshness = freshness; self.champion = champion
        self.selfTags = selfTags; self.gold = gold; self.ownedItemIDs = ownedItemIDs
        self.allies = allies; self.enemies = enemies; self.heldAugments = heldAugments
        self.offeredAugments = offeredAugments; self.items = items
    }

    /// The caller must explicitly choose the offer. No screen disappearance or
    /// recommendation result is interpreted as a selection.
    public mutating func chooseAugment(id: String) throws {
        try ScenarioDecoder.validate(self)
        guard heldAugments.count < 8,
              !heldAugments.contains(where: { $0.id == id }),
              offeredAugments.filter({ $0.id == id }).count == 1,
              let choice = offeredAugments.first(where: { $0.id == id }) else {
            throw ScenarioError.invalid("That offer is duplicated, already held, missing, or exceeds the held-augment limit.")
        }
        heldAugments.append(choice)
        offeredAugments = []
    }

    /// The same bounded catalog pool used by the deterministic baseline and by
    /// any separately opted-in explanation service. Invalid scenarios fail closed.
    public var allowedNextItems: [Item] {
        do { try ScenarioDecoder.validate(self) } catch { return [] }
        let owned = Set(ownedItemIDs)
        let ownedGroups = Set(items.filter { owned.contains($0.id) }.compactMap(\.exclusiveGroup))
        return items.filter { item in
            !owned.contains(item.id)
                && (item.exclusiveGroup.map { !ownedGroups.contains($0) } ?? true)
                && !item.effect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !Set(item.tags.map { $0.lowercased() }).intersection(CoachEngine.supportedTags).isEmpty
        }
    }

    /// Rejects unsupported recommendations before a caller can display them.
    /// Affordability is separate: a route is a plan, never a claim of purchase.
    public func validateRoute(itemIDs: [String]) throws {
        try ScenarioDecoder.validate(self)
        guard (1...2).contains(itemIDs.count), Set(itemIDs).count == itemIDs.count else {
            throw ScenarioError.invalid("A route must contain one or two distinct item IDs.")
        }
        let allowed = Dictionary(uniqueKeysWithValues: allowedNextItems.map { ($0.id, $0) })
        let route = itemIDs.compactMap { allowed[$0] }
        guard route.count == itemIDs.count else {
            throw ScenarioError.invalid("Route contains an unknown, owned, excluded or unmodeled item.")
        }
        let groups = route.compactMap(\.exclusiveGroup)
        guard Set(groups).count == groups.count else {
            throw ScenarioError.invalid("Route items belong to the same exclusive group.")
        }
    }
}

public enum ScenarioError: Error, LocalizedError, Equatable {
    case invalid(String)
    public var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

public enum ScenarioDecoder {
    public static let maximumBytes = 262_144

    public static func decode(_ data: Data) throws -> Scenario {
        guard !data.isEmpty, data.count <= maximumBytes else {
            throw ScenarioError.invalid("Scenario files must be nonempty and at most 256 KiB.")
        }
        do {
            let object = try JSONSerialization.jsonObject(with: data)
            try checkShape(object)
            let scenario = try JSONDecoder().decode(Scenario.self, from: data)
            try validate(scenario)
            return scenario
        } catch let error as ScenarioError { throw error }
        catch { throw ScenarioError.invalid("Invalid scenario JSON. Use the exported example's schema and field types.") }
    }

    public static func encode(_ scenario: Scenario) throws -> Data {
        try validate(scenario)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(scenario)
        guard data.count <= maximumBytes else { throw ScenarioError.invalid("Scenario exceeds 256 KiB.") }
        return data
    }

    public static func validate(_ scenario: Scenario) throws {
        guard scenario.schemaVersion == 1 else { throw ScenarioError.invalid("Unsupported scenario schema version.") }
        try text(scenario.title, limit: 160, field: "title")
        try text(scenario.patch, limit: 60, field: "patch")
        try text(scenario.sourceLabel, limit: 240, field: "sourceLabel")
        try champion(scenario.champion)
        try tags(scenario.selfTags)
        guard (0...100_000).contains(scenario.gold) else { throw ScenarioError.invalid("Gold must be between 0 and 100,000.") }
        guard scenario.allies.count <= 4, scenario.enemies.count <= 5 else {
            throw ScenarioError.invalid("Use at most four allies and five enemies; the player's champion is separate.")
        }
        for player in scenario.allies + scenario.enemies {
            try champion(player.champion); try text(player.role, limit: 60, field: "role")
            try tags(player.tags); try tags(player.visibleItemTags)
        }
        guard scenario.heldAugments.count <= 8, scenario.offeredAugments.count <= 3,
              scenario.items.count <= 80, scenario.ownedItemIDs.count <= 12 else {
            throw ScenarioError.invalid("Limits: 8 held augments, 3 offers, 80 catalog items and 12 owned item IDs.")
        }
        try unique(scenario.heldAugments.map(\.id), field: "held augment IDs")
        // Duplicate offers remain visible as ineligible advice, so an ambiguous
        // imported offer cannot silently become an accepted selection.
        for augment in scenario.heldAugments + scenario.offeredAugments {
            try identifier(augment.id); try text(augment.name, limit: 120, field: "augment name")
            try text(augment.effect, limit: 1_500, field: "augment effect", allowEmpty: true)
            try tags(augment.tags)
        }
        try unique(scenario.items.map(\.id), field: "catalog item IDs")
        try unique(scenario.ownedItemIDs, field: "owned item IDs")
        for id in scenario.ownedItemIDs { try identifier(id) }
        let ownedIDs = Set(scenario.ownedItemIDs)
        let ownedGroups = scenario.items.filter { ownedIDs.contains($0.id) }.compactMap(\.exclusiveGroup)
        try unique(ownedGroups, field: "exclusive groups among owned finished items")
        var componentsByID: [String: Component] = [:]
        let itemIDs = Set(scenario.items.map(\.id))
        for item in scenario.items {
            try identifier(item.id); try text(item.name, limit: 120, field: "item name")
            try text(item.effect, limit: 1_500, field: "item effect", allowEmpty: true)
            try tags(item.tags)
            guard (1...30_000).contains(item.cost), item.components.count <= 8 else {
                throw ScenarioError.invalid("Each item needs a cost of 1–30,000 and at most eight components.")
            }
            if let group = item.exclusiveGroup { try identifier(group) }
            try unique(item.components.map(\.id), field: "component IDs within an item")
            for component in item.components {
                try identifier(component.id); try text(component.name, limit: 120, field: "component name")
                guard (1...item.cost).contains(component.cost), !itemIDs.contains(component.id) else {
                    throw ScenarioError.invalid("Component costs must fit their item; component IDs cannot also be finished-item IDs.")
                }
                if let previous = componentsByID[component.id], previous != component {
                    throw ScenarioError.invalid("A shared component ID must have the same name and cost everywhere.")
                }
                componentsByID[component.id] = component
            }
            guard item.components.reduce(0, { $0 + $1.cost }) <= item.cost else {
                throw ScenarioError.invalid("Listed component costs cannot exceed their finished item's cost.")
            }
        }
    }

    private static func text(_ value: String, limit: Int, field: String, allowEmpty: Bool = false) throws {
        guard value.count <= limit, allowEmpty || !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t" }) else {
            throw ScenarioError.invalid("Invalid or oversized \(field).")
        }
    }
    private static func champion(_ value: String) throws {
        try text(value, limit: 80, field: "champion")
        guard !value.contains("#"), !value.contains("@"), !value.contains("://") else {
            throw ScenarioError.invalid("Champion fields accept champion names, not player IDs, email addresses or URLs.")
        }
    }
    private static func identifier(_ value: String) throws {
        guard !value.isEmpty, value.count <= 80,
              value.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.").contains($0) }) else {
            throw ScenarioError.invalid("IDs must use 1–80 ASCII letters, digits, dashes, dots or underscores.")
        }
    }
    private static func tags(_ values: [String]) throws {
        guard values.count <= 24 else { throw ScenarioError.invalid("At most 24 tags are allowed per field.") }
        for value in values { try identifier(value) }
    }
    private static func unique(_ values: [String], field: String) throws {
        guard Set(values).count == values.count else { throw ScenarioError.invalid("Duplicate \(field).") }
    }
    private static func object(_ value: Any, allowed: Set<String>, field: String) throws -> [String: Any] {
        guard let object = value as? [String: Any], Set(object.keys).isSubset(of: allowed) else {
            throw ScenarioError.invalid("Unknown fields in \(field); player identities and live data are not part of this format.")
        }
        return object
    }
    private static func checkShape(_ value: Any) throws {
        let root = try object(value, allowed: ["schemaVersion", "title", "patch", "sourceLabel", "freshness", "champion", "selfTags", "gold", "ownedItemIDs", "allies", "enemies", "heldAugments", "offeredAugments", "items"], field: "scenario")
        for key in ["allies", "enemies"] {
            for entry in root[key] as? [Any] ?? [] {
                _ = try object(entry, allowed: ["champion", "role", "damage", "tags", "visibleItemTags"], field: key)
            }
        }
        for key in ["heldAugments", "offeredAugments"] {
            for entry in root[key] as? [Any] ?? [] {
                _ = try object(entry, allowed: ["id", "name", "effect", "tags"], field: key)
            }
        }
        for entry in root["items"] as? [Any] ?? [] {
            let item = try object(entry, allowed: ["id", "name", "cost", "effect", "tags", "components", "exclusiveGroup"], field: "items")
            for component in item["components"] as? [Any] ?? [] {
                _ = try object(component, allowed: ["id", "name", "cost"], field: "components")
            }
        }
    }
}
