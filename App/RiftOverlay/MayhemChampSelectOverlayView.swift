import MayhemDomainCore
import MayhemLiveCore
import SwiftUI

struct MayhemGameplanIcons: View {
    let plan: MayhemDraftGameplan

    var body: some View {
        HStack(spacing: 5) {
            if !plan.core.isEmpty {
                Text("CORE").foregroundStyle(goldSoft)
                ForEach(plan.core) { item in
                    MayhemCachedItemIcon(id: item.id, name: item.name, patch: plan.patch, size: 26)
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(goldSoft.opacity(0.52), lineWidth: 1))
                        .accessibilityLabel(item.name).help("\(plan.champion) · \(plan.intent.title) · \(item.name)")
                }
            }
            if !plan.hunt.isEmpty {
                if !plan.core.isEmpty {
                    Rectangle().fill(ivoryText.opacity(0.18)).frame(width: 1, height: 18).padding(.horizontal, 3)
                }
                Text("HUNT").foregroundStyle(synergyViolet)
                ForEach(plan.hunt) { card in
                    MayhemCachedAugmentIcon(name: card.name, rarity: card.rarity, url: card.icon, size: 26)
                        .help([plan.champion, card.name, card.rarity].compactMap { $0 }.joined(separator: " · "))
                }
            }
        }
        .font(.system(size: 9, weight: .bold))
        .fixedSize()
    }
}

struct MayhemPlanStrip: View {
    let options: [MayhemBuildIntent]
    let selected: MayhemBuildIntent
    var gameplan: MayhemDraftGameplan? = nil
    let choose: (MayhemBuildIntent) -> Void

