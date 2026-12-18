import MayhemLiveCore
import SwiftUI

struct MayhemBuildPreview: View {
    @ObservedObject var store: MayhemLiveStore
    @State private var mode = "ingame"
    @State private var champion = "kayle"
    @State private var augment = "none"
    @State private var magic = true
    @State private var offerPreset = "onhit"
    @State private var lobbyPreset = "nofront"

    private static let offerPresets: [(key: String, label: String, ids: [Int])] = [
        ("onhit", "On-Hit Trio", [MayhemAugmentID.masterOfDuality, MayhemAugmentID.doubleTap, MayhemAugmentID.typhoon]),       // Master of Duality, Double Tap, Typhoon
        ("mage", "Burn & Crit Trio", [MayhemAugmentID.erosion, MayhemAugmentID.jeweledGauntlet, MayhemAugmentID.veilOfWarding]),   // Erosion, Jeweled Gauntlet, Veil of Warding
        ("convert", "Pivot Trio", [MayhemAugmentID.adapt, MayhemAugmentID.escapade, MayhemAugmentID.apexInventor]),      // ADAPt, escAPADe, Apex Inventor
        ("tank", "Tank & Support", [MayhemAugmentID.proteinShake, MayhemAugmentID.armoredImpact, MayhemAugmentID.sonicBoom]),     // Protein Shake, Armored Impact, Sonic Boom
        ("maestro", "Jhin Maestro (4 cards)", [MayhemAugmentID.erosion, MayhemAugmentID.bluntForce, MayhemAugmentID.sonicBoom, MayhemAugmentID.jeweledGauntlet])
    ]

    private static let lobbyPresets: [(key: String, label: String, local: String, allies: [String], bench: [String])] = [
        ("flex", "Flex frontline", "volibear", ["lux", "xerath", "ezreal", "brand"], ["poppy", "kayle", "sona", "ashe", "garen"]),
        ("nofront", "0 Frontline", "jinx", ["lux", "xerath", "ezreal", "brand"], ["poppy", "kayle", "sona", "ashe", "garen"]),
        ("allad", "All-AD Team", "ashe", ["jinx", "yasuo", "zed", "darius"], ["gwen", "brand", "kayle", "kassadin", "caitlyn"]),
        ("keep", "Keep OP Carry", "kayle", ["nautilus", "jinx", "lux", "sona"], ["ashe", "garen", "nunu", "kennen"])
    ]

    private func refresh() {
        store.setPreview(magic: magic, champion: champion,
                         conversion: MayhemStatConversion.Direction(rawValue: augment))
        applyPreset()
    }

    private func applyPreset() {
        if let preset = Self.offerPresets.first(where: { $0.key == offerPreset }) {
            store.setPreviewOffers(preset.ids)
        }
    }

    private func applyLobby() {
        if let preset = Self.lobbyPresets.first(where: { $0.key == lobbyPreset }) {
            store.setPreviewChampSelect(localKey: preset.local, allyKeys: preset.allies, benchKeys: preset.bench, timeLeft: 24)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Picker("Preview Mode", selection: $mode) {
                    Text("In-Game HUD").tag("ingame")
                    Text("Champ Select").tag("champselect")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 224).controlSize(.small)
                Spacer(minLength: 8)
                if mode == "ingame" {
                    Picker("Champion", selection: $champion) {
                        Text("Volibear").tag("volibear")
                        Text("Kayle").tag("kayle")
                        Text("Jinx").tag("jinx")
                        Text("Malphite").tag("malphite")
                        Text("Miss Fortune").tag("missfortune")
                    }.controlSize(.small)
                    Picker("Offer", selection: $offerPreset) {
                        ForEach(Self.offerPresets, id: \.key) { preset in
                            Text(preset.label).tag(preset.key)
                        }
                    }.controlSize(.small)
                    Picker("Enemies", selection: $magic) {
                        Text("AP").tag(true)
                        Text("AD").tag(false)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 88).controlSize(.small)
                } else {
                    Picker("Lobby", selection: $lobbyPreset) {
                        ForEach(Self.lobbyPresets, id: \.key) { preset in
                            Text(preset.label).tag(preset.key)
                        }
                    }.controlSize(.small)
                }
            }

            if mode == "champselect" {
                VStack(alignment: .leading, spacing: 12) {
                    Text("CHAMP SELECT PICK ADVISOR PREVIEW · CLICK ANY BENCH CHAMP TO SIMULATE SWAP")
                        .font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(goldAccent)
                    if let advice = store.champSelectAdvice {
                        MayhemChampSelectOverlayView(
                            advice: advice,
                            patch: store.data.catalog.patch,
                            compact: false,
                            plan: .draft(store),
                            onSelectCandidate: { store.swapPreviewChampSelect(to: $0) }
                        )
                    } else {
                        Text("Loading champion win-rate table…").font(.callout).foregroundStyle(subtleText)
                    }
                }
                .padding(18)
                .background(
                    LinearGradient(colors: [Color(red: 0.035, green: 0.042, blue: 0.062),
                                            Color(red: 0.025, green: 0.029, blue: 0.044)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("LIVE HUD PREVIEW")
                        .font(.system(size: 10, weight: .bold)).tracking(0.9).foregroundStyle(goldAccent)
                    HStack(alignment: .top, spacing: 14) {
                        CompactAdvice(store: store, interactive: true)
                        Spacer(minLength: 8)
                    }
                    if !store.offeredIDs.isEmpty {
                        let presentations = store.augmentPresentations
                        let ratings = store.aegisRatings
                        let reroll = store.cachedOfferSnapshot.reroll
                        HStack(alignment: .bottom, spacing: 14) {
                            ForEach(store.offeredIDs, id: \.self) { id in
                                let pres = presentations[id] ?? .waiting
                                let rec = store.cachedOfferSnapshot.recommendations[id]
                                let partner = store.cachedOfferSnapshot.heldPartners[id]
                                VStack(spacing: 7) {
                                    MayhemAugmentBadge(
                                        name: store.augmentName(id),
                                        presentation: pres,
                                        reference: MayhemAugmentReference(store: store, id: id),
                                        aegisRating: ratings[id],
                                        decisionCue: reroll.cue(for: id),
                                        pivot: store.pivots.diffs[id]?.itemLabel(intent: store.buildIntent),
                                        recommendation: rec,
                                        heldPartner: partner,
                                        patch: store.data.catalog.patch,
                                        contentWidth: MayhemAugmentBadge.width
                                    )
                                    Text(store.augmentName(id))
                                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.76))
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .background(
                    LinearGradient(colors: [Color(red: 0.035, green: 0.042, blue: 0.062),
                                            Color(red: 0.025, green: 0.029, blue: 0.044)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
            }
        }
        .onAppear { applyPreset(); applyLobby() }
        .onChange(of: store.data.loaded) { loaded in
            if loaded {
                if store.offeredIDs.isEmpty { applyPreset() }
                if store.champSelectAdvice == nil { applyLobby() }
            }
        }
        .onChange(of: mode) { store.previewingDraft = $0 == "champselect" }
        .onChange(of: champion) { _ in refresh() }
        .onChange(of: augment) { _ in refresh() }
        .onChange(of: magic) { _ in refresh() }
        .onChange(of: offerPreset) { _ in applyPreset() }
        .onChange(of: lobbyPreset) { _ in applyLobby() }
    }
}
