import AppKit
import SwiftUI

// Aegis Brand Pack tokens: Obsidian #0C0C12 · Ivory #F6F4F1 · Champagne Gold #D9AD74 · Light Gold #FFE3B1
let goldAccent = Color(red: 0.851, green: 0.678, blue: 0.455)
let goldSoft = Color(red: 1.000, green: 0.890, blue: 0.694)
let ivoryText = Color(red: 0.965, green: 0.957, blue: 0.945)
let obsidianBg = Color(red: 0.047, green: 0.047, blue: 0.071)
let sidebarBg = Color(red: 0.059, green: 0.061, blue: 0.088)
let surfaceCard = Color(red: 0.082, green: 0.086, blue: 0.120)
let hudTop = Color(red: 0.102, green: 0.108, blue: 0.148)
let hudBottom = Color(red: 0.051, green: 0.053, blue: 0.080)
let emeraldOwned = Color(red: 0.29, green: 0.87, blue: 0.50)
let amberWarn = Color(red: 0.98, green: 0.75, blue: 0.28)
let synergyViolet = Color(red: 0.68, green: 0.72, blue: 1.0)
let subtleText = ivoryText.opacity(0.56)

/// Loads Aegis brand artwork from `Bundle.main` (packaged `Aegis.app`) or `Bundle.module` (SwiftPM).
enum AegisBrandAssets {
    private static func url(for name: String, ext: String) -> URL? {
        if Bundle.main.bundleURL.pathExtension == "app",
           let appURL = Bundle.main.url(forResource: name, withExtension: ext) {
            return appURL
        }
        return Bundle.module.url(forResource: name, withExtension: ext)
            ?? Bundle.main.url(forResource: name, withExtension: ext)
    }

    static let menuBarIcon: NSImage? = {
        for candidate in ["Aegis-MenuBar-template@2x", "Aegis-MenuBar-template@3x", "Aegis-MenuBar-template"] {
            if let file = url(for: candidate, ext: "png"), let img = NSImage(contentsOf: file) {
                img.size = NSSize(width: 18, height: 18)
                img.isTemplate = true
                return img
            }
        }
        return NSImage(systemSymbolName: "shield.lefthalf.filled", accessibilityDescription: "Aegis")
    }()

    static let symbolGold: NSImage? = {
        guard let file = url(for: "Aegis-symbol-gold", ext: "png"),
              let img = NSImage(contentsOf: file) else { return nil }
        return img
    }()

    static let symbolMetallic: NSImage? = {
        guard let file = url(for: "Aegis-symbol-transparent", ext: "png"),
              let img = NSImage(contentsOf: file) else { return nil }
        return img
    }()

    static let appIcon: NSImage? = {
        guard let file = url(for: "Aegis", ext: "icns") else { return nil }
        return NSImage(contentsOf: file)
    }()
}

struct AegisEmblem: View {
    let size: CGFloat
    var metallic: Bool = false

    var body: some View {
        if let img = (metallic ? AegisBrandAssets.symbolMetallic : AegisBrandAssets.symbolGold) ?? AegisBrandAssets.symbolGold {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: size * 0.78, weight: .semibold))
                .foregroundStyle(goldAccent)
                .frame(width: size, height: size)
        }
    }
}

func tierColor(_ grade: String?) -> Color {
    switch grade?.uppercased() {
    case "OP": return Color(red: 1.0, green: 0.33, blue: 0.41)
    case "S+": return Color(red: 1.0, green: 0.50, blue: 0.36)
    case "S": return Color(red: 0.96, green: 0.79, blue: 0.44)
    case "S-": return Color(red: 0.90, green: 0.72, blue: 0.42)
    case "A+": return Color(red: 0.45, green: 0.72, blue: 1.0)
    case "A": return Color(red: 0.38, green: 0.65, blue: 0.98)
    case "A-": return Color(red: 0.34, green: 0.59, blue: 0.90)
    case "B+", "B", "B-": return Color(red: 0.56, green: 0.67, blue: 0.82)
    case "C+", "C", "C-": return Color.white.opacity(0.48)
    case "D", "F": return Color.white.opacity(0.36)
    default: return Color.white.opacity(0.32)
    }
}

/// Compact wrapping flow layout for recommended item chips in Match Details.
struct MayhemChipFlow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: min(maxWidth, usedWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
