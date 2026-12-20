import CoreGraphics
import CoreText
import Foundation
import MayhemLiveCore

/// The ability labels are often too small for text-line OCR. Search only the
/// lower HUD for four ordered, uniformly spaced glyphs. No guess from two keys,
/// cached geometry or another player's icons can establish this anchor.
enum MayhemHUDKeyLocator {
    private struct Glyph {
        let x, y, width, height: Int
        let shape: [UInt16]
        let area: Int
        let smallVariant: Bool

        init(x: Int, y: Int, width: Int, height: Int, pixels: [UInt8], stride: Int, threshold: UInt8, smallVariant: Bool = false) {
            self.smallVariant = smallVariant
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            var rows = [UInt16](repeating: 0, count: 16)
            for i in 0..<16 {
                let row = (y + (2 * i + 1) * height / 32) * stride + x
                for j in 0..<16 where pixels[row + (2 * j + 1) * width / 32] >= threshold {
                    rows[i] |= 1 << j
                }
            }
            shape = rows
            area = rows.reduce(0) { $0 + $1.nonzeroBitCount }
        }

        func overlap(_ other: Glyph) -> Double {
            let ratio = Double(width * other.height) / Double(height * other.width)
            guard (0.54...1.85).contains(ratio), area > 0 else { return 0 }
            var intersection = 0
            for i in 0..<16 { intersection += (shape[i] & other.shape[i]).nonzeroBitCount }
            return 2 * Double(intersection) / Double(area + other.area)
        }
    }

