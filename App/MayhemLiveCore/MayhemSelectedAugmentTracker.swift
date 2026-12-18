import Foundation

/// Public static artwork only. No game image, player identity, or game state is serialized here.
public struct MayhemAugmentIcon: Codable, Equatable, Sendable {
    public let id: Int
    public let url: URL
    public let sharedIconIDs: [Int]
    public init(id: Int, url: URL, sharedIconIDs: [Int]) {
        self.id = id; self.url = url; self.sharedIconIDs = sharedIconIDs.sorted()
    }
}

public enum MayhemAugmentIconCatalog {
    public static func decode(kiwiData: Data, patch: String) throws -> [MayhemAugmentIcon] {
        guard patch.range(of: #"^\d{1,3}\.\d{1,3}$"#, options: .regularExpression) != nil,
              !kiwiData.isEmpty, kiwiData.count <= 24 * 1_024 * 1_024,
              let root = try JSONSerialization.jsonObject(with: kiwiData) as? [String: Any] else {
            throw MayhemCatalogError.invalid("Invalid bounded KIWI icon catalog.")
        }
        let lists = root.values.compactMap { ($0 as? [String: Any])?["AugmentList"] as? [String] }
        guard lists.count == 1, let list = lists.first, list.count <= 500 else {
            throw MayhemCatalogError.invalid("Expected one KIWI augment list.")
        }
        var entries: [Int: URL] = [:]
        for reference in list {
            guard let record = root[reference] as? [String: Any], record["__type"] as? String == "AugmentData",
                  record["Enabled"] as? Bool != false,
                  let id = record["AugmentPlatformId"] as? Int, id > 0 else { continue }
            guard entries[id] == nil, let raw = record["AugmentSmallIconPath"] as? String else {
                throw MayhemCatalogError.invalid("Missing or duplicate KIWI icon identity.")
            }
            let path = raw.lowercased()
            let isIconPath = path.hasPrefix("assets/ux/") || path.hasPrefix("assets/maps/particles/kiwi/")
            guard isIconPath, path.hasSuffix(".tex"), path.count < 240,
                  !path.contains(".."), path.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_./-".contains($0)) }),
                  let url = URL(string: "https://raw.communitydragon.org/\(patch)/game/" + path.dropLast(4) + ".png") else {
                throw MayhemCatalogError.invalid("Unsupported public augment icon path.")
            }
            entries[id] = url
        }
        guard !entries.isEmpty else { throw MayhemCatalogError.invalid("No KIWI augment icons.") }
        let groups = Dictionary(grouping: entries.keys, by: { entries[$0]! })
        return entries.keys.sorted().map { MayhemAugmentIcon(id: $0, url: entries[$0]!, sharedIconIDs: groups[entries[$0]!]!) }
    }
}

/// Coordinates are normalized to the game image with bottom-left origin.
public struct MayhemHUDKey: Equatable, Sendable {
    public let key: String
    public let x: Double
    public let y: Double
    public init(key: String, x: Double, y: Double) { self.key = key; self.x = x; self.y = y }
}

public struct MayhemHUDSlot: Equatable, Sendable {
    public let index: Int
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
}

/// The five local augment cells sit immediately left of the champion portrait.
/// Anchor to the player's Q/W/E/R row, never to scoreboard rows or a global image search.
public enum MayhemSelfHUDLayout {
    public static func slots(keys: [MayhemHUDKey], aspect: Double) -> [MayhemHUDSlot] {
        guard aspect.isFinite, (1.2...4).contains(aspect) else { return [] }
        let labels = ["Q", "W", "E", "R"]
        let valid = keys.filter { labels.contains($0.key) && (0.2...0.75).contains($0.x) && (0.015...0.14).contains($0.y) }
        guard (3...4).contains(valid.count), Set(valid.map(\.key)).count == valid.count else { return [] }
        var row = labels.compactMap { label in valid.first { $0.key == label } }
        if row.count == 3, let missing = labels.firstIndex(where: { label in !valid.contains { $0.key == label } }),
           let first = labels.firstIndex(of: row[0].key), let last = labels.firstIndex(of: row[2].key) {
            // One obscured key is recoverable only on an otherwise precise uniform row.
            // Artwork, margins, panel validation and multi-frame confirmation still apply.
            let step = (row[2].x - row[0].x) / Double(last - first)
            let x = row[0].x + Double(missing - first) * step
            guard (0.2...0.75).contains(x), step > 0,
                  abs(row[1].x - row[0].x - (missing == 1 ? 2 : 1) * step) < step * 0.06 else { return [] }
            row.insert(.init(key: labels[missing], x: x, y: row[0].y), at: missing)
        }
        let gaps = (1...3).map { row[$0].x - row[$0 - 1].x }
        let spacing = gaps.reduce(0, +) / 3
        let verticalSpacing = spacing * aspect
        guard (0.025...0.075).contains(verticalSpacing),
              gaps.allSatisfy({ abs($0 / spacing - 1) < 0.15 }),
              row.allSatisfy({ abs($0.y - row[0].y) < verticalSpacing * 0.12 }) else { return [] }
        let side = spacing * 0.76
        let left = row[0].x - spacing * 5.50
        let top = row[0].y + verticalSpacing * 0.50
        let result = (0..<5).map { index in
            MayhemHUDSlot(index: index, x: left + Double(index % 3) * spacing * 0.90,
                          y: top - Double(index / 3) * verticalSpacing * 0.90,
                          width: side, height: side * aspect)
        }
        guard result.allSatisfy({ $0.x - $0.width / 2 > 0 && $0.x + $0.width / 2 < row[0].x &&
            $0.y - $0.height / 2 >= 0 && $0.y + $0.height / 2 < 0.19 }) else { return [] }
        return result
    }
}

public struct MayhemHeldSlotEvidence: Equatable, Sendable {
    public let slot: Int
    public let candidateIDs: [Int]
    public let confidence: Double
    public let margin: Double
    public let isEmpty: Bool
    public init(slot: Int, candidateIDs: [Int] = [], confidence: Double = 0, margin: Double = 0, isEmpty: Bool = false) {
        self.slot = slot; self.candidateIDs = candidateIDs; self.confidence = confidence
        self.margin = margin; self.isEmpty = isEmpty
    }
}

/// Counts only. Never attach captured images, OCR strings or coordinates.
public struct MayhemHUDKeyDiagnostics: Equatable, Sendable {
    public var w = 0, h = 0, lit = 0, examined = 0
    public var q = 0, wKey = 0, e = 0, r = 0, ocr = 0
    public init() {}
}

public struct MayhemHeldPanelObservation: Equatable, Sendable {
    public let epoch: UUID
    public let capturedAt: Date
    public var hudKeyDiag: MayhemHUDKeyDiagnostics?
    public let selfPanelLocated: Bool
    public let choiceVisible: Bool
    public let slots: [MayhemHeldSlotEvidence]
    public let status: String
    public init(epoch: UUID, capturedAt: Date = Date(), selfPanelLocated: Bool = false,
                choiceVisible: Bool = false, slots: [MayhemHeldSlotEvidence] = [], status: String = "Selected augment panel not readable") {
        self.epoch = epoch; self.capturedAt = capturedAt; self.selfPanelLocated = selfPanelLocated
        self.choiceVisible = choiceVisible; self.slots = slots; self.status = status
    }
}

public struct MayhemHeldSelectionState: Equatable, Sendable {
    public let heldAugmentIDs: [Int]
    /// All five slots were independently read repeatedly. False means the list may be incomplete.
    public let isComplete: Bool
    public let status: String
}

/// Offers, hover position, clicks, rerolls and disappearing cards are deliberately not selection evidence.
/// Only repeated observations of the player's own held-augment HUD cells can update this tracker.
public struct MayhemSelectedAugmentTracker: Sendable {
    private struct Streak: Sendable {
        var value: Int?; var count: Int; var first: Date; var last: Date
    }
    public private(set) var epoch: UUID
    private var streaks: [Int: Streak] = [:]
    private var committed: [Int: Int] = [:]
    private var emptySlots = Set<Int>()
    private var lastObservation = Date.distantPast
    private var completeAt = Date.distantPast
    private var latestStatus = "Waiting for visible selected augment icons"
    public init(epoch: UUID = UUID()) { self.epoch = epoch }
    public mutating func reset(epoch: UUID) { self = Self(epoch: epoch) }

