import MayhemDomainCore
import MayhemLiveCore
import SwiftUI

/// Manual selection keeps the draft advisor usable before the public game
/// feed is available. Only champion keys chosen from the catalog are accepted.
struct MayhemManualDraft: View {
    @ObservedObject var store: MayhemLiveStore
    @State private var local = ""
    @State private var allies: [String] = []
    @State private var bench: [String] = []
    @State private var query = ""

    private func refresh() {
        store.setManualDraft(localKey: local, allyKeys: allies, benchKeys: bench)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Build a draft").font(.headline)
            Text("Select your champion, teammates and available bench picks.").foregroundStyle(subtleText)
            TextField("Search champions", text: $query).textFieldStyle(.roundedBorder)
            MayhemChipFlow(spacing: 6, lineSpacing: 5) {
                ForEach([local] + allies + bench, id: \.self) { key in
                    if !key.isEmpty {
                        let role = key == local ? "You" : allies.contains(key) ? "Ally" : "Bench"
                        Button(role + " · " + store.championName(key) + " ×") {
                            if key == local { local = "" }
                            allies.removeAll { $0 == key }
                            bench.removeAll { $0 == key }
                            refresh()
                        }.controlSize(.small)
                    }
                }
                Button("Clear") { local = ""; allies = []; bench = []; refresh() }
            }
            if !query.isEmpty {
                let options = store.data.catalog.champions.values.filter {
                    $0.name.localizedCaseInsensitiveContains(query) && $0.key != local &&
                        !allies.contains($0.key) && !bench.contains($0.key)
                }.sorted { $0.name < $1.name }
                ForEach(options.prefix(6), id: \.key) { champ in
                    HStack {
                        Text(champ.name)
                        Spacer()
                        Button("You") { local = champ.key; query = ""; refresh() }
                        Button("Ally") { allies.append(champ.key); query = ""; refresh() }.disabled(allies.count >= 4)
                        Button("Bench") { bench.append(champ.key); query = ""; refresh() }.disabled(bench.count >= 10)
                    }.controlSize(.small)
                }
            }
        }
        .disabled(store.isLive || !store.data.loaded)
        .onAppear {
            guard let draft = store.manualDraft else { return }
            local = store.data.championKey(forNumericID: draft.localChampionID) ?? ""
            allies = draft.allyChampionIDs.compactMap { store.data.championKey(forNumericID: $0) }
            bench = draft.benchChampionIDs.compactMap { store.data.championKey(forNumericID: $0) }
        }
    }
}

struct MayhemTeamTag: View {
    @ObservedObject var store: MayhemLiveStore
    let member: MayhemPlayer
    let enemy: Bool
    let snapshot: Bool
    @State private var showing = false
    @State private var query = ""
    private var options: [MayhemAugment] {
        store.data.catalog.augments.values.filter {
            !store.isIgnoredSkillEmpowermentAugment($0.id) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }.sorted {
            let a = member.augments.contains($0.id), b = member.augments.contains($1.id)
            return a != b ? a : $0.name < $1.name
        }
    }
    private var chip: some View {
        HStack(spacing: 4) {
            Text(store.championName(member.championKey))
            if !member.augments.isEmpty {
                Text("\(member.augments.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(goldAccent)
            } else if !snapshot {
                Image(systemName: "plus").font(.system(size: 8, weight: .semibold)).foregroundStyle(subtleText)
            }
        }
        .foregroundStyle(ivoryText).padding(.horizontal, 7).padding(.vertical, 3)
        .background(.white.opacity(0.07), in: Capsule())
    }
    var body: some View {
        if snapshot { chip } else {
            Button { query = ""; showing = true } label: { chip }
                .buttonStyle(.plain)
                .help(member.augments.isEmpty ? "Tag a known augment" : member.augments.map(store.augmentName).joined(separator: " · "))
                .popover(isPresented: $showing) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(store.championName(member.championKey) + " · Augments").font(.headline)
                        TextField("Search augments", text: $query).textFieldStyle(.roundedBorder)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 3) {
                                ForEach(options) { option in
                                    let known = member.augments.contains(option.id)
                                    Button {
                                        store.toggleTeamAugment(option.id, championKey: member.championKey, enemy: enemy)
                                    } label: {
                                        Label(option.name, systemImage: known ? "checkmark.circle.fill" : "circle")
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.vertical, 4).contentShape(Rectangle())
                                    }.buttonStyle(.plain).disabled(!known && member.augments.count >= 5)
                                }
                            }
                        }
                    }.padding(14).frame(width: 276, height: 330)
                }
        }
    }
}

struct MayhemManualPlan: View {
    @ObservedObject var store: MayhemLiveStore
    let advice: MayhemChampSelectRecommendation
    @State private var intent: MayhemBuildIntent = .auto

    var body: some View {
        let plan = advice.currentPick.map { pick in
            MayhemPlanStrip(options: store.intentOptions(for: pick.championKey), selected: intent,
                gameplan: store.gameplan(for: advice, intent: intent)) { intent = $0 }
        }
        MayhemChampSelectOverlayView(advice: advice, patch: store.data.catalog.patch, compact: false, plan: plan)
    }
}