    private static let labels = ["Q", "W", "E", "R"]
    private static let references: [[Glyph]] = (labels + ["A", "S", "D", "F", "M", "X", "H", "P"]).map { label in
        var result = [Glyph]()
        for family in ["Helvetica-Bold", "TimesNewRomanPS-BoldMT", "ArialMT", "Baskerville-Bold", "Monaco"] {
            for size in [7.0, 8, 9, 10, 12, 14, 16, 19] {
                var pixels = [UInt8](repeating: 0, count: 32 * 32)
                pixels.withUnsafeMutableBytes { bytes in
                    guard let ctx = CGContext(data: bytes.baseAddress, width: 32, height: 32, bitsPerComponent: 8,
                        bytesPerRow: 32, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
                    let font = CTFontCreateWithName(family as CFString, size, nil)
                    let text = NSAttributedString(string: label, attributes: [
                        .init(kCTFontAttributeName as String): font,
                        .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
                    ])
                    let line = CTLineCreateWithAttributedString(text)
                    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                    ctx.textPosition = CGPoint(x: 16 - bounds.midX, y: 16 - bounds.midY)
                    CTLineDraw(line, ctx)
                }
                for threshold: UInt8 in size <= 10 ? [110, 140, 175, 205] : [140] {
                    let lit = pixels.indices.filter { pixels[$0] >= threshold }
                    let xs = lit.map { $0 % 32 }
                    guard let left = xs.min(), let right = xs.max(), let first = lit.first, let last = lit.last else { continue }
                    result.append(Glyph(x: left, y: first / 32, width: right - left + 1,
                                        height: last / 32 - first / 32 + 1, pixels: pixels, stride: 32, threshold: threshold,
                                        smallVariant: size < 10 || threshold != 140))
                }
            }
        }
        return result
    }

    // Small raster variants can look like a different letter at a larger
    // scale. Limit their use to the small and muted passes.
    private static let standard = references.map { $0.filter { !$0.smallVariant } }

    private static func classify(_ glyph: Glyph, threshold: UInt8) -> Int? {
        guard (52...212).contains(glyph.area) else { return nil }
        let candidates = glyph.height <= 7 || threshold < 140 ? references : standard
        let scores = candidates.map { variants in
            variants.reduce(0.0) { max($0, glyph.overlap($1)) }
        }
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }),
              best < labels.count, scores[best] >= 0.74,
              scores.indices.allSatisfy({ $0 == best || scores[best] - scores[$0] >= 0.008 }) else { return nil }
        return best
    }

    static func locate(in image: CGImage) -> [MayhemHUDKey] {
        var diagnostics = MayhemHUDKeyDiagnostics()
        return locate(in: image, diagnostics: &diagnostics)
    }

    static func locate(in image: CGImage, diagnostics: inout MayhemHUDKeyDiagnostics) -> [MayhemHUDKey] {
        diagnostics = .init()
        diagnostics.w = image.width
        diagnostics.h = image.height
        let w = Double(image.width), h = Double(image.height), aspect = w / h
        guard (1.2...4).contains(aspect), (360...2500).contains(image.height), image.width <= 4096 else { return [] }
        let rect = CGRect(x: 0.22 * w, y: 0.84 * h, width: 0.52 * w, height: h * 0.16).integral
        guard let crop = image.cropping(to: rect) else { return [] }
        let width = crop.width, height = crop.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return [] }
        // Each pass searches independently first; for the two bright passes
        // (140 and 100), gradient-shaded keycaps can split across thresholds
        // (e.g. Q/W/R cleanest at 140, E cleanest at 100), so combine those
        // two candidate pools before falling back to muted passes.
        var brightPool = [[MayhemHUDKey]](repeating: [], count: labels.count)
        for threshold: UInt8 in [140, 100, 74, 60] {
            if Task.isCancelled { break }
            let result = search(pixels, width: width, height: height, rect: rect, w: w, h: h,
                                threshold: threshold, diagnostics: &diagnostics)
            if !result.row.isEmpty { return result.row }
            if threshold >= 100 {
                for idx in labels.indices {
                    for key in result.candidates[idx] where !brightPool[idx].contains(where: {
                        abs($0.x - key.x) < 0.004 && abs($0.y - key.y) < 0.004
                    }) {
                        brightPool[idx].append(key)
                    }
                }
                if threshold == 100 {
                    let merged = matchRow(candidates: brightPool, w: w, h: h)
                    if !merged.isEmpty { return merged }
                }
            }
        }
        return []
    }

    private static func search(_ pixels: [UInt8], width: Int, height: Int, rect: CGRect,
                               w: Double, h: Double, threshold: UInt8,
                               diagnostics: inout MayhemHUDKeyDiagnostics) -> (row: [MayhemHUDKey], candidates: [[MayhemHUDKey]]) {
        var count = 0
        var lit = pixels.indices.map { i in
            guard pixels[i] >= threshold else { return false }
            if threshold < 100, i >= 4 * width, i < pixels.count - 4 * width,
               i % width >= 4, i % width < width - 4,
               pixels[i - 4 * width] > 60, pixels[i + 4 * width] > 60,
               pixels[i - 4] > 60, pixels[i + 4] > 60 { return false }
            count += 1
            return true
        }
        diagnostics.lit = max(diagnostics.lit, count)
        guard count >= 32, count < width * height * 3 / 4 else { return ([], Array(repeating: [], count: labels.count)) }
        var candidates = [[MayhemHUDKey]](repeating: [], count: labels.count)
        var examined = 0
        defer {
            diagnostics.examined += examined
            diagnostics.q = max(diagnostics.q, candidates[0].count)
            diagnostics.wKey = max(diagnostics.wKey, candidates[1].count)
            diagnostics.e = max(diagnostics.e, candidates[2].count)
            diagnostics.r = max(diagnostics.r, candidates[3].count)
        }
        for start in lit.indices where lit[start] {
            var stack = [start]
            lit[start] = false
            var left = width, right = 0, top = height, bottom = 0, ink = 0
            while let i = stack.popLast() {
                let x = i % width, y = i / width
                ink += 1
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                for row in max(0, y - 1)...min(height - 1, y + 1) {
                    for col in max(0, x - 1)...min(width - 1, x + 1) {
                        let j = row * width + col
                        if lit[j] { lit[j] = false; stack.append(j) }
                    }
                }
            }
            let gw = right - left + 1, gh = bottom - top + 1
            guard gw >= 3, gh >= 5, Double(gh) >= h * 0.0045, Double(gh) <= h * 0.034,
                  (0.44...1.75).contains(Double(gw) / Double(gh)), ink >= 8, ink < gw * gh else { continue }
            // Muted letters must be isolated on a dark keycap. Keep threshold 100
            // open to gradient-shaded bright keycaps whose lower bar dips below 140.
            if threshold < 140 || gh < 6 {
                guard top >= 2, left >= 2, bottom + 2 < height, right + 2 < width else { continue }
                if threshold < 100, (top...bottom).contains(where: { y in
                    (left...right).contains { pixels[y * width + $0] >= 190 }
                }) { continue }
                var dark = 0
                for x in left...right {
                    if pixels[(top - 2) * width + x] < 65 { dark += 1 }
                    if pixels[(bottom + 2) * width + x] < 65 { dark += 1 }
                }
                for y in top...bottom {
                    if pixels[y * width + left - 2] < 65 { dark += 1 }
                    if pixels[y * width + right + 2] < 65 { dark += 1 }
                }
                guard dark * 2 >= 3 * (gw + gh) else { continue }
            }
            examined += 1
            guard examined <= 180, !Task.isCancelled else { return ([], candidates) }
            let glyph = Glyph(x: left, y: top, width: gw, height: gh, pixels: pixels, stride: width, threshold: threshold)
            guard let index = classify(glyph, threshold: threshold) else { continue }
            let x = (rect.minX + Double(left + right + 1) / 2) / w
            let y = 1 - (rect.minY + Double(top + bottom + 1) / 2) / h
            candidates[index].append(.init(key: labels[index], x: x, y: y))
        }
        return (matchRow(candidates: candidates, w: w, h: h), candidates)
    }

    private static func matchRow(candidates: [[MayhemHUDKey]], w: Double, h: Double) -> [MayhemHUDKey] {
        guard candidates.allSatisfy({ (1...12).contains($0.count) }) else { return [] }
        var answer = [MayhemHUDKey]()
        for q in candidates[0] {
            for r in candidates[3] {
                let pitch = (r.x - q.x) / 3
                guard (0.025...0.075).contains(pitch * w / h) else { continue }
                for wKey in candidates[1] where abs(q.x + pitch - wKey.x) < pitch * 0.07 {
                    for e in candidates[2] where abs(r.x - pitch - e.x) < pitch * 0.07 {
                        let row = [q, wKey, e, r]
                        guard !MayhemSelfHUDLayout.slots(keys: row, aspect: w / h).isEmpty else { continue }
                        guard answer.isEmpty else { return [] }
                        answer = row
                    }
                }
            }
        }
        return answer
    }
}
