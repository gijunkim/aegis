import AppKit
import MayhemDomainCore
import ScreenCaptureKit
import RiftCore
import MayhemLiveCore

enum GameWindow {
    static func isGame(name: String?, bundle: String?) -> Bool {
        let name = name?.lowercased() ?? "", bundle = bundle?.lowercased() ?? ""
        if !bundle.isEmpty { return bundle == "com.riotgames.leagueoflegends.gameclient" }
        return name == "leagueoflegends"
    }
    @MainActor static var runningPID: pid_t? {
        NSWorkspace.shared.runningApplications.first {
            isGame(name: $0.localizedName, bundle: $0.bundleIdentifier)
        }?.processIdentifier
    }
    @MainActor static var isRunning: Bool { runningPID != nil }
    @MainActor static var frontmostPID: pid_t? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              isGame(name: app.localizedName, bundle: app.bundleIdentifier) else { return nil }
        return app.processIdentifier
    }

    static func appKitFrame(_ frame: CGRect, primaryScreenTop: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryScreenTop - frame.maxY, width: frame.width, height: frame.height)
    }

    struct Pointer: Sendable {
        let point: CGPoint
        let pressed: Bool
        let capturedAt: Date

        @MainActor static func sample(pid: pid_t, frame: CGRect, capturedAt: Date) -> Self? {
            guard let top = NSScreen.screens.first?.frame.maxY else { return nil }
            return sample(pid: pid, frontmost: GameWindow.frontmostPID, frame: frame, primaryScreenTop: top,
                          location: NSEvent.mouseLocation, buttons: NSEvent.pressedMouseButtons,
                          capturedAt: capturedAt, now: Date())
        }

        @MainActor static func sample(pid: pid_t, frontmost: pid_t?, frame: CGRect, primaryScreenTop: CGFloat,
                                      location: CGPoint, buttons: Int, capturedAt: Date, now: Date) -> Self? {
            guard pid == frontmost, (0...0.08).contains(now.timeIntervalSince(capturedAt)),
                  let point = MayhemLiveStore.normalizedPointer(location, in: appKitFrame(frame, primaryScreenTop: primaryScreenTop))
            else { return nil }
            return .init(point: point, pressed: buttons & 1 != 0, capturedAt: capturedAt)
        }

        // A sampled hold that started before the picker opened is not a pick.
        // The global event monitor independently handles presses between captures.
        func newPress(after prior: Self?) -> Bool {
            guard pressed, let prior, !prior.pressed else { return false }
            let age = capturedAt.timeIntervalSince(prior.capturedAt)
            return age > 0 && age <= 0.85
        }

        func forPicker(after previous: Self?) -> Self? {
            // Hide pre-existing drags from both the press and motion paths.
            guard pressed else { return self }
            if let previous, previous.pressed {
                let age = capturedAt.timeIntervalSince(previous.capturedAt)
                return age > 0 && age <= 0.85 ? self : nil
            }
            return newPress(after: previous) ? self : nil
        }
    }
}

struct ScannedHints: Sendable {
    let cards: [RecognizedCard]
    let skillAnchors: [String: HintAnchor]
    let summary: String
    var exactTriple = false
    var choiceVisible = false
    var exactCardIDs = Set<Int>()
    var pointer: CGPoint?
    var leftMouseDown = false
    var capturedAt = Date()
    var windowFrame: CGRect? = nil
    var windowLayer: Int = 0
    var relicScan: HealthRelicScan? = nil
    var legacyPositions: PlayerUIAnchorRecognition.Positions? = nil
    var scoreboardAugments: [String: [Int]] = [:]
    var scoreboardDiagnostics = MayhemScoreboardAugmentDetector.Diagnostics()
    var scoreboardMs: Double? = nil
    var minimapFrame: CGRect? = nil
    var heldPanel: MayhemHeldPanelObservation? = nil
    var captureMs: Double? = nil
    var ocrMs: Double? = nil
    var fallbackUsed: Bool = false
    var laneCount: Int = 3
    var shards: [ScannedShard] = []
    var anvilVisible = false
    var visibleRarities: [Int: String] = [:]
    var squadVision: MayhemVisionReading?
}

struct ScannedShard: Sendable, Equatable {
    let lane: Int
    let anchor: CGPoint
    let shard: MayhemShard
}

enum MayhemPicker {
    static func rescueSlots(_ read: AugmentRecognition.CardRead, laneCount: Int) -> Set<Int> {
        let known = read.cards.filter { read.exactCardIDs.contains($0.id) }.compactMap {
            StableCards.slot(for: $0.anchor.x, laneCount: laneCount)
        }
        return Set(0..<laneCount).subtracting(known)
    }

