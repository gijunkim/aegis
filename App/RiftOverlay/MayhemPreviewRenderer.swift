import AppKit
import MayhemDomainCore
import SwiftUI

extension MayhemAppDelegate {
    static func renderPreviewSnapshots(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = MayhemLiveStore()
        MayhemSnapshot.prepare(store, scenario: .death)
        let draft = MayhemSnapshot.draft()
        let cores = MayhemSnapshot.bearPlans.flatMap { $0.core.map(\.id) }
        MayhemItemIconCache.shared.warmSnapshot(patch: MayhemSnapshot.patch,
            items: Array(MayhemSnapshot.itemNames.keys) + cores + (MayhemSnapshot.draftPlan.gameplan?.core.map(\.id) ?? []),
            champions: MayhemSnapshot.draftNames + ["Kassadin", "Volibear", "Sett", "Malphite", "Taric"])
        func render<V: View>(_ name: String, _ width: Int, _ height: Int, _ view: V) throws {
            let renderer = ImageRenderer(content: view.frame(width: CGFloat(width), height: CGFloat(height))
                .environment(\.colorScheme, .dark).environment(\.displayScale, 2))
            renderer.scale = 2
            guard let image = renderer.cgImage, image.width == width * 2, image.height == height * 2,
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: directory.appendingPathComponent("aegis-v2-\(name).png"), options: .atomic)
        }
        try render("champ-select", 1200, 680, MayhemChampSelectSnapshotCanvas(advice: draft, patch: MayhemSnapshot.patch))
        try render("draft-plans", 1140, 660, MayhemPlanCanvas())
        try render("astra-coach", 1260, 1160, MayhemControlView(store: store, snapshot: true))
        MayhemSnapshot.prepare(store, scenario: .tactical)
        try render("ingame-tactical", 1180, 890, MayhemTacticalCanvas(store: store))
        try render("combat-hud", 970, 590, MayhemCombatCanvas(stages: MayhemCombatCanvas.samples()))
        try render("squad-tactics", 1140, 730, MayhemSquadCanvas(store: store))
        try render("stat-anvils", 1100, 620, MayhemStatAnvilSnapshotCanvas())
        try render("match-review", 1260, 810, MayhemControlView(store: store, selection: .review, snapshot: true))
        try render("review-decisions", 1260, 810, MayhemControlView(store: store, selection: .review, snapshot: true, reviewPanel: .audit))
        try render("review-trends", 1260, 810, MayhemControlView(store: store, selection: .review, snapshot: true, reviewPanel: .trends))
        try render("fight-clock", 1140, 660, MayhemFightClockCanvas())
        try render("respawn", 1140, 660, MayhemReturnCanvas())
        try render("maestro", 1140, 620, MayhemMaestroCanvas())
    }
}

/// Offscreen Champ Select mockup used only by `--snapshot-preview` to demonstrate the
/// floating `MayhemChampSelectOverlayView` docked beside League Client's ARAM Mayhem lobby.
private struct MayhemChampSelectSnapshotCanvas: View {
    let advice: MayhemChampSelectRecommendation
    let patch: String?

    var body: some View {
        ZStack(alignment: .center) {
            LinearGradient(
                colors: [Color(red: 0.032, green: 0.038, blue: 0.055),
                         Color(red: 0.018, green: 0.022, blue: 0.034)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            HStack(alignment: .top, spacing: 18) {
                // Stylized League Client ARAM Mayhem Champ Select window
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ARAM MAYHEM · CHAMPION SELECT")
                                .font(.system(size: 11, weight: .bold)).tracking(1.4).foregroundStyle(goldAccent)
                            Text("Choose your champion — swap freely from the bench before timer ends")
                                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Text("\(advice.timeLeftSeconds ?? 24)")
                            .font(.system(size: 24, weight: .bold, design: .serif)).monospacedDigit()
                            .foregroundStyle(goldSoft)
                    }

                    // Bench bar
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AVAILABLE BENCH")
                            .font(.system(size: 9.5, weight: .bold)).tracking(1.0).foregroundStyle(.white.opacity(0.45))
                        HStack(spacing: 10) {
                            ForEach(advice.candidates.filter { !$0.isCurrentPick }) { cand in
                                VStack(spacing: 4) {
                                    MayhemCachedChampionIcon(canonicalID: cand.canonicalID, name: cand.name, patch: patch, size: 46, cornerRadius: 8)
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(cand.id == advice.bestPick?.id ? goldAccent : .white.opacity(0.18),
                                                    lineWidth: cand.id == advice.bestPick?.id ? 2 : 1))
                                    Text(cand.name).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.76))
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.07), lineWidth: 1))

                    // Your 5-player roster
                    VStack(alignment: .leading, spacing: 8) {
                        Text("YOUR TEAM")
                            .font(.system(size: 9.5, weight: .bold)).tracking(1.0).foregroundStyle(.white.opacity(0.45))
                        if let mine = advice.currentPick {
                            HStack(spacing: 10) {
                                MayhemCachedChampionIcon(canonicalID: mine.canonicalID, name: mine.name, patch: patch, size: 40, cornerRadius: 8)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(goldAccent, lineWidth: 1.5))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(mine.name) (You)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                                    Text("Current pick").font(.system(size: 10.5)).foregroundStyle(goldSoft.opacity(0.75))
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(goldAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(goldAccent.opacity(0.35), lineWidth: 1))
                        }
                        ForEach(Array(advice.teamSummary.allyCanonicalIDs.enumerated()), id: \.offset) { idx, canonical in
                            let name = idx < advice.teamSummary.allyNames.count ? advice.teamSummary.allyNames[idx] : canonical
                            HStack(spacing: 10) {
                                MayhemCachedChampionIcon(canonicalID: canonical, name: name, patch: patch, size: 36, cornerRadius: 7)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.14), lineWidth: 1))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.88))
                                    Text("Teammate \(idx + 1)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 12) {
                        Label("Local comfort", systemImage: "lock.fill")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(goldSoft)
                        Text("Sample history  ·  Saved results can break a close tie by up to 0.25 points per pick.")
                            .font(.system(size: 12)).foregroundStyle(subtleText)
                    }.padding(.horizontal, 8)
                }
                .padding(22)
                .frame(width: 780, height: 600)
                .background(
                    LinearGradient(colors: [Color(red: 0.068, green: 0.078, blue: 0.112),
                                            Color(red: 0.042, green: 0.048, blue: 0.072)],
                                   startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(goldAccent.opacity(0.24), lineWidth: 1))

                // Real floating Champ Select Pick Advisor docked cleanly to the right edge of the League Client!
                MayhemChampSelectOverlayView(advice: advice, patch: patch, compact: true, plan: MayhemSnapshot.draftPlan)
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 8)
            }
        }
    }
}
