import AppKit
import MayhemDomainCore
import SwiftUI

enum MayhemAugmentBadgeGeometry {
    /// Neighbor midpoints reserve one horizontal lane per recognized title.
    /// Narrow lanes reduce wrapping width, preserving the selected font scale.
    static func frames(anchors: [Int: CGPoint], gameFrame: CGRect, bounds: CGRect, scale: CGFloat,
                       picks: Set<Int> = [], heights: [Int: CGFloat] = [:]) -> [Int: CGRect] {
        guard scale.isFinite, scale > 0, bounds.width > 0, bounds.height > 0 else { return [:] }
        let sorted = anchors.filter { $0.value.x.isFinite && $0.value.y.isFinite &&
            (0...1).contains($0.value.x) && (0...1).contains($0.value.y) }.sorted { $0.value.x < $1.value.x }
        let centers = sorted.map { gameFrame.minX + $0.value.x * gameFrame.width }
        var result: [Int: CGRect] = [:]
        for (index, entry) in sorted.enumerated() {
            let left = index == 0 ? bounds.minX + 3 * scale : max(bounds.minX, (centers[index - 1] + centers[index]) / 2 + 3 * scale)
            let right = index == sorted.count - 1 ? bounds.maxX - 3 * scale : min(bounds.maxX, (centers[index] + centers[index + 1]) / 2 - 3 * scale)
            guard right > left else { continue }
            let width = min(MayhemAugmentBadge.width * scale, right - left)
            let baseHeight = heights[entry.key] ?? MayhemAugmentBadge.renderedHeight(isPick: picks.contains(entry.key))
            let height = min(baseHeight * scale, bounds.height)
            let x = min(right - width, max(left, centers[index] - width / 2))
            let titleY = gameFrame.minY + entry.value.y * gameFrame.height
            let y = min(bounds.maxY - height, max(bounds.minY, titleY))
            result[entry.key] = CGRect(x: x, y: y, width: width, height: height)
        }
        return result
    }
}

struct MayhemAugmentReference {
    let detail: String
    let pairingGrade: String?
    let pairingChampionScoped: Bool
    let aramMayhemValue: String?
    let aramMayhemChampionScoped: Bool

    @MainActor init?(store: MayhemLiveStore, id: Int) {
        let pairing = store.pairingBadgeRating(for: id)
        let badgeTier = store.aramMayhemBadgeRating(for: id)
        self.init(partners: store.pairingPartners(for: id), hasHeldPartner: store.pairingHasHeldPartner(for: id),
                  picks: store.pairingPickCount(for: id), champion: store.context?.championName,
                  championTier: pairing?.value,
                  pairingChampionScoped: pairing?.isChampionSpecific ?? true,
                  aramMayhem: badgeTier.map { ($0.value, $0.detail) },
                  aramMayhemChampionScoped: badgeTier?.isChampionSpecific ?? false)
    }

    init?(partners: [String], hasHeldPartner: Bool, picks: Int?, champion: String?, championTier: String? = nil,
          pairingChampionScoped: Bool = true,
          aramMayhem: (value: String, detail: String)? = nil, aramMayhemChampionScoped: Bool = false) {
        let champion = champion.flatMap { $0.isEmpty ? nil : $0 }
        let cleanedTier = championTier.flatMap { $0.isEmpty ? nil : $0 }
        pairingGrade = pairingChampionScoped ? (champion == nil ? nil : cleanedTier) : cleanedTier
        self.pairingChampionScoped = pairingChampionScoped
        aramMayhemValue = aramMayhem?.value
        self.aramMayhemChampionScoped = aramMayhemChampionScoped
        let pickLabel = picks.flatMap { count -> String? in
            guard count >= 0 else { return nil }
            return count == 1 ? "1 pick" : "\(count.formatted()) picks"
        }
        let count: String? = if let champion, let pickLabel { "\(pickLabel) on \(champion)" } else { nil }
        var lines = [String]()
        if let pairingGrade {
            if pairingChampionScoped, let champion {
                lines.append("Guide grade \(pairingGrade) for \(champion).")
            } else if !pairingChampionScoped {
                lines.append("Guide grade \(pairingGrade) overall.")
            }
        }
        if hasHeldPartner, let partner = partners.first { lines.append("You already hold \(partner).") }
        if let count { lines.append(count + " for this augment.") }
        if !partners.isEmpty { lines.append("Common pairs include " + partners.joined(separator: ", ")) }
        if let aramMayhem { lines.append(aramMayhem.detail) }
        guard !lines.isEmpty else { return nil }
        detail = lines.joined(separator: " ")
    }
}