    // A fourth unreadable title still occupies a column. Ignore descriptions
    // on other rows and duplicate Vision results from overlapping crops.
    static func columns(_ cards: [RecognizedCard], lines: [RecognizedLine], minimum: Int) -> Int {
        if StableCards.inferredLaneCount(for: cards, current: minimum) == 4 ||
            cards.contains(where: { $0.anchor.x < 0.22 || $0.anchor.x > 0.78 }) { return 4 }
        guard cards.count >= 2, let anchor = cards.first?.anchor else { return 3 }
        // On narrow windows the outer titles may sit just inside 22/78%.
        // Three titles with no center in the four-slot pattern still need a probe.
        if cards.count == 3 && cards.allSatisfy({ abs($0.anchor.x - 0.5) > 0.065 }),
           cards.contains(where: { abs($0.anchor.x - 0.5) > 0.245 }) { return 4 }
        if cards.count == 3 {
            let xs = cards.map(\.anchor.x).sorted()
            let span = xs[2] - xs[0]
            if (0.42...0.56).contains(span), abs(xs[0] + xs[2] - 1) < 0.035,
               abs(abs(xs[1] - 0.5) - span / 6) < 0.018 { return 4 }
        }
        let regions = lines.filter {
            $0.confidence >= 0.5 && $0.height >= 0.008 && $0.width >= 0.023 &&
            abs($0.y + $0.height / 2 + 0.025 - anchor.y) < 0.04 &&
            $0.text.contains(where: \.isLetter)
        }
        let centers = [0.19, 0.39, 0.61, 0.81]
        return centers.allSatisfy { center in regions.contains { abs($0.x - center) < 0.075 } } ? 4 : 3
    }

    static func rarities(_ cards: [RecognizedCard], in lines: [RecognizedLine], columns: Int) -> [Int: String] {
        let names = ["silver": "Silver", "gold": "Gold", "prismatic": "Prismatic"]
        let tiers = lines.compactMap { line -> (Int, String)? in
            guard line.confidence >= 0.8, let name = names[line.text.lowercased()],
                  let lane = StableCards.slot(for: line.x, laneCount: columns),
                  let card = cards.first(where: { StableCards.slot(for: $0.anchor.x, laneCount: columns) == lane }),
                  abs(line.x - card.anchor.x) < 0.065, abs(line.y - card.anchor.y) < 0.14 else { return nil }
            return (card.id, name)
        }
        return Dictionary(grouping: tiers, by: \.0).compactMapValues { rows in
            Set(rows.map(\.1)).count == 1 ? rows.first?.1 : nil
        }
    }

    static let anvilVocabulary: [String] = MayhemShardKind.allCases.map(\.rawValue) +
        MayhemShardTier.allCases.map(\.rawValue) + [
            "Stat Anvil", "Attack Damage", "Ability Power", "Ability Haste", "Attack Speed", "Armor",
            "Magic Resist", "Magic Resistance", "Health", "Size", "Critical Strike Chance",
            "Crit Chance", "Critical Strike Damage", "Lethality", "Armor Penetration",
            "Magic Penetration", "Move Speed", "Movement Speed", "Omnivamp",
            "Heal & Shield Power", "Tenacity", "Two Random Shards", "Shardholder Value"
        ]

    static func hasAnvilCue(in lines: [RecognizedLine]) -> Bool {
        lines.contains { line in
            guard (0.16...0.84).contains(line.x), (0.23...0.82).contains(line.y),
                  line.confidence >= 0.5, line.height >= 0.008 else { return false }
            return line.text.lowercased().filter { $0.isLetter || $0.isNumber } == "statanvil"
        }
    }

    // A title is enough to isolate the picker, even if overlapping reads
    // disagree on the only visible lane and we must withhold every badge.
    static func anvil(in lines: [RecognizedLine]) -> (visible: Bool, shards: [ScannedShard]) {
        let parsed = parseAnvilLanes(in: lines)
        return (parsed.visible, parsed.shards)
    }

    /// Prefer the accurate OCR pass per lane instead of concatenating fast and
    /// accurate lines together. Mixing both passes creates false digit/unit
    /// conflicts in MayhemStatAnvil.parse and causes roll values to oscillate.
    /// Fall back to fast-pass lines only for lanes where accurate OCR saw no title.
    static func anvil(accurate: [RecognizedLine], fallback: [RecognizedLine]) -> (visible: Bool, shards: [ScannedShard]) {
        let primary = parseAnvilLanes(in: accurate)
        let secondary = parseAnvilLanes(in: fallback)
        guard primary.visible || secondary.visible else { return (false, []) }
        var byLane = Dictionary(uniqueKeysWithValues: primary.shards.map { ($0.lane, $0) })
        for shard in secondary.shards where !primary.titleLanes.contains(shard.lane) && byLane[shard.lane] == nil {
            byLane[shard.lane] = shard
        }
        return (true, (0..<3).compactMap { byLane[$0] })
    }

