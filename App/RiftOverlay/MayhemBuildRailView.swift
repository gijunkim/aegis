import MayhemSubscriptionAI
import SwiftUI

struct MayhemLiveTipStrip: View {
    let tip: SubscriptionLiveTip
    static let height: CGFloat = 92
    private var tint: Color {
        switch tip.urgency {
        case .info: return synergyViolet
        case .action: return goldSoft
        case .alert: return amberWarn
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                Text("ASTRA LIVE").tracking(1)
                Spacer()
                Text(tip.category.rawValue.uppercased()).tracking(0.8)
            }.font(.system(size: 9, weight: .bold)).foregroundStyle(tint)
            Text(tip.headline).font(.system(size: 12, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.76)
            Text(tip.tip).font(.system(size: 11, weight: .medium))
                .lineLimit(2).minimumScaleFactor(0.86).foregroundStyle(ivoryText.opacity(0.9))
            Text(tip.focus).font(.system(size: 10, weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.85).foregroundStyle(tint)
        }
        .foregroundStyle(ivoryText)
        .padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(height: Self.height)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(tint.opacity(0.23)))
        .accessibilityElement(children: .combine)
    }
}

/// The same compact view is used in game and in documentation previews.
/// Reveals core items as purchases complete, with a separate slot for boots.
struct CompactAdvice: View {
    @ObservedObject var store: MayhemLiveStore
    var interactive = false
    var floating = false
    static let width: CGFloat = 324
    static let height: CGFloat = 134

    private static func showsSummary(_ store: MayhemLiveStore, threats: [String], hasFocus: Bool) -> Bool {
        guard hasFocus && threats.isEmpty else { return true }
        let concept = store.overlayHUDConcept ?? store.overlayBuildConcept
        return concept != "Adaptive build" && concept.caseInsensitiveCompare(store.buildIntent.title) != .orderedSame
    }

    static func preferredHeight(for store: MayhemLiveStore, interactive: Bool = false) -> CGFloat {
        var result = height + (interactive ? 28 : 0)
        if let priority = store.targetPriority {
            result += MayhemFocusStrip.height + 6
            if !showsSummary(store, threats: store.compactCallouts(priority), hasFocus: true) { result -= 20 }
        }
        if let clock = store.fightClock { result += MayhemClockStrip.height(clock) + 6 }
        if store.showsLiveTipInHUD { result += MayhemLiveTipStrip.height + 6 }
        if !store.pivots.hunt.isEmpty { result += 56 }
        if store.spike != nil { result += 18 }
        return result
    }

    static func preferredWidth(coreCount: Int, hasBoots: Bool) -> CGFloat {
        if hasBoots {
            switch coreCount {
            case ...3: return 246
            case 4: return 286
            default: return width
            }
        }
        let slots = max(3, min(6, coreCount))
        let rowWidth = CGFloat(slots) * 40 + CGFloat(slots - 1) * 5.5
        return max(246, min(width, ceil(24 + rowWidth + 20)))
    }

    static func preferredWidth(for store: MayhemLiveStore) -> CGFloat {
        preferredWidth(coreCount: store.overlayVisibleCoreItemIDs.count, hasBoots: store.overlayRecommendedBootID != nil)
    }

    private var badgeTag: (text: String, color: Color)? {
        if store.data.fallbackCatalogLabel != nil, let patch = store.data.catalog.patch {
            return ("PATCH " + patch.split(separator: ".").prefix(2).joined(separator: "."), amberWarn)
        }
        if store.isPreview {
            return ("PREVIEW", Color.white.opacity(0.55))
        }
        return nil
    }

