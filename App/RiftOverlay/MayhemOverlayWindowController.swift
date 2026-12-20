import AppKit
import MayhemDomainCore
import MayhemLiveCore
import SwiftUI

private final class MayhemPlanHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class MayhemPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func updatePlan<Content: View>(_ root: Content) {
        if let host = contentView as? MayhemPlanHostingView<Content> {
            host.rootView = root
        } else {
            contentView = MayhemPlanHostingView(rootView: root)
        }
    }

    func present(at target: NSRect, level targetLevel: NSWindow.Level, opacity: CGFloat) {
        // Compare at backing pixel precision so fractional layout doesn't keep reordering the panel.
        let aligned = backingAlignedRect(target, options: .alignAllEdgesNearest)
        let frameChanged = frame != aligned
        let levelChanged = level != targetLevel
        if frameChanged { setFrame(aligned, display: true) }
        if alphaValue != opacity { alphaValue = opacity }
        if levelChanged { level = targetLevel }
        if !isVisible || levelChanged || frameChanged { orderFrontRegardless() }
    }
}

@MainActor final class MayhemOverlayController {
    private struct BadgeRenderKey: Equatable {
        let id: Int
        let name: String
        let width: Int
        let height: Int
        let scaleMilli: Int
        let presentation: MayhemAugmentPresentation
        let aegisRating: MayhemAegisRating?
        let decisionCue: String?
        let pivot: String?
        let recommendation: MayhemAugmentItemGuide.ResolvedRecommendation?
        let heldPartner: String?
        let patch: String?
    }

    private var buildPanel: MayhemPanel?
    private var lastDraftIntent: MayhemBuildIntent?
    private var lastGameplan: MayhemDraftGameplan?
    private var champSelectPanel: MayhemPanel?
    private var lastChampSelectAdvice: MayhemChampSelectRecommendation?
    private var lastChampSelectPatch: String?
    private var badges: [Int: MayhemPanel] = [:]
    private var badgeKeys: [Int: BadgeRenderKey] = [:]
    private var lastScale: CGFloat = 0
    private var lastBuildSize: NSSize = .zero
    private var shardPanels: [Int: MayhemPanel] = [:]
    private var shardKeys: [Int: ShardKey] = [:]
    private struct ShardKey: Equatable {
        let advice: MayhemShardAdvice
        let widthTenths: Int
        let heightTenths: Int
        let scaleMilli: Int
    }

    func hideAll() {
        releaseGameOverlays()
        releaseChampSelectOverlay()
    }

    private func hideGameOverlays() {
        buildPanel?.ignoresMouseEvents = true
        buildPanel?.orderOut(nil)
        for (_, badge) in badges { badge.orderOut(nil) }
        for badge in shardPanels.values { badge.orderOut(nil) }
    }

    private func releaseGameOverlays() {
        buildPanel?.ignoresMouseEvents = true
        buildPanel?.contentView = nil
        buildPanel?.close()
        buildPanel = nil
        lastScale = 0
        lastBuildSize = .zero
        for (_, badge) in badges { badge.contentView = nil; badge.close() }
        badges.removeAll()
        badgeKeys.removeAll()
        for badge in shardPanels.values { badge.contentView = nil; badge.close() }
        shardPanels.removeAll()
        shardKeys.removeAll()
    }

    private func releaseChampSelectOverlay() {
        champSelectPanel?.contentView = nil
        champSelectPanel?.close()
        champSelectPanel = nil
        lastChampSelectAdvice = nil
        lastChampSelectPatch = nil
        lastDraftIntent = nil
        lastGameplan = nil
    }