    @MainActor static func draft(_ store: MayhemLiveStore) -> Self? {
        guard let draft = store.champSelectAdvice, let pick = draft.currentPick else { return nil }
        let options = store.intentOptions(for: pick.championKey)
        guard options.count > 1 else { return nil }
        return Self(options: options, selected: store.draftIntent, gameplan: store.gameplan(for: draft, intent: store.draftIntent)) { [weak store] intent in
            guard store?.champSelectAdvice?.currentPick?.championKey == pick.championKey else { return }
            store?.selectBuildIntent(intent, draft: true)
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            Text("PLAN").tracking(0.7).font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(subtleText).padding(.trailing, 2).fixedSize()
            ForEach(options, id: \.self) { intent in
                let active = selected == intent
                Button { choose(intent) } label: {
                    Text(intent.title).font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .padding(.horizontal, options.count == 5 ? 4 : 8).frame(height: 22)
                        .foregroundStyle(active ? obsidianBg : ivoryText.opacity(0.84))
                        .background(active ? goldSoft : .white.opacity(0.065), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .frame(height: 22)
        .help("Choose a build plan · ⌥⌘B to cycle")
    }
}

/// Floating Obsidian & Brushed-Gold Champ Select Pick Advisor panel.
/// Reflects changes to the selected pool.
struct MayhemChampSelectOverlayView: View {
    static let compactWidth: CGFloat = 336

    let advice: MayhemChampSelectRecommendation
    let patch: String?
    var compact: Bool = true
    var plan: MayhemPlanStrip? = nil
    var onSelectCandidate: ((Int) -> Void)? = nil

    static func preferredHeight(candidateCount: Int, showsGameplan: Bool = true) -> CGFloat {
        let rows = min(max(candidateCount, 1), 8)
        return 211 + (showsGameplan ? 34 : 0) + CGFloat(rows) * 40
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header
            HStack(spacing: 7) {
                AegisEmblem(size: 15, metallic: false)
                Text("AEGIS")
                    .font(.system(size: 10, weight: .bold)).tracking(1.6)
                    .foregroundStyle(goldSoft)
                Text(advice.queueLabel.uppercased())
                    .font(.system(size: 8.5, weight: .bold)).tracking(0.6)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.white.opacity(0.06), in: Capsule())
                Spacer()
                if let secs = advice.timeLeftSeconds {
                    Text("\(secs)s")
                        .font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .foregroundStyle(secs <= 10 ? amberWarn : .white.opacity(0.75))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.white.opacity(0.07), in: Capsule())
                }
            }

            // Live 4-teammate comp strip + comp need badges
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(Array(advice.teamSummary.allyCanonicalIDs.enumerated()), id: \.offset) { idx, canonical in
                        let name = idx < advice.teamSummary.allyNames.count ? advice.teamSummary.allyNames[idx] : canonical
                        MayhemCachedChampionIcon(canonicalID: canonical, name: name, patch: patch, size: 22, cornerRadius: 5)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(.white.opacity(0.16), lineWidth: 0.75))
                    }
                }
                Text(advice.teamSummary.damageSplitLabel)
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.66))
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if let need = advice.teamSummary.needs.first {
                    let isBalanced = need == "Balanced Comp"
                    Text(need)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(isBalanced ? emeraldOwned : amberWarn)
                        .fixedSize()
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background((isBalanced ? emeraldOwned : amberWarn).opacity(0.13), in: Capsule())
                }
            }

            // Hero Best-Pick recommendation card — always matches headline (Swap -> bestPick, Keep -> currentPick)
            if let featured = advice.featuredPick {
                HStack(spacing: 10) {
                    MayhemCachedChampionIcon(canonicalID: featured.canonicalID, name: featured.name, patch: patch, size: 38, cornerRadius: 8)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(goldAccent.opacity(0.85), lineWidth: 1.5))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: "star.fill").font(.system(size: 8.5)).foregroundStyle(goldAccent)
                            Text(advice.shouldSwap ? "BEST SWAP" : "BEST PICK")
                                .font(.system(size: 9, weight: .bold)).tracking(0.8)
                                .foregroundStyle(goldAccent)
                            if let plan = advice.winCondition {
                                Text("·  " + plan)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(goldSoft).lineLimit(1).minimumScaleFactor(0.9)
                            }
                        }
                        HStack(spacing: 6) {
                            Text(advice.headline)
                                .font(.system(size: 14.5, weight: .bold)).foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
                            if let signal = featured.personal {
                                ViewThatFits(in: .horizontal) {
                                    Text(signal.badge).fixedSize()
                                    Text(signal.record).fixedSize()
                                    Text("\(signal.wins)–\(signal.games - signal.wins)").fixedSize()
                                }.font(.system(size: 10, weight: .semibold)).foregroundStyle(signal.watchDeaths ? amberWarn : goldSoft)
                                    .help(signal.detail)
                            }
                        }
                        Text(featured.swapWarning == nil && compact ? [featured.priorPatch.map { "Prior " + $0 }, featured.fitTag].compactMap { $0 }.joined(separator: " · ") : featured.heroDetail)
                            .font(.system(size: 10.5)).foregroundStyle(featured.swapWarning == nil ? .white.opacity(0.72) : amberWarn)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(featured.tier)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(tierColor(featured.tier))
                        Text(featured.winRate.map { String(format: "%.1f%%", $0) } ?? "—")
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white.opacity(featured.winRate == nil ? 0.45 : 0.85))
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .background(
                    LinearGradient(colors: [goldAccent.opacity(0.17), goldAccent.opacity(0.06)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(goldAccent.opacity(0.55), lineWidth: 1))
            }

            // Ranked Pool (Your Pick + Bench Champions)
            VStack(spacing: 4) {
                HStack {
                    Text(advice.bestBench?.swapDelta == nil ? "AVAILABLE POOL" : "POOL  ·  CHANGE VS YOU")
                        .font(.system(size: 8.5, weight: .bold)).tracking(0.7)
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    Text("TIER · WR")
                        .font(.system(size: 8.5, weight: .bold)).tracking(0.7)
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(.horizontal, 4)

                ForEach(Array(advice.candidates.prefix(8).enumerated()), id: \.element.id) { _, cand in
                    let isTop = cand.championID == advice.featuredPick?.championID
                    HStack(spacing: 8) {
                        MayhemCachedChampionIcon(canonicalID: cand.canonicalID, name: cand.name, patch: patch, size: 26, cornerRadius: 5)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(isTop ? goldAccent.opacity(0.8) : .white.opacity(0.14), lineWidth: isTop ? 1.25 : 0.75))
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(cand.name)
                                    .font(.system(size: 12, weight: isTop ? .semibold : .medium))
                                    .foregroundStyle(.white.opacity(isTop ? 0.98 : 0.86))
                                    .lineLimit(1)
                                if cand.isCurrentPick {
                                    Text("YOU")
                                        .font(.system(size: 8, weight: .bold)).tracking(0.5)
                                        .foregroundStyle(goldSoft)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(goldAccent.opacity(0.18), in: Capsule())
                                }
                            }
                            if let fit = cand.swapWarning ?? cand.fitTag {
                                ViewThatFits(in: .horizontal) {
                                    if let signal = cand.personal, cand.swapWarning == nil, signal.watchDeaths {
                                        Text(signal.badge).fixedSize().foregroundStyle(amberWarn).help(signal.detail)
                                        Text("Watch deaths").fixedSize().foregroundStyle(amberWarn).help(signal.detail)
                                    } else if let signal = cand.personal, cand.swapWarning == nil {
                                        Text(fit + " · " + signal.record).fixedSize().help(signal.detail)
                                    }
                                    Text(fit).minimumScaleFactor(0.85)
                                }
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(cand.swapWarning == nil && cand.fitPositive
                                                     ? (fit == "Balanced" ? .white.opacity(0.52) : emeraldOwned)
                                                     : amberWarn)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if let delta = cand.swapDeltaLabel {
                            Text(delta)
                                .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(cand.swapWarning != nil ? amberWarn :
                                    (isTop && advice.shouldSwap ? emeraldOwned : .white.opacity(0.62)))
                                .fixedSize()
                        }
                        Text(cand.tier)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(tierColor(cand.tier))
                            .frame(width: 26, alignment: .trailing)
                        Text(cand.winRate.map { String(format: "%.1f%%", $0) } ?? "—")
                            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 44, alignment: .trailing)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(
                        (isTop ? goldAccent.opacity(0.08) : (cand.isCurrentPick ? .white.opacity(0.055) : .white.opacity(0.02))),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isTop ? goldAccent.opacity(0.32) : .white.opacity(0.05), lineWidth: 0.8)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelectCandidate?(cand.championID)
                    }
                }
            }
            if let plan {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if let pick = advice.currentPick, plan.gameplan != nil {
                            MayhemCachedChampionIcon(canonicalID: pick.canonicalID, name: pick.name,
                                patch: patch, size: 20, cornerRadius: 10)
                                .overlay(Circle().strokeBorder(goldSoft.opacity(0.65), lineWidth: 1))
                                .help("Your plan · " + pick.name)
                        }
                        plan
                    }
                    if let gameplan = plan.gameplan { MayhemGameplanIcons(plan: gameplan) }
                }
            }
        }
        .padding(13)
        .frame(width: compact ? Self.compactWidth : nil, alignment: .topLeading)
        .background(
            LinearGradient(colors: [hudTop.opacity(0.97), hudBottom.opacity(0.97)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [goldAccent.opacity(0.38), .white.opacity(0.10)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
        )
    }
}
