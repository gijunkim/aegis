import MayhemLiveCore
import MayhemDomainCore
import SwiftUI

private let dangerRed = Color(red: 1, green: 0.33, blue: 0.41)
private let actionGreen = Color(red: 0.27, green: 0.94, blue: 0.65)

struct MayhemFocusStrip: View {
    static let height: CGFloat = 32
    let selection: MayhemTargetPriority.Selection
    let patch: String?
    let canonical: (MayhemTargetPriority.Target) -> String

    var body: some View {
        HStack(spacing: 6) {
            if selection.allDown {
                Label("ALL DOWN · PUSH", systemImage: "chevron.forward.2")
                    .font(.system(size: 12, weight: .heavy)).foregroundStyle(actionGreen)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(selection.marks) { mark in
                    let focus = mark.call == .focus
                    let color = focus ? dangerRed : amberWarn
                    let target = mark.target
                    HStack(spacing: 6) {
                        MayhemCachedChampionIcon(canonicalID: canonical(target), name: target.name,
                            patch: patch, size: 25, cornerRadius: 13)
                            .padding(2)
                            .overlay(Circle().strokeBorder(color, lineWidth: 1.5))
                            .overlay(alignment: .bottomTrailing) {
                                if target.hot {
                                    Image(systemName: "flame.fill").font(.system(size: 8, weight: .heavy))
                                        .foregroundStyle(amberWarn).frame(width: 11, height: 11)
                                        .background(obsidianBg, in: Circle()).offset(x: 1)
                                }
                            }
                        VStack(alignment: .leading, spacing: 1) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 4) {
                                    Text(mark.call.rawValue)
                                    Text(target.name).foregroundStyle(ivoryText.opacity(0.86))
                                }.fixedSize()
                                Text(mark.call.rawValue)
                            }
                            .font(.system(size: 9.5, weight: .heavy)).foregroundStyle(color)
                            Text(target.reason).font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(ivoryText).minimumScaleFactor(0.72)
                        }.lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(mark.call.rawValue) \(target.name), \(target.reason)")
                    .help("\(mark.call.rawValue) · \(target.name) · \(target.reason)")
                }
            }
        }
        .frame(height: Self.height)
    }
}

struct MayhemClockStrip: View {
    let clock: MayhemFightClock
    var window: MayhemClockWindow? = nil
    private var tint: Color {
        switch clock.signal.urgency {
        case .emerald: return actionGreen
        case .amber: return amberWarn
        case .crimson: return dangerRed
        }
    }
    static func height(_ clock: MayhemFightClock) -> CGFloat { 56 }

    private func pip(alive: Bool, color: Color, observation: MayhemFightClock.AllyPip?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        let fill = observation?.fraction
        let hpTint = (fill ?? 1) < 0.35 ? dangerRed : (fill ?? 1) < 0.55 ? amberWarn : actionGreen
        let border = fill == nil ? color : hpTint
        return shape.fill(color.opacity(alive && fill == nil ? 1 : 0.06))
            .frame(width: 10, height: 9)
            .overlay(alignment: .bottom) {
                if let fill {
                    // Keep an observed sliver distinct from a hollow death marker.
                    Rectangle().fill(hpTint).frame(width: 10, height: max(2, 9 * fill))
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(border.opacity(alive ? 1 : 0.42), lineWidth: 1))
            .overlay(alignment: .top) {
                if observation?.ready == true {
                    Circle().fill(Color(red: 0.62, green: 1, blue: 0.26)).frame(width: 3, height: 3)
                        .offset(y: -4)
                }
            }
    }

    private func pips(allies: Bool) -> some View {
        let count = allies ? clock.now.us : clock.now.them
        let color = allies ? actionGreen : dangerRed
        let timer = allies ? clock.firstAlly : clock.firstDefender
        return HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { position in
                let index = allies ? position : 4 - position
                pip(alive: index < count, color: color, observation: allies ? clock.allyPip(index) : nil)
            }
        }
        .frame(width: 62).offset(y: 1)
        .frame(width: 92, alignment: allies ? .leading : .trailing)
        .overlay(alignment: allies ? .trailing : .leading) {
            if let timer {
                Text("\(timer)s").font(.system(size: 9, weight: .bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.78)
                    .foregroundStyle(color).frame(width: 27, height: 13)
                    .background(color.opacity(0.12), in: Capsule())
            }
        }
    }

    @ViewBuilder private var progress: some View {
        if let window {
            bar(window.fraction(at: ProcessInfo.processInfo.systemUptime))
        } else if let seconds = clock.signal.seconds {
            bar(min(1, Double(seconds) / 25))
        } else {
            Color.clear.frame(height: 3)
        }
    }

    private func bar(_ value: Double) -> some View {
        GeometryReader { box in
            Capsule().fill(tint.opacity(0.14))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: box.size.width * value)
                }
        }.frame(height: 3)
    }

    var body: some View {
        let signal = clock.signal
        HStack(spacing: 0) {
            Capsule().fill(tint).frame(width: 3)
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: signal.urgency == .crimson ? "exclamationmark.triangle.fill" :
                        signal.urgency == .emerald ? "chevron.forward.2" : "clock.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(signal.stamp).font(.system(size: 15, weight: .heavy)).tracking(0.25)
                    if clock.order == .shop, clock.bridge?.allyInhibDown == true {
                        Text("→ Clear supers").font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(ivoryText)
                    }
                    Spacer(minLength: 1)
                    if let seconds = signal.seconds {
                        Text("\(seconds)s").font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                }.foregroundStyle(tint).frame(height: 18)
                HStack(spacing: 0) {
                    pips(allies: true)
                    Spacer(minLength: 1)
                    Text(clock.now.score).font(.system(size: 10, weight: .bold)).foregroundStyle(ivoryText)
                    Spacer(minLength: 1)
                    pips(allies: false)
                }.frame(height: 13)
                progress
            }
            .padding(.horizontal, 6)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity).frame(height: Self.height(clock))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.82)
        .background(LinearGradient(colors: [tint.opacity(0.15), tint.opacity(0.045)],
                                   startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([signal.stamp, clock.now.score, signal.detail ?? clock.guidance ?? clock.caption]
            .joined(separator: ", "))
    }
}