    private static func parseAnvilLanes(in lines: [RecognizedLine]) -> (visible: Bool, titleLanes: Set<Int>, shards: [ScannedShard]) {
        var visible = lines.filter { (0.16...0.84).contains($0.x) && (0.23...0.82).contains($0.y) &&
            $0.confidence >= 0.5 && $0.height >= 0.008 }
        // Require adjacent centred fragments in the same lane. A description
        // mentioning a shard elsewhere in the panel cannot supply the title.
        for tail in visible where ["shard", "shards"].contains(tail.text.lowercased()) {
            for head in visible where abs(head.x - tail.x) < 0.045 && (0.012...0.052).contains(head.y - tail.y) &&
                StableCards.slot(for: head.x) == StableCards.slot(for: tail.x) {
                let text = head.text + " " + tail.text
                if MayhemStatAnvil.isShardTitle(text) {
                    visible.append(.init(text: text, x: head.x, y: head.y, width: head.width,
                                         height: head.height, confidence: min(head.confidence, tail.confidence)))
                }
            }
        }
        let titles = visible.filter { MayhemStatAnvil.isShardTitle($0.text) }
        guard !titles.isEmpty else { return (false, [], []) }
        let titleLanes = Set(titles.compactMap { StableCards.slot(for: $0.x) })
        let grouped = Dictionary(grouping: visible) { StableCards.slot(for: $0.x) }
        let shards: [ScannedShard] = (0..<3).compactMap { lane in
            guard let title = titles.filter({ StableCards.slot(for: $0.x) == lane })
                .max(by: { $0.confidence < $1.confidence }) else { return nil }
            let nearby = grouped[lane, default: []].filter {
                abs($0.x - title.x) < 0.105 && abs($0.y - title.y) < 0.26 && $0.text != title.text
            }.sorted { $0.y > $1.y }
            guard let shard = MayhemStatAnvil.parse([title.text] + nearby.map(\.text)) else { return nil }
            return ScannedShard(lane: lane, anchor: CGPoint(x: title.x, y: title.y + title.height / 2 + 0.025),
                                shard: shard)
        }
        return (true, titleLanes, shards)
    }
}

