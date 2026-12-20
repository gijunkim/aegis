import Foundation
import CoreGraphics
import Vision

public enum GameFrameRecognition {
    private static func applyLanguages(_ preferred: [String], to request: VNRecognizeTextRequest) {
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        var seen = Set<String>()
        let available = preferred.filter { supported.contains($0) && seen.insert($0).inserted }
        request.recognitionLanguages = available.isEmpty ? ["en-US"] : available
    }
    public static func scoreboardLines(image: CGImage,
                                       recognitionLanguages: [String] = ["en-US", "zh-Hans"],
                                       scanRelicTimers: Bool = true,
                                       centered: Bool = false) throws -> [RecognizedLine] {
        let w = Double(image.width), h = Double(image.height)
        func contentX(_ x: Double) -> Double {
            AdaptiveOverlayLayout.contentX(x, width: w, height: h)
        }
        // The live probe needs only the table and four timer cells. Crop
        // explicitly so Vision's coordinates always refer to this rectangle.
        let left = centered ? contentX(0.12) : 0.04
        let cropRect = CGRect(x: left * w, y: centered ? 0.15 * h : 0,
                              width: (1 - 2 * left) * w, height: centered ? 0.68 * h : h).integral
        guard let table = image.cropping(to: cropRect) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        applyLanguages(recognitionLanguages + ["en-US"], to: request)
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        try VNImageRequestHandler(cgImage: table, options: [:]).perform([request])
        var lines = (request.results ?? []).compactMap { observation -> RecognizedLine? in
            guard let text = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return RecognizedLine(text: text.string,
                                  x: (cropRect.minX + box.midX * cropRect.width) / w,
                                  y: (h - cropRect.maxY + box.midY * cropRect.height) / h,
                                  width: box.width * cropRect.width / w,
                                  height: box.height * cropRect.height / h,
                                  confidence: text.confidence)
        }

        // A full-frame Vision pass tends to reverse or merge the tiny timer
        // glyphs (for example 0:22 becomes 22:0). Reading Riot's four fixed
        // cells independently preserves both the digits and their slot order.
        guard scanRelicTimers, !centered || HealthRelicRecognition.scan(lines: lines).scoreboardVisible else { return lines }
        for centerX in [0.469, 0.499, 0.529, 0.559] {
            let cropRect = CGRect(x: w * contentX(centerX - 0.018), y: 0,
                                  width: min(w, h * 16 / 9) * 0.036,
                                  height: h * 0.045).integral
            guard let crop = image.cropping(to: cropRect) else { continue }
            let cellRequest = VNRecognizeTextRequest()
            cellRequest.recognitionLevel = .accurate
            cellRequest.recognitionLanguages = ["en-US"]
            cellRequest.usesLanguageCorrection = false
            cellRequest.minimumTextHeight = 0.05
            guard (try? VNImageRequestHandler(cgImage: crop, options: [:]).perform([cellRequest])) != nil else { continue }
            guard let candidate = (cellRequest.results ?? [])
                .flatMap({ $0.topCandidates(3) })
                .first(where: { $0.string.contains(":") || $0.string.contains("：") }) else { continue }
            lines.append(RecognizedLine(text: candidate.string,
                                        x: centerX,
                                        y: 0.98,
                                        width: 0.036,
                                        height: 0.02,
                                        confidence: candidate.confidence))
        }
        return lines
    }

