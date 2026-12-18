import CoreGraphics
import Foundation
import MayhemLiveCore

/// Temporal stabilizer for Stat Anvil OCR offers.
///
/// Vision scans every 200 ms while a Stat Anvil is open. Without stabilization,
/// a single noisy frame drops a lane (flashing the Best Shard badge and closing
/// its NSPanel), drops a parsed roll back to an estimate, or jitters anchors.
/// This keeps confirmed lanes, tiers, rolls and anchors steady while still
/// promoting newly read rolls immediately and switching on two agreeing frames.
struct StableShards {
    private struct RollValue: Equatable {
        let value: Double
        let isPercent: Bool
    }

    private struct PendingKind {
        var shard: ScannedShard
        var count: Int
    }

    private var committed: [ScannedShard?] = Array(repeating: nil, count: 3)
    private var laneSeenAt: [Date?] = Array(repeating: nil, count: 3)
    private var laneMisses: [Int] = Array(repeating: 0, count: 3)
    private var pendingKind: [PendingKind?] = Array(repeating: nil, count: 3)
    private var pendingTier: [(tier: MayhemShardTier, count: Int)?] = Array(repeating: nil, count: 3)
    private var pendingRolls: [[MayhemShardKind: (roll: RollValue, count: Int)]] = Array(repeating: [:], count: 3)
    private var lastAnvilAt: Date?
    private var absentFrames = 0

    static let anchorJitterThreshold: CGFloat = 0.025
    static let maxLaneMissFrames = 2
    static let maxLaneMissSeconds: TimeInterval = 0.75
    static let maxFullAbsenceSeconds: TimeInterval = 0.55

    mutating func reset() {
        self = .init()
    }

    mutating func observe(_ scanned: [ScannedShard], anvilVisible: Bool,
                          hasRegularOffer: Bool = false, now: Date) -> [ScannedShard] {
        let active = anvilVisible || !scanned.isEmpty
        guard active else {
            if hasRegularOffer || !hasCommitted {
                reset()
                return []
            }
            let elapsed = lastAnvilAt.map { now.timeIntervalSince($0) } ?? .greatestFiniteMagnitude
            if absentFrames == 0 && elapsed >= 0 && elapsed < Self.maxFullAbsenceSeconds {
                absentFrames = 1
                return resolved
            }
            reset()
            return []
        }

        absentFrames = 0
        lastAnvilAt = now

        var byLane: [ScannedShard?] = Array(repeating: nil, count: 3)
        for item in scanned where (0..<3).contains(item.lane) {
            byLane[item.lane] = item
        }

        for lane in 0..<3 {
            guard let fresh = byLane[lane] else {
                pendingKind[lane] = nil
                pendingTier[lane] = nil
                pendingRolls[lane] = [:]
                guard committed[lane] != nil else { continue }
                laneMisses[lane] += 1
                let missingFor = laneSeenAt[lane].map { now.timeIntervalSince($0) } ?? .greatestFiniteMagnitude
                if laneMisses[lane] > Self.maxLaneMissFrames || missingFor < 0 || missingFor >= Self.maxLaneMissSeconds {
                    committed[lane] = nil
                    laneSeenAt[lane] = nil
                    laneMisses[lane] = 0
                }
                continue
            }

            laneMisses[lane] = 0
            laneSeenAt[lane] = now

            guard let prev = committed[lane] else {
                committed[lane] = fresh
                pendingKind[lane] = nil
                pendingTier[lane] = nil
                pendingRolls[lane] = [:]
                continue
            }

            if fresh.shard.kind == prev.shard.kind {
                pendingKind[lane] = nil
                committed[lane] = mergeSameKind(previous: prev, fresh: fresh, lane: lane)
                continue
            }

            // Require two consecutive agreeing frames before replacing a committed
            // shard kind so a single-frame OCR misread cannot swap the card.
            if let existing = pendingKind[lane], existing.shard.shard.kind == fresh.shard.kind {
                let merged = mergeBestFields(base: existing.shard, incoming: fresh)
                committed[lane] = merged
                pendingKind[lane] = nil
                pendingTier[lane] = nil
                pendingRolls[lane] = [:]
            } else {
                pendingKind[lane] = PendingKind(shard: fresh, count: 1)
            }
        }
        return resolved
    }

    private mutating func mergeSameKind(previous: ScannedShard, fresh: ScannedShard, lane: Int) -> ScannedShard {
        let anchor: CGPoint
        if abs(fresh.anchor.x - previous.anchor.x) > Self.anchorJitterThreshold ||
            abs(fresh.anchor.y - previous.anchor.y) > Self.anchorJitterThreshold {
            anchor = fresh.anchor
        } else {
            anchor = previous.anchor
        }

        let tier: MayhemShardTier?
        switch (previous.shard.tier, fresh.shard.tier) {
        case let (old?, nil):
            tier = old
            pendingTier[lane] = nil
        case (nil, let new?):
            tier = new
            pendingTier[lane] = nil
        case let (old?, new?) where old == new:
            tier = old
            pendingTier[lane] = nil
        case let (old?, new?):
            if pendingTier[lane]?.tier == new {
                tier = new
                pendingTier[lane] = nil
            } else {
                pendingTier[lane] = (new, 1)
                tier = old
            }
        case (nil, nil):
            tier = nil
            pendingTier[lane] = nil
        }

        var rolls = previous.shard.rolls
        var percents = previous.shard.percentRolls
        for part in previous.shard.kind.parts {
            guard let newValue = fresh.shard.rolls[part] else {
                pendingRolls[lane].removeValue(forKey: part)
                continue
            }
            let freshRoll = RollValue(value: newValue, isPercent: fresh.shard.percentRolls.contains(part))
            if let oldValue = previous.shard.rolls[part] {
                let oldRoll = RollValue(value: oldValue, isPercent: previous.shard.percentRolls.contains(part))
                if freshRoll == oldRoll {
                    pendingRolls[lane].removeValue(forKey: part)
                } else if pendingRolls[lane][part]?.roll == freshRoll {
                    rolls[part] = freshRoll.value
                    if freshRoll.isPercent { percents.insert(part) } else { percents.remove(part) }
                    pendingRolls[lane].removeValue(forKey: part)
                } else {
                    pendingRolls[lane][part] = (freshRoll, 1)
                }
            } else {
                rolls[part] = freshRoll.value
                if freshRoll.isPercent { percents.insert(part) } else { percents.remove(part) }
                pendingRolls[lane].removeValue(forKey: part)
            }
        }

        let shard = MayhemShard(kind: previous.shard.kind, tier: tier, rolls: rolls, percentRolls: percents)
        return ScannedShard(lane: lane, anchor: anchor, shard: shard)
    }

    private func mergeBestFields(base: ScannedShard, incoming: ScannedShard) -> ScannedShard {
        var rolls = base.shard.rolls
        var percents = base.shard.percentRolls
        for part in incoming.shard.kind.parts {
            if let value = incoming.shard.rolls[part] {
                rolls[part] = value
                if incoming.shard.percentRolls.contains(part) { percents.insert(part) } else { percents.remove(part) }
            }
        }
        let tier = incoming.shard.tier ?? base.shard.tier
        return ScannedShard(
            lane: incoming.lane,
            anchor: incoming.anchor,
            shard: MayhemShard(kind: incoming.shard.kind, tier: tier, rolls: rolls, percentRolls: percents)
        )
    }

    private var hasCommitted: Bool { committed.contains { $0 != nil } }
    private var resolved: [ScannedShard] { committed.compactMap { $0 } }
}