actor CardScanner {
    private var cachedWindow: SCWindow?
    private var cachedPID: pid_t?
    private var windowUpdatedAt = Date.distantPast
    private var fallbackAt = Date.distantPast
    private var bandProbeAt = Date.distantPast
    private var lastChoiceVisible = false
    private var lastAnvilVisible = false
    private var lastChoicePointer: GameWindow.Pointer?
    private var lastLaneCount = 3
    private var scanEpoch: UUID?
    private var indexedCatalog: [AugmentRating] = []
    private var titleIndex = AugmentRecognition.TitleIndex(catalog: [])
    private var skillProbeAt = Date.distantPast
    private var relicProbeAt = Date.distantPast
    private var lastTableOCR = Date.distantPast
    private var tabBurst = TabBurst()
    private var squadDetector = MayhemSquadVision()
    private var squadWindow: CGWindowID?

    func invalidateSquadVision() {
        guard squadWindow != nil else { return }
        squadDetector = .init()
        squadWindow = nil
    }

    /// Release ScreenCaptureKit window handles, Vision indices and frame buffers while idle.
    func releaseIdleResources() {
        cachedWindow = nil
        cachedPID = nil
        windowUpdatedAt = .distantPast
        indexedCatalog = []
        titleIndex = AugmentRecognition.TitleIndex(catalog: [])
        scoreboardDetector = MayhemScoreboardAugmentDetector()
        cachedMinimapFrame = nil
        tabBurst = TabBurst()
        lastChoiceVisible = false
        lastAnvilVisible = false
        lastChoicePointer = nil
        invalidateSquadVision()
    }
    private var minimapProbeAt = Date.distantPast
    private var cachedMinimapFrame: CGRect?
    private let heldDetector = MayhemHeldAugmentDetector()
    private var scoreboardDetector = MayhemScoreboardAugmentDetector()

    /// Spend one early recheck on a credible hit, then return to the normal
    /// cadence. Fast title OCR can also identify the opening of a fresh Tab.
    struct TabBurst {
        private(set) var visible = false
        private var confirm = false
        private var rejectedFastSignal = false

        func expedited(tableSignal: Bool) -> Bool { (!visible && tableSignal && !rejectedFastSignal) || confirm }

        mutating func observe(visible: Bool, phase: MayhemScoreboardAugmentDetector.Diagnostics.Phase,
                              tableSignal: Bool = false) {
            confirm = visible && !self.visible && phase == .pending
            rejectedFastSignal = tableSignal && !visible
            self.visible = visible
        }
    }

    static func shouldProbeScoreboard(enabled: Bool, choiceVisible: Bool, anvilVisible: Bool,
                                      hasCards: Bool, elapsed: TimeInterval, expedited: Bool = false) -> Bool {
        enabled && !choiceVisible && !anvilVisible && !hasCards && elapsed >= (expedited ? 0.4 : 0.85)
    }

    @available(macOS 14.0, *)
    func scan(pid: pid_t, catalog: [AugmentRating], recognitionLanguages: [String],
              scanSkills: Bool, scanScoreboard: Bool, scanRelicTimers: Bool,
              heldAugmentIcons: [MayhemAugmentIcon] = [], heldEpoch: UUID? = nil, matchLaneCount: Int = 3,
              scoreboardRoster: MayhemScoreboardRoster? = nil,
              visionRequest: MayhemVisionRequest? = nil) async throws -> ScannedHints {
        if scanEpoch != heldEpoch {
            invalidateSquadVision()
            lastChoiceVisible = false
            lastAnvilVisible = false
            lastChoicePointer = nil
            lastLaneCount = 3
            scanEpoch = heldEpoch
            fallbackAt = .distantPast
            bandProbeAt = .distantPast
            relicProbeAt = .distantPast
            lastTableOCR = .distantPast
            tabBurst = TabBurst()
            scoreboardDetector = MayhemScoreboardAugmentDetector()
        }
        let started = Date()
        let window: SCWindow
        if let cachedWindow, cachedPID == pid, Date().timeIntervalSince(windowUpdatedAt) < 5 {
            window = cachedWindow
        } else {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            // Capture only the actual game process, never the desktop or this overlay.
            let candidates = content.windows.filter { $0.owningApplication?.processID == pid && $0.frame.width >= 640 && $0.frame.height >= 360 }
            // Metal full-screen games can publish an equally large helper window.
            // Prefer the actual game window title over a largest-area-only tie.
            let named = candidates.filter { $0.title == "League of Legends (TM) Client" }
            guard let selected = (named.isEmpty ? candidates : named).max(by: {
                if $0.isOnScreen != $1.isOnScreen { return !$0.isOnScreen }
                if $0.frame.size != $1.frame.size { return $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
                return $0.windowID < $1.windowID
            }) else {
                lastChoiceVisible = false
                lastAnvilVisible = false
                lastChoicePointer = nil
                lastLaneCount = 3
                invalidateSquadVision()
                return ScannedHints(cards: [], skillAnchors: [:], summary: "未找到可捕获的游戏窗口")
            }
            window = selected
            cachedWindow = selected; cachedPID = pid; windowUpdatedAt = Date()
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        // Vision does not need a Retina-sized 4K frame. Keeping the longest
        // edge near 1600 pixels substantially lowers capture and OCR cost.
        let scale = min(2.0, 1600.0 / window.frame.width)
        config.width = Int(window.frame.width * scale)
        config.height = Int(window.frame.height * scale)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let image: CGImage
        let captureStart = CFAbsoluteTimeGetCurrent()
        do { image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
        catch { cachedWindow = nil; invalidateSquadVision(); throw error }
        let captureMs = (CFAbsoluteTimeGetCurrent() - captureStart) * 1000
        let capturedAt = Date()
        let wasChoiceVisible = lastChoiceVisible
        let wasAnvilVisible = lastAnvilVisible
        try Task.checkCancellation()
        let pointer = heldEpoch == nil ? nil :
            await GameWindow.Pointer.sample(pid: pid, frame: window.frame, capturedAt: capturedAt)
        let ocrStart = CFAbsoluteTimeGetCurrent()
        // Drain temporary Vision and image buffers before the next probe or actor hop.
        var lines = try autoreleasepool {
            try GameFrameRecognition.fastCardTitleLines(image: image, catalog: catalog,
                                                        recognitionLanguages: recognitionLanguages)
        }
        if indexedCatalog != catalog {
            indexedCatalog = catalog
            titleIndex = AugmentRecognition.TitleIndex(catalog: catalog)
        }
        var read = AugmentRecognition.read(lines: lines, index: titleIndex)
        let minimum = max(matchLaneCount, wasChoiceVisible ? lastLaneCount : 3)
        var laneCount = MayhemPicker.columns(read.cards, lines: lines, minimum: minimum)
        var anvil = MayhemPicker.anvil(in: lines)
        var usedFallback = false
        // Stat pickers are independent, including in a four-augment match.
        // Per-column accurate OCR reads all three cards reliably even across
        // bright Prismatic borders and inline stat icons.
        let probedAnvil = anvil.visible || wasAnvilVisible ||
            (!read.hasChoiceEvidence && MayhemPicker.hasAnvilCue(in: lines))
        if probedAnvil {
            let detail = autoreleasepool {
                (try? GameFrameRecognition.statAnvilColumnLines(image: image,
                    recognitionLanguages: recognitionLanguages, extraWords: MayhemPicker.anvilVocabulary)) ?? []
            }
            anvil = MayhemPicker.anvil(accurate: detail, fallback: lines)
            if anvil.visible { usedFallback = true }
        }
        if !catalog.isEmpty && !anvil.visible && read.cards.count < laneCount {
            let active = read.hasChoiceEvidence || wasChoiceVisible
            if active || capturedAt.timeIntervalSince(bandProbeAt) >= 1.5 {
                bandProbeAt = capturedAt
                usedFallback = true
                lines += autoreleasepool {
                    (try? GameFrameRecognition.cardTitleBandLines(image: image, catalog: catalog,
                        recognitionLanguages: recognitionLanguages, slots: MayhemPicker.rescueSlots(read, laneCount: laneCount),
                        laneCount: laneCount)) ?? []
                }
                try Task.checkCancellation()
                read = AugmentRecognition.read(lines: lines, index: titleIndex)
                anvil = MayhemPicker.anvil(in: lines)
                laneCount = MayhemPicker.columns(read.cards, lines: lines, minimum: laneCount)
                if !anvil.visible && (active || read.hasChoiceEvidence) && read.cards.count < laneCount &&
                    (capturedAt.timeIntervalSince(fallbackAt) >= 0.6 || !wasChoiceVisible) {
                    fallbackAt = capturedAt
                    let slots = MayhemPicker.rescueSlots(read, laneCount: laneCount)
                    lines += autoreleasepool {
                        (try? GameFrameRecognition.cardTitleLines(image: image, catalog: catalog,
                            recognitionLanguages: recognitionLanguages, laneCount: laneCount, slots: slots)) ?? []
                    }
                    try Task.checkCancellation()
                    read = AugmentRecognition.read(lines: lines, index: titleIndex)
                    anvil = MayhemPicker.anvil(in: lines)
                    laneCount = MayhemPicker.columns(read.cards, lines: lines, minimum: laneCount)
                }
            }
        }
        if !probedAnvil && anvil.visible {
            let detail = autoreleasepool {
                (try? GameFrameRecognition.statAnvilColumnLines(image: image,
                    recognitionLanguages: recognitionLanguages, extraWords: MayhemPicker.anvilVocabulary)) ?? []
            }
            anvil = MayhemPicker.anvil(accurate: detail, fallback: lines)
            usedFallback = true
        }
        let ocrMs = (CFAbsoluteTimeGetCurrent() - ocrStart) * 1000
        let cards = anvil.visible ? [] : read.cards
        let choiceVisible = !anvil.visible && read.hasChoiceEvidence
        if !choiceVisible { laneCount = matchLaneCount }
        let exact = read.isExactTriple && cards.count == laneCount
        let pickerPointer = !anvil.visible && (choiceVisible || wasChoiceVisible) ?
            pointer?.forPicker(after: lastChoicePointer) : nil
        lastChoicePointer = choiceVisible ? pickerPointer : nil
        lastChoiceVisible = choiceVisible
        lastAnvilVisible = anvil.visible
        lastLaneCount = laneCount
        let aspect = Double(image.width) / Double(image.height)
        let savedAspect = UserDefaults.standard.double(forKey: "skillPlusAspect.v1")
        let saved = UserDefaults.standard.data(forKey: "skillPlusAnchors.v1").flatMap { try? JSONDecoder().decode([String: HintAnchor].self, from: $0) }
        let calibrated = savedAspect > 0 && abs(aspect / savedAspect - 1) < 0.03 &&
            ["Q", "W", "E", "R"].allSatisfy { key in saved?[key].map { (0...1).contains($0.x) && (0...1).contains($0.y) } == true }
        let shouldProbeSkills = scanSkills && !choiceVisible && !calibrated && Date().timeIntervalSince(skillProbeAt) >= 1.5
        if shouldProbeSkills { skillProbeAt = Date() }
        let hud = shouldProbeSkills ? autoreleasepool {
            (try? GameFrameRecognition.skillLines(image: image)) ?? []
        } : []
        let anchors = SkillHUDRecognition.anchors(lines: hud, imageAspect: aspect)
        let heldPanel: MayhemHeldPanelObservation?
        if let heldEpoch, !choiceVisible, cards.isEmpty, !anvil.visible {
            heldPanel = await heldDetector.scan(image: image, icons: heldAugmentIcons,
                names: Dictionary(catalog.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                epoch: heldEpoch, choiceVisible: choiceVisible, skillLines: hud, cursor: pointer?.point, capturedAt: capturedAt)
        } else { heldPanel = nil }
        // A failed optional probe must never discard a completed offer scan.
        var legacyPositions: PlayerUIAnchorRecognition.Positions?
        var scoreboardAugments = [String: [Int]]()
        var diagnostics = MayhemScoreboardAugmentDetector.Diagnostics()
        var scoreboardMs: Double?
        var relicScan: HealthRelicScan?
        let canReadTab = scanScoreboard && !choiceVisible && !anvil.visible && cards.isEmpty
        if heldEpoch != nil && !canReadTab {
            tabBurst = TabBurst()
            scoreboardDetector = MayhemScoreboardAugmentDetector()
        }
        let elapsed = capturedAt.timeIntervalSince(relicProbeAt)
        let tableEvidence = heldEpoch != nil && (canReadTab || visionRequest != nil) &&
            MayhemScoreboardAugmentDetector.isLikelyScoreboard(lines: lines, roster: scoreboardRoster)
        let likelyTable = canReadTab && elapsed >= 0.4 && tableEvidence
        if Self.shouldProbeScoreboard(enabled: scanScoreboard, choiceVisible: choiceVisible,
                                      anvilVisible: anvil.visible, hasCards: !cards.isEmpty,
                                      elapsed: elapsed, expedited: heldEpoch != nil && tabBurst.expedited(tableSignal: likelyTable)) {
            try Task.checkCancellation()
            relicProbeAt = capturedAt
            let start = CFAbsoluteTimeGetCurrent()
            // The fast offer pass already covers both teams. Avoid a second
            // accurate OCR pass on ordinary empty screens. Periodically retry
            // independently for layouts the fast text pass could not read.
            var tab = [RecognizedLine]()
            if heldEpoch == nil || likelyTable || capturedAt.timeIntervalSince(lastTableOCR) >= 2.5 {
                lastTableOCR = capturedAt
                tab = autoreleasepool {
                    (try? GameFrameRecognition.scoreboardLines(image: image,
                        recognitionLanguages: scoreboardRoster?.recognitionLanguages ?? recognitionLanguages,
                        scanRelicTimers: scanRelicTimers, centered: heldEpoch != nil)) ?? []
                }
                if heldEpoch != nil, let scoreboardRoster {
                    tab = scoreboardRoster.evidence(primary: tab, supplemental: lines)
                }
            }
            if heldEpoch == nil { legacyPositions = .init(tab) }
            let scan = heldEpoch == nil ? HealthRelicRecognition.scan(lines: tab) :
                MayhemScoreboardAugmentDetector.tabScan(lines: tab, roster: scoreboardRoster)
            if heldEpoch != nil, scan.scoreboardVisible { lastTableOCR = .distantPast }
            relicScan = scan
            if let heldEpoch, let scoreboardRoster {
                let templates = scan.scoreboardVisible ? await heldDetector.sharedTemplates() : []
                scoreboardAugments = autoreleasepool {
                    scoreboardDetector.scan(image: image, lines: tab, relicScan: scan,
                        roster: scoreboardRoster, templates: templates, epoch: heldEpoch, capturedAt: capturedAt)
                }
                diagnostics = scoreboardDetector.diagnostics
                tabBurst.observe(visible: scan.scoreboardVisible, phase: diagnostics.phase, tableSignal: likelyTable)
            }
            scoreboardMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        }
        if !choiceVisible && Date().timeIntervalSince(minimapProbeAt) >= 2 {
            minimapProbeAt = Date()
            cachedMinimapFrame = autoreleasepool {
                MinimapFrameRecognition.normalizedFrame(image: image)
            }
        }
        let squadVision: MayhemVisionReading?
        if let visionRequest, heldEpoch != nil, scanEpoch == heldEpoch {
            try Task.checkCancellation()
            if squadWindow != window.windowID {
                squadDetector = .init()
                squadWindow = window.windowID
            }
            let obstructed = choiceVisible || wasChoiceVisible || anvil.visible || !cards.isEmpty ||
                tableEvidence || tabBurst.visible || relicScan?.scoreboardVisible == true
            squadVision = autoreleasepool {
                squadDetector.scan(image, at: capturedAt, request: visionRequest, obstructed: obstructed,
                                   shopVisible: MayhemSquadVision.hasShop(lines))
            }
        } else {
            invalidateSquadVision()
            squadVision = nil
        }
        let relicSummary = relicScan.map { " · 计分板 \($0.scoreboardVisible ? "已读取" : "未展开") · 血包 \($0.readings.count)" } ?? ""
        let summary = "\(usedFallback ? "兼容扫描" : "标题快速扫描") · 卡片 \(cards.count)/\(laneCount) · \(exact ? "本帧确认" : "等待确认")\(relicSummary) · \(String(format: "%.2f", Date().timeIntervalSince(started))) 秒"
        return ScannedHints(cards: cards, skillAnchors: anchors, summary: summary, exactTriple: exact,
                            choiceVisible: choiceVisible, exactCardIDs: anvil.visible ? [] : read.exactCardIDs,
                            pointer: pickerPointer?.point, leftMouseDown: pickerPointer?.pressed == true,
                            capturedAt: capturedAt, windowFrame: window.frame, windowLayer: window.windowLayer, relicScan: relicScan,
                            legacyPositions: legacyPositions, scoreboardAugments: scoreboardAugments,
                            scoreboardDiagnostics: diagnostics, scoreboardMs: scoreboardMs,
                            minimapFrame: cachedMinimapFrame, heldPanel: heldPanel, captureMs: captureMs,
                            ocrMs: ocrMs, fallbackUsed: usedFallback, laneCount: laneCount, shards: anvil.shards,
                            anvilVisible: anvil.visible,
                            visibleRarities: MayhemPicker.rarities(cards, in: lines, columns: laneCount),
                            squadVision: squadVision)
    }
}

@MainActor final class AutoRecognition: ObservableObject {
    @Published var championStatus = "等待进入对局…"
    @Published var cardStatus = "自动识别需要屏幕录制权限"
    @Published var hasScreenPermission = false
    @Published var detectedChampion: String?
    @Published var detectedLevel: Int?
    @Published var skillRanks: [String: Int] = [:]
    @Published var ownedItemIDs: [Int] = []
    @Published var cardHints: [RecognizedCard] = []
    @Published var skillAnchors: [String: HintAnchor] = [:]
    @Published var scanSummary = "尚未读取游戏画面"
    private(set) var scoreboardLines = PlayerUIAnchorRecognition.Positions()
    @Published private(set) var scoreboardVisible = false
    @Published private(set) var minimapFrame: CGRect?
    private var capturedFrame: CGRect?
    private var capturedPID: pid_t?
    private var capturedLayer = 0
    var capturedGameSurface: GameSurface? {
        guard Date().timeIntervalSince(frameUpdatedAt) < 2, let frame = capturedFrame,
              let pid = capturedPID, GameWindow.frontmostPID == pid else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return GameSurface(frame: CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height),
                           layer: capturedLayer, foreground: true)
    }
    private(set) var playerUpdatedAt = Date.distantPast
    private(set) var frameUpdatedAt = Date.distantPast
    private weak var guide: GuideStore?
    private weak var objectiveTimers: ObjectiveTimerStore?
    private let live = LiveClient()
    private let scanner = CardScanner()
    private var championTask: Task<Void, Never>?
    private var cardTask: Task<Void, Never>?
    private var stable = StableCards()
    private var mode: String?
    private var revision = 0
    private var wasGameForeground = false
    private var scoreboardUpdatedAt = Date.distantPast
    private var summaryUpdatedAt = Date.distantPast

    var isAramMode: Bool { mode == "ARAM" || mode == "KIWI" }
    var isScoreboardVisible: Bool {
        scoreboardVisible && Date().timeIntervalSince(scoreboardUpdatedAt) < 1.5
    }

    var recommendedSkill: String? {
        guard let guide, !guide.loading, detectedChampion == guide.championKey,
              Date().timeIntervalSince(playerUpdatedAt) < 2.5,
              let level = detectedLevel, let skills = guide.skills else { return nil }
        return SkillRecommendation.next(level: level, ranks: skillRanks, order: skills.order,
                                        priority: skills.priority, standardRanks: !MayhemChampionTraits[guide.championKey].has(.nonstandardRanks))
    }
    var skillStatus: String {
        guard let level = detectedLevel else { return "等待技能等级数据" }
        guard ["Q", "W", "E", "R"].allSatisfy({ skillRanks[$0] != nil }) else { return "接口未提供完整技能等级" }
        let spent = ["Q", "W", "E", "R"].reduce(0) { $0 + (skillRanks[$1] ?? 0) }
        guard spent < level else { return "当前技能点已用完 · 不显示加点提示" }
        return "还有 \(level - spent) 点可加 · \(recommendedSkill.map { "推荐 " + $0 } ?? "暂无可用攻略建议")"
    }
    func start(guide: GuideStore, objectiveTimers: ObjectiveTimerStore) {
        self.guide = guide
        self.objectiveTimers = objectiveTimers
        championTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let result = try await self.live.champion()
                    guard !Task.isCancelled else { return }
                    if self.detectedChampion != result.key { self.resetCards() }
                    self.mode = result.mode
                    if self.detectedChampion != result.key { self.detectedChampion = result.key }
                    if self.detectedLevel != result.level { self.detectedLevel = result.level }
                    if self.skillRanks != result.ranks { self.skillRanks = result.ranks }
                    if self.ownedItemIDs != result.itemIDs { self.ownedItemIDs = result.itemIDs }
                    self.playerUpdatedAt = Date()
                    let nextStatus = "已识别 \(result.key) · 等级 \(result.level) · \(result.mode)"
                    if self.championStatus != nextStatus { self.championStatus = nextStatus }
                    let championChanged = guide.championKey != result.key
                    let detectedGuideMode = GuideMode.from(liveMode: result.mode)
                    let modeChanged = detectedGuideMode.map { guide.mode != $0 } ?? false
                    if championChanged {
                        self.resetCards()
                        guide.championKey = result.key
                    }
                    if let detectedGuideMode, modeChanged {
                        self.resetCards()
                        guide.mode = detectedGuideMode
                    } else if championChanged {
                        guide.load()
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    self.detectedChampion = nil; self.detectedLevel = nil; self.mode = nil
                    self.skillRanks = [:]; self.playerUpdatedAt = .distantPast
                    self.ownedItemIDs = []
                    self.championStatus = "等待对局；当前没有可用的本地对局数据。"
                    self.resetCards()
                }
                do { try await Task.sleep(nanoseconds: 600_000_000) } catch { return }
            }
        }
        cardTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.scanIfReady()
                let gameIsForeground = GameWindow.frontmostPID != nil
                let augmentMode = self.mode == "KIWI" || self.mode == "ARAM" || self.mode == "CHERRY"
                let delay: UInt64 = !gameIsForeground ? 750_000_000 : (augmentMode ? 350_000_000 : 650_000_000)
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
        }
    }
    func resetCards() {
        revision += 1; stable = StableCards(); guide?.recognized = []
        if !cardHints.isEmpty { cardHints = [] }
        if !skillAnchors.isEmpty { skillAnchors = [:] }
        frameUpdatedAt = .distantPast
        scoreboardLines = .init()
        if scoreboardVisible { scoreboardVisible = false }
        scoreboardUpdatedAt = .distantPast
    }
    func pauseForApplicationChange() {
        let foreground = GameWindow.frontmostPID != nil
        if wasGameForeground && !foreground { resetCards() }
        wasGameForeground = foreground
    }
    func requestPermission() {
        hasScreenPermission = CGRequestScreenCaptureAccess()
        cardStatus = hasScreenPermission ? "权限已开启，请切回 LoL" : "请在系统设置的「屏幕与系统音频录制」中开启 Aegis，必要时重启应用。"
    }
    func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
    }
    private func scanIfReady() async {
        guard let guide else { return }
        hasScreenPermission = CGPreflightScreenCaptureAccess()
        guard #available(macOS 14.0, *) else { cardStatus = "画面识别需要 macOS 14 或更新版本"; resetCards(); return }
        guard hasScreenPermission else { cardStatus = "等待屏幕录制授权 · 只识别 LoL 窗口，不保存或上传画面"; resetCards(); return }
        guard let pid = GameWindow.frontmostPID else { cardStatus = "当前在游戏外，已暂停；下方保留最近一次游戏内检测结果"; resetCards(); return }
        // HUD localization is independent of mode, hero lookup and augment downloads.
        // Practice Tool can use the same skill guidance to test placement.
        let scanCards = (mode == "KIWI" || mode == "ARAM" || mode == "CHERRY") &&
            detectedChampion == guide.championKey && !guide.loading && !guide.augments.isEmpty
        let catalog = scanCards ? guide.augments : []
        let isAram = mode == "KIWI" || mode == "ARAM"
        let key = guide.championKey, version = revision, catalogDate = guide.fetchedAt
        do {
            let result = try await scanner.scan(pid: pid, catalog: catalog,
                                                recognitionLanguages: LanguageSettings.shared.gameLanguage.visionLanguages,
                                                scanSkills: recommendedSkill != nil,
                                                scanScoreboard: true,
                                                scanRelicTimers: isAram)
            guard !Task.isCancelled, revision == version, GameWindow.frontmostPID == pid else { return }
            let validCards = scanCards && !guide.loading && guide.fetchedAt == catalogDate && guide.championKey == key
            let confirmed = stable.observe(validCards ? result.cards : [],
                                            choiceVisible: validCards && result.choiceVisible,
                                            exactTriple: validCards && result.exactTriple)
            let confirmedIDs = confirmed.map(\.id)
            if guide.recognized != confirmedIDs { guide.recognized = confirmedIDs }
            if cardHints != confirmed { cardHints = confirmed }
            if skillAnchors != result.skillAnchors { skillAnchors = result.skillAnchors }
            if minimapFrame != result.minimapFrame { minimapFrame = result.minimapFrame }
            capturedFrame = result.windowFrame; capturedLayer = result.windowLayer; capturedPID = pid
            frameUpdatedAt = Date()
            if let relicScan = result.relicScan {
                scoreboardLines = result.legacyPositions ?? .init()
                if scoreboardVisible != relicScan.scoreboardVisible { scoreboardVisible = relicScan.scoreboardVisible }
                scoreboardUpdatedAt = Date()
                if isAram { objectiveTimers?.observeHealthRelicScan(relicScan) }
            }
            if Date().timeIntervalSince(summaryUpdatedAt) >= 1 {
                summaryUpdatedAt = Date()
                scanSummary = "\(Date().formatted(date: .omitted, time: .standard)) · " + result.summary
            }
            let nextCardStatus = !validCards ? "技能栏识别中；海克斯评级等待模式和攻略数据" : (confirmed.isEmpty ? "尚未确认海克斯卡片" : "已识别 \(confirmed.count) 张卡片，显示对应评级")
            if cardStatus != nextCardStatus { cardStatus = nextCardStatus }
        } catch {
            guard !Task.isCancelled, revision == version else { return }
            resetCards()
            cardStatus = "无法读取 LoL 画面，请检查屏幕录制权限。"
            scanSummary = "画面读取失败：\((error as NSError).domain) / \((error as NSError).code)"
        }
    }
    func stop() { championTask?.cancel(); cardTask?.cancel(); resetCards() }
}