    /// A panel from the previous round cannot vouch for the new selection.
    public mutating func beginOffer() {
        completeAt = .distantPast
        streaks.removeAll(keepingCapacity: true)
    }

    @discardableResult
    public mutating func observe(_ observation: MayhemHeldPanelObservation, allowedIDs: Set<Int>, now: Date = Date()) -> MayhemHeldSelectionState {
        guard observation.epoch == epoch, observation.capturedAt > lastObservation,
              now.timeIntervalSince(observation.capturedAt) <= 3,
              observation.capturedAt.timeIntervalSince(now) <= 0.5 else { return state(now: now) }
        lastObservation = observation.capturedAt
        latestStatus = observation.status
        guard observation.selfPanelLocated, !observation.choiceVisible, observation.slots.count == 5,
              Set(observation.slots.map(\.slot)) == Set(0..<5) else {
            streaks = [:]; completeAt = .distantPast
            return state(now: now)
        }
        let ids = observation.slots.compactMap { $0.candidateIDs.count == 1 ? $0.candidateIDs.first : nil }
        let duplicates = Set(ids.filter { id in ids.filter { $0 == id }.count > 1 })
        var stableSlots = Set<Int>()
        for slot in observation.slots {
            let validScore = slot.confidence.isFinite && slot.margin.isFinite
            let id = slot.candidateIDs.count == 1 ? slot.candidateIDs.first : nil
            let identified = id.map { allowedIDs.contains($0) && !duplicates.contains($0) } == true &&
                validScore && slot.confidence >= 0.92 && slot.margin >= 0.08 && !slot.isEmpty
            let empty = slot.isEmpty && slot.candidateIDs.isEmpty && validScore && slot.confidence >= 0.98
            guard identified || empty else { streaks[slot.slot] = nil; continue }
            let value = identified ? id : nil
            var streak = streaks[slot.slot]
            if streak?.value != value || streak == nil || observation.capturedAt.timeIntervalSince(streak!.last) > 2 {
                streak = Streak(value: value, count: 0, first: observation.capturedAt, last: observation.capturedAt)
            }
            streak!.count += 1; streak!.last = observation.capturedAt
            streaks[slot.slot] = streak
            guard streak!.count >= 3, observation.capturedAt.timeIntervalSince(streak!.first) >= 0.6 else { continue }
            if let value {
                // Do not duplicate/migrate an icon while its previous slot is obscured.
                guard !committed.contains(where: { $0.key != slot.slot && $0.value == value }) else { continue }
                committed[slot.slot] = value; emptySlots.remove(slot.slot)
            }
            else {
                // Darkness is weaker than positively identified artwork. A hidden/occluded
                // slot must not erase a known pick; only a new icon or match reset replaces it.
                guard committed[slot.slot] == nil else { continue }
                emptySlots.insert(slot.slot)
            }
            stableSlots.insert(slot.slot)
        }
        completeAt = stableSlots.count == 5 ? observation.capturedAt : .distantPast
        return state(now: now)
    }

    public func state(now: Date = Date()) -> MayhemHeldSelectionState {
        let ids = committed.keys.sorted().compactMap { committed[$0] }
        let complete = now.timeIntervalSince(completeAt) >= 0 && now.timeIntervalSince(completeAt) < 3
        let status = complete ? "Selected augments read automatically from your HUD" :
            (ids.isEmpty ? latestStatus : "\(ids.count) selected augment(s) confirmed; other slots may be unreadable")
        return MayhemHeldSelectionState(heldAugmentIDs: ids, isComplete: complete, status: status)
    }
}
