import AppKit
import SwiftUI
import MayhemCore
import MayhemAI

private let teal = Color(red: 0.35, green: 0.88, blue: 0.78)
private let canvas = Color(red: 0.055, green: 0.07, blue: 0.10)
private let surface = Color(red: 0.09, green: 0.11, blue: 0.15)

@MainActor final class CoachModel: ObservableObject {
    @Published private(set) var scenario = Scenario.demo
    @Published private(set) var analysis = CoachEngine.analyze(Scenario.demo)
    @Published private(set) var aiReview: AIReview?
    @Published private(set) var busy = false
    @Published private(set) var blocked = false
    @Published var notice = ""
    @Published var apiKey = ""
    @Published var modelName = "gpt-4.1-mini"
    @Published var showAISetup = false
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        checkGamePresence()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkGamePresence() }
        }
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.checkGamePresence() }
            })
        }
    }

    private func leagueIsOpen() -> Bool {
        NSWorkspace.shared.runningApplications.contains { app in
            LeagueAppPresence.matches(bundleID: app.bundleIdentifier, name: app.localizedName,
                                      executableName: app.executableURL?.lastPathComponent)
        }
    }

    func checkGamePresence() {
        let nowBlocked = leagueIsOpen()
        if nowBlocked && !blocked {
            cancelAI()
            aiReview = nil
            showAISetup = false
            notice = "Review is paused while League is open. Close the League client and game to continue."
        }
        if blocked && !nowBlocked { notice = "League is closed. Offline review is available." }
        blocked = nowBlocked
    }

    func cancelAI() {
        generation = UUID()
        task?.cancel()
        task = nil
        busy = false
    }

    func replace(_ next: Scenario, message: String = "Scenario updated. Local comparison recalculated.") {
        checkGamePresence()
        guard !blocked else { return }
        do {
            try ScenarioDecoder.validate(next)
            cancelAI()
            scenario = next
            analysis = CoachEngine.analyze(next)
            aiReview = nil
            notice = message
        } catch { notice = error.localizedDescription }
    }

    func setGold(_ amount: Int) {
        var next = scenario
        next.gold = amount
        replace(next)
    }

    func toggleItem(_ id: String) {
        var next = scenario
        if next.ownedItemIDs.contains(id) { next.ownedItemIDs.removeAll { $0 == id } }
        else { next.ownedItemIDs.append(id) }
        replace(next)
    }

    func explore(_ id: String) {
        var next = scenario
        do {
            try next.chooseAugment(id: id)
            replace(next, message: "Added to this fictional scenario. The build alternatives now reflect that choice.")
        } catch { notice = error.localizedDescription }
    }

    func importScenario() {
        checkGamePresence()
        guard !blocked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "Open a fictional or completed-match scenario. Do not import a live match."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 256_000 else { throw ImportError.tooLarge }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            replace(try ScenarioDecoder.decode(data), message: "Saved scenario validated and imported.")
        } catch { notice = "Could not open scenario: \(error.localizedDescription)" }
    }

    func exportScenario() {
        checkGamePresence()
        guard !blocked else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "mayhem-scenario.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ScenarioDecoder.encode(scenario).write(to: url, options: .atomic)
            notice = "Scenario exported. It contains only the fields shown in the scenario model."
        } catch { notice = "Could not save scenario: \(error.localizedDescription)" }
    }

    func requestAI() {
        checkGamePresence()
        guard !blocked else { return }
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { showAISetup = true; return }
        cancelAI()
        let currentGeneration = generation
        let snapshot = scenario
        let baseline = analysis
        let key = apiKey
        let model = modelName
        busy = true
        aiReview = nil
        notice = "Sending this saved scenario to OpenAI for analysis…"
        task = Task {
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let scenarioJSON = String(decoding: try ScenarioDecoder.encode(snapshot), as: UTF8.self)
                let baselineJSON = String(decoding: try encoder.encode(baseline), as: UTF8.self)
                let input = AIReviewInput(scenarioJSON: scenarioJSON, baseAnalysisJSON: baselineJSON,
                    offeredChoiceIDs: baseline.augments.filter(\.eligible).map(\.id),
                    allowedItemIDs: snapshot.allowedNextItems.map(\.id))
                let response = try await AIReviewClient().review(input: input, apiKey: key, model: model)
                for route in response.itemRoutes { try snapshot.validateRoute(itemIDs: route.itemIDs) }
                try Task.checkCancellation()
                checkGamePresence()
                guard !blocked, generation == currentGeneration else { return }
                aiReview = response
                busy = false
                notice = "AI review ready for this scenario. Verify its reasoning against the supplied mechanics."
            } catch is CancellationError {
                if generation == currentGeneration { busy = false; notice = "AI request cancelled." }
            } catch {
                guard generation == currentGeneration else { return }
                busy = false
                notice = error.localizedDescription
            }
        }
    }

    enum ImportError: LocalizedError {
        case tooLarge
        var errorDescription: String? { "Choose a scenario smaller than 256 KB." }
    }
}