struct MayhemAugmentBadge: View {
    static let width: CGFloat = 194
    static let height: CGFloat = 42
    private static let pickHeaderHeight: CGFloat = 22
    private static let partnerRowHeight: CGFloat = 18
    private static let itemStripHeight: CGFloat = 50
    private static let warningRowHeight: CGFloat = 20

    // A four-card offer can leave just 136pt. Keep the exact gold figure
    // visible and abbreviate the item only if the full line cannot fit.
    static func fittingPivot(_ label: String, width: CGFloat) -> String {
        guard let split = label.range(of: " · ") else { return label }
        let available = width - (width < 160 ? 4 : 8)
        let font = NSFont.systemFont(ofSize: 10, weight: .bold)
        func fits(_ value: String) -> Bool {
            (value as NSString).size(withAttributes: [.font: font]).width * 0.7 <= available
        }
        guard !fits(label),
              let action = label[..<split.lowerBound].range(of: "→ +") ?? label[..<split.lowerBound].range(of: "↑ ")
        else { return label }
        let name = label[action.upperBound..<split.lowerBound]
        let short = name.split(separator: " ").max { $0.count < $1.count } ?? name
        let suffix = label[split.lowerBound...]
        let compact = String(label[..<action.upperBound]) + short + suffix
        if fits(compact) { return compact }
        let prefix = String(label[..<action.lowerBound]) + (label[action] == "↑ " ? "↑" : "+")
        let brief = prefix + short + suffix
        return fits(brief) ? brief : prefix + short.prefix(8) + "." + suffix
    }

    static func renderedHeight(isPick: Bool, hasItems: Bool = false, hasWarning: Bool = false, hasPartner: Bool = false,
                               hasPivot: Bool = false, mixed: Bool = false) -> CGFloat {
        var total = height
        if isPick { total += pickHeaderHeight }
        if hasPartner { total += partnerRowHeight }
        if hasPivot { total += partnerRowHeight }
        if mixed { total += partnerRowHeight }
        if hasItems { total += itemStripHeight }
        if hasWarning { total += warningRowHeight }
        return total
    }

    let name: String
    let presentation: MayhemAugmentPresentation
    var reference: MayhemAugmentReference?
    var aegisRating: MayhemAegisRating? = nil
    var decisionCue: String? = nil
    var pivot: String? = nil
    var recommendation: MayhemAugmentItemGuide.ResolvedRecommendation? = nil
    var heldPartner: String? = nil
    var patch: String? = nil
    var contentWidth: CGFloat = Self.width

    private var cueColor: Color { decisionCue == "KEEP" ? emeraldOwned : amberWarn }

    var pickTitle: String? {
        guard presentation.suggested else { return nil }
        switch presentation.source {
        case "AI": return "AI pick"
        case "Aegis": return "Aegis pick"
        case "Local": return "Local pick"
        case "Synergy": return "Synergy pick"
        case "Champion guide": return presentation.label == "Common pick" ? "Common pick" : "Guide pick"
        case "Match stats": return presentation.label == "Strong pick" ? "Strong pick" : "Guide pick"
        default: return presentation.label
        }
    }

    private var displayPickLabel: String? {
        guard presentation.suggested else { return nil }
        return presentation.source == "AI" ? "AI PICK" : "BEST PICK"
    }

    var accessibilityDetail: String {
        var parts = [presentation.detail]
        if let aegisRating, aegisRating.summary != presentation.detail { parts.append(aegisRating.summary) }
        if let reference { parts.append(reference.detail) }
        if let recommendation {
            if !recommendation.items.isEmpty {
                parts.append("Recommended items: " + recommendation.items.map(\.name).joined(separator: ", ") + ".")
            }
            if let avoid = recommendation.avoid { parts.append("Watch out: \(avoid).") }
        }
        return parts.joined(separator: " ")
    }

