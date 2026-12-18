import Foundation
import CoreGraphics
import Testing
import RiftCore
import MayhemLiveCore
@testable import Aegis

/// Artificial rows and in-memory image buffers only. No game, screenshot
/// capture, network, or disk-backed images are needed by these checks.
struct MayhemScoreboardAugmentDetectorTests {
    private let keys = ["ashe", "lulu", "garen", "vi", "nunu", "malphite", "kassadin", "jax", "vayne", "nami"]

    private func canvas(_ w: Int, _ h: Int) throws -> CGContext {
        try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                               bytesPerRow: 4 * w, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func icon(ring: Bool) throws -> CGImage {
        let c = try canvas(64, 64)
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        if ring {
            c.fillEllipse(in: CGRect(x: 8, y: 8, width: 48, height: 48))
            c.setBlendMode(.clear)
            c.fillEllipse(in: CGRect(x: 20, y: 20, width: 24, height: 24))
        } else {
            c.fill(CGRect(x: 8, y: 24, width: 48, height: 16))
            c.fill(CGRect(x: 24, y: 8, width: 16, height: 48))
        }
        return try #require(c.makeImage())
    }

    private func roster(duplicate: Bool = false) throws -> MayhemScoreboardRoster {
        let list = keys.enumerated().map { i, key in
            ["rawChampionName": "game_character_displayname_" + key, "championName": i == 5 ? "말파이트" : key,
             "scores": ["kills": duplicate && i == 6 ? 5 : (i == 9 ? 0 : i), "deaths": 2, "assists": 11],
             "team": i < 5 ? "ORDER" : "CHAOS", "level": 11,
             "riotId": "HiddenFixture\(i)#XX", "summonerName": "LocalOnly\(i)"] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: list)
        return MayhemScoreboardRoster(players: try JSONDecoder().decode([LiveRosterPlayer].self, from: data),
            champions: ["nunu": .init(key: "nunu", name: "Nunu & Willump")])
    }

    private func board(width: Int, mirrored: Bool, cross: CGImage?, ring: CGImage?) throws -> (CGImage, [RecognizedLine]) {
        let height = 900
        let c = try canvas(width, height)
        c.setFillColor(CGColor(red: 0.025, green: 0.04, blue: 0.065, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let inset = Double(width - 1600) / 2
        var lines = [RecognizedLine]()
        for i in 0..<10 {
            let left = (i < 5) != mirrored
            let row = i % 5
            let y = Double(625 - 65 * row)
            let x = inset + (left ? 505.0 : 1095.0)
            // Leave one label unreadable. Resolve its owner by elimination.
            if i != 6 {
                lines.append(RecognizedLine(text: i == 0 ? "LocalOnly0" : "HiddenFixture\(i)",
                    x: x / Double(width), y: y / Double(height), width: 0.058, height: 0.014, confidence: 0.98))
            }
            let center = x + (left ? 34 : -34)
            if let cross, i == 0 || i == 6 {
                c.draw(cross, in: CGRect(x: center - 10, y: y - 24, width: 20, height: 20))
            }
            if let ring, i == 5 || i == 6 {
                c.draw(ring, in: CGRect(x: center + 12, y: y - 26, width: 24, height: 24))
            }
            if let cross, i == 1 {
                // Identical artwork is insufficient in the spell column or
                // above the nameplate, even on repeated Tab observations.
                c.draw(cross, in: CGRect(x: x + (left ? -190 : 190), y: y - 24, width: 20, height: 20))
                c.draw(cross, in: CGRect(x: center - 10, y: y + 6, width: 20, height: 20))
            }
            if i == 4 || i == 7 {
                // Deliberately busy non-glyph cells in both columns.
                c.setFillColor(CGColor(red: 1, green: 0.65, blue: 0.09, alpha: 1))
                for k in 0..<80 {
                    c.fill(CGRect(x: center - 10 + Double(k * 17 % 20), y: y - 24 + Double(k * 11 % 19),
                                  width: 2, height: 2))
                }
            }
        }
        if let cross { c.draw(cross, in: CGRect(x: 30, y: 550, width: 24, height: 24)) }
        lines.append(.init(text: "0:21", x: 0.499, y: 0.98, width: 0.032, height: 0.02, confidence: 1))
        return (try #require(c.makeImage()), lines)
    }

    @Test(arguments: ["champions", "scores", "mixed", "duplicate"])
    func hiddenNamesAndMirroredColumns(_ mode: String) async throws {
        let players = try roster(duplicate: mode == "duplicate")
        let cross = try icon(ring: false)
        let templates = await MayhemHeldAugmentDetector(iconArtwork: [([3051], cross)]).sharedTemplates()
        let canvas = try canvas(1600, 900)
        var lines = [RecognizedLine]()
        for i in keys.indices {
            let y = 625.0 - 65 * Double(i % 5)
            func add(_ text: String, x: Double) {
                lines.append(.init(text: text, x: i < 5 ? 1 - x : x, y: y / 900,
                                   width: 0.055, height: 0.014, confidence: 0.98))
            }
            if mode == "champions" || (mode == "mixed" && i % 2 == 0) {
                let display = [4: "Nunu & Willump", 5: "말파이트"]
                add(display[i] ?? keys[i].capitalized, x: 0.35)
            }
            if mode != "champions" {
                let kills = mode == "duplicate" && i == 6 ? 5 : (i == 9 ? 0 : i)
                add("\(kills) / 2 / 11", x: 0.46)
            }
            if i == 5 || i == 6 {
                canvas.draw(cross, in: CGRect(x: 221, y: y - 23, width: 18, height: 18))
            }
        }
        let image = try #require(canvas.makeImage())
        let scan = MayhemScoreboardAugmentDetector.tabScan(lines: lines, roster: players)
        #expect(scan.scoreboardVisible && scan.readings.isEmpty)
        var detector = MayhemScoreboardAugmentDetector()
        let epoch = UUID(), now = Date()
        for frame in 0...1 {
            let found = detector.scan(image: image, lines: lines, relicScan: scan, roster: players,
                templates: templates, epoch: epoch, capturedAt: now.addingTimeInterval(Double(frame)))
            #expect(detector.diagnostics.locatedRows == (mode == "duplicate" ? 8 : 10))
            if frame == 0 || mode == "duplicate" {
                #expect(found.isEmpty)
            } else {
                #expect(found == ["malphite": [3051], "kassadin": [3051]])
                #expect(detector.diagnostics.candidateIslands == 2)
                #expect(detector.diagnostics.bestScore >= 0.88)
            }
        }
    }

    @Test func ordinaryCombatTextCannotKeepTabOCRRunning() throws {
        let players = try roster()
        let hud = (0..<12).map { i in
            RecognizedLine(text: i < 5 ? keys[i] : "Damage +95", x: i < 5 ? 0.35 : 0.7,
                           y: 0.24 + Double(i) * 0.045, width: 0.06, height: 0.018, confidence: 1)
        }
        #expect(HealthRelicRecognition.scan(lines: hud).scoreboardVisible)
        #expect(!MayhemScoreboardAugmentDetector.isLikelyScoreboard(lines: hud, roster: players))
        #expect(!MayhemScoreboardAugmentDetector.tabScan(lines: hud, roster: players).scoreboardVisible)
    }

    @Test(arguments: [1600, 2160])
    func twoDistinctFramesUseSharedArtworkAndOnlyReturnChampionKeys(_ width: Int) async throws {
        let cross = try icon(ring: false), ring = try icon(ring: true)
        let held = MayhemHeldAugmentDetector(iconArtwork: [([3051], cross), ([3049], ring)])
        let templates = await held.sharedTemplates()
        let (image, lines) = try board(width: width, mirrored: width > 1600, cross: cross, ring: ring)
        let players = try roster(), epoch = UUID(), now = Date()
        let scan = HealthRelicRecognition.scan(lines: lines)
        #expect(scan.scoreboardVisible && scan.readings.map(\.remaining) == [21])
        var detector = MayhemScoreboardAugmentDetector()
        func read(_ dt: Double, _ match: UUID) -> [String: [Int]] {
            detector.scan(image: image, lines: lines, relicScan: scan, roster: players,
                          templates: templates, epoch: match, capturedAt: now.addingTimeInterval(dt))
        }
        #expect(read(0, epoch).isEmpty)
        #expect(read(0, epoch).isEmpty)
        let output = read(0.85, epoch)
        #expect(output == ["ashe": [3051], "malphite": [3049], "kassadin": [3051, 3049]])
        let json = String(decoding: try JSONEncoder().encode(output), as: UTF8.self)
        #expect(!json.contains("HiddenFixture") && !json.contains("LocalOnly") && !json.contains("#XX"))
        #expect(read(1.70, UUID()).isEmpty)
        #expect(read(6, epoch).isEmpty)
        #expect(read(10, epoch).isEmpty)
    }

    @Test func darkNoiseSharedArtAndSimilarRunnerUpStayUnknown() async throws {
        let cross = try icon(ring: false), ring = try icon(ring: true)
        let held = MayhemHeldAugmentDetector(iconArtwork: [([3051, 1018], cross), ([3049], ring), ([1180], ring)])
        let templates = await held.sharedTemplates()
        let players = try roster(), epoch = UUID(), now = Date()
        for lit in [false, true] {
            let (image, lines) = try board(width: 1600, mirrored: false, cross: lit ? cross : nil, ring: lit ? ring : nil)
            var detector = MayhemScoreboardAugmentDetector()
            for i in 0..<3 {
                let found = detector.scan(image: image, lines: lines, relicScan: HealthRelicRecognition.scan(lines: lines),
                                          roster: players, templates: templates, epoch: epoch,
                                          capturedAt: now.addingTimeInterval(Double(i)))
                #expect(found.isEmpty)
            }
        }
    }

    @Test(arguments: [false, true])
    func loneSpellArtCannotAuthenticateItselfAcrossFrames(_ mirrored: Bool) async throws {
        let cross = try icon(ring: false)
        let templates = await MayhemHeldAugmentDetector(iconArtwork: [([3051], cross)]).sharedTemplates()
        let (blank, lines) = try board(width: 1600, mirrored: mirrored, cross: nil, ring: nil)
        let players = try roster(), epoch = UUID(), now = Date()
        let tab = MayhemScoreboardAugmentDetector.tabScan(lines: lines, roster: players)
        for trueGlyph in [false, true] {
            let c = try canvas(1600, 900)
            c.draw(blank, in: CGRect(x: 0, y: 0, width: 1600, height: 900))
            c.draw(cross, in: CGRect(x: mirrored ? 1285 : 315, y: 536, width: 20, height: 20))
            if trueGlyph { c.draw(cross, in: CGRect(x: mirrored ? 1051 : 529, y: 601, width: 20, height: 20)) }
            let image = try #require(c.makeImage())
            var detector = MayhemScoreboardAugmentDetector()
            for i in 0...2 {
                let result = detector.scan(image: image, lines: lines, relicScan: tab, roster: players,
                    templates: templates, epoch: epoch, capturedAt: now.addingTimeInterval(Double(i)))
                #expect(detector.diagnostics.candidateHits == (trueGlyph ? 2 : 1))
                #expect(result == (trueGlyph && i > 0 ? ["ashe": [3051]] : [:]))
            }
        }
    }

    @Test(arguments: [false, true])
    func repeatedSpellColumnCannotValidateItselfAcrossTeams(_ mirrored: Bool) async throws {
        let cross = try icon(ring: false), ring = try icon(ring: true)
        let templates = await MayhemHeldAugmentDetector(iconArtwork: [([3051], cross), ([3049], ring)]).sharedTemplates()
        let (blank, lines) = try board(width: 1600, mirrored: mirrored, cross: nil, ring: nil)
        let players = try roster(), epoch = UUID(), now = Date()
        let tab = MayhemScoreboardAugmentDetector.tabScan(lines: lines, roster: players)
        for width in [4, 10] {
            let image = try canvas(1600, 900)
            image.draw(blank, in: CGRect(x: 0, y: 0, width: 1600, height: 900))
            for side in [315, 1265] {
                for row in 0..<(width / 2) {
                    image.draw(cross, in: CGRect(x: side, y: 601 - row * 65, width: 20, height: 20))
                }
            }
            image.draw(ring, in: CGRect(x: mirrored ? 1049 : 527, y: 599, width: 24, height: 24))
            let frame = try #require(image.makeImage())
            var detector = MayhemScoreboardAugmentDetector()
            for index in 0...2 {
                let result = detector.scan(image: frame, lines: lines, relicScan: tab, roster: players,
                                           templates: templates, epoch: epoch, capturedAt: now.addingTimeInterval(Double(index)))
                #expect(detector.diagnostics.candidateHits == width + 1)
                #expect(result == (index == 0 ? [:] : ["ashe": [3049]]))
            }
        }
    }

    @Test func rejectedVisibilityAndConflictingRowsBreakStability() async throws {
        let cross = try icon(ring: false)
        let held = MayhemHeldAugmentDetector(iconArtwork: [([3051], cross)])
        let templates = await held.sharedTemplates()
        let (image, lines) = try board(width: 1600, mirrored: false, cross: cross, ring: nil)
        let players = try roster(), epoch = UUID(), now = Date()
        var detector = MayhemScoreboardAugmentDetector()
        let conflict = RecognizedLine(text: lines[0].text, x: 0.66, y: lines[0].y,
                                      width: 0.04, height: 0.013, confidence: 0.99)
        for (i, rows) in [lines, [], lines, [conflict] + lines.dropFirst(), lines].enumerated() {
            let found = detector.scan(image: image, lines: rows, relicScan: HealthRelicRecognition.scan(lines: rows),
                                      roster: players, templates: templates, epoch: epoch,
                                      capturedAt: now.addingTimeInterval(Double(i)))
            #expect(found.isEmpty)
        }
    }

    @Test func visualOrderWinsAndMissingBandsNeverShiftOtherRows() async throws {
        let cross = try icon(ring: false)
        let held = MayhemHeldAugmentDetector(iconArtwork: [([3051], cross)])
        let templates = await held.sharedTemplates()
        let (image, lines) = try board(width: 1600, mirrored: false, cross: cross, ring: nil)
        let players = try roster(), now = Date()
        func repeated(_ rows: [RecognizedLine]) -> [String: [Int]] {
            let scan = HealthRelicRecognition.scan(lines: rows)
            let epoch = UUID()
            var detector = MayhemScoreboardAugmentDetector()
            _ = detector.scan(image: image, lines: rows, relicScan: scan, roster: players,
                              templates: templates, epoch: epoch, capturedAt: now)
            return detector.scan(image: image, lines: rows, relicScan: scan, roster: players,
                                 templates: templates, epoch: epoch, capturedAt: now.addingTimeInterval(1))
        }
        let swapped = lines.map { line in
            let text = line.text == "LocalOnly0" ? "HiddenFixture1" :
                (line.text == "HiddenFixture1" ? "LocalOnly0" : line.text)
            return RecognizedLine(text: text, x: line.x, y: line.y, width: line.width,
                                  height: line.height, confidence: line.confidence)
        }
        #expect(repeated(swapped) == ["lulu": [3051], "kassadin": [3051]])
        // No names at all on row two. The remaining four paired bands
        // still determine the pitch. Do not fabricate a row-two owner.
        let missing = lines.filter { $0.text != "HiddenFixture1" }
        #expect(repeated(missing) == ["ashe": [3051]])
    }

    @Test func duplicateAndWeakAliasMatchesAreRejected() {
        let index = PlayerUIAnchorRecognition.ExactIndex(labels: [
            ("SameLabel#AA", "ashe"), ("SameLabel#BB", "sona"), ("Distinct#CC", "lulu")
        ])
        func line(_ text: String, _ confidence: Float = 1) -> RecognizedLine {
            .init(text: text, x: 0.3, y: 0.55, width: 0.03, height: 0.015, confidence: confidence)
        }
        #expect(index.anchors(lines: [line("SameLabel"), line("Distinct", 0.4)]).isEmpty)
        #expect(index.anchors(lines: [line("Distinct"), line("Distinct")]).isEmpty)
        #expect(Set(index.anchors(lines: [line("SameLabel#BB")]).keys) == ["sona"])
    }

    @Test func offerOCRHasPriorityAndCadenceIsBounded() {
        func probe(_ elapsed: Double, choice: Bool = false, anvil: Bool = false, cards: Bool = false) -> Bool {
            CardScanner.shouldProbeScoreboard(enabled: true, choiceVisible: choice, anvilVisible: anvil,
                                              hasCards: cards, elapsed: elapsed)
        }
        #expect(!probe(0.84))
        #expect(probe(0.85))
        #expect(!probe(2, choice: true))
        #expect(!probe(2, anvil: true))
        #expect(!probe(2, cards: true))
    }

    @Test func aBriefTabCanConfirmWithoutDoublingLongScansOrInterferingWithCards() {
        var burst = CardScanner.TabBurst()
        func probe(_ time: Double, table: Bool = true, picker: Bool = false) -> Bool {
            CardScanner.shouldProbeScoreboard(enabled: true, choiceVisible: picker, anvilVisible: false,
                hasCards: false, elapsed: time, expedited: burst.expedited(tableSignal: table))
        }
        #expect(!probe(0.4, table: false) && !probe(0.399))
        #expect(probe(0.4))
        burst.observe(visible: true, phase: .pending)
        #expect(probe(0.4, table: false) && !probe(1, picker: true))
        burst.observe(visible: true, phase: .pending)
        #expect(!probe(0.84) && probe(0.85))
        burst.observe(visible: true, phase: .confirmed)
        #expect(!probe(0.5))
        burst.observe(visible: false, phase: .hidden)
        #expect(!probe(0.5, table: false) && probe(0.5))
        burst.observe(visible: true, phase: .unmatched)
        #expect(!probe(0.5))
        for _ in 0..<10 {
            burst.observe(visible: false, phase: .hidden, tableSignal: true)
            #expect(!probe(0.5) && probe(0.85))
        }
        burst.observe(visible: false, phase: .hidden)
        #expect(probe(0.5))
    }
}

extension MayhemScoreboardAugmentDetectorTests {
    private func box(_ text: String, _ x: Double, _ y: Double, width: Double = 0.018,
                     confidence: Float = 0.97) -> RecognizedLine {
        .init(text: text, x: x, y: y, width: width, height: 0.014, confidence: confidence)
    }

    @Test func splitScoreRequiresTwoExplicitSeparatorsOnTheSameRowAndTeam() throws {
        func scores(_ input: [RecognizedLine]) -> [String] {
            MayhemScoreboardRoster.scoreRows(input).map(\.text)
        }
        let first = box("1／2", 0.43, 0.6), last = box("⁄11", 0.45, 0.604)
        #expect(scores([first, last]) == ["1/2/11"])
        #expect(scores(["1", "/", "2", "/", "11"].enumerated().map {
            box($0.element, 0.32 + Double($0.offset) * 0.012, 0.52, width: 0.009)
        }) == ["1/2/11"])
        #expect(scores([box("1 / 22 / 105", 0.32, 0.54)]) == ["1/22/105"])
        #expect(scores([first, box("11", 0.45, 0.6)]).isEmpty)
        #expect(scores([first, box("/11", 0.45, 0.61)]).isEmpty)
        #expect(scores([first, box("/11", 0.45, 0.6, confidence: 0.3)]).isEmpty)
        #expect(scores([box("1/", 0.49, 0.6), box("2/11", 0.51, 0.6)]).isEmpty)
        #expect(scores([box("I/2/11", 0.43, 0.6)]).isEmpty)
        let players = try roster()
        #expect(scores(players.evidence(primary: [first, last], supplemental: [box("1/2/11", 0.442, 0.601)])) == ["1/2/11"])
        #expect(scores(players.evidence(primary: [first, last], supplemental: [box("1/3/11", 0.44, 0.6)])).isEmpty)
    }

    @Test(arguments: [1280, 1600, 1920, 3200])
    func complementaryPassesRecoverSplitScoresAndOffsetLabels(_ width: Int) async throws {
        let cross = try icon(ring: false), ring = try icon(ring: true)
        let held = MayhemHeldAugmentDetector(iconArtwork: [([3051], cross), ([3049], ring)])
        let templates = await held.sharedTemplates()
        let mirrored = width > 1600
        let (base, _) = try board(width: 1600, mirrored: mirrored, cross: cross, ring: ring)
        let height = width * 9 / 16
        let c = try canvas(width, height)
        c.interpolationQuality = .high
        c.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(c.makeImage())
        let players = try roster()
        var primary = [RecognizedLine](), supplement = [RecognizedLine]()
        for i in keys.indices {
            let left = (i < 5) != mirrored
            let x = left ? 0.43 : 0.55
            let y = (625.0 - 65 * Double(i % 5)) / 900
            let score = [box("\(i == 9 ? 0 : i)／2", x, y - 0.017), box("/11", x + 0.02, y - 0.017)]
            if i % 2 == 0 { primary += score }
            supplement += score
            if i == 1 || i == 3 || i == 7 {
                let label = box(keys[i], left ? 0.30 : 0.70, y)
                primary.append(label)
                supplement.append(label)
            }
        }
        let lines = players.evidence(primary: primary, supplemental: supplement)
        let tab = MayhemScoreboardAugmentDetector.tabScan(lines: lines, roster: players)
        #expect(tab.scoreboardVisible)
        var detector = MayhemScoreboardAugmentDetector()
        let epoch = UUID(), now = Date()
        func read(_ dt: Double, visible: Bool = true, artwork: Bool = true) -> [String: [Int]] {
            detector.scan(image: image, lines: lines, relicScan: .init(scoreboardVisible: visible, readings: []),
                          roster: players, templates: artwork ? templates : [], epoch: epoch,
                          capturedAt: now.addingTimeInterval(dt))
        }
        #expect(read(0, artwork: false).isEmpty)
        #expect(detector.diagnostics.phase == .artwork && detector.diagnostics.locatedRows == 10)
        #expect(read(0.9).isEmpty)
        #expect(detector.diagnostics.scoreRows == 10 && detector.diagnostics.templateCount == 2)
        #expect(read(1.0, visible: false).isEmpty)
        #expect(detector.diagnostics.phase == .hidden)
        #expect(read(1.8).isEmpty)
        #expect(detector.diagnostics.phase == .pending)
        let result = read(2.7)
        #expect(result == ["ashe": [3051], "malphite": [3049], "kassadin": [3051, 3049]])
        #expect(detector.diagnostics.phase == .confirmed)
    }
}

extension MayhemScoreboardAugmentDetectorTests {
    @Test func ambiguityCountersAndPairwiseCosines() async throws {
        let cross = try icon(ring: false), ring = try icon(ring: true)
        let variant = try canvas(64, 64)
        variant.draw(cross, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        variant.setFillColor(CGColor(gray: 1, alpha: 1))
        variant.fill(CGRect(x: 15, y: 15, width: 10, height: 10))
        let similar = try #require(variant.makeImage())
        let source = MayhemHeldAugmentDetector(iconArtwork: [
            ([3051, 3051], cross), ([1037], similar), ([1018, 1048], ring), ([1180], cross)
        ])
        let templates = await source.sharedTemplates()
        #expect(templates[0].ids == [3051])
        var pairs = [Double]()
        for i in templates.indices {
            for j in templates.indices where j > i {
                pairs.append(zip(templates[i].values, templates[j].values).reduce(0.0) { $0 + Double($1.0 * $1.1) })
            }
        }
        print("Fixture template cosines", pairs)
        #expect(pairs[0] > 0.91 && pairs[0] < 0.99)
        #expect(pairs.contains { $0 > 0.999 })
        // The close pair is resolvable under a nameplate. Adding the
        // identical rival below must turn the same glyph into an abstention.
        let (close, labels) = try board(width: 1600, mirrored: false, cross: cross, ring: nil)
        var near = MayhemScoreboardAugmentDetector()
        let match = UUID(), start = Date()
        for frame in 0...1 {
            let result = near.scan(image: close, lines: labels,
                relicScan: .init(scoreboardVisible: true, readings: []), roster: try roster(),
                templates: Array(templates.prefix(2)), epoch: match, capturedAt: start.addingTimeInterval(Double(frame)))
            #expect(near.diagnostics.topMargin < 0.06)
            #expect(result == (frame == 0 ? [:] : ["ashe": [3051]]), "\(near.diagnostics) \(result)")
        }
        let (image, lines) = try board(width: 1600, mirrored: false, cross: cross, ring: ring)
        let players = try roster(), epoch = UUID(), now = Date()
        var detector = MayhemScoreboardAugmentDetector()
        for frame in 0...1 {
            let found = detector.scan(image: image, lines: lines,
                relicScan: .init(scoreboardVisible: true, readings: []), roster: players,
                templates: templates, epoch: epoch, capturedAt: now.addingTimeInterval(Double(frame)))
            let d = detector.diagnostics
            let audit = try #require(d.art)
            #expect(audit.sharedGroups == 1 && audit.pairsAbove91 == 3 && audit.highestCosine > 0.999)
            #expect(found.isEmpty && d.rejectedMargin > 0 && d.rejectedSharedArt > 0)
            #expect(d.bestScore > 0.9 && d.secondScore > 0 && d.topGroupSize > 0 && d.topMargin >= 0)
        }
    }

    @Test func dimTintAndDuplicateIdentitiesOnOneRow() async throws {
        let cross = try icon(ring: false), ring = try icon(ring: true)
        let source = MayhemHeldAugmentDetector(iconArtwork: [([3051], cross), ([3049], ring)])
        let templates = await source.sharedTemplates()
        let (blank, lines) = try board(width: 1600, mirrored: false, cross: nil, ring: nil)
        let players = try roster(), epoch = UUID(), now = Date()
        let c = try canvas(1600, 900)
        c.draw(blank, in: CGRect(x: 0, y: 0, width: 1600, height: 900))
        for x in [483, 506] { c.draw(cross, in: CGRect(x: x, y: 601, width: 20, height: 20)) }
        let rect = CGRect(x: 529, y: 600, width: 22, height: 22)
        c.clip(to: rect, mask: ring)
        c.setFillColor(CGColor(red: 0.44, green: 0.35, blue: 0.16, alpha: 1))
        c.fill(rect)
        let image = try #require(c.makeImage())
        var detector = MayhemScoreboardAugmentDetector()
        for frame in 0...1 {
            let found = detector.scan(image: image, lines: lines,
                relicScan: .init(scoreboardVisible: true, readings: []), roster: players,
                templates: templates, epoch: epoch, capturedAt: now.addingTimeInterval(Double(frame)))
            #expect(detector.diagnostics.rejectedDuplicate == 2)
            #expect(found == (frame == 0 ? [:] : ["ashe": [3049]]))
        }
    }
}
