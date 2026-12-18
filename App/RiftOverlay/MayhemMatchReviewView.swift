import MayhemLiveCore
import MayhemDomainCore
import MayhemSubscriptionAI
import SwiftUI

private let reviewGold = Color(red: 1, green: 0.88, blue: 0.65)
private let reviewGreen = Color(red: 0.37, green: 0.91, blue: 0.72)
private let reviewRed = Color(red: 1, green: 0.57, blue: 0.52)
private let reviewMuted = Color(red: 0.66, green: 0.68, blue: 0.75)

private extension View {
    func reviewSurface() -> some View {
        background(Color.white.opacity(0.043), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.08)))
    }

    func reviewLabel(_ color: Color = reviewMuted) -> some View {
        font(.system(size: 10, weight: .bold)).tracking(0.6).foregroundStyle(color)
    }
}

struct MayhemMatchReviewView: View {
    let catalog: MayhemCatalog
    let preview: Bool
    var debriefRevision = 0
    var saveFailed = false
    var personal = MayhemPersonalHistory()
    enum Panel: String, CaseIterable { case debrief = "Debrief", audit = "Decisions", trends = "Trends" }
    @State var panel: Panel = .debrief
    @State var showReplayTrends = false
    @State private var saved: [MayhemPostGame] = []
    @State private var pendingID: Date?
    @State private var report: MayhemMatchReviewReader.Report?
    @State private var revision = 0
    @State private var latest = false
    @State private var page = 0
    @State private var selected: Date?
    private var replayHistory: MayhemPersonalHistory { preview ? MayhemReviewPreview.sample.personal : personal }
    private var canCompare: Bool { !latest && !replayHistory.games.isEmpty }
    private var comparingReplays: Bool { panel == .trends && canCompare && showReplayTrends }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Match Review")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                if preview {
                    Text("SAMPLE").reviewLabel(reviewGold)
                }
                Spacer()
                HStack(spacing: 2) {
                    scopeButton("Last session", active: latest)
                    scopeButton("All matched", active: !latest)
                }
                .padding(3).background(.white.opacity(0.05), in: Capsule())
                if !preview {
                    Button {
                        revision += 1
                    } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain).help("Read local replays and sessions again")
                }
            }
            if let data = preview ? MayhemReviewPreview.sample : report {
                let matches = latest ? Self.lastSession(data.matches) : data.matches
                let linked = Set(data.matches.map(\.id))
                let unlinked = saved.filter { !linked.contains($0.id) }
                if saveFailed { Text("The local debrief could not be saved. Replay analysis remains available.").foregroundStyle(reviewRed) }
                if !unlinked.isEmpty { pending(unlinked, latestMatch: data.matches.first?.id) }
                if matches.isEmpty {
                    if unlinked.isEmpty { empty(data) }
                } else {
                    let summary = MayhemMatchReview.Summary(matches: matches)
                    let match = matches.first { $0.id == selected } ?? matches[0]
                    overview(summary)
                    ReviewColumns {
                        history(summary, match)
                        details(match, summary: summary)
                    }
                    insights(summary)
                    if !preview {
                        Text("\(matches.count) games shown   ·   \(data.matches.count) matched from \(data.replayCount) replays and \(data.sessionCount) session files")
                            .font(.caption).foregroundStyle(reviewMuted)
                    }
                }
            } else {
                ProgressView("Matching local lineups…").frame(maxWidth: .infinity, minHeight: 225)
            }
        }
        .font(.system(size: 13)).foregroundStyle(Color(white: 0.96)).monospacedDigit()
        .task(id: "\(revision)-\(catalog.patch ?? "")-\(preview)-\(debriefRevision)") {
            guard !preview else { return }
            let source = catalog
            let records = await MayhemDebriefArchive.live.load()
            guard !Task.isCancelled else { return }
            saved = records
            let task = Task.detached(priority: .utility) { MayhemMatchReviewReader.load(catalog: source) }
            let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            if !Task.isCancelled { report = result }
        }
    }

    private func empty(_ report: MayhemMatchReviewReader.Report) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.stack").font(.largeTitle).foregroundStyle(reviewGold)
            Text("No matched games yet").font(.title3.bold())
            Text(report.unavailable
                 ? "Play an ARAM: Mayhem match with Aegis running and save the replay in League to see debriefs here. Replays and session logs stay strictly on your Mac."
                 : "Save a replay for a game played with Aegis, then refresh. Only unambiguous lineups count.")
                .foregroundStyle(reviewMuted)
        }
        .multilineTextAlignment(.center).padding(30)
        .frame(maxWidth: .infinity, minHeight: 240).reviewSurface()
    }

    static func lastSession(_ matches: [MayhemMatchReview]) -> [MayhemMatchReview] {
        var session: [MayhemMatchReview] = []
        for game in matches {
            if let previous = session.last, previous.id.timeIntervalSince(game.id) > Double(game.seconds + 3_600) { break }
            session.append(game)
        }
        return session
    }

    private func scopeButton(_ text: String, active: Bool) -> some View {
        Button {
            if !active { latest.toggle(); selected = nil; page = 0; showReplayTrends = false }
        } label: {
            Text(text).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(active ? reviewGold : reviewMuted)
                .background(active ? reviewGold.opacity(0.13) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Last session groups matches separated by less than one hour of downtime.")
    }

    private func percent(_ rate: Double?) -> String {
        rate.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
    }

    private func overview(_ summary: MayhemMatchReview.Summary) -> some View {
        let recent = Array(summary.matches.prefix(12).reversed())
        let rates = recent.indices.map { i in
            MayhemMatchReview.Summary(matches: Array(recent.prefix(i + 1))).winRate
        }
        return HStack(spacing: 0) {
            metric(comparingReplays ? "MATCHED W–L" : "RECORD", "\(summary.wins)–\(summary.matches.count - summary.wins)", color: reviewGold,
                   trend: recent.map { $0.won ? 1.0 : 0.0 }, outcome: true)
            metric("WIN RATE", percent(summary.winRate), color: reviewGreen, trend: rates)
                .help("Running win rate across the 12 most recent matched games, oldest to newest")
            metric("AVG KDA", summary.mean(\.kda).map { String(format: "%.2f", $0) } ?? "—", trend: recent.map(\.kda))
                .help("Mean of (kills + assists) ÷ max(1, deaths) per game")
            metric("AVG KP", percent(summary.mean(\.participation)), trend: recent.map(\.participation))
            metric("DMG SHARE", percent(summary.mean(\.share)), trend: recent.map(\.share))
            metric("HELD ACC.", percent(summary.agreement), color: reviewGold,
                   trend: recent.map { MayhemMatchReview.Summary(matches: [$0]).agreement })
                .help("Held capture accuracy — confirmed replay picks ÷ (all replay picks + extra held IDs)")
        }
        .padding(.vertical, 14)
        .background(LinearGradient(colors: [reviewGold.opacity(0.075), .clear, reviewGreen.opacity(0.045)],
                                   startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
        .reviewSurface()
    }

    private func metric(_ title: String, _ value: String, color: Color = .white,
                        trend: [Double?], outcome: Bool = false) -> some View {
        VStack(spacing: 5) {
            Text(title).reviewLabel()
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(color)
            let peak = max(1, trend.compactMap { $0 }.max() ?? 1)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(trend.indices, id: \.self) { i in
                    let v = trend[i] ?? 0
                    let tint = outcome ? (v > 0 ? reviewGreen : reviewRed) : color.opacity(0.68)
                    Capsule().fill(trend[i] == nil ? .clear : tint)
                        .frame(width: 4, height: outcome ? 12 : 2 + 13 * v / peak)
                }
            }
            .frame(height: 15).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private func history(_ summary: MayhemMatchReview.Summary, _ match: MayhemMatchReview) -> some View {
        let pages = max(1, (summary.matches.count + 5) / 6)
        let current = min(page, pages - 1)
        let visible = Array(summary.matches.dropFirst(current * 6).prefix(6))
        return GeometryReader { frame in
            let columns = frame.size.width > 400 ? 3 : 1
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("MATCHES").reviewLabel(reviewGold)
                    Spacer()
                    Button { page = max(0, current - 1) } label: { Image(systemName: "chevron.left") }
                        .disabled(current == 0).help("Newer matches")
                    Text("\(current + 1) / \(pages)").font(.caption.monospacedDigit())
                    Button { page = min(pages - 1, current + 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(current == pages - 1).help("Older matches")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                ForEach(0..<((visible.count + columns - 1) / columns), id: \.self) { line in
                    HStack(spacing: 4) {
                        ForEach(visible.dropFirst(line * columns).prefix(columns)) { row in
                            Button { selected = row.id } label: {
                                historyRow(row, active: row.id == match.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(10).reviewSurface()
    }

    private func historyRow(_ row: MayhemMatchReview, active: Bool) -> some View {
        let color = row.won ? reviewGreen : reviewRed
        return HStack(spacing: 10) {
            Text(row.won ? "W" : "L").font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(color).frame(width: 30, height: 30)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(row.champion).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                HStack(spacing: 7) {
                    Text("\(row.kills)/\(row.deaths)/\(row.assists)")
                    Text(row.id, format: .dateTime.month(.abbreviated).day())
                }.foregroundStyle(reviewMuted).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.82)
            }
            Spacer(minLength: 0)
            if active { Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(reviewGold) }
        }
        .padding(8).background(active ? reviewGold.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? reviewGold.opacity(0.37) : .clear))
        .contentShape(Rectangle())
    }

    private func details(_ match: MayhemMatchReview, summary: MayhemMatchReview.Summary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(match.champion).font(.system(size: 21, weight: .semibold, design: .rounded))
                Text(match.won ? "VICTORY" : "DEFEAT").reviewLabel(match.won ? reviewGreen : reviewRed)
                Text(String(format: "%d:%02d", match.seconds / 60, match.seconds % 60))
                    .font(.caption).foregroundStyle(reviewMuted)
                Spacer()
                Text("\(match.kills) / \(match.deaths) / \(match.assists)").fontWeight(.semibold)
                Text("\(match.damage.formatted()) DMG").fontWeight(.semibold).foregroundStyle(reviewGold)
            }
            HStack(spacing: 3) {
                ForEach(Panel.allCases, id: \.self) { choice in
                    Button { panel = choice } label: {
                        Text(choice.rawValue).font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(panel == choice ? reviewGold : reviewMuted)
                            .background(panel == choice ? reviewGold.opacity(0.12) : .clear, in: Capsule())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Text(String(format: "%.1f deaths / 10m", match.deathsPerTen))
                    .font(.caption).foregroundStyle(reviewMuted)
            }
            switch panel {
            case .debrief:
                if let local = match.debrief {
                    // Replay-confirmed choices supersede a contrary live inference.
                    debrief(local.restoringSelection(from: saved))
                }
                Divider()
                matchup(match)
            case .audit:
                decisions(match)
            case .trends:
                trends(summary)
            }
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 406, alignment: .topLeading).reviewSurface()
    }

    private func pending(_ records: [MayhemPostGame], latestMatch: Date?) -> some View {
        let newest = records.first
        let current = records.first { $0.id == pendingID } ?? (newest.map { $0.id > (latestMatch ?? .distantPast) } == true ? newest : nil)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SAVED WITHOUT REPLAY").reviewLabel()
                Spacer()
                Menu {
                    ForEach(records) { entry in
                        Button("\(catalog.champions[entry.champion]?.name ?? entry.champion.capitalized) · \(entry.id.formatted())") {
                            pendingID = entry.id
                        }
                    }
                } label: {
                    if let current {
                        Text("\(catalog.champions[current.champion]?.name ?? current.champion.capitalized) · \(current.id.formatted())")
                    } else { Text("\(records.count) saved") }
                }.fixedSize()
            }
            if let current { debrief(current) }
        }.padding(14).reviewSurface()
    }

    private func debrief(_ record: MayhemPostGame) -> some View {
        let lines = record.takeaways(catalog: preview ? MayhemReviewPreview.sampleCatalog : catalog)
        let labels = ["PICK", "BUILD", "RESET"]
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("POST-GAME DEBRIEF").reviewLabel(reviewGold)
                Spacer()
                Text(record.selection == nil ? "ON DEVICE" : "ASTRA").reviewLabel(reviewGreen)
            }
            ForEach(lines.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(labels[i]).reviewLabel(reviewMuted)
                        if let time = lines[i].time {
                            Text(time).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(reviewGold)
                        }
                    }.frame(width: 48, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(lines[i].observation).font(.system(size: 13, weight: .semibold))
                        Text(lines[i].play).font(.system(size: 12.5)).foregroundStyle(Color.white.opacity(0.78))
                    }.fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(.vertical, 5)
    }

    private func decisions(_ match: MayhemMatchReview) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("AUGMENT AUDIT").reviewLabel(reviewGold)
                Spacer()
                if match.extraHolds > 0 { Text("\(match.extraHolds) extra held").foregroundStyle(reviewRed) }
                Text("Δ = your score − #1").font(.caption).foregroundStyle(reviewMuted)
            }
            audit(match)
            Divider()
            Text("FINAL BUILD  /  AEGIS PLAN").reviewLabel(reviewGold)
            build("Final", items: match.inventory, reference: match.opening)
            build("First plan", items: match.opening, reference: match.inventory)
            if !match.purchases.isEmpty {
                let followed = match.purchases.filter { $0.subject == $0.alternative }.count
                Text("\(followed)/\(match.purchases.count) observed completions matched the preceding core call.")
                    .font(.caption).foregroundStyle(reviewMuted)
            }
        }
    }

    private func trends(_ summary: MayhemMatchReview.Summary) -> some View {
        func format(_ value: Double?) -> String { value.map { String(format: "%.2f", $0) } ?? "—" }
        let local = comparingReplays
        let history = summary.trendGames(local: replayHistory, useLocal: local)
        let roles = MayhemMatchReview.Summary.records(history.games.map { ($0.role, $0.won) })
        let rates = history.games.map { (rate: $0.deathsPerTen, won: $0.won) }
        return VStack(alignment: .leading, spacing: 9) {
            if canCompare {
                HStack(spacing: 4) {
                    ForEach([false, true], id: \.self) { all in
                        Button { showReplayTrends = all } label: {
                            Text(all ? "Local replays · \(replayHistory.games.count)" : "Matched · \(summary.matches.count)")
                                .font(.system(size: 12, weight: .semibold)).padding(.vertical, 5).padding(.horizontal, 9)
                                .foregroundStyle(local == all ? reviewGold : reviewMuted)
                                .background(local == all ? reviewGold.opacity(0.12) : .clear, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(local == all ? .isSelected : [])
                    }
                }.help("Choose the games used for role records and deaths. Shopping always requires matched telemetry.")
            } else {
                Text("MATCHED GAMES  ·  \(summary.matches.count)").reviewLabel(reviewGold)
            }
            ForEach(roles, id: \.key) { entry in
                HStack {
                    Text(entry.key)
                    Spacer()
                    Text("\(entry.wins)–\(entry.games - entry.wins)").foregroundStyle(reviewMuted)
                    Text(percent(Double(entry.wins) / Double(entry.games))).foregroundStyle(reviewGreen).frame(width: 48, alignment: .trailing)
                }
            }
            Divider()
            Text("Deaths / 10m   \(format(history.meanDeaths(won: true))) in wins   ·   \(format(history.meanDeaths(won: false))) in losses")
            Text(MayhemPersonalHistory.correlation(rates).map { "Correlation with wins   r = \(format($0))   ·   Association only" }
                 ?? "Correlation needs 10 games, varied rates and 3 of each result.")
                .font(.caption).foregroundStyle(reviewMuted)
            if let gap = history.deathGap {
                let value = String(format: "%+.2f", gap.lossMinusWin)
                Text("Same champion · \(value) deaths / 10m in losses across \(gap.games) games on \(gap.champions) champions")
                    .font(.caption).foregroundStyle(reviewMuted).fixedSize(horizontal: false, vertical: true)
                    .help("Compares losses with wins for each champion with both outcomes. Excludes games under five minutes. More balanced records carry more weight.")
            }
            Divider()
            if local { Text("SHOPPING  ·  \(summary.matches.count) MATCHED GAMES").reviewLabel(reviewGold) }
            if let gold = summary.returnGold {
                Text("Average \(gold)g on return   ·   \(summary.resets.count) paired \(summary.resets.count == 1 ? "reset" : "resets")")
                if let rate = summary.completion {
                    Text("\(rate.finished)/\(rate.affordable) affordable cores completed on reset.")
                        .font(.caption).foregroundStyle(reviewMuted)
                }
            } else { Text("No paired shop observations yet.").foregroundStyle(reviewMuted) }
        }
    }

    private func matchup(_ match: MayhemMatchReview) -> some View {
        let damage = match.incoming.shares
        let colors = [Color(red: 0.66, green: 0.62, blue: 1), reviewRed, Color(white: 0.90)]
        let labels = ["Magic", "Physical", "True"]
        return VStack(spacing: 9) {
            HStack(spacing: 12) {
                Text("ENEMY DAMAGE").reviewLabel()
                Spacer()
                if damage.isEmpty { Text("—") }
                ForEach(damage.indices, id: \.self) { i in
                    Text("\(labels[i]) \(damage[i])%").fontWeight(.semibold).foregroundStyle(colors[i])
                }
            }
            if !damage.isEmpty {
                GeometryReader { frame in
                    HStack(spacing: 0) {
                        ForEach(damage.indices, id: \.self) { i in
                            colors[i].frame(width: frame.size.width * CGFloat(damage[i]) / 100)
                        }
                    }
                }.frame(height: 8).clipShape(Capsule())
            }
            HStack {
                Text("Enemy healing").foregroundStyle(reviewMuted)
                Text(match.healing.formatted()).fontWeight(.semibold)
                Spacer()
                Text("Team anti-heal").foregroundStyle(reviewMuted)
                Text(match.proactive > 0 ? "\(match.proactive) active" : match.reactive > 0 ? "Thorns only" : "None")
                    .fontWeight(.semibold).foregroundStyle(match.proactive > 0 ? reviewGreen : reviewRed)
            }
        }
        .help("Enemy magic, physical and true damage to champions. Healing includes self-heals. Team anti-heal checks final items.")
    }

    private func audit(_ match: MayhemMatchReview) -> some View {
        let showGain = match.audit.contains { $0.rerollGain != nil }
        return VStack(spacing: 8) {
            HStack(spacing: 9) {
                Text("#").frame(width: 14)
                Text("YOUR PICK").frame(maxWidth: .infinity, alignment: .leading)
                Text("AEGIS #1").frame(maxWidth: .infinity, alignment: .leading)
                Text("Δ").frame(width: 28)
                if showGain { Text("EV").frame(width: 32) }
                Text("HELD").frame(width: 66)
            }.reviewLabel()
            ForEach(match.audit, id: \.slot) { row in
                HStack(spacing: 9) {
                    Text("\(row.slot)").foregroundStyle(reviewMuted).frame(width: 14)
                    choice(row.pick, row.score)
                    choice(row.comparison, row.bestScore)
                    Text(row.delta.map { $0 == 0 ? "0" : String(format: "%+d", $0) } ?? "—")
                        .fontWeight(.semibold).foregroundStyle((row.delta ?? 0) < 0 ? reviewRed : reviewMuted)
                        .frame(width: 28)
                    if showGain {
                        Text(row.rerollGain.map { String(format: "%+.0f", $0) } ?? "—").frame(width: 32)
                    }
                    Text(row.captured ? "Captured" : "Missed").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(row.captured ? reviewGreen : reviewRed).frame(width: 66)
                }.frame(minHeight: 20)
            }
        }
        .help("Replay slots linked by card ID to fresh offers. Keep marks the fallback. Score marks a numeric leader without an endorsement. EV shows reroll gain. A dash means no reliable comparison.")
    }

    private func choice(_ name: String, _ score: Int?) -> some View {
        HStack(spacing: 6) {
            Text(name).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 1)
            if let score { Text("\(score)").foregroundStyle(reviewMuted).font(.caption.monospacedDigit()) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func build(_ label: String, items: [String], reference: [String]) -> some View {
        let list = items.enumerated().reduce(Text("")) { text, entry in
            text + Text(entry.offset == 0 ? "" : "  ·  ").foregroundColor(reviewMuted) +
                Text(entry.element).foregroundColor(reference.contains(entry.element) ? reviewGreen : Color(white: 0.90))
        }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).frame(width: 59, alignment: .leading).foregroundStyle(reviewMuted)
            (items.isEmpty ? Text("—") : list).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 12))
            .help("Green items appear in both the first logged plan and the replay inventory.")
    }

    private func insights(_ summary: MayhemMatchReview.Summary) -> some View {
        HStack(alignment: .top, spacing: 18) {
            leaders(comparingReplays ? "MATCHED CHAMPIONS" : "TOP CHAMPIONS", summary.leaders(by: \.champion))
            leaders(comparingReplays ? "MATCHED CLASSES" : "TOP CLASSES", summary.leaders(by: \.role))
            VStack(alignment: .leading, spacing: 7) {
                Text("RECURRING LEAKS").reviewLabel(reviewGold)
                let leaks = summary.leaks
                if leaks.isEmpty { Text("No repeated flags").foregroundStyle(reviewMuted) }
                ForEach(leaks.indices, id: \.self) { i in
                    HStack {
                        Text(leaks[i].0)
                        Spacer()
                        Text("\(leaks[i].1)×").fontWeight(.semibold).foregroundStyle(reviewRed)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("Games with a logged pick gap of 8+ points, or 40k+ healing worth at least half your team's damage and no final anti-heal item.")
        }
        .font(.system(size: 12)).padding(14).reviewSurface()
    }

    private func leaders(_ title: String, _ records: [MayhemMatchReview.Summary.Record]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).reviewLabel(reviewGold)
            if records.isEmpty { Text("Unavailable").foregroundStyle(reviewMuted) }
            ForEach(records.prefix(2), id: \.key) { entry in
                HStack {
                    Text(entry.key)
                    Spacer()
                    Text("\(entry.wins)–\(entry.games - entry.wins)").foregroundStyle(reviewMuted)
                    Text(percent(Double(entry.wins) / Double(entry.games))).foregroundStyle(reviewGreen)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Observed record ranked with one prior win and one loss to temper small samples.")
    }

    /// Keep the list beside the full detail at desktop width. At narrow window
    /// sizes give the audit the entire row and keep six games visible per page.
    private struct ReviewColumns: Layout {
        private func sizes(width: CGFloat, subviews: Subviews) -> (list: CGSize, detail: CGSize, stack: Bool) {
            let stack = width < 740
            let list: CGFloat = width < 800 ? 184 : 208
            let w = stack ? width : width - list - 14
            let height = max(406, subviews[1].sizeThatFits(.init(width: w, height: nil)).height)
            return (.init(width: stack ? width : list, height: stack ? 166 : height), .init(width: w, height: height), stack)
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.width ?? 930
            let measures = sizes(width: width, subviews: subviews)
            return .init(width: width, height: measures.detail.height + (measures.stack ? measures.list.height + 14 : 0))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let measures = sizes(width: bounds.width, subviews: subviews)
            subviews[0].place(at: bounds.origin, proposal: .init(measures.list))
            let x = bounds.maxX - measures.detail.width
            let y = bounds.maxY - measures.detail.height
            subviews[1].place(at: .init(x: x, y: y), proposal: .init(measures.detail))
        }
    }
}