    private var visibleItems: [MayhemAugmentItemGuide.RecommendedItem] {
        guard let items = recommendation?.items, !items.isEmpty else { return [] }
        let maxCount = contentWidth < 152 ? 3 : (contentWidth < 178 ? 4 : 5)
        return Array(items.prefix(maxCount))
    }

    private func bonusPillColor(_ tag: String) -> Color {
        if tag == "BLOCKED" || tag == "OFF-COMP" || tag == "ANTI-SYNERGY" || tag == "CHAMP TRAP" || tag == "ORDER BUG" { return amberWarn }
        if tag == "EARLY TRAP" || tag == "LATE TRAP" { return amberWarn }
        if tag == "EARLY SPIKE" { return emeraldOwned }
        if tag == "LATE SPIKE" { return goldAccent }
        if tag == "GOD COMBO" { return tierColor("OP") }
        if tag.contains("COMBO") { return synergyViolet }
        if tag.contains("ITEM") { return emeraldOwned }
        return goldSoft
    }

    var body: some View {
        let items = visibleItems
        let hasItems = !items.isEmpty
        let warning = recommendation?.avoid
        let hasWarning = warning != nil
        let hasPartner = heldPartner != nil
        let totalHeight = Self.renderedHeight(isPick: presentation.suggested, hasItems: hasItems,
                                              hasWarning: hasWarning, hasPartner: hasPartner,
                                              hasPivot: pivot != nil, mixed: aegisRating?.crossTierLabel != nil)

        VStack(spacing: 0) {
            if let label = displayPickLabel {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(LinearGradient(colors: [goldAccent.opacity(0.45), goldSoft, goldAccent.opacity(0.45)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 1.5)
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill").font(.system(size: 8.5, weight: .bold))
                        Text(label).font(.system(size: 9.5, weight: .bold)).tracking(0.9)
                    }
                    .foregroundStyle(goldSoft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(goldAccent.opacity(0.20)).frame(height: 1)
                }
                .frame(height: Self.pickHeaderHeight)
                .background(
                    LinearGradient(colors: [goldAccent.opacity(0.20), goldAccent.opacity(0.08)],
                                   startPoint: .top, endPoint: .bottom)
                )
            }

            // Single unified Aegis Tier row (letter-only for instant glanceability, zero third-party branding).
            HStack(spacing: contentWidth < 160 ? 3 : 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        if decisionCue == nil || contentWidth >= 160 { AegisEmblem(size: 10, metallic: false) }
                        Text(decisionCue ?? "AEGIS TIER")
                            .font(.system(size: decisionCue == nil ? 8 : 9, weight: .bold))
                            .tracking(decisionCue == nil ? 0.85 : 0.25)
                            .foregroundStyle(decisionCue == nil ? goldAccent.opacity(0.78) : cueColor)
                            .lineLimit(1).minimumScaleFactor(0.82)
                    }
                    if let tag = aegisRating?.bonusTag {
                        Text(tag)
                            .font(.system(size: 8.5, weight: .bold)).tracking(0.45)
                            .foregroundStyle(bonusPillColor(tag))
                            .lineLimit(1).minimumScaleFactor(0.82)
                    } else if let rating = aegisRating {
                        Text(rating.hasMixedSignals ? "Mixed signals" : (rating.confidence == .low ? "General meta" : "Champion fit"))
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                    } else {
                        Text("Unrated")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.35))
                    }
                }
                Spacer(minLength: 0)
                if let rating = aegisRating {
                    let isOP = rating.tier == "OP"
                    Text(rating.tier)
                        .font(.system(size: isOP ? 16 : 18, weight: .bold))
                        .tracking(isOP ? 0.6 : 0)
                        .foregroundStyle(tierColor(rating.tier))
                        .padding(.horizontal, isOP ? 8 : 2)
                        .padding(.vertical, isOP ? 2 : 0)
                        .background(isOP ? tierColor("OP").opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isOP ? tierColor("OP").opacity(0.42) : .clear, lineWidth: 0.9))
                } else {
                    Text("—")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white.opacity(0.32))
                }
            }
            .padding(.horizontal, contentWidth < 160 ? 8 : 11)
            .frame(height: Self.height)

            if let rating = aegisRating, let adjustment = rating.crossTier {
                Text("\(adjustment.label)  ·  \(rating.score - adjustment.points) → \(rating.score)")
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(synergyViolet).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity).frame(height: Self.partnerRowHeight)
                    .background(synergyViolet.opacity(0.09))
            }
            if let pivot {
                Text(Self.fittingPivot(pivot, width: contentWidth)).font(.system(size: 10, weight: .bold))
                    .foregroundStyle(goldSoft).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, contentWidth < 160 ? 2 : 4).frame(maxWidth: .infinity).frame(height: Self.partnerRowHeight)
                    .background(goldAccent.opacity(0.13))
            }
            if let heldPartner {
                let isClash = heldPartner.hasPrefix("Clashes")
                let displayText = (heldPartner.hasPrefix("Pairs ") || isClash) ? heldPartner : "Pairs w/ \(heldPartner)"
                HStack(spacing: 4) {
                    Image(systemName: isClash ? "exclamationmark.triangle.fill" : "bolt.fill").font(.system(size: 8))
                    Text(displayText)
                        .font(.system(size: 9.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                }
                .foregroundStyle(isClash ? amberWarn : synergyViolet)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity).frame(height: Self.partnerRowHeight)
                .background((isClash ? amberWarn : synergyViolet).opacity(0.10))
            }

            if hasItems, let recommendation {
                VStack(spacing: 4) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                    Text(pivot == nil ? recommendation.pivot ?? recommendation.origin.shortLabel : "CORE ITEMS")
                        .font(.system(size: recommendation.pivot == nil ? 8 : 9, weight: .bold))
                        .tracking(recommendation.pivot == nil ? 0.8 : 0.35)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(recommendation.origin == .meta ? .white.opacity(0.46) : goldAccent.opacity(0.85))
                        .lineLimit(1)
                    HStack(spacing: 5.5) {
                        ForEach(items) { item in
                            ZStack(alignment: .topTrailing) {
                                MayhemCachedItemIcon(id: item.id, name: item.name, patch: patch, size: 28, cornerRadius: 6)
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(item.owned ? emeraldOwned
                                                : (item.planned ? goldAccent.opacity(0.85) : .white.opacity(0.16)),
                                                lineWidth: item.owned || item.planned ? 1.5 : 0.75))
                                if item.owned {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(emeraldOwned)
                                        .background(Color(red: 0.04, green: 0.05, blue: 0.07), in: Circle())
                                        .offset(x: 2, y: -2)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 3)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity).frame(height: Self.itemStripHeight)
                .background(Color.black.opacity(0.28))
            }

            if let warning {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8.5))
                    Text(warning)
                        .font(.system(size: 9.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(amberWarn)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity).frame(height: Self.warningRowHeight)
                .background(amberWarn.opacity(0.12))
            }
        }
        .frame(width: contentWidth, height: totalHeight)
        .background(
            LinearGradient(colors: [hudTop.opacity(0.96), hudBottom.opacity(0.96)],
                           startPoint: .top, endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    decisionCue != nil ? cueColor.opacity(0.72) : (presentation.suggested ? goldAccent.opacity(0.68) : .white.opacity(0.13)),
                    lineWidth: presentation.suggested || decisionCue != nil ? 1.25 : 0.9
                )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([
            name, pickTitle, decisionCue, pivot ?? recommendation?.pivot, aegisRating?.crossTierLabel,
            aegisRating.map { "Aegis \($0.tier)" } ?? "Aegis unrated", aegisRating?.bonusTag,
            items.isEmpty ? nil : "Items " + items.map(\.name).joined(separator: ", ")
        ].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityHint(Text(accessibilityDetail))
    }
}