    private func updateChampSelect(_ store: MayhemLiveStore) {
        guard store.champSelectEnabled, !store.isLive,
              let advice = store.champSelectAdvice,
              let client = LeagueClientSurface.current(), client.foreground else {
            if !store.champSelectEnabled || store.isLive || store.champSelectAdvice == nil {
                releaseChampSelectOverlay()
            } else {
                champSelectPanel?.orderOut(nil)
            }
            return
        }
        let width = MayhemChampSelectOverlayView.compactWidth
        let plan = MayhemPlanStrip.draft(store)
        let height = MayhemChampSelectOverlayView.preferredHeight(candidateCount: advice.candidates.count,
            showsGameplan: plan?.gameplan != nil)
        let window = champSelectPanel ?? makePanel()
        if window.ignoresMouseEvents { window.ignoresMouseEvents = false }
        if champSelectPanel == nil || lastDraftIntent != store.draftIntent || lastGameplan != plan?.gameplan ||
            lastChampSelectAdvice != advice || lastChampSelectPatch != store.data.catalog.patch {
            window.updatePlan(MayhemChampSelectOverlayView(
                advice: advice,
                patch: store.data.catalog.patch,
                compact: true, plan: plan
            )
                .frame(width: width, height: height, alignment: .topLeading)
                .preferredColorScheme(.dark))
            champSelectPanel = window
            lastDraftIntent = store.draftIntent
            lastGameplan = plan?.gameplan
            lastChampSelectAdvice = advice
            lastChampSelectPatch = store.data.catalog.patch
        }
        let screen = LeagueClientSurface.bestScreen(for: client.frame)
        // Dock cleanly to the right of the League Client window; fall back inside top-right if near screen edge.
        let rightOutsideX = client.frame.maxX + 12
        let x: CGFloat
        if rightOutsideX + width <= screen.maxX - 8 {
            x = rightOutsideX
        } else if client.frame.minX - width - 12 >= screen.minX + 8 {
            x = client.frame.minX - width - 12
        } else {
            x = min(screen.maxX - width - 12, max(screen.minX + 12, client.frame.maxX - width - 14))
        }
        let y = min(screen.maxY - height - 12, max(screen.minY + 12, client.frame.maxY - height - 18))
        let targetFrame = NSRect(x: x, y: y, width: width, height: height)
        let level = NSWindow.Level(rawValue: max(Int(NSWindow.Level.floating.rawValue), client.layer + 1))
        window.present(at: targetFrame, level: level, opacity: store.overlayOpacity)
    }

    func update(_ store: MayhemLiveStore) {
        if !store.isLive {
            releaseGameOverlays()
            updateChampSelect(store)
            return
        }
        releaseChampSelectOverlay()
        guard store.overlayEnabled, let game = store.capturedGameSurface ?? GameSurface.current(), game.foreground else {
            hideGameOverlays()
            return
        }
        let bounds = game.placementBounds
        let scale = min(CGFloat(store.overlayScale), bounds.width / 980, bounds.height / 700)
        let interactive = store.canClickBuildPanel
        let width = interactive ? CompactAdvice.width : CompactAdvice.preferredWidth(for: store)
        let height = CompactAdvice.preferredHeight(for: store, interactive: interactive)
        let size = NSSize(width: width * scale, height: height * scale)
        let window = buildPanel ?? makePanel()
        let clickThrough = !interactive
        let modeChanged = window.ignoresMouseEvents != clickThrough
        if modeChanged { window.ignoresMouseEvents = clickThrough }
        if buildPanel == nil || modeChanged || lastScale != scale || lastBuildSize != size {
            window.updatePlan(CompactAdvice(store: store, interactive: interactive, floating: true)
                .frame(width: width, height: height, alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: width * scale, height: height * scale, alignment: .topLeading)
                .preferredColorScheme(.dark))
            buildPanel = window
            lastScale = scale
            lastBuildSize = size
        }
        let x = store.overlayLeft ? bounds.minX + 18 * scale : bounds.maxX - size.width - 18 * scale
        let y = max(bounds.minY + 8, bounds.maxY - size.height - 82 * scale)
        let targetFrame = NSRect(x: x, y: y, width: size.width, height: size.height)
        let level = NSWindow.Level(rawValue: max(Int(CGShieldingWindowLevel()) + 1, game.layer + 1))

        var shown = Set<Int>()
        var badgeFrames: [NSRect] = []
        let snapshot = store.cachedOfferSnapshot
        let presentations = snapshot.presentations
        let badgeScale = min(scale, game.frame.width / 1120)
        let anchors = store.cards.reduce(into: [Int: CGPoint]()) {
            $0[$1.id] = CGPoint(x: CGFloat($1.anchor.x), y: CGFloat($1.anchor.y))
        }

        var heights: [Int: CGFloat] = [:]
        for card in store.cards {
            let presentation = presentations[card.id] ?? .waiting
            let rec = snapshot.recommendations[card.id]
            let partner = snapshot.heldPartners[card.id]
            heights[card.id] = MayhemAugmentBadge.renderedHeight(
                isPick: presentation.suggested,
                hasItems: !(rec?.items.isEmpty ?? true),
                hasWarning: rec?.avoid != nil,
                hasPartner: partner != nil,
                hasPivot: store.pivots.diffs[card.id] != nil,
                mixed: snapshot.ratings[card.id]?.crossTierLabel != nil
            )
        }

        let layouts = MayhemAugmentBadgeGeometry.frames(
            anchors: anchors, gameFrame: game.frame, bounds: bounds,
            scale: badgeScale,
            picks: Set(presentations.filter { $0.value.suggested }.keys),
            heights: heights
        )

        let ratings = snapshot.ratings
        for card in store.cards {
            let cue = snapshot.reroll.cue(for: card.id)
            guard let badgeFrame = layouts[card.id] else { continue }
            let badge = badges[card.id] ?? makePanel(); badges[card.id] = badge; shown.insert(card.id)
            let presentation = presentations[card.id] ?? .waiting
            let reference = MayhemAugmentReference(store: store, id: card.id)
            let rating = ratings[card.id]
            let recommendation = snapshot.recommendations[card.id]
            let partner = snapshot.heldPartners[card.id]
            let badgeSize = badgeFrame.size
            let contentWidth = badgeSize.width / badgeScale
            let augmentName = store.augmentName(card.id)
            let renderKey = BadgeRenderKey(
                id: card.id, name: augmentName,
                width: Int((badgeSize.width * 10).rounded()),
                height: Int((badgeSize.height * 10).rounded()),
                scaleMilli: Int((badgeScale * 1000).rounded()),
                presentation: presentation,
                aegisRating: rating,
                decisionCue: cue,
                pivot: store.pivots.diffs[card.id]?.itemLabel(intent: store.buildIntent),
                recommendation: recommendation,
                heldPartner: partner,
                patch: store.data.catalog.patch
            )
            // Only rebuild the SwiftUI NSHostingView when card content or geometry actually changes.
            if badgeKeys[card.id] != renderKey {
                badge.contentView = NSHostingView(rootView: MayhemAugmentBadge(
                    name: augmentName,
                    presentation: presentation,
                    reference: reference,
                    aegisRating: rating,
                    decisionCue: cue,
                    pivot: renderKey.pivot,
                    recommendation: recommendation,
                    heldPartner: partner,
                    patch: store.data.catalog.patch,
                    contentWidth: contentWidth
                )
                    .scaleEffect(badgeScale, anchor: .topLeading)
                    .frame(width: badgeSize.width, height: badgeSize.height, alignment: .topLeading)
                    .preferredColorScheme(.dark))
                badgeKeys[card.id] = renderKey
            }
            badgeFrames.append(badgeFrame)
            badge.present(at: badgeFrame, level: level, opacity: store.overlayOpacity)
        }
        for id in Array(badges.keys) where !shown.contains(id) {
            badges.removeValue(forKey: id)?.close()
            badgeKeys.removeValue(forKey: id)
        }
        badgeFrames += updateShards(store, game: game, bounds: bounds, scale: badgeScale, level: level)
        // Give the augment comparison precedence on a choice screen when the
        // top-left build panel would cover it. The build returns with the cards gone.
        if badgeFrames.contains(where: { $0.intersects(targetFrame) }) {
            if window.isVisible { window.orderOut(nil) }
        } else {
            window.present(at: targetFrame, level: level, opacity: store.overlayOpacity)
        }
    }

