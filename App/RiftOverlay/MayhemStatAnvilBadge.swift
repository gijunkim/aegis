import MayhemLiveCore
import SwiftUI

enum MayhemAnvilPalette {
    static let gold = Color(red: 0.88, green: 0.69, blue: 0.44)
    static let light = Color(red: 1.0, green: 0.89, blue: 0.70)
    static let ink = Color(red: 0.047, green: 0.047, blue: 0.071)
}

private extension MayhemShard {
    var tierTint: Color {
        switch tier {
        case .silver: return Color(red: 0.76, green: 0.82, blue: 0.89)
        case .gold: return MayhemAnvilPalette.gold
        case .prismatic: return Color(red: 0.77, green: 0.70, blue: 1)
        case nil: return .white.opacity(0.65)
        }
    }

    func label(compact: Bool = false) -> String {
        var names: [MayhemShardKind: String] = [
            .attackDamage: "AD", .abilityPower: "AP", .haste: "Haste", .attackSpeed: "AS",
            .magicResist: "MR", .health: "HP", .healthAndSize: "Max HP", .crit: "Crit",
            .critDamage: "Crit dmg", .magicPen: "Magic pen", .armorPen: "Armor pen", .moveSpeed: "Speed", .healShield: "Heal & shield",
            .twoRandom: "2 Random", .fortune: "Gold", .shardholder: "Shard value"
        ]
        if compact {
            names[.healShield] = "H&S"
            names[.shardholder] = "Shards"
            names[.magicPen] = "M.Pen"
            names[.armorPen] = "A.Pen"
            names[.omnivamp] = "Vamp"
        }
        let percent: Set<MayhemShardKind> = [
            .attackSpeed, .healthAndSize, .crit, .critDamage, .moveSpeed, .omnivamp, .healShield, .tenacity, .shardholder
        ]
        let caption = names[kind] ?? String(name.dropLast(6))
        guard !rolls.isEmpty else { return caption }
        let parts = kind.parts
        guard parts.count > 1 else {
            let amount = rolls[kind]?.formatted(.number.precision(.fractionLength(0...2))) ?? "?"
            let suffix = percentRolls.contains(kind) || percent.contains(kind) ? "%" : ""
            return "+\(amount)\(suffix) \(caption)"
        }
        let namesForPair: [MayhemShardKind: String] = [.armor: "AR", .haste: "AH"]
        return parts.map { part in
            let amount = rolls[part]?.formatted(.number.precision(.fractionLength(0...1))) ?? "?"
            return amount + (namesForPair[part] ?? names[part] ?? "")
        }.joined(separator: compact ? "·" : " · ")
    }
}

struct MayhemStatAnvilBadge: View {
    static let width: CGFloat = 194
    static let height: CGFloat = 80
    let advice: MayhemShardAdvice
    var contentWidth: CGFloat = Self.width

    var header: String { advice.best ? "★ BEST SHARD" : "STAT ANVIL" }
    var points: String { (advice.isEstimate && advice.score > 0 ? "≈" : "") + String(advice.score) }
    var statLabel: String { advice.shard.label(compact: contentWidth < 170 || points.count > 2) }

    var body: some View {
        let best = advice.best
        let shard = advice.shard
        let compact = contentWidth < 160
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(header).tracking(compact ? 0.2 : 0.7).foregroundStyle(best ? MayhemAnvilPalette.light : .white.opacity(0.70))
                Spacer(minLength: 0)
                if let tier = shard.tier {
                    Text(tier.rawValue.uppercased()).foregroundStyle(shard.tierTint)
                }
            }
            .font(.system(size: compact ? 8.5 : 9.5, weight: .bold))
            .padding(.horizontal, compact ? 7 : 11)
            .frame(height: 21)
            .background(best ? MayhemAnvilPalette.gold.opacity(0.18) : .white.opacity(0.045))
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(statLabel).font(.system(size: compact ? 13 : 14, weight: .semibold))
                    if let comparison = advice.comparison {
                        Text(comparison).font(.system(size: 10, weight: .medium)).foregroundStyle(MayhemAnvilPalette.light)
                    }
                }
                Spacer(minLength: 0)
                Text(points)
                    .font(.system(size: compact ? 18 : 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(best ? MayhemAnvilPalette.light : .white)
                    .layoutPriority(1)
            }
            .padding(.horizontal, compact ? 7 : 11)
            .frame(height: 36)
            Text(advice.impactLabel ?? advice.reason)
                .font(.system(size: advice.impactLabel == nil ? 11 : 12, weight: advice.impactLabel == nil ? .medium : .bold))
                .monospacedDigit()
                .foregroundStyle(advice.score == 0 ? Color.orange : best ? MayhemAnvilPalette.light : .white.opacity(0.90))
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 23)
                .background(.black.opacity(0.19))
        }
        .lineLimit(1).minimumScaleFactor(0.72)
        .foregroundStyle(.white)
        .frame(width: contentWidth, height: Self.height)
        .background(LinearGradient(colors: [Color(red: 0.13, green: 0.13, blue: 0.17), MayhemAnvilPalette.ink],
                                   startPoint: .top, endPoint: .bottom))
        .clipShape(shape)
        .overlay(shape.strokeBorder(best ? MayhemAnvilPalette.gold : shard.tierTint.opacity(0.32), lineWidth: best ? 1.4 : 0.8))
        .help(advice.reason)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([header, shard.name, shard.tier?.rawValue, shard.label(), points + " points",
                             advice.comparison, advice.impactLabel, advice.reason].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Facets are drawn as vector paths so the preview needs no remote card art.
