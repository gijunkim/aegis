import MayhemLiveCore
import SwiftUI

/// Offscreen preview artwork, never attached to a live overlay panel.
private struct AnvilCrystal: View {
    let tint: Color
    let symbol: String

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: 1)
            Circle().stroke(tint.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [1, 5])).padding(7)
            Canvas { graphics, size in
                let points = [(0.5, 0.03), (0.85, 0.33), (0.73, 0.75), (0.5, 0.97), (0.27, 0.75),
                              (0.15, 0.33), (0.5, 0.22), (0.7, 0.4), (0.5, 0.77), (0.3, 0.4)]
                    .map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) }
                let faces: [([Int], Double)] = [
                    ([0, 1, 6], 0.67), ([0, 6, 5], 1), ([1, 7, 6], 0.95), ([1, 2, 7], 0.50),
                    ([2, 8, 7], 0.30), ([2, 3, 8], 0.74), ([3, 4, 8], 0.40), ([4, 9, 8], 0.70),
                    ([4, 5, 9], 0.46), ([5, 6, 9], 0.75), ([6, 7, 8, 9], 0.20)
                ]
                for (indices, opacity) in faces {
                    var face = Path()
                    face.addLines(indices.map { points[$0] })
                    face.closeSubpath()
                    graphics.fill(face, with: .color(tint.opacity(opacity)))
                    graphics.stroke(face, with: .color(.white.opacity(0.26)), lineWidth: 0.65)
                }
            }
            .padding(14)
            .shadow(color: tint.opacity(0.55), radius: 14)
            Image(systemName: symbol).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 142, height: 142)
    }
}

struct MayhemStatAnvilSnapshotCanvas: View {
    private static let preview: (advice: [MayhemShardAdvice], defenses: String) = {
        let spellCore = MayhemItem(id: MayhemItemID.rabadonsDeathcap, name: "Rabadon's Deathcap", stats: ["FlatMagicDamageMod": 130])
        let conversion = MayhemAugment(id: MayhemAugmentID.escapade, name: MayhemAugmentEffect.escapade.rawValue, evidence: .source,
            statConversion: .init(direction: .apToBonusAD, rate: 0.6, destinationAmp: 0.15))
        let champion = MayhemChampion(key: "jinx", name: "Jinx", tags: [.marksman])
        let catalog = MayhemCatalog(items: [MayhemItemID.rabadonsDeathcap: spellCore], augments: [MayhemAugmentID.escapade: conversion], champions: ["jinx": champion])
        let enemies = ["Ahri", "Brand", "Lux", "Kassadin", "Syndra"].map {
            MayhemPlayer(championKey: $0.lowercased(), name: $0, level: 15, items: [MayhemItemID.rabadonsDeathcap])
        }
        let context = MayhemContext(championKey: "jinx", championName: "Jinx", level: 15, enemies: enemies,
                                    heldAugmentIDs: [MayhemAugmentID.escapade], heldSelectionConfirmed: true,
                                    liveStats: .init(attackDamage: 300, critChance: 1, critDamage: 2, magicResist: 97))
        let lines = [["Ability Power Shard", "+50 Ability Power"], ["Magic Resistance Shard", "+22 Magic Resist"],
                     ["Critical Shard", "+25% Crit Chance"]]
        let shards = lines.compactMap { MayhemStatAnvil.parse(["Gold"] + $0) }
        let profile = MayhemBuildPlanner.pressure(context, catalog)
        let defenses = "Enemy avg  \(Int(profile.averageEnemyArmor.rounded())) AR  ·  \(Int(profile.averageEnemyMR.rounded())) MR"
        return (MayhemStatAnvil.rank(shards, context: context, catalog: catalog), defenses)
    }()

    static var sample: [MayhemShardAdvice] { preview.advice }

    private func column(_ advice: MayhemShardAdvice) -> some View {
        let kind = advice.shard.kind
        let tint = kind == .abilityPower ? Color(red: 0.81, green: 0.59, blue: 1.0) :
            (kind == .magicResist ? Color(red: 0.39, green: 0.83, blue: 1.0) : MayhemAnvilPalette.light)
        let symbol = kind == .abilityPower ? "bolt.fill" : (kind == .magicResist ? "shield.fill" : "scope")
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        return VStack(spacing: 13) {
            MayhemStatAnvilBadge(advice: advice)
                .shadow(color: MayhemAnvilPalette.gold.opacity(advice.best ? 0.24 : 0), radius: 14)
            VStack(spacing: 13) {
                AnvilCrystal(tint: tint, symbol: symbol)
                Text(advice.shard.name).font(.system(size: 19, weight: .semibold))
                Text(advice.reason)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
            }
            .frame(width: 286, height: 258)
            .background(LinearGradient(colors: [tint.opacity(0.13), .white.opacity(0.025)],
                                       startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(shape.strokeBorder(advice.best ? MayhemAnvilPalette.gold : tint.opacity(0.29), lineWidth: advice.best ? 1.4 : 1))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("AEGIS   /   IN-GAME HUD").tracking(2).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(MayhemAnvilPalette.gold)
                    Text("Stat Anvil").font(.system(size: 34, weight: .bold))
                }
                Spacer()
                Label("Jinx  ·  Lv 15", systemImage: "person.crop.circle.fill")
                Text("·").foregroundStyle(MayhemAnvilPalette.gold).padding(.horizontal, 6)
                Text(MayhemAugmentEffect.escapade.rawValue).foregroundStyle(MayhemAnvilPalette.light)
                Text("·").foregroundStyle(MayhemAnvilPalette.gold).padding(.horizontal, 6)
                Text("AP heavy")
            }
            .font(.system(size: 15, weight: .medium))
            Rectangle().fill(MayhemAnvilPalette.gold.opacity(0.27)).frame(height: 1).padding(.vertical, 26)
            HStack(spacing: 39) {
                ForEach(Self.sample.indices, id: \.self) { index in column(Self.sample[index]) }
            }
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1).padding(.vertical, 24)
            HStack(spacing: 9) {
                Image(systemName: "function").foregroundStyle(MayhemAnvilPalette.gold)
                Text("Projected combat gain  ·  Ranked by utility points")
                Spacer()
                Text(Self.preview.defenses).foregroundStyle(MayhemAnvilPalette.light).monospacedDigit()
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.70))
        }
        .frame(width: 936)
        .frame(width: 1100, height: 620)
        .foregroundStyle(.white)
        .background(RadialGradient(colors: [Color(red: 0.15, green: 0.12, blue: 0.12), MayhemAnvilPalette.ink],
                                   center: .topLeading, startRadius: 0, endRadius: 740))
    }
}