    private func updateShards(_ store: MayhemLiveStore, game: GameSurface, bounds: CGRect,
                              scale: CGFloat, level: NSWindow.Level) -> [CGRect] {
        let cards = store.shardCards
        let anchors = Dictionary(uniqueKeysWithValues: cards.map { ($0.lane, $0.anchor) })
        let frames = MayhemAugmentBadgeGeometry.frames(anchors: anchors, gameFrame: game.frame, bounds: bounds,
            scale: scale, heights: anchors.mapValues { _ in MayhemStatAnvilBadge.height })
        var visible = Set<Int>()
        for (card, advice) in zip(cards, store.shardAdvice) {
            let lane = card.lane
            guard let frame = frames[lane] else { continue }
            let panel = shardPanels[lane] ?? makePanel()
            let contentWidth = frame.width / scale
            let key = ShardKey(
                advice: advice,
                widthTenths: Int((contentWidth * 10).rounded()),
                heightTenths: Int((frame.height * 10).rounded()),
                scaleMilli: Int((scale * 1000).rounded())
            )
            if shardKeys[lane] != key {
                panel.contentView = NSHostingView(rootView: MayhemStatAnvilBadge(advice: advice, contentWidth: contentWidth)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                    .preferredColorScheme(.dark))
                shardKeys[lane] = key
            }
            shardPanels[lane] = panel
            visible.insert(lane)
            panel.present(at: frame, level: level, opacity: store.overlayOpacity)
        }
        for lane in Array(shardPanels.keys) where !visible.contains(lane) {
            shardPanels.removeValue(forKey: lane)?.close()
            shardKeys.removeValue(forKey: lane)
        }
        return visible.compactMap { frames[$0] }
    }

    private func makePanel() -> MayhemPanel {
        let panel = MayhemPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.isFloatingPanel = true; panel.isReleasedWhenClosed = false; panel.animationBehavior = .none
        panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .canJoinAllApplications]
        return panel
    }
}