    public static func skillLines(image: CGImage) throws -> [RecognizedLine] {
        // A physical crop keeps Vision's character boxes in an explicit
        // coordinate system. Upscale tiny Retina labels only for OCR.
        let w = Double(image.width), h = Double(image.height)
        let rect = CGRect(x: 0.2 * w, y: 0.78 * h, width: 0.6 * w, height: 0.22 * h).integral
        guard var crop = image.cropping(to: rect) else { return [] }
        let region = CGRect(x: rect.minX / w, y: 1 - rect.maxY / h, width: rect.width / w, height: rect.height / h)
        if crop.width <= 1100, crop.height <= 350,
           let ctx = CGContext(data: nil, width: crop.width * 2, height: crop.height * 2, bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            ctx.interpolationQuality = .high
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
            crop = ctx.makeImage() ?? crop
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.customWords = ["Q", "W", "E", "R", "D", "F"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.012
        try VNImageRequestHandler(cgImage: crop, options: [:]).perform([request])
        var lines: [RecognizedLine] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            // Vision often joins Q W E R with D F and item hotkeys. Keep the
            // individual ability tokens instead of rejecting the entire row.
            let compact = text.filter { !$0.isWhitespace }
            let joinedKeys = !compact.isEmpty && compact.count <= 10 && compact.allSatisfy { "QWERDFqwerdf1234567+＋".contains($0) }
            let indices = text.indices.filter { index in
                guard "QWERqwer+＋".contains(text[index]) else { return false }
                if joinedKeys { return true }
                let before = index == text.startIndex || !text[text.index(before: index)].isLetter
                let afterIndex = text.index(after: index)
                let after = afterIndex == text.endIndex || !text[afterIndex].isLetter
                return before && after
            }
            for index in indices {
                let range = index..<text.index(after: index)
                guard let box = try? candidate.boundingBox(for: range)?.boundingBox else { continue }
                lines.append(RecognizedLine(text: String(text[index]).uppercased(),
                                            x: region.minX + box.midX * region.width,
                                            y: region.minY + box.midY * region.height,
                                            width: box.width * region.width,
                                            height: box.height * region.height,
                                            confidence: candidate.confidence))
            }
        }
        return lines
    }
    /// A single title-strip pass covering both choice layouts.
    public static func fastCardTitleLines(image: CGImage, catalog: [AugmentRating],
                                          recognitionLanguages: [String] = ["zh-Hans", "en-US"],
                                          accurateWords: [String]? = nil) throws -> [RecognizedLine] {
        guard !catalog.isEmpty else { return [] }
        let rect = CGRect(x: 0.06 * Double(image.width), y: 0.16 * Double(image.height),
                          width: 0.88 * Double(image.width), height: 0.60 * Double(image.height)).integral
        guard let crop = image.cropping(to: rect) else { return [] }
        return try lines(image: crop, catalog: catalog, recognitionLanguages: recognitionLanguages,
                         fast: accurateWords == nil, extraWords: accurateWords ?? []).map { line in
            RecognizedLine(text: line.text,
                           x: (rect.minX + line.x * rect.width) / Double(image.width),
                           y: (Double(image.height) - rect.maxY + line.y * rect.height) / Double(image.height),
                           width: line.width * rect.width / Double(image.width),
                           height: line.height * rect.height / Double(image.height), confidence: line.confidence)
        }
    }
    /// Read each choice column separately so small titles are not lost in a
    /// full-frame OCR pass. Coordinates are mapped back to the game window.
    public static func cardTitleLines(image: CGImage, catalog: [AugmentRating],
                                     recognitionLanguages: [String] = ["zh-Hans", "en-US"],
                                     laneCount: Int = 3, slots: Set<Int>? = nil) throws -> [RecognizedLine] {
        try titleColumns(image: image, catalog: catalog, recognitionLanguages: recognitionLanguages,
                         slots: slots ?? Set(0..<(laneCount == 4 ? 4 : 3)), top: 0.15, height: 0.60, laneCount: laneCount)
    }

    public static func cardTitleBandLines(image: CGImage, catalog: [AugmentRating],
                                          recognitionLanguages: [String] = ["zh-Hans", "en-US"],
                                          slots: Set<Int>, laneCount: Int = 3) throws -> [RecognizedLine] {
        try titleColumns(image: image, catalog: catalog, recognitionLanguages: recognitionLanguages,
                         slots: slots, top: 0.28, height: 0.48, laneCount: laneCount)
    }

    /// Read each Stat Anvil column independently with accurate OCR so inline
    /// stat icons and bright Prismatic borders do not drop the middle card.
    public static func statAnvilColumnLines(image: CGImage,
                                            recognitionLanguages: [String] = ["zh-Hans", "en-US"],
                                            extraWords: [String] = []) throws -> [RecognizedLine] {
        let w = Double(image.width), h = Double(image.height)
        let columns = [(0.18, 0.42), (0.38, 0.62), (0.58, 0.82)]
        var result: [RecognizedLine] = []
        for (rawLeft, rawRight) in columns {
            let left = AdaptiveOverlayLayout.contentX(rawLeft, width: w, height: h)
            let right = AdaptiveOverlayLayout.contentX(rawRight, width: w, height: h)
            let rect = CGRect(x: left * w, y: 0.24 * h,
                              width: (right - left) * w, height: 0.48 * h).integral
            guard let crop = image.cropping(to: rect) else { continue }
            let observations = try lines(image: crop, catalog: [],
                                         recognitionLanguages: recognitionLanguages,
                                         fast: false, extraWords: extraWords,
                                         minimumTextHeight: 0.015)
            result += observations.map { line in
                RecognizedLine(text: line.text,
                               x: (rect.minX + line.x * rect.width) / w,
                               y: (h - rect.maxY + line.y * rect.height) / h,
                               width: line.width * rect.width / w,
                               height: line.height * rect.height / h, confidence: line.confidence)
            }
        }
        return result
    }

    private static func titleColumns(image: CGImage, catalog: [AugmentRating], recognitionLanguages: [String],
                                     slots: Set<Int>, top: Double, height: Double, laneCount: Int = 3) throws -> [RecognizedLine] {
        guard !catalog.isEmpty else { return [] }
        var result: [RecognizedLine] = []
        let columns = laneCount == 4
            ? [(0.06, 0.30), (0.28, 0.52), (0.48, 0.72), (0.70, 0.94)]
            : [(0.12, 0.38), (0.38, 0.62), (0.62, 0.88)]
        for slot in columns.indices where slots.contains(slot) {
            let (left, right) = columns[slot]
            let rect = CGRect(x: left * Double(image.width), y: top * Double(image.height),
                              width: (right - left) * Double(image.width), height: height * Double(image.height)).integral
            guard let crop = image.cropping(to: rect) else { continue }
            let observations = try lines(image: crop, catalog: catalog, recognitionLanguages: recognitionLanguages)
            result += observations.map { line in
                RecognizedLine(text: line.text,
                               x: (rect.minX + line.x * rect.width) / Double(image.width),
                               y: (Double(image.height) - rect.maxY + line.y * rect.height) / Double(image.height),
                               width: line.width * rect.width / Double(image.width),
                               height: line.height * rect.height / Double(image.height), confidence: line.confidence)
            }
        }
        return result
    }
    public static func cardIDs(image: CGImage, catalog: [AugmentRating],
                               recognitionLanguages: [String] = ["zh-Hans", "en-US"]) throws -> [Int] {
        AugmentRecognition.cardIDs(lines: try lines(image: image, catalog: catalog,
                                                    recognitionLanguages: recognitionLanguages), catalog: catalog)
    }
    public static func lines(image: CGImage, catalog: [AugmentRating],
                             recognitionLanguages: [String] = ["zh-Hans", "en-US"],
                             fast: Bool = false, extraWords: [String] = [],
                             minimumTextHeight: Float = 0.008) throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        applyLanguages(recognitionLanguages, to: request)
        request.usesLanguageCorrection = false
        request.customWords = catalog.flatMap { [$0.name, $0.englishName ?? ""] + $0.alternateNames }.filter { !$0.isEmpty } + extraWords
        request.minimumTextHeight = minimumTextHeight
        // No file write or upload: the frame and recognized strings are transient.
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        var lines = (request.results ?? []).compactMap { observation -> RecognizedLine? in
            guard let text = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return RecognizedLine(text: text.string, x: box.midX, y: box.midY, width: box.width, height: box.height, confidence: text.confidence)
        }
        // Long names may wrap to two lines. Join only nearby lines in the same column.
        let original = lines
        for upper in original {
            for lower in original where lower.y < upper.y && upper.y - lower.y < max(upper.height, lower.height) * 2.2 && abs(upper.x - lower.x) < 0.035 {
                lines.append(RecognizedLine(text: upper.text + " " + lower.text, x: upper.x, y: upper.y,
                                            width: max(upper.width, lower.width), height: upper.height,
                                            confidence: min(upper.confidence, lower.confidence)))
            }
        }
        return lines
    }
}
