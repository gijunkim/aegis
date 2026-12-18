"""Fast offline guardrails for the active SwiftPM sources. Run with unittest discovery."""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "App"
OVERLAY = Path("RiftOverlay")
LIVE = Path("MayhemLiveCore")
DOMAIN = Path("MayhemDomainCore")
ITEMS = LIVE / "MayhemItemTaxonomy.swift"
AUGMENTS = LIVE / "MayhemAugmentSemantics.swift"
CHAMPIONS = LIVE / "MayhemChampionTraits.swift"
PURE = {LIVE, DOMAIN}
LOCALIZATION = {OVERLAY / name for name in ("Localization.swift", "LocalizationSupplemental.swift")}
OFFSCREEN = {OVERLAY / name for name in (
    "MayhemSnapshot.swift", "MayhemStatAnvilPreview.swift", "MayhemPreviewRenderer.swift"
)}
DEMOS = OFFSCREEN | {
    OVERLAY / "MayhemBuildPreview.swift", OVERLAY / "MayhemLiveStore+Preview.swift",
    DOMAIN / "MayhemReviewPreview.swift",
}

# Fixed requirements remain protected even if a registry entry is deleted.
TRACKED_ITEMS = {3033, 3036, 3165, 3075, 3084, 3087, 3089, 6695, 3153, 3156,
                 3143, 3065, 2502, 6617, 3078, 4645}
TRACKED_AUGMENTS = {1205, 1206, 1129, 3051, 3049, 1029, 1054, 1225, 1353, 1041, 1134}
TRACKED_NAMES = {"adapt", "escapade", "marksmage", "armoredimpact", "drawyoursword",
                 "dualwield", "etherealweapon", "bluebarrier", "masterofduality", "sapmagic"}
TRACKED_CHAMPIONS = {"kayle", "volibear", "sona", "nilah", "viego", "swain", "zilean",
                     "ambessa", "xinzhao", "trundle", "pyke", "malphite", "jinx"}
FORBIDDEN = {"AppKit", "SwiftUI", "ScreenCaptureKit", "Vision", "CoreGraphics", "WebKit",
             "AVFoundation", "Carbon", "Combine", "Aegis", "MayhemSubscriptionAI"}

# No build, network or user data required. Strip comments without treating URLs as comments.
TOKENS = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*[\s\S]*?\*/')
QUOTED = re.compile(r'"([^"\\\n]*)"')
NUMBER = re.compile(r'\b(?:0x[\da-f_]+|0o[0-7_]+|0b[01_]+|\d[\d_]*)\b', re.I)
IMPORT = re.compile(r'\bimport\s+(?:(?:class|struct|func|typealias|enum|var|let|protocol|actor)\s+)?(\w+)')
TARGET = re.compile(r'\.(?:executableTarget|target)\s*\(\s*name:\s*"(\w+)"(.*?)'
                    r'(?=\n\s*\.(?:executableTarget|target|testTarget)\s*\(|\n\s*\]\s*\n\))', re.S)


def uncomment(source):
    return TOKENS.sub(lambda match: match[0] if match[0].startswith('"')
                      else ' ' + '\n' * match[0].count('\n'), source)


def normalized(name):
    return ''.join(c for c in name.casefold() if c.isalnum())


def list_argument(target, key):
    arg = re.search(r'\b' + key + r':\s*\[(.*?)\]', target, re.S)
    return set(QUOTED.findall(arg[1])) if arg else set()


def declaration_block(source, name):
    start = re.search(r"\bpublic enum " + name + r"\b", source).start()
    end = source.index("\n}", start)
    return source[start:end]


def registered_ids(source, name):
    block = declaration_block(source, name)
    return [int(value) for value in re.findall(r'\bstatic let \w+\s*=\s*([\d_]+)\b', block)]


def locations(path, source, pattern, check=lambda match: True):
    for match in pattern.finditer(source):
        if check(match):
            line = source.count('\n', 0, match.start()) + 1
            yield f"{path}:{line}  {match[0]}"


def number(match):
    value = match[0].replace('_', '')
    return int(value, 0) if value[:2].lower() in {'0b', '0x', '0o'} else int(value)


def unrelated_number(path, match):
    """Narrow non-ID collisions. Never exempt a whole UI or fixture file."""
    before = match.string[max(0, match.start() - 48):match.start()]
    after = match.string[match.end():match.end() + 32]
    value = number(match)
    if path == OVERLAY / "MayhemSnapshot.swift":
        return ((value == 3065 and before.endswith("gold: ")) or
                (value == 3100 and before.endswith("MayhemItemID.duskAndDawn: (")) or
                (value in {1028, 1030} and before.endswith(".frame(width: ")))
    if path == OVERLAY / "MayhemPreviewRenderer.swift":
        return value == 1180 and before.endswith('render("ingame-tactical", ')
    if path == OVERLAY / "MayhemLiveApp.swift":
        return value == 1060 and before.endswith("width: ") and after.startswith(", height: 800)")
    if path == Path("RiftCore/Recognition.swift"):
        return value == 8010 and after.startswith(': "Conqueror"')
    return path == Path("MayhemCoach/App.swift") and value == 2026 and before.endswith("© ")


