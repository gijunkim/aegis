import MayhemDomainCore
import MayhemLiveCore
import SwiftUI

struct MayhemControlView: View {
    enum Section: String, CaseIterable {
        case game = "In-Game HUD", draft = "Champ Select", review = "Match Review"
        var symbol: String {
            switch self {
            case .game: return "scope"
            case .draft: return "person.3.fill"
            case .review: return "chart.bar.xaxis"
            }
        }
    }
    @ObservedObject var store: MayhemLiveStore
    @State var selection: Section = .game
    var snapshot = false
    var reviewPanel: MayhemMatchReviewView.Panel = .debrief

    @ViewBuilder private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if snapshot {
            content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView { content() }
        }
    }

    private var shortPatch: String {
        store.data.catalog.patch ?? "Loading…"
    }

    var body: some View {
        HStack(spacing: 0) {
            scrolling { sidebar }
                .frame(width: 260)
                .background(sidebarBg)
            Rectangle().fill(.white.opacity(0.07)).frame(width: 1)
            scrolling {
                VStack(alignment: .leading, spacing: 18) {
                    if selection != .review { header }
                    switch selection {
                    case .review:
                        MayhemMatchReviewView(catalog: store.data.catalog, preview: store.isPreview,
                                              debriefRevision: store.debriefRevision, saveFailed: store.debriefSaveFailed,
                                              personal: store.personalDraftEnabled && !store.isPreview ? store.personalHistory : .init(),
                                              panel: reviewPanel, showReplayTrends: snapshot)
                    case .draft:
                        if let draft = store.champSelectAdvice {
                            MayhemChampSelectOverlayView(advice: draft, patch: store.data.catalog.patch, compact: false, plan: .draft(store))
                        } else {
                            block("CHAMP SELECT") {
                                Text("Waiting for the next draft").font(.title3.weight(.semibold))
                                Text("Compare bench picks, role coverage and your team’s win condition when you enter the lobby.")
                                    .foregroundStyle(subtleText)
                            }
                            if !store.isPreview && !store.isLive {
                                DisclosureGroup("Compare a manual draft") {
                                    MayhemManualDraft(store: store)
                                    if let manual = store.manualDraftAdvice {
                                        MayhemManualPlan(store: store, advice: manual).id(manual.currentPick?.championID)
                                    }
                                }
                            }
                        }
                    case .game:
                        gameContent
                    }
                }.padding(24)
            }
            .id(selection)
            .background(obsidianBg)
        }
        .onChange(of: selection) { section in store.previewingDraft = section == .draft }
        .onChange(of: store.champSelectAdvice != nil) { active in
            if selection != .review && !store.isPreview { selection = active ? .draft : .game }
        }
        .onChange(of: store.isLive) { active in
            if active && selection == .draft { selection = .game }
        }
        .tint(goldAccent)
        .sheet(isPresented: $store.showingTierImport) {
            ARAMTierImportSheet(reports: store.tierReports, catalog: store.data.catalog, championKey: store.context?.championKey)
        }
    }

    @ViewBuilder private var gameContent: some View {
        if store.isPreview && !snapshot { MayhemBuildPreview(store: store).disabled(!store.data.loaded) }
        if let context = store.context {
            HStack(alignment: .top, spacing: 16) {
                CompactAdvice(store: store, interactive: true)
                VStack(alignment: .leading, spacing: 10) {
                    compositions(context)
                    if let clock = store.fightClock { MayhemReturnTimeline(clock: clock) }
                    ForEach(store.pivots.hunt) { target in
                        Text(target.name + "  ·  " + target.reason)
                            .font(.callout).foregroundStyle(synergyViolet)
                    }
                }
            }
            if !store.liveTipHistory.isEmpty && !snapshot {
                DisclosureGroup("Astra · recent tips") {
                    ForEach(store.liveTipHistory.reversed()) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "%d:%02d", entry.gameTime / 60, entry.gameTime % 60) + "   " + entry.tip.headline)
                                .font(.callout.bold()).foregroundStyle(goldSoft)
                            Text(entry.tip.tip + "  ·  " + entry.tip.focus).font(.callout)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                    }
                }.foregroundStyle(ivoryText)
            }
            if !store.shardAdvice.isEmpty {
                block("STAT ANVIL") {
                    MayhemChipFlow(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(store.shardAdvice.enumerated()), id: \.offset) { _, advice in
                            MayhemStatAnvilBadge(advice: advice, contentWidth: MayhemStatAnvilBadge.width)
                        }
                    }
                }
            }
            if let analysis = store.analysis {
                augmentChoicesSection(analysis)
                if !snapshot { buildRoutesSection(analysis) }
                if !snapshot && !analysis.warnings.isEmpty {
                    Text(analysis.warnings.joined(separator: "\n"))
                        .font(.caption).foregroundStyle(subtleText).padding(.horizontal, 4)
                }
            }
            if !snapshot { augmentEditor }
        } else {
            standbyCard
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(selection.rawValue)
                    .font(.system(size: 23, weight: .semibold, design: .default)).tracking(0.3)
                    .foregroundStyle(ivoryText)
                Text(selection == .review ? "Local replays and Aegis sessions" :
                     store.isPreview ? "ARAM Mayhem · Sample match" : store.status)
                    .font(.callout).foregroundStyle(subtleText)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(store.isLive ? emeraldOwned : (store.isPreview ? goldAccent : .secondary))
                    .frame(width: 7, height: 7)
                Text(store.isPreview ? "PREVIEW" : store.isLive ? "LIVE" : "STANDBY")
                    .font(.system(size: 10.5, weight: .bold)).tracking(0.8)
                    .foregroundStyle(store.isLive ? emeraldOwned : (store.isPreview ? goldSoft : subtleText))
            }
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(.white.opacity(0.05), in: Capsule())
            .overlay(Capsule().stroke((store.isLive ? emeraldOwned : (store.isPreview ? goldAccent : .white)).opacity(0.24), lineWidth: 1))
        }
    }

    private func cleanDetailText(_ text: String, hasTip: Bool) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if hasTip && (trimmed.hasPrefix("Possible fit from class or effect-text signals") || trimmed.hasPrefix("Effect:")) {
            return nil
        }
        return trimmed
    }

    private func aegisScorePill(_ rating: MayhemAegisRating?) -> some View {
        HStack(spacing: 5) {
            Text("AEGIS")
                .font(.system(size: 9, weight: .bold)).tracking(0.6)
                .foregroundStyle(goldAccent.opacity(0.85))
            if let rating {
                Text(rating.tier)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(tierColor(rating.tier))
            } else {
                Text("—")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 3.5)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 0.8))
    }

    private func augmentChoicesSection(_ analysis: MayhemAnalysis) -> some View {
        block("AUGMENT CHOICES & CORE ITEMS") {
            if analysis.augmentAdvice.isEmpty {
                Text("Offered augment cards appear here automatically with their synergy items. You can also search any augment below.")
                    .font(.callout).foregroundStyle(subtleText)
            }
            let presentations = store.augmentPresentations
            let ratings = store.aegisRatings
            ForEach(analysis.augmentAdvice) { choice in
                let presentation = presentations[choice.id]
                let rating = ratings[choice.id]
                let recommended = store.cachedOfferSnapshot.recommendations[choice.id] ?? store.recommendedItems(for: choice.id, limit: 6)
                let partner = store.heldSynergyPill(for: choice.id)
                let isPick = presentation?.suggested == true
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(choice.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        if let cue = store.cachedOfferSnapshot.reroll.cue(for: choice.id) {
                            Text(cue).font(.system(size: 10, weight: .bold)).tracking(0.4)
                                .foregroundStyle(cue == "KEEP" ? emeraldOwned : amberWarn)
                                .fixedSize()
                        } else if isPick {
                            HStack(spacing: 4) {
                                Image(systemName: "star.fill").font(.system(size: 9))
                                Text("BEST PICK").font(.system(size: 10, weight: .bold)).tracking(0.5)
                            }
                            .foregroundStyle(goldSoft)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(goldAccent.opacity(0.16), in: Capsule())
                            .overlay(Capsule().stroke(goldAccent.opacity(0.45), lineWidth: 1))
                        }
                        if let tag = rating?.bonusTag, tag == "ON PLAN" || tag == "PIVOT" {
                            Text(tag).font(.system(size: 10, weight: .bold)).foregroundStyle(goldSoft)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(goldAccent.opacity(0.12), in: Capsule()).fixedSize()
                        }
                        if let partner {
                            let isClash = partner.hasPrefix("Clashes")
                            HStack(spacing: 3) {
                                Image(systemName: isClash ? "exclamationmark.triangle.fill" : "bolt.fill").font(.system(size: 8.5))
                                Text(partner).font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(isClash ? amberWarn : synergyViolet)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background((isClash ? amberWarn : synergyViolet).opacity(0.13), in: Capsule())
                        }
                        Spacer()
                        aegisScorePill(rating)
                        Button { store.setHeld(choice.id) } label: {
                            Text("Pick").font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                            .disabled(store.isPreview == false && !store.isLive)
                    }
                    if let label = rating?.crossTierLabel {
                        Text(label).font(.callout.bold()).foregroundStyle(synergyViolet)
                    }
                    if let diff = store.pivots.diffs[choice.id] {
                        Text(diff.itemLabel(intent: store.buildIntent)).font(.callout.bold()).foregroundStyle(goldSoft)
                        Text(diff.after.map(store.name).joined(separator: " → "))
                            .font(.caption).foregroundStyle(ivoryText.opacity(0.8))
                    }
                    if let recommended, !recommended.items.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(recommended.pivot ?? recommended.origin.shortLabel)
                                .font(.system(size: 9.5, weight: .bold)).tracking(0.7)
                                .foregroundStyle(recommended.origin == .meta ? subtleText : goldAccent.opacity(0.85))
                            MayhemChipFlow(spacing: 6, lineSpacing: 6) {
                                ForEach(recommended.items) { item in
                                    HStack(spacing: 6) {
                                        MayhemCachedItemIcon(id: item.id, name: item.name,
                                                             patch: store.data.catalog.patch, size: 22, cornerRadius: 5)
                                        Text(item.name)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(.white.opacity(0.92))
                                            .lineLimit(1)
                                        if item.owned {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 10.5)).foregroundStyle(emeraldOwned)
                                        }
                                    }
                                    .padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 4)
                                    .background(item.owned ? emeraldOwned.opacity(0.12) : .white.opacity(0.05),
                                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(item.owned ? emeraldOwned.opacity(0.45)
                                                : (item.planned ? goldAccent.opacity(0.55) : .white.opacity(0.09)),
                                                lineWidth: 1))
                                }
                            }
                        }
                    }
                    if let avoid = recommended?.avoid {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10.5))
                            Text("Watch out: \(avoid)").font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(amberWarn)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(amberWarn.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    if let tip = recommended?.tip, !tip.isEmpty {
                        Text(tip).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.84))
                    }
                    if let presentation, presentation.source == "AI" {
                        Text(presentation.detail).font(.callout).foregroundStyle(goldSoft)
                    }
                    if let rating {
                        Text(rating.summary).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.54))
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let presentation, presentation.source != "AI", let cleaned = cleanDetailText(presentation.detail, hasTip: !(recommended?.tip?.isEmpty ?? true)) {
                        Text(cleaned).font(.system(size: 11.5)).foregroundStyle(subtleText)
                    }
                }
                .padding(14)
                .background(isPick ? goldAccent.opacity(0.055) : .white.opacity(0.02),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isPick ? goldAccent.opacity(0.42) : .white.opacity(0.07), lineWidth: 1))
            }
        }
    }

    private func buildRoutesSection(_ analysis: MayhemAnalysis) -> some View {
        block("BUILD ROUTES") {
            if let route = store.aiReview?.itemRoutes.first {
                Text("ASTRA  ·  " + route.buildConcept).font(.callout.bold()).foregroundStyle(goldSoft)
                Text(route.itemIDs.compactMap(Int.init).map(store.name).joined(separator: "  →  "))
                Text(route.explanation).font(.callout).foregroundStyle(ivoryText.opacity(0.8))
            }
            ForEach(analysis.itemRoutes.prefix(3)) { route in
                VStack(alignment: .leading, spacing: 6) {
                    Text(route.itemIDs.map(store.name).joined(separator: "  →  "))
                        .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(goldSoft)
                    Text(route.reasons.prefix(2).joined(separator: " "))
                        .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.82))
                    if let tradeoff = route.tradeoffs.first {
                        Text(tradeoff).font(.caption).foregroundStyle(subtleText)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var standbyCard: some View {
        block("READY FOR ARAM MAYHEM") {
            HStack(spacing: 16) {
                AegisEmblem(size: 42, metallic: true)
                    .frame(width: 56, height: 56)
                    .background(goldAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(goldAccent.opacity(0.24), lineWidth: 1))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Champ Select advisor, build path & augment item overlays")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(ivoryText)
                    Text("Aegis automatically compares bench picks in ARAM Mayhem Champ Select. In game, hold Tab to check team augments and relic timers.")
                        .font(.callout).foregroundStyle(subtleText)
                }
            }
            Divider().overlay(.white.opacity(0.07))
            VStack(alignment: .leading, spacing: 7) {
                Label("Live Champ Select sync for bench picks and team coverage", systemImage: "arrow.triangle.2.circlepath")
                Label("Unified Aegis Tiers (OP–D) + curated core item pairings", systemImage: "square.grid.2x2.fill")
                Label("Fight Clock, reset timing and live Stat Anvil rankings", systemImage: "timer")
                Label("Review your builds and augment choices in Match Review", systemImage: "chart.bar.xaxis")
            }.font(.callout).foregroundStyle(ivoryText.opacity(0.74))
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 9) {
                AegisEmblem(size: 22, metallic: true)
                Text("AEGIS")
                    .font(.system(size: 15, weight: .semibold)).tracking(2.6)
                    .foregroundStyle(ivoryText)
                Spacer()
                Text("v\(AegisRelease.version)")
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(goldSoft)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(goldAccent.opacity(0.14), in: Capsule())
            }
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
            VStack(spacing: 4) {
                ForEach(Section.allCases, id: \.self) { section in
                    Button { selection = section } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.symbol).frame(width: 18)
                            Text(section.rawValue).font(.system(size: 13, weight: .semibold))
                            Spacer()
                            if selection == section { Circle().frame(width: 5, height: 5) }
                        }
                        .padding(.horizontal, 12).frame(height: 36)
                        .foregroundStyle(selection == section ? goldSoft : ivoryText.opacity(0.72))
                        .background(selection == section ? goldAccent.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
            if selection == .review {
                reviewGuide
            } else {
                coachControls
                overlaySettings
            }
        }.padding(18)
    }

    private var coachControls: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "sparkles")
                Text("ASTRA AI COACH").tracking(1.1)
                Spacer()
                if store.account != nil || snapshot {
                    Circle().fill(emeraldOwned).frame(width: 7, height: 7)
                }
            }
            .font(.system(size: 11, weight: .bold)).foregroundStyle(goldAccent)
            if snapshot || store.account != nil {
                if snapshot {
                    HStack {
                        Text("gpt-6.3-astra")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .padding(8).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                } else {
                    Picker("Model", selection: $store.selectedModel) {
                        ForEach(store.models) { model in Text(model.id).tag(model.id) }
                    }
                    .labelsHidden().frame(maxWidth: .infinity)
                }
                sidebarSwitch("Death-screen tips", isOn: snapshot ? .constant(true) : $store.liveCoachEnabled)
                sidebarSwitch("Post-game Astra", isOn: snapshot ? .constant(true) : $store.automaticDebrief)
                    .help("Rank anonymous game events after a match. Turn off for local-only debriefs.")
                HStack(spacing: 12) {
                    Button { store.requestLiveTip(force: true) } label: {
                        Text(store.askingLiveTip ? "Thinking…" : "Ask Astra Now")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(obsidianBg)
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(goldAccent, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).disabled(!snapshot && !store.canAskLiveTip)
                    Button("Disconnect") { store.disconnect() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(ivoryText.opacity(0.8))
                }
                Text(snapshot ? "Connected  ·  3/12 automatic tips" : store.aiStatus)
                    .font(.caption).foregroundStyle(subtleText).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(store.isPreview ? "Sample match · sign-in is off" : store.aiStatus)
                    .font(.caption).foregroundStyle(ivoryText.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                if store.waitingForChatGPT && !store.isPreview {
                    HStack {
                        Button("Retry now") { store.restoreSubscriptionIfAvailable() }
                        Spacer()
                        Button("Disconnect") { store.disconnect() }
                    }.disabled(store.connecting)
                } else {
                    Button { store.connect() } label: {
                        Text(store.connecting ? "Connecting…" : "Continue with ChatGPT")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(obsidianBg)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(goldAccent, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).disabled(store.connecting || store.isPreview)
                }
            }
            Text("Only game facts are shared. Player names stay off the feed.")
                .font(.system(size: 10.5)).foregroundStyle(subtleText).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).foregroundStyle(ivoryText)
        .background(goldAccent.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(goldAccent.opacity(0.2)))
    }

    private var reviewGuide: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("READING THE AUDIT").font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(goldAccent)
            reviewNote("arrow.up.right", "Pick gap", "Your score minus the top score. “Score” marks a leader when no pick was endorsed.")
            reviewNote("dice", "Reroll EV", "Estimated gain over the kept card. Draws of the same rarity count equally. Thin samples alone cannot justify rolling a playable hand.")
            reviewNote("checkmark.circle", "Held accuracy", "Replay picks found in the held list. Extra captures lower the rate.")
            reviewNote("shield", "Anti-heal", "Active items can apply wounds on damage. Reactive items require an enemy attack.")
            Spacer(minLength: 12)
            Label("Private match history", systemImage: "lock.fill").font(.callout.weight(.semibold)).foregroundStyle(goldSoft)
            Text("Replay matching stays on this Mac. If enabled, Astra receives anonymous game facts after play. Ambiguous matches stay out of totals.")
                .font(.callout).foregroundStyle(subtleText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func reviewNote(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(ivoryText)
            Text(detail).font(.system(size: 12)).lineSpacing(2).foregroundStyle(ivoryText.opacity(0.66))
        }
    }

    @ViewBuilder private var overlaySettings: some View {
            VStack(alignment: .leading, spacing: 11) {
                Text("OVERLAY")
                    .font(.system(size: 10, weight: .bold)).tracking(0.9).foregroundStyle(subtleText)
                sidebarSwitch("Show in game", isOn: $store.overlayEnabled)
                sidebarSwitch("Core items on cards", isOn: $store.showRecommendedItems)
                sidebarSwitch("Champ Select advisor", isOn: $store.champSelectEnabled)
                sidebarSwitch("Local comfort", isOn: snapshot ? .constant(true) : $store.personalDraftEnabled)
                    .help("Use saved Mayhem replays for close draft ties and optional role and death trends. Off by default. Personal records stay local.")
                if store.personalDraftEnabled {
                    Text(store.personalHistory.games.isEmpty ? "Waiting for linked replay history" :
                        "\(store.personalHistory.games.count) local games · ±0.25 pts max")
                        .font(.system(size: 11)).foregroundStyle(subtleText)
                }
                sidebarSwitch("Fight Clock audio cues", isOn: $store.fightClockAudioEnabled)
                    .help("Key transitions only · at least 20 seconds apart")
                sidebarSwitch("Squad health vision", isOn: $store.healthVisionEnabled)
                    .help("Estimate team health and visible enemy bars from the game window. Your own HP and respawn timers always use the local game feed.")
                sidebarSwitch("Build panel on left", isOn: $store.overlayLeft)
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text("Scale").font(.caption).foregroundStyle(subtleText); Spacer(); Text("\(Int(store.overlayScale * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75)) }
                    controlSlider($store.overlayScale, in: 0.75...1.25)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text("Opacity").font(.caption).foregroundStyle(subtleText); Spacer(); Text("\(Int(store.overlayOpacity * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75)) }
                    controlSlider($store.overlayOpacity, in: 0.55...1)
                }
                Button {
                    store.requestPermission()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: snapshot || store.permission ? "checkmark.shield.fill" : "display")
                            .foregroundStyle(snapshot || store.permission ? emeraldOwned : goldAccent)
                        Text(snapshot ? "Overlay preview" : store.permission ? "Screen Recording Active" : "Allow Screen Recording")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                Text("ENGINE")
                    .font(.system(size: 10, weight: .bold)).tracking(0.9).foregroundStyle(subtleText)
                VStack(alignment: .leading, spacing: 6) {
                    Label("Cycle build plan   ⌥⌘B", systemImage: "keyboard")
                    Label("Unified Aegis Tiers (OP–D)", systemImage: "sparkles")
                    Label("Tab scoreboard recognition", systemImage: "scope")
                }
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.74))
            }
            Spacer(minLength: 10)
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(store.data.loaded ? emeraldOwned : amberWarn).frame(width: 6, height: 6)
                    Text(snapshot ? "Patch \(shortPatch) · Preview" : "Patch \(shortPatch) · \(store.data.catalog.augments.count) augments")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                }
                HStack(spacing: 6) {
                    Button("Refresh Data") { store.reloadData() }.buttonStyle(.plain).font(.caption).foregroundStyle(goldSoft)
                }
                Text("Read-only overlay. No automation or injection.")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.38))
            }
    }

    private func compositions(_ context: MayhemContext) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach([false, true], id: \.self) { enemy in
                let team = enemy ? context.enemies : context.allies
                HStack {
                    Text(enemy ? "ENEMY TEAM" : "YOUR TEAM")
                        .font(.system(size: 10, weight: .bold)).tracking(0.8)
                        .foregroundStyle(enemy ? Color(red: 0.96, green: 0.52, blue: 0.48) : goldAccent)
                    Spacer()
                    if enemy {
                        Text(store.teamSignals.joined(separator: "  ·  ")).foregroundStyle(goldSoft)
                    } else if !snapshot {
                        Text("Click a champion to tag augments").foregroundStyle(subtleText)
                    }
                }.font(.system(size: 10, weight: .medium))
                MayhemChipFlow(spacing: 6, lineSpacing: 4) {
                    if !enemy {
                        Text(store.championName(context.championKey)).foregroundStyle(goldSoft)
                            .padding(.horizontal, 5).padding(.vertical, 3)
                    }
                    ForEach(Array(team.enumerated()), id: \.offset) { _, member in
                        MayhemTeamTag(store: store, member: member, enemy: enemy, snapshot: snapshot)
                            .id(member.championKey)
                    }
                }.font(.system(size: 12, weight: .medium))
            }
            if !store.teamWarnings.isEmpty {
                Divider()
                Label(store.teamWarnings.joined(separator: "   /   "), systemImage: "scope")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(amberWarn)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(surfaceCard, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(.white.opacity(0.07), lineWidth: 1))
    }

    private var augmentEditor: some View {
        block("AUGMENT BROWSER & HELD OVERRIDE") {
            Text(store.heldAugmentStatus).font(.caption).foregroundStyle(subtleText)
            ForEach(store.heldIDs, id: \.self) { id in
                HStack {
                    Text(store.augmentName(id)).font(.callout.bold())
                    Spacer()
                    Button("Remove") { store.removeHeld(id) }.controlSize(.small)
                }
            }
            if !store.recentOfferIDs.isEmpty {
                HStack(spacing: 6) {
                    Text("Mark picked:").font(.caption).foregroundStyle(subtleText)
                    ForEach(store.recentOfferIDs.filter { !store.heldIDs.contains($0) }, id: \.self) { id in
                        Button(store.augmentName(id)) { store.setHeld(id) }.controlSize(.small)
                    }
                }
            }
            Toggle("Include held augments in advice", isOn: $store.heldConfirmed)
                .toggleStyle(.switch).controlSize(.small)
                .onChange(of: store.heldConfirmed) { _ in store.reanalyze() }
            if store.manualOffers {
                Button("Resume automatic offer detection") { store.useDetectedOffers() }.controlSize(.small)
            }
            TextField("Search augments to inspect items or test combos…", text: $store.augmentSearch)
                .textFieldStyle(.roundedBorder)
            if !store.augmentSearch.isEmpty {
                ForEach(store.matchingAugments.prefix(12)) { augment in
                    let rec = store.recommendedItems(for: augment.id, limit: 4)
                    HStack(spacing: 8) {
                        Text(augment.name).font(.callout)
                        if let rec, !rec.items.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(rec.items) { item in
                                    MayhemCachedItemIcon(id: item.id, name: item.name,
                                                         patch: store.data.catalog.patch, size: 20, cornerRadius: 4)
                                }
                            }
                        }
                        if let avoid = rec?.avoid {
                            Text(avoid).font(.caption2).foregroundStyle(amberWarn)
                        }
                        Spacer()
                        Button(store.offeredIDs.contains(augment.id) ? "Remove" : "Offer") { store.toggleOffer(augment.id) }
                            .controlSize(.small)
                        Button("Held") { store.setHeld(augment.id) }
                            .controlSize(.small)
                            .disabled(store.heldIDs.contains(augment.id))
                    }
                }
            }
        }
    }

    @ViewBuilder private func controlSlider(_ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        if snapshot {
            let position = (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound)
            GeometryReader { proxy in
                let offset = max(0, proxy.size.width - 12) * position
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14)).frame(height: 3)
                    Capsule().fill(goldAccent).frame(width: offset + 6, height: 3)
                    Circle().fill(ivoryText).frame(width: 12, height: 12).offset(x: offset)
                }
            }.frame(height: 12)
        } else { Slider(value: value, in: range).controlSize(.small) }
    }

    private func sidebarSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.86))
            Spacer(minLength: 8)
            if snapshot {
                Capsule().fill(isOn.wrappedValue ? goldAccent : subtleText)
                    .frame(width: 29, height: 16)
                    .overlay(alignment: isOn.wrappedValue ? .trailing : .leading) {
                        Circle().fill(ivoryText).padding(2)
                    }
            } else {
                Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
        }
    }

    private func block<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold)).tracking(0.9)
                .foregroundStyle(goldAccent)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(surfaceCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.07), lineWidth: 1))
    }
}
