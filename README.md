# Aegis

Native macOS companion overlay and decision engine for **League of Legends · ARAM: Mayhem**.

Aegis runs a fast local domain engine (`<10 ms`) for situational augment ranking, adaptive item-build planning, champion-select bench advice, fight-clock & wave tactics, Stat Anvil marginal math, and post-game match review—plus optional AI coaching via Sign in with ChatGPT.

See [docs/MAYHEM-README.txt](docs/MAYHEM-README.txt) for full feature behavior, setup notes, and data boundaries.

## Architecture

- **`App/MayhemLiveCore`** — Pure Foundation domain primitives, declarative registries (`MayhemItemTaxonomy`, `MayhemAugmentSemantics`, `MayhemChampionTraits`), build planner, reactive policies, and `AegisLocalConfig`.
- **`App/MayhemDomainCore`** — Pure domain scoring & analysis engines (`MayhemAegisRating`, `MayhemSituationalAugments`, `MayhemChampSelectAdvisor`, `MayhemTactics`, `MayhemPivots`, `MayhemMatchReview`, `MayhemPersonalHistory`). Zero AppKit/SwiftUI/capture imports.
- **`App/MayhemSubscriptionAI`** — Optional ChatGPT subscription OAuth (PKCE loopback) and structured live/debrief codecs.
- **`App/RiftCore`** — Local Live Client API models, TLS certificate pinning, and OCR/frame recognition helpers.
- **`App/RiftOverlay`** (`Aegis` executable) — macOS menu-bar app, click-through floating HUD panels, ScreenCaptureKit frame capture, and SwiftUI control window.
- **`script/test_architecture_guards.py`** — Automated CI guards enforcing single-source registries, pure-domain module boundaries, file-size limits, and frame/polling performance invariants.

## Personal & Machine-Local Settings

All personal preferences, credentials, replays, telemetry logs, and machine-specific build overrides stay **outside Git**:

1. **Runtime preferences** live in macOS `UserDefaults` (`local.aegis.app`).
2. **Runtime directories** default to standard macOS user paths (`~/Library/Application Support/Aegis/...`, `~/Library/Logs/Aegis-v2`, `~/Documents/League of Legends/Replays`, `~/Library/Caches/local.aegis.app/item-icons`) and can be overridden via either:
   - Optional user-local file `~/Library/Application Support/Aegis/local-config.json` (template: [config/local-config.example.json](config/local-config.example.json)), or
   - Process environment variables (`AEGIS_SUBSCRIPTION_DIR`, `AEGIS_MATCH_STATS_DIR`, `AEGIS_TIERS_FILE`, `AEGIS_DEBRIEFS_DIR`, `AEGIS_LOGS_DIR`, `AEGIS_ADDITIONAL_LOGS_DIRS`, `AEGIS_REPLAYS_DIR`, `AEGIS_CACHE_DIR`, `AEGIS_PREFERRED_MODEL`).
3. **Build & packaging overrides** live in gitignored `config/local.env` (template: [config/local.env.example](config/local.env.example)) for `AEGIS_BUNDLE_ID`, `AEGIS_SIGNING_IDENTITY`, `AEGIS_INSTALL_DIR`, `INSTALL_TO_APPLICATIONS`, and `AEGIS_OUTPUT_DIR`.

## Build, Test & Package

Requirements: macOS 14+ (Apple Silicon), Swift 5.9+, Python 3.

```bash
# Build Aegis
./script/swift_coach.sh build --product Aegis -j 4

# Run Swift test suite
./script/swift_coach.sh test -j 4 --disable-xctest --enable-swift-testing

# Run Python unit tests & architecture guards
python3 -m unittest discover -s script -p 'test_*.py'

# Package release archive (set INSTALL_TO_APPLICATIONS=1 to install to /Applications)
bash ./script/package_aegis.sh ./dist

# Launch no-game UI preview
open /Applications/Aegis.app --args --preview
```

## Notice

Aegis is an independent companion project and is not endorsed by or affiliated with Riot Games. Riot's policies restrict third-party tools that make live gameplay decisions; use at your own discretion.