    var body: some View {
        let bootID = store.overlayRecommendedBootID
        let coreItems = store.overlayVisibleCoreItemIDs
        let panelWidth = interactive ? Self.width : Self.preferredWidth(for: store)
        let next = store.overlayNextCoreItemID
        let priority = store.targetPriority
        let threats = store.compactCallouts(priority)
        let concept = store.overlayHUDConcept ?? store.overlayBuildConcept
        VStack(alignment: .leading, spacing: 6) {
            if interactive, let key = store.context?.championKey {
                MayhemPlanStrip(options: store.intentOptions(for: key), selected: store.buildIntent) { intent in
                    guard store.context?.championKey == key, !floating || store.canClickBuildPanel else { return }
                    store.selectBuildIntent(intent)
                }
            }
            MayhemBuyBanner(buy: store.buyPoint, fallback: store.overlayCorePurchaseTitle,
                            shopping: store.fightClock?.order == .shop, resetWindow: store.fightClock?.isResetWindow == true,
                            intent: interactive ? .auto : store.buildIntent, tag: badgeTag)
                .accessibilityHint(store.data.fallbackCatalogLabel ?? "")

            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CORE ITEMS")
                        .font(.system(size: 7.5, weight: .bold)).tracking(0.75)
                        .foregroundStyle(.white.opacity(0.42))
                    HStack(spacing: 5.5) {
                        ForEach(Array(coreItems.enumerated()), id: \.offset) { index, id in
                            MayhemBuildItemCell(id: id, name: store.name(id), patch: store.data.catalog.patch,
                                                owned: store.context?.ownedItemIDs.contains(id) == true,
                                                next: next == id, position: index + 1)
                        }
                    }.frame(height: 41)
                }

                if let bootID {
                    Spacer(minLength: 8)
                    Rectangle()
                        .fill(.white.opacity(0.11))
                        .frame(width: 1, height: 38)
                        .padding(.bottom, 1)
                    Spacer(minLength: 8)
                    VStack(alignment: .center, spacing: 3) {
                        Text("BOOTS")
                            .font(.system(size: 7.5, weight: .bold)).tracking(0.75)
                            .foregroundStyle(goldAccent.opacity(0.72))
                        MayhemBuildItemCell(id: bootID, name: store.name(bootID), patch: store.data.catalog.patch,
                                            owned: store.context?.ownedItemIDs.contains(bootID) == true,
                                            next: next == bootID, position: 6)
                    }
                }
            }

            if Self.showsSummary(store, threats: threats, hasFocus: priority != nil) {
                HStack(spacing: 5) {
                    Image(systemName: threats.isEmpty ? "bolt.fill" : "scope")
                    ViewThatFits(in: .horizontal) {
                        Text(threats.isEmpty ? concept : threats.joined(separator: "  ·  ")).fixedSize()
                        Text(threats.first ?? concept).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(goldSoft).frame(height: 14)
            }
            if let spike = store.spike {
                Label(spike, systemImage: "waveform.path.ecg")
                    .font(.system(size: 10.5, weight: .bold)).foregroundStyle(amberWarn)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(height: 12)
            }
            if let priority {
                MayhemFocusStrip(selection: priority, patch: store.data.catalog.patch) { target in
                    store.data.canonicalChampionID(for: target.championKey) ?? (store.isPreview ? target.name : "")
                }
            }
            if let clock = store.fightClock {
                MayhemClockStrip(clock: clock, window: store.isLive ? store.clockWindow : nil)
            }
            if store.showsLiveTipInHUD, let tip = store.liveTip { MayhemLiveTipStrip(tip: tip) }
            if !store.pivots.hunt.isEmpty { MayhemHuntStrip(targets: store.pivots.hunt).frame(height: 50) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(width: panelWidth, height: Self.preferredHeight(for: store, interactive: interactive), alignment: .topLeading)
        .background(
            LinearGradient(colors: [hudTop.opacity(0.96), hudBottom.opacity(0.96)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.07)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
        )
    }
}

private struct MayhemBuildItemCell: View {
    let id: Int
    let name: String
    let patch: String?
    let owned: Bool
    let next: Bool
    let position: Int

    var body: some View {
        ZStack(alignment: .topTrailing) {
            MayhemCachedItemIcon(id: id, name: name, patch: patch, size: 40, cornerRadius: 7)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(next ? goldAccent : (owned ? emeraldOwned.opacity(0.55) : .white.opacity(0.14)),
                            lineWidth: next ? 1.8 : 0.9))
                .opacity(next || owned ? 1 : 0.86)
            if owned {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(emeraldOwned)
                    .background(Color(red: 0.04, green: 0.05, blue: 0.07), in: Circle())
                    .offset(x: 2, y: -2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(owned ? "owned" : next ? "next purchase" : "planned item \(position)")")
    }
}
