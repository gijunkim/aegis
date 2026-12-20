import Foundation
import CoreGraphics
import CoreText
import Testing
import MayhemLiveCore
import RiftCore
@testable import Aegis

/// Generated local pixel fixtures exercise the actual matcher; they do not establish real-game accuracy.
/// No test invokes screen capture, public asset loading, mouse input, or the game.
struct MayhemHeldAugmentDetectorTests {
    private func context(_ width: Int, _ height: Int) throws -> CGContext {
        try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func artwork(_ kind: Int) throws -> CGImage {
        let canvas = try context(64, 64)
        canvas.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        if kind == 0 {
            canvas.fill(CGRect(x: 10, y: 25, width: 44, height: 14))
            canvas.fill(CGRect(x: 25, y: 8, width: 14, height: 48))
        } else {
            canvas.fillEllipse(in: CGRect(x: 8, y: 8, width: 48, height: 48))
            canvas.setBlendMode(.clear)
            canvas.fillEllipse(in: CGRect(x: 20, y: 20, width: 24, height: 24))
        }
        return try #require(canvas.makeImage())
    }

    private func keys(aspect: Double, scale: Double = 1) -> [MayhemHUDKey] {
        let spacing = 0.055 * scale / aspect
        return ["Q", "W", "E", "R"].enumerated().map {
            MayhemHUDKey(key: $0.element, x: 0.5 - spacing * 2.8 + Double($0.offset) * spacing, y: 0.06 * scale)
        }
    }

    private func frame(width: Int = 1920, height: Int = 1080, keys: [MayhemHUDKey], glyph: CGImage?,
                       elsewhere: Bool = false, obstruction: Bool = false) throws -> CGImage {
        let canvas = try context(width, height)
        canvas.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let slots = MayhemSelfHUDLayout.slots(keys: keys, aspect: Double(width) / Double(height))
        for slot in slots {
            let side = slot.width * Double(width)
            let rect = CGRect(x: slot.x * Double(width) - side / 2, y: slot.y * Double(height) - side / 2, width: side, height: side)
            canvas.setFillColor(CGColor(red: 0.01, green: 0.015, blue: 0.02, alpha: 1))
            canvas.fill(rect.insetBy(dx: -4, dy: -4))
            if slot.index == 0, let glyph, !elsewhere { canvas.draw(glyph, in: rect) }
            if obstruction, slot.index == 3 {
                // Non-augment contents in the shared stats-panel area invalidate the whole panel.
                canvas.setFillColor(CGColor(red: 0.8, green: 0.6, blue: 0.1, alpha: 1))
                canvas.fill(CGRect(x: rect.minX + 2, y: rect.minY + 3, width: rect.width - 4, height: rect.height * 0.55))
            }
        }
        if elsewhere, let glyph { canvas.draw(glyph, in: CGRect(x: width / 3, y: height / 2, width: 50, height: 50)) }
        return try #require(canvas.makeImage())
    }

    @Test(arguments: [1.6, 16.0 / 9, 21.0 / 9])
    func localHUDArtworkMatchesAcrossAspects(_ aspect: Double) async throws {
        let first = try artwork(0), second = try artwork(1)
        let detector = MayhemHeldAugmentDetector(iconArtwork: [([1001], first), ([1002], second)])
        let hud = keys(aspect: aspect)
        let image = try frame(width: Int(1080 * aspect), keys: hud, glyph: first)
        let observation = await detector.inspect(image: image, keys: hud, names: [:], cursor: nil,
                                                  epoch: UUID(), capturedAt: Date())
        #expect(observation.selfPanelLocated)
        #expect(observation.slots.first?.candidateIDs == [1001])
        #expect(observation.slots.dropFirst().allSatisfy { $0.isEmpty })
    }

    @Test func suppliedSkillOCRIsUsableWithoutPixelLabels() throws {
        let aspect = 1.6
        let hud = keys(aspect: aspect)
        let image = try frame(width: 1600, height: 1000, keys: hud, glyph: nil)
        let lines = hud.map {
            RecognizedLine(text: $0.key, x: $0.x, y: $0.y, width: 0.005, height: 0.007, confidence: 0.9)
        }
        var diagnostics = MayhemHUDKeyDiagnostics()
        let recovered = MayhemHeldAugmentDetector.hudKeys(image: image, skillLines: lines, diagnostics: &diagnostics)
        #expect(recovered.map(\.key) == ["Q", "W", "E", "R"])
        #expect(diagnostics.ocr == 4 && diagnostics.w == 1600 && diagnostics.h == 1000)
        #expect(!MayhemSelfHUDLayout.slots(keys: recovered, aspect: aspect).isEmpty)
        let fragment = MayhemHeldAugmentDetector.hudKeys(image: image, skillLines: Array(lines.prefix(2)), diagnostics: &diagnostics)
        #expect(MayhemSelfHUDLayout.slots(keys: fragment, aspect: aspect).isEmpty)
    }

    @Test func singleMissingLabelRecoversOnlyFromAnUnambiguousRow() async throws {
        let glyph = try artwork(0)
        let detector = MayhemHeldAugmentDetector(iconArtwork: [([1001], glyph)])
        let hud = keys(aspect: 16.0 / 9)
        let image = try frame(keys: hud, glyph: glyph)
        for missing in hud {
            let partial = hud.filter { $0 != missing }
            let observation = await detector.inspect(image: image, keys: partial, names: [:], cursor: nil,
                                                      epoch: UUID(), capturedAt: Date())
            #expect(observation.selfPanelLocated)
            #expect(observation.slots.first?.candidateIDs == [1001])
        }
        let shifted = MayhemHUDKey(key: "W", x: hud[1].x - 0.008, y: hud[1].y)
        for bad in [[hud[0], hud[2]], [hud[0], hud[1], hud[1], hud[3]], [hud[0], shifted, hud[2]]] {
            #expect(MayhemSelfHUDLayout.slots(keys: bad, aspect: 16.0 / 9).isEmpty)
        }
    }

    @Test func opponentOrOfferRegionAndBlankPanelDoNotCount() async throws {
        let glyph = try artwork(0)
        let detector = MayhemHeldAugmentDetector(iconArtwork: [([1001], glyph)])
        let hud = keys(aspect: 16.0 / 9)
        for elsewhere in [false, true] {
            let image = try frame(keys: hud, glyph: elsewhere ? glyph : nil, elsewhere: elsewhere)
            let observation = await detector.inspect(image: image, keys: hud, names: [:], cursor: nil,
                                                      epoch: UUID(), capturedAt: Date())
            #expect(!observation.selfPanelLocated)
            #expect(observation.slots.allSatisfy { $0.candidateIDs.isEmpty })
        }
    }

    @Test func sharedArtworkStaysAmbiguousAndStatsPanelIsRejected() async throws {
        let glyph = try artwork(0)
        let detector = MayhemHeldAugmentDetector(iconArtwork: [([1001, 1002], glyph)])
        let hud = keys(aspect: 16.0 / 9)
        let image = try frame(keys: hud, glyph: glyph)
        let observation = await detector.inspect(image: image, keys: hud, names: [:], cursor: nil,
                                                  epoch: UUID(), capturedAt: Date())
        #expect(observation.selfPanelLocated)
        #expect(observation.slots.first?.candidateIDs == [1001, 1002])
        let obscured = try frame(keys: hud, glyph: glyph, obstruction: true)
        let rejected = await detector.inspect(image: obscured, keys: hud, names: [:], cursor: nil,
                                               epoch: UUID(), capturedAt: Date())
        #expect(!rejected.selfPanelLocated)
    }

    @Test func iconFetchBoundaryAllowsOnlyPinnedPublicArtwork() throws {
        let magicMissile = "https://raw.communitydragon.org/16.22/game/assets/maps/particles/kiwi/magicmissile_small.png"
        #expect(MayhemHeldAugmentDetector.validIconURL(try #require(URL(string: magicMissile))))
        #expect(MayhemHeldAugmentDetector.validIconURL(try #require(URL(string: "https://raw.communitydragon.org/16.22/game/assets/ux/cherry/augments/icons/legday_small.png"))))
        for address in ["http://raw.communitydragon.org/16.22/game/assets/ux/a.png",
                        "https://raw.communitydragon.org/latest/game/assets/ux/a.png",
                        "https://raw.communitydragon.org/16.22/game/assets/ux/a.png?screen=secret",
                        "https://example.com/16.22/game/assets/ux/a.png",
                        "https://raw.communitydragon.org:444/16.22/game/assets/ux/a.png"] {
            #expect(!MayhemHeldAugmentDetector.validIconURL(try #require(URL(string: address))))
        }
    }
}

extension MayhemHeldAugmentDetectorTests {
    private func labeledImage(fontName: String, size: Double, width: Int = 1600, height: Int = 900,
                              text: String = "QWER", icons: Bool = true, gray: CGFloat = 0.96) throws -> CGImage {
        let canvas = try context(width, height)
        let labels = keys(aspect: Double(width) / Double(height))
        let background = try frame(width: width, height: height, keys: labels, glyph: icons ? artwork(0) : nil)
        canvas.draw(background, in: CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        for (letter, key) in zip(text, labels) {
            let text = NSAttributedString(string: String(letter), attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(text)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let x = (key.x * Double(width)).rounded(), y = (key.y * Double(height)).rounded()
            canvas.setFillColor(CGColor(gray: 0.03, alpha: 1))
            canvas.fill(CGRect(x: x-12, y: y-11, width: 24, height: 22))
            canvas.textPosition = CGPoint(x: x-bounds.midX, y: y-bounds.midY)
            CTLineDraw(line, canvas)
        }
        return try #require(canvas.makeImage())
    }

    @Test func visionOnGeneratedLabels() async throws {
        let detector = MayhemHeldAugmentDetector(iconArtwork: [([1001], try artwork(0))])
        var located = 0, matched = 0
        for name in ["Helvetica-Bold", "Georgia-Bold", "AvenirNext-DemiBold", "Menlo-Bold"] {
            for size in [10.0, 12.0, 14.0, 16.0] {
                let image = try labeledImage(fontName: name, size: size)
                let keys = MayhemHUDKeyLocator.locate(in: image)
                if !MayhemSelfHUDLayout.slots(keys: keys, aspect: 16.0 / 9).isEmpty { located += 1 }
                let observation = await detector.inspect(image: image, keys: keys, names: [:], cursor: nil,
                                                        epoch: UUID(), capturedAt: Date())
                if observation.selfPanelLocated, observation.slots.first?.candidateIDs == [1001] { matched += 1 }
            }
        }
        #expect(located >= 10 && matched == located)
        print("Generated labels (16): located \(located), matched \(matched)")
    }
}

extension MayhemHeldAugmentDetectorTests {
    @Test func syntheticKeysRejectOtherRowsOrASingleSwappedLetter() throws {
        for name in ["Helvetica-Bold", "Georgia-Bold", "AvenirNext-DemiBold", "Menlo-Bold"] {
            for text in ["ABCD", "ASDF", "WQER", "QWRE", "QWEP", "QWFR", "QMER", "QWE", "WERT", "DWER", "QHER"] {
                let image = try labeledImage(fontName: name, size: 14, text: text)
                #expect(MayhemHUDKeyLocator.locate(in: image).isEmpty, "Unexpected \(text) in \(name)")
            }
        }
    }
}

extension MayhemHeldAugmentDetectorTests {
    @Test func syntheticKeysIndependentFontAndScaleCheck() async throws {
        let detector = MayhemHeldAugmentDetector(iconArtwork: [([1001], try artwork(0))])
        var located = 0, matched = 0, unlabelled = 0
        var times = [Double]()
        for name in ["Arial-BoldMT", "Verdana-Bold", "Palatino-Bold", "GillSans-SemiBold", "Courier-Bold"] {
            for (width, height, size) in [(1280, 720, 11.0), (1440, 900, 13.0), (1600, 700, 12.0), (1920, 1080, 15.0)] {
                let image = try labeledImage(fontName: name, size: size, width: width, height: height)
                let start = CFAbsoluteTimeGetCurrent()
                let row = MayhemHUDKeyLocator.locate(in: image)
                times.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
                if !row.isEmpty { located += 1 }
                let panel = await detector.inspect(image: image, keys: row, names: [:], cursor: nil,
                                                   epoch: UUID(), capturedAt: Date())
                if panel.selfPanelLocated {
                    #expect(panel.slots.first?.candidateIDs == [1001])
                    matched += 1
                }
                let blank = try labeledImage(fontName: name, size: size, width: width, height: height, text: "ASDF")
                if !MayhemHUDKeyLocator.locate(in: blank).isEmpty { unlabelled += 1 }
            }
        }
        print("Generated labels holdout (20): located \(located), matched \(matched), incorrect \(unlabelled), median ms \(times.sorted()[9])")
        #expect(matched > 0 && unlabelled == 0)
    }
}

extension MayhemHeldAugmentDetectorTests {
    @Test(arguments: [900, 1000])
    func mutedSmallKeycapsAndWrongLetters(_ height: Int) throws {
        for size in [8.0, 9.0, 10.0] {
            var diag = MayhemHUDKeyDiagnostics()
            let frame = try labeledImage(fontName: "Helvetica-Bold", size: size, height: height, gray: 0.50)
            let found = MayhemHUDKeyLocator.locate(in: frame, diagnostics: &diag)
            #expect(found.map(\.key) == ["Q", "W", "E", "R"], "\(height) \(size) \(diag)")
            #expect(diag.w == 1600 && diag.h == height && diag.examined >= 4)
            for wrong in ["QWEP", "QMER", "QWRE", "ASDF", "QWE"] {
                let image = try labeledImage(fontName: "Helvetica-Bold", size: size, height: height, text: wrong, gray: 0.5)
                #expect(MayhemHUDKeyLocator.locate(in: image).isEmpty, "\(wrong) \(height) \(size)")
            }
        }
    }

    @Test func mixedBrightAndDimGradientKeycapsLocateCompleteRow() throws {
        let width = 1600, height = 900
        let canvas = try context(width, height)
        let labels = keys(aspect: Double(width) / Double(height))
        let background = try frame(width: width, height: height, keys: labels, glyph: artwork(0))
        canvas.draw(background, in: CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 10, nil)
        for (idx, (letter, key)) in zip("QWER", labels).enumerated() {
            // Simulate E having a dimmer bronze gradient while Q/W/R are bright gold.
            let gray: CGFloat = idx == 2 ? 0.50 : 0.96
            let text = NSAttributedString(string: String(letter), attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(text)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let x = (key.x * Double(width)).rounded(), y = (key.y * Double(height)).rounded()
            canvas.setFillColor(CGColor(gray: 0.03, alpha: 1))
            canvas.fill(CGRect(x: x - 12, y: y - 11, width: 24, height: 22))
            canvas.textPosition = CGPoint(x: x - bounds.midX, y: y - bounds.midY)
            CTLineDraw(line, canvas)
        }
        let image = try #require(canvas.makeImage())
        let found = MayhemHUDKeyLocator.locate(in: image)
        #expect(found.map(\.key) == ["Q", "W", "E", "R"])
    }
}
