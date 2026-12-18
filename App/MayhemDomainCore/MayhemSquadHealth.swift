public enum MayhemVisionConfidence: String, Equatable, Sendable {
    case unavailable, confirmed
}

/// Slot order is only for the compact strip. No champion, summoner, or position
/// leaves the scanner. A missing ultimate marker is never treated as ready.
public struct MayhemSquadHealth: Equatable, Sendable {
    public let selfHPFraction: Double?
    public let allyHPFractions: [Double]
    public let ready: [Bool]
    public let confidence: MayhemVisionConfidence
    public var allyUltsReady: Int { ready.filter { $0 }.count }
    public var allyLowCount: Int { allyHPFractions.filter { $0 < 0.35 }.count }
    public var average: Double? {
        guard confidence == .confirmed, let selfHPFraction else { return nil }
        return (allyHPFractions.reduce(selfHPFraction, +)) / Double(allyHPFractions.count + 1)
    }

    public init(selfHPFraction: Double? = nil, allyHPFractions: [Double] = [], ready: [Bool] = [],
         confidence: MayhemVisionConfidence = .unavailable) {
        self.selfHPFraction = selfHPFraction.flatMap { (0...1).contains($0) ? $0 : nil }
        let valid = confidence == .confirmed && (1...4).contains(allyHPFractions.count) &&
            ready.count == allyHPFractions.count && allyHPFractions.allSatisfy { $0 > 0 && $0 <= 1 }
        self.confidence = valid ? .confirmed : .unavailable
        self.allyHPFractions = valid ? allyHPFractions : []
        self.ready = valid ? ready : []
    }
}

public struct MayhemEnemyBarSummary: Equatable, Sendable {
    public let visibleEnemyBars: Int
    public let lowHealthEnemies: Int
    public let averageEnemyHP: Double?
    public let confidence: MayhemVisionConfidence

    public init(visibleEnemyBars: Int = 0, lowHealthEnemies: Int = 0, averageEnemyHP: Double? = nil,
         confidence: MayhemVisionConfidence = .unavailable) {
        let valid = confidence == .confirmed && (1...5).contains(visibleEnemyBars) &&
            (0...visibleEnemyBars).contains(lowHealthEnemies) && (averageEnemyHP.map { $0 > 0 && $0 <= 1 } ?? false)
        self.visibleEnemyBars = valid ? visibleEnemyBars : 0
        self.lowHealthEnemies = valid ? lowHealthEnemies : 0
        self.averageEnemyHP = valid ? averageEnemyHP : nil
        self.confidence = valid ? .confirmed : .unavailable
    }
}

public struct MayhemVisionRequest: Sendable {
    public internal(set) var selfHPFraction: Double?
    public let alliesAlive: Int
    public let enemiesAlive: Int
    // Transient bits from the API in roster order. A death and a simultaneous
    // respawn must invalidate the old evidence even if the counts match.
    public internal(set) var lifeMask: Int? = nil
    public internal(set) var selfDead = false

    public func sameRoster(as other: Self) -> Bool {
        alliesAlive == other.alliesAlive && enemiesAlive == other.enemiesAlive &&
            lifeMask == other.lifeMask && selfDead == other.selfDead
    }
}