@main struct MayhemCoachApp: App {
    @StateObject private var model = CoachModel()
    var body: some Scene {
        WindowGroup("Mayhem Coach Lab") {
            CoachView(model: model)
                .preferredColorScheme(.dark)
                .frame(minWidth: 980, minHeight: 700)
        }
        .defaultSize(width: 1220, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("About this prototype") {
                    NSApplication.shared.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Mayhem Coach Lab",
                        .applicationVersion: "0.1.0 — Offline prototype",
                        .credits: NSAttributedString(string: "Offline scenario study lab.\nNot endorsed by Riot Games. No live-game connection is included.")
                    ])
                }
            }
        }
    }
}

struct CoachView: View {
    @ObservedObject var model: CoachModel
    @State private var showDetails = false
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(teal.opacity(0.2))
            if model.blocked { blockedView }
            else {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { scenarioPanel.padding(22) }.frame(width: 320)
                    Rectangle().fill(Color.white.opacity(0.07)).frame(width: 1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            intro
                            if let review = model.aiReview { aiSection(review) }
                            augmentSection
                            routeSection
                            caveats
                        }.padding(26)
                    }
                }
            }
            Divider()
            HStack {
                Image(systemName: model.busy ? "sparkles" : "info.circle").foregroundColor(teal)
                Text(model.notice.isEmpty ? "Fictional demo • Change gold, inventory, or an augment to explore another route." : model.notice)
                    .font(.system(size: 11)).foregroundColor(.secondary).lineLimit(2)
                Spacer()
                Text("ENGLISH PREVIEW").font(.system(size: 9, weight: .medium)).foregroundColor(.secondary)
            }.padding(.horizontal, 22).padding(.vertical, 10)
        }
        .background(canvas)
        .sheet(isPresented: $model.showAISetup) { aiSetup }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "hexagon.fill").font(.system(size: 30)).foregroundStyle(teal)
                .overlay(Image(systemName: "sparkle").foregroundColor(canvas).font(.system(size: 14, weight: .bold)))
            VStack(alignment: .leading, spacing: 3) {
                Text("MAYHEM COACH LAB").font(.system(size: 17, weight: .bold, design: .rounded)).tracking(1.1)
                Text("Explore a build. Understand the tradeoffs.").font(.system(size: 12)).foregroundColor(.secondary)
            }
            Spacer()
            Label("Offline prototype", systemImage: "shield.lefthalf.filled").font(.system(size: 11, weight: .medium))
                .foregroundColor(teal).padding(.horizontal, 11).padding(.vertical, 7).background(teal.opacity(0.1)).clipShape(Capsule())
            Button { model.importScenario() } label: { Image(systemName: "square.and.arrow.down") }.help("Import saved scenario").disabled(model.blocked)
            Button { model.exportScenario() } label: { Image(systemName: "square.and.arrow.up") }.help("Export scenario").disabled(model.blocked)
            Button { model.showAISetup = true } label: { Image(systemName: "slider.horizontal.3") }.help("Optional AI settings").disabled(model.blocked)
        }.buttonStyle(.borderless).padding(22)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("THE DECISION ROOM").font(.system(size: 10, weight: .bold)).tracking(2).foregroundColor(teal)
                    Text("More than a tier list.").font(.system(size: 28, weight: .semibold, design: .rounded))
                }
                Spacer()
                if model.busy {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { model.cancelAI(); model.notice = "AI request cancelled." }
                } else {
                    Button { model.showAISetup = true } label: {
                        Label("Analyze with AI", systemImage: "sparkles").font(.system(size: 12, weight: .semibold))
                    }.buttonStyle(.borderedProminent).tint(teal).foregroundColor(canvas)
                }
            }
            Text(model.analysis.summary).font(.system(size: 13)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Label("Fictional or completed-match study only. Live-game recommendations are not included.", systemImage: "lock.shield")
                .font(.system(size: 11)).foregroundColor(Color.orange.opacity(0.9))
        }
    }

    private var scenarioPanel: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                label("YOUR SCENARIO")
                Spacer()
                Button("Reset demo") { model.replace(.demo, message: "Fictional demo restored.") }.font(.system(size: 10)).buttonStyle(.borderless).foregroundColor(teal)
            }
            Menu {
                Button("Mixed opposing team") { model.replace(.demo) }
                Button("Magic-heavy opposing team") { model.replace(.demoMagicThreat) }
                Button("Physical-heavy opposing team") { model.replace(.demoPhysicalThreat) }
            } label: {
                Label("Change example composition", systemImage: "person.3")
                    .font(.system(size: 11))
            }.menuStyle(.borderlessButton).foregroundColor(teal)
            VStack(alignment: .leading, spacing: 10) {
                Text(model.scenario.champion).font(.system(size: 26, weight: .semibold, design: .rounded))
                Text(model.scenario.title).font(.system(size: 12)).foregroundColor(.secondary)
                HStack {
                    Text("Gold available").font(.system(size: 12)).foregroundColor(.secondary)
                    Spacer()
                    Stepper(value: Binding(get: { model.scenario.gold }, set: { model.setGold($0) }), in: 0...30000, step: 100) {
                        Text("\(model.scenario.gold)").font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundColor(.yellow)
                    }.frame(width: 116)
                }
                Text("Patch: \(model.scenario.patch) · \(model.scenario.freshness.rawValue)")
                    .font(.system(size: 10)).foregroundColor(.secondary)
            }.padding(16).background(surface).cornerRadius(12)
            VStack(alignment: .leading, spacing: 9) {
                label("HELD AUGMENTS")
                if model.scenario.heldAugments.isEmpty { Text("None selected in this scenario.").font(.system(size: 12)).foregroundColor(.secondary) }
                ForEach(model.scenario.heldAugments, id: \.id) { augment in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.diamond").foregroundColor(teal)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(augment.name).font(.system(size: 12, weight: .medium))
                            Text(augment.effect).font(.system(size: 10)).foregroundColor(.secondary)
                        }
                    }
                }
            }
            roster("YOUR TEAM", model.scenario.allies, tint: teal)
            roster("OPPOSING TEAM", model.scenario.enemies, tint: .orange)
            VStack(alignment: .leading, spacing: 9) {
                label("INVENTORY WHAT-IF")
                Text("Mark an item as owned to reconsider the route.").font(.system(size: 10)).foregroundColor(.secondary)
                ForEach(model.scenario.items, id: \.id) { item in
                    Button { model.toggleItem(item.id) } label: {
                        HStack {
                            Image(systemName: model.scenario.ownedItemIDs.contains(item.id) ? "checkmark.square.fill" : "square")
                                .foregroundColor(model.scenario.ownedItemIDs.contains(item.id) ? teal : .secondary)
                            Text(item.name).font(.system(size: 11)).foregroundColor(.primary)
                            Spacer()
                        }
                    }.buttonStyle(.plain)
                }
            }
            DisclosureGroup("Scenario data", isExpanded: $showDetails) {
                Text(String(decoding: (try? ScenarioDecoder.encode(model.scenario)) ?? Data(), as: UTF8.self))
                    .font(.system(size: 9, design: .monospaced)).textSelection(.enabled).foregroundColor(.secondary)
            }.font(.system(size: 11)).foregroundColor(.secondary)
        }
    }

    private var augmentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Augment possibilities", subtitle: "LOCAL RULES · EXPLAINED FIT, NO WIN-RATE ESTIMATES")
            if model.analysis.augments.isEmpty {
                Text("Your choice is now in the scenario. Compare the updated routes below, or reset to explore another augment.")
                    .font(.system(size: 12)).foregroundColor(.secondary).padding(18).frame(maxWidth: .infinity, alignment: .leading).background(surface).cornerRadius(12)
            }
            ForEach(model.analysis.augments, id: \.id) { choice in
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "diamond").foregroundColor(teal)
                        Text(choice.name).font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text(choice.fitLabel).font(.system(size: 10, weight: .medium)).foregroundColor(teal)
                    }
                    ForEach(Array(choice.reasons.enumerated()), id: \.offset) { _, reason in
                        Text(reason).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Explore this choice") { model.explore(choice.id) }
                        .font(.system(size: 11, weight: .medium)).buttonStyle(.bordered).disabled(!choice.eligible)
                }.padding(17).frame(maxWidth: .infinity, alignment: .leading).background(surface).cornerRadius(12)
            }
        }
    }

    private var routeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Build alternatives", subtitle: "LOCAL RULES · RECOMPUTED FOR THIS SCENARIO")
            ForEach(model.analysis.routes, id: \.id) { route in
                VStack(alignment: .leading, spacing: 12) {
                    Text(route.title).font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 9) {
                        ForEach(Array(route.items.enumerated()), id: \.offset) { index, item in
                            if index > 0 { Image(systemName: "arrow.right").foregroundColor(.secondary) }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name).font(.system(size: 12, weight: .medium)).foregroundColor(teal)
                                Text("\(item.cost) total gold").font(.system(size: 10)).foregroundColor(.secondary)
                            }.padding(10).background(teal.opacity(0.06)).cornerRadius(8)
                        }
                    }
                    Text(route.nextPurchase).font(.system(size: 12, weight: .medium))
                    ForEach(Array(route.reasons.enumerated()), id: \.offset) { _, reason in
                        Text(reason).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(17).frame(maxWidth: .infinity, alignment: .leading).background(surface).cornerRadius(12)
            }
            if model.analysis.routes.isEmpty { Text("No supported unowned route remains in this scenario’s item catalog.").font(.system(size: 12)).foregroundColor(.secondary) }
        }
    }

    private func aiSection(_ review: AIReview) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("AI scenario review", systemImage: "sparkles").font(.system(size: 17, weight: .semibold)).foregroundColor(teal)
            Text(review.summary).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(review.alternatives.enumerated()), id: \.offset) { _, alternative in
                let name = model.scenario.offeredAugments.first { $0.id == alternative.choiceID }?.name ?? alternative.choiceID
                VStack(alignment: .leading, spacing: 5) {
                    Text(name).font(.system(size: 13, weight: .semibold))
                    Text(alternative.explanation).font(.system(size: 12))
                    Text("Tradeoff: \(alternative.tradeoff)").font(.system(size: 11)).foregroundColor(.secondary)
                }
            }
            ForEach(Array(review.itemRoutes.enumerated()), id: \.offset) { _, route in
                Text(route.itemIDs.map { id in model.scenario.items.first { $0.id == id }?.name ?? id }.joined(separator: " → "))
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(teal)
                Text(route.explanation).font(.system(size: 12)).foregroundColor(.secondary)
            }
            ForEach(Array(review.uncertainties.enumerated()), id: \.offset) { _, uncertainty in
                Label(uncertainty, systemImage: "questionmark.circle").font(.system(size: 11)).foregroundColor(.orange)
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(teal.opacity(0.045)).overlay(RoundedRectangle(cornerRadius: 13).stroke(teal.opacity(0.4))).cornerRadius(13)
    }

    private var caveats: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(model.analysis.warnings.enumerated()), id: \.offset) { _, warning in
                Label(warning, systemImage: "info.circle").font(.system(size: 11)).foregroundColor(.secondary)
            }
            Text("Mayhem Coach Lab isn’t endorsed by Riot Games and doesn’t reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games, and all associated properties are trademarks or registered trademarks of Riot Games, Inc.")
                .font(.system(size: 9)).foregroundColor(.secondary).padding(.top, 6)
        }
    }

    private var blockedView: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield").font(.system(size: 50)).foregroundColor(teal)
            Text("Review paused while League is open").font(.system(size: 25, weight: .semibold))
            Text("This prototype is for fictional scenarios and reflection after a match.\nClose the League client and game to use it. It has no live-game mode.")
                .multilineTextAlignment(.center).foregroundColor(.secondary)
            Button("Check again") { model.checkGamePresence() }.buttonStyle(.bordered)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(50)
    }

    private var aiSetup: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Optional AI review", systemImage: "sparkles").font(.system(size: 23, weight: .semibold)).foregroundColor(teal)
            Text("Analyze this saved scenario with OpenAI. The local comparison works without an API key.")
                .font(.system(size: 13)).foregroundColor(.secondary)
            TextField("API model", text: $model.modelName).textFieldStyle(.roundedBorder)
            SecureField("OpenAI API key", text: $model.apiKey).textFieldStyle(.roundedBorder)
            Text("Only the current scenario and local analysis are sent when you press the button below. Scenario text is sent as entered: avoid personal details. Your key stays in memory for this session and is never saved. API usage may incur charges.")
                .font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Clear key") { model.apiKey = "" }
                Spacer()
                Button("Cancel") { model.showAISetup = false }
                Button("Send scenario & analyze") { model.showAISetup = false; model.requestAI() }
                    .buttonStyle(.borderedProminent).tint(teal).foregroundColor(canvas)
                    .disabled(model.blocked || model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.modelName.isEmpty)
            }
        }.padding(30).frame(width: 510).background(canvas)
    }

    private func label(_ title: String) -> some View {
        Text(title).font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundColor(.secondary)
    }
    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 19, weight: .semibold, design: .rounded))
            Text(subtitle).font(.system(size: 9, weight: .medium)).tracking(0.6).foregroundColor(.secondary)
        }
    }
    private func roster(_ title: String, _ players: [Combatant], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            label(title)
            ForEach(Array(players.enumerated()), id: \.offset) { _, player in
                HStack(alignment: .top, spacing: 10) {
                    Text(String(player.champion.prefix(1))).font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tint).frame(width: 28, height: 28).background(tint.opacity(0.1)).cornerRadius(7)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.champion).font(.system(size: 12, weight: .medium))
                        Text("\(player.role) · \(player.damage.rawValue)").font(.system(size: 10)).foregroundColor(.secondary)
                    }
                    Spacer()
                }
            }
        }
    }
}