class ArchitectureGuards(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        manifest = uncomment((ROOT / "Package.swift").read_text())
        cls.targets = dict(TARGET.findall(manifest))
        overlay = cls.targets["Aegis"]
        if re.search(r'\b(?:exclude|sources)\s*:', overlay):
            raise AssertionError("Active Aegis target must not exclude Swift sources from architecture guards")
        cls.raw = {file.relative_to(APP): file.read_text() for file in sorted(APP.rglob("*.swift"))}
        cls.sources = {path: uncomment(text) for path, text in cls.raw.items()}
        cls.pure = {p: s for p, s in cls.sources.items() if Path(p.parts[0]) in PURE}
        cls.overlay = {p: s for p, s in cls.sources.items() if p.is_relative_to(OVERLAY)}
        cls.item_ids = registered_ids(cls.sources[ITEMS], "MayhemItemID")
        cls.augment_ids = registered_ids(cls.sources[AUGMENTS], "MayhemAugmentID")

    def test_swiftpm_layers(self):
        for target, deps in (("MayhemLiveCore", set()), ("MayhemDomainCore", {"MayhemLiveCore", "RiftCore"})):
            args = self.targets[target]
            self.assertIn(f'path: "App/{target}"', args)
            self.assertEqual(list_argument(args, "dependencies"), deps)
            self.assertNotRegex(args, r'\b(?:exclude|sources)\s*:')
        self.assertIn("MayhemDomainCore", list_argument(self.targets["Aegis"], "dependencies"))
        self.assertNotRegex(self.targets["Aegis"], r'\b(?:exclude|sources)\s*:')
        for engine in ("MayhemAegisRating", "MayhemCompAugmentFit", "MayhemChampSelectAdvisor",
                       "MayhemTactics", "MayhemPivots", "MayhemPersonalHistory", "MayhemReviewEvidence",
                       "MayhemReviewPrivacy", "MayhemPostGame", "MayhemMetaPriors", "MayhemAugmentItemGuide",
                       "MayhemLocalMatchStats", "MayhemPairingGuide", "MayhemMatchReview", "ARAMTierReports"):
            self.assertIn(DOMAIN / (engine + ".swift"), self.pure)
            self.assertNotIn(OVERLAY / (engine + ".swift"), self.overlay)

    def test_domain_imports(self):
        violations = []
        for path, text in self.pure.items():
            code = QUOTED.sub('""', text)
            violations.extend(locations(path, code, IMPORT, lambda m: m[1] in FORBIDDEN))
            violations.extend(locations(path, code, re.compile(r"\b(?:URLSession|NSHostingView|NSPanel)\b")))
        self.assertEqual(violations, [])

    def test_domain_resource_ownership(self):
        resources = {"augment-item-guide.json", "mayhem-meta-priors.json", "mayhem-augment-calibration.json"}
        self.assertIn('.process("Resources")', self.targets["MayhemDomainCore"])
        for name in resources:
            self.assertTrue((APP / DOMAIN / "Resources" / name).is_file(), name)
            self.assertFalse((APP / OVERLAY / "Resources" / name).exists(), name)
        packaging = (ROOT / "script/package_aegis.sh").read_text()
        self.assertIn('DOMAIN_DIR="$BIN_DIR/Aegis_MayhemDomainCore.bundle"', packaging)
        self.assertEqual(set(re.findall(r'"\$DOMAIN_DIR/([\w-]+\.json)"', packaging)), resources)

    def test_no_package_visibility(self):
        self.assertEqual([hit for path, text in self.pure.items()
                          for hit in locations(path, QUOTED.sub('""', text), re.compile(r"\bpackage\b"))], [])

    def check_ids(self, registry, ids, required):
        known = set(ids)
        self.assertEqual(len(known), len(ids), f"Alias in {registry}")
        self.assertFalse(required - known, f"Missing IDs in {registry}: {sorted(required - known)}")
        violations = []
        for path, text in self.sources.items():
            # The wire namespaces overlap (e.g. Trinity Force and The Boom and the Bass).
            # Only an ID declaration in the other enum may reuse a value from both.
            for file, name in ((ITEMS, "MayhemItemID"), (AUGMENTS, "MayhemAugmentID")):
                if path == file:
                    block = declaration_block(text, name)
                    declarations = re.sub(r"(?m)^\s*public static let \w+ = [\d_]+[ \t]*$",
                                          lambda m: '\n' * m[0].count('\n'), block)
                    text = text.replace(block, declarations, 1)
            violations.extend(locations(path, text, NUMBER, lambda m: number(m) in known and
                                        not unrelated_number(path, m)))
        self.assertEqual(violations, [], f"Use {registry} for IDs\n" + '\n'.join(violations))

    def test_numeric_namespaces(self):
        # These are known collisions between independent item and augment catalogs.
        # Any new overlap requires evidence that both platform IDs really exist.
        self.assertEqual(set(self.item_ids) & set(self.augment_ids),
                         {1001, 1027, 1028, 1057, 1058, 3004, 3078, 3118, 3123})

    def test_item_registry(self):
        self.check_ids(ITEMS, self.item_ids, TRACKED_ITEMS)
        # Moving numbers to named IDs alone does not centralize a role set.
        group = re.compile(r'\[\s*MayhemItemID\.\w+\s*,\s*MayhemItemID\.\w+')
        self.assertEqual([hit for path, text in self.sources.items() if path not in DEMOS | {ITEMS, AUGMENTS}
                          for hit in locations(path, text, group)], [])

    def test_augment_registry(self):
        self.check_ids(AUGMENTS, self.augment_ids, TRACKED_AUGMENTS)
        effects = declaration_block(self.sources[AUGMENTS], "MayhemAugmentEffect")
        names = {normalized(name) for name in QUOTED.findall(effects)}
        self.assertFalse(TRACKED_NAMES - names)
        violations = []
        for path, text in self.sources.items():
            if path == AUGMENTS:
                continue
            if path == Path("RiftCore/Recognition.swift"):
                text = text.replace('8369: "First Strike"', '')  # Rune, separate ID space.
            if path == DOMAIN / "MayhemReviewPreview.swift":
                text = text.replace('"Light ’Em Up!"', '')  # Typographic preview label.
            violations.extend(locations(path, text, QUOTED, lambda m: normalized(m[1]) in names))
        self.assertEqual(violations, [])

    def test_one_augment_identity_lookup(self):
        registry = self.sources[AUGMENTS]
        ids = set(re.findall(r'static let (\w+) =', declaration_block(registry, "MayhemAugmentID")))
        names = set(re.findall(r'case (\w+) =', declaration_block(registry, "MayhemAugmentEffect")))
        mapping = re.findall(r'\bID\.(\w+): \.(\w+)\b', registry)
        self.assertCountEqual(mapping, [(name, name) for name in ids & names])
        bypass = re.compile(r'(?:==|!=)\s*MayhemAugmentEffect\.\w+\.rawValue'
                            r'|MayhemAugmentEffect\.\w+\.rawValue\s*(?:==|!=)'
                            r'|MayhemAugmentEffect\s*\(\s*rawValue:')
        self.assertEqual([hit for path, text in self.sources.items() if path != AUGMENTS
                          for hit in locations(path, text, bypass)], [])

    def test_champion_traits(self):
        fixture = ROOT / "Tests/MayhemAppTests/Fixtures/roster-shop-16.23.json"
        keys = set(json.loads(fixture.read_text())["champions"]) | TRACKED_CHAMPIONS
        violations = []
        for path, text in self.sources.items():
            if path == CHAMPIONS or path in LOCALIZATION or path in DEMOS:
                continue
            # These two wire decoders translate form IDs, independent of gameplay traits.
            if path == Path("RiftCore/Recognition.swift"):
                text = re.sub(r'"[a-z]+": "(?:wukong|gnar|elise|nidalee|shyvana|jayce|kayn|kled|quinn)"', '', text)
            if path == LIVE / "MayhemCatalogDecoder.swift":
                text = text.replace('"monkeyking" ? "wukong"', '')
            violations.extend(locations(path, text, QUOTED, lambda m: normalized(m[1]) in keys))
        self.assertEqual(violations, [])

    def test_file_size(self):
        oversized = {str(path): len(text.splitlines()) for path, text in self.raw.items()
                     if path not in LOCALIZATION and len(text.splitlines()) > 950}
        self.assertEqual(oversized, {})

    def require_code(self, filename, *snippets):
        source = self.overlay[OVERLAY / (filename + ".swift")]
        compact = re.sub(r'\s+', '', source)
        for snippet in snippets:
            self.assertTrue(re.sub(r'\s+', '', snippet) in compact, f"{filename} lost {snippet}")

    def test_capture_and_poll_cadence(self):
        cadence = self.overlay[OVERLAY / "MayhemCadence.swift"]

        def constant(name):
            match = re.search(rf'\blet\s+{name}(?::\s*\w+)?\s*=\s*([\d_]+)\s*$', cadence, re.M)
            self.assertIsNotNone(match, name)
            return int(match[1])

        self.assertEqual(constant("idleCaptureMilliseconds"), 900)
        self.assertEqual(constant("pickerCaptureMilliseconds"), 200)
        self.assertEqual(constant("livePollNanoseconds"), 750_000_000)
        self.assertGreaterEqual(constant("backgroundPollNanoseconds"), 750_000_000)
        self.require_code("MayhemCadence",
                          ".milliseconds(pickerVisible ? pickerCaptureMilliseconds : idleCaptureMilliseconds)",
                          "idleCaptureNanoseconds = UInt64(idleCaptureMilliseconds) * 1_000_000",
                          "overlayInterval = TimeInterval(livePollNanoseconds) / 1_000_000_000")
        self.require_code("MayhemCaptureCoordinator",
                          "Task.sleep(for: MayhemCadence.captureDelay(pickerVisible: store.pickerVisible))",
                          "Task.sleep(nanoseconds: MayhemCadence.idleCaptureNanoseconds)")
        self.require_code("MayhemGamePoller",
                          "interval = MayhemCadence.backgroundPollNanoseconds",
                          "interval = MayhemCadence.livePollNanoseconds",
                          "Task.sleep(nanoseconds: interval)")
        self.require_code("MayhemLiveApp",
                          "Timer.scheduledTimer(withTimeInterval: MayhemCadence.overlayInterval, repeats: true)")

    def test_frame_processing_releases_temporary_buffers(self):
        self.require_code("AutoRecognition",
                          "SCScreenshotManager.captureImage(",
                          "autoreleasepool { try GameFrameRecognition.fastCardTitleLines(",
                          "scoreboardAugments = autoreleasepool {",
                          "squadVision = autoreleasepool {")
        self.require_code("MayhemHeldAugmentDetector", "return autoreleasepool {")

    def test_floating_hud_has_no_animation_clock_or_blur(self):
        self.assertIn(OVERLAY / "MayhemTacticalHUD.swift", self.overlay)
        violations = []
        for path, text in self.overlay.items():
            violations.extend(locations(path, text, re.compile(r'\bTimelineView\b')))
            if path not in OFFSCREEN:
                violations.extend(locations(path, text, re.compile(r'\.\s*shadow\s*\(')))
        self.assertEqual(violations, [])

    def test_overlay_reuses_hosts_and_only_reorders_on_change(self):
        self.require_code("MayhemOverlayWindowController",
                          "if let host = contentView as? MayhemPlanHostingView<Content> { host.rootView = root }",
                          "if buildPanel == nil || modeChanged || lastScale != scale || lastBuildSize != size {"
                          " window.updatePlan(CompactAdvice(",
                          "if badgeKeys[card.id] != renderKey { badge.contentView = NSHostingView(",
                          "if shardKeys[lane] != key { panel.contentView = NSHostingView(",
                          "let frameChanged = frame != aligned", "let levelChanged = level != targetLevel",
                          "if !isVisible || levelChanged || frameChanged { orderFrontRegardless() }")
        controller = self.overlay[OVERLAY / "MayhemOverlayWindowController.swift"]
        self.assertEqual(len(re.findall(r'\bMayhemPlanHostingView\s*\(', controller)), 1)
        self.assertEqual(len(re.findall(r'\bNSHostingView\s*\(', controller)), 2)
        self.assertEqual(sum(len(re.findall(r'\borderFrontRegardless\s*\(', s)) for s in self.overlay.values()), 1)

    def test_click_through_and_global_observers(self):
        self.require_code("MayhemOverlayWindowController",
                          "let interactive = store.canClickBuildPanel",
                          "let clickThrough = !interactive",
                          "window.ignoresMouseEvents = clickThrough")
        self.require_code("MayhemLiveStore+Lifecycle",
                          "NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]",
                          "NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: cycle)",
                          '== [.command, .option], event.charactersIgnoringModifiers?.lowercased() == "b"')

    def test_astra_sidebar_has_only_two_switches(self):
        sidebar = self.overlay[OVERLAY / "MayhemMainWindowView.swift"]
        controls = sidebar.split("var coachControls:", 1)[1].split("var reviewGuide:", 1)[0]
        bindings = re.findall(r'sidebarSwitch\([^$]*?\$store\.(\w+)', controls)
        self.assertEqual(bindings, ["liveCoachEnabled", "automaticDebrief"])
        self.assertEqual(len(re.findall(r'\b(?:Toggle|sidebarSwitch)\s*\(', controls)), 2)


if __name__ == "__main__":
    unittest.main()
