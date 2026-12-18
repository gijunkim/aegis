<p align="center">
  <img src="docs/assets/aegis-icon.png" alt="Aegis logo" width="120" height="120">
</p>

<h1 align="center">Aegis</h1>

<p align="center">
  <strong>Native macOS companion overlay &amp; tactical decision engine for League of Legends · ARAM: Mayhem</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-0C0C12?style=flat-square&amp;logo=apple&amp;logoColor=F6F4F1" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.9%2B-0C0C12?style=flat-square&amp;logo=swift&amp;logoColor=D9AD74" alt="Swift 5.9+">
  <img src="https://img.shields.io/badge/release-v2.8.1-D9AD74?style=flat-square&amp;labelColor=0C0C12" alt="Version 2.8.1">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-0C0C12?style=flat-square" alt="MIT License"></a>
</p>

<br>

<p align="center">
  <img src="docs/assets/ingame-hud.png" alt="Aegis in-game tactical HUD, Fight Clock, and augment recommendation overlay" width="900">
</p>

<p align="center">
  <em>In-Game Tactical HUD — live build rail, Fight Clock, threat portraits, and situational Aegis augment ratings with core item synergies.</em>
</p>

---

## Why Aegis

Aegis is a lightweight, native Swift/AppKit overlay built specifically for **ARAM: Mayhem**. Its on-device engine scores augments, plans adaptive item paths, models Stat Anvil gains, and tracks live teamfight windows in **under 10 ms** — with **0% idle CPU** when League is closed and zero bloatware.

- **Situational Augment Intelligence (`OP`–`D`):** Evaluates offered augments (including 4-card Maestro hands) using your champion kit, live owned items, inferred or declared build intent, confirmed held-augment synergies, allied frontline redundancy, enemy damage/healing profiles, and stacking time left.
- **Adaptive Build Rail & Pivot Cost:** Tracks your next core purchase, affordable death-shop components, Grievous Wounds & penetration pivots, and the exact gold cost / stranded component tradeoff when an augment shifts your build path.
- **Live Fight Clock & Target Priority:** Projects alive counts across upcoming respawn and cannon-wave windows (`GO · ULTS UP`, `HOLD GATE`, `BUY NOW`, `BACK · TEAM LOW`) alongside `FOCUS` / `WATCH` / `PEEL` threat portraits.
- **Zero-Lag Native Rendering:** Event-driven watchers, `autoreleasepool`-bounded ScreenCaptureKit scans, click-through HUD panels (`ignoresMouseEvents` while alive), no `TimelineView`, and no live blur/shadow passes.

---

## Product Tour

### Champ Select Pick Advisor & Build Plans

Automatically docks beside the League Client in ARAM: Mayhem Champ Select, ranking every bench swap against your team's damage split, frontline, and waveclear (`Lose AD`, `Lose sustained DPS`, `Lose waveclear`). Declare a build plan (`Auto`, `On-Hit`, `Crit`, `Tank`, `AP Burst`, etc.) in lobby or anytime in-game with **`⌥⌘B`** to preview your **`CORE`** items and **`HUNT`** augments.

<p align="center">
  <img src="docs/assets/champ-select.png" alt="Aegis Champ Select advisor docked beside the ARAM Mayhem lobby" width="900">
</p>

### Stat Anvil Marginal Math

When a Stat Anvil choice appears, Aegis models the real marginal combat gain (`+DPS%` or `+EHP%`) against the enemy team's current armor/MR, flagging conversion scalings (`ADAPt`, `escAPADe`) and over-capped stats so you never waste a shard.

<p align="center">
  <img src="docs/assets/stat-anvils.png" alt="Aegis Stat Anvil marginal math overlay" width="900">
</p>

### On-Device Match Review & Optional Astra AI Coach

Review your games right inside Aegis: every replay-matched match audits your augment picks, reroll EV, death-shop gold discipline, incoming damage split, and anti-heal coverage. Optionally connect your own ChatGPT account (**Sign in with ChatGPT** — no API key needed) to unlock **Death-screen tips** and **Post-game Astra debriefs** while keeping all augment and build decisions 100% local and instant.

<p align="center">
  <img src="docs/assets/match-review.png" alt="Aegis Match Review debrief, audit, and trends" width="900">
</p>

---

## Quick Start

### Requirements

- **macOS 14 Sonoma or later** (Apple Silicon or Intel)
- **Xcode Command Line Tools** (`xcode-select --install`) or Xcode with Swift 5.9+
- **League of Legends for macOS** (English game client recommended for augment OCR)

### Build & Install

```bash
git clone https://github.com/gijunkim/aegis.git
cd aegis
make install
```

`make install` builds a release binary, packages and ad-hoc signs **`/Applications/Aegis.app`**, and writes a release zip to `./dist/`.

### Try Without Launching League

Explore every overlay, Champ Select plan, Stat Anvil card, and sample Match Review immediately:

```bash
make preview
```

### First-Launch Setup

1. Open **`/Applications/Aegis.app`** (if macOS blocks an ad-hoc build on first launch, go to **System Settings → Privacy & Security → Open Anyway**).
2. Click the **Aegis** shield icon in the macOS menu bar and grant **Screen Recording** permission when prompted, then restart Aegis if macOS requests it.
3. *(Optional)* Grant **Input Monitoring** if you want to cycle build plans anytime with **`⌥⌘B`** (Aegis only observes the shortcut and never sends game input).
4. *(Optional)* Click **Continue with ChatGPT** in the sidebar to enable Death-screen tips and Post-game Astra debriefs. The full local engine works without signing in.
5. Queue into **ARAM: Mayhem** — Aegis automatically activates in Champ Select and in-game, and stays completely idle (`0% CPU`) in all other modes or when League is closed.

---

## Privacy & Boundaries

| Capability | How Aegis Handles It |
|---|---|
| **Screen Recording** | Reads augment cards, held-augment icons, scoreboard icons, and team HP bars locally in memory. Frames are never saved or uploaded. |
| **League Client & Live API** | Read-only local loopback HTTPS pinned to Riot's bundled root CA (`riotgames.pem`). Never injects, modifies game files, clicks, buys, casts, or edits runes/spells. |
| **Match History & Replays** | Reads your local `.rofl` replay headers and private session logs (`0600`) strictly on your Mac. |
| **Optional ChatGPT Coaching** | Uses official OAuth PKCE loopback (`session.json` stored owner-only `0600` in Application Support). Sends only anonymized game mechanics (champions, items, gold, timers) — never screenshots, Riot IDs, or player names. |

---

## Engineering & Testing

Aegis enforces strict architectural separation with automated CI guardrails ([test_architecture_guards.py](script/test_architecture_guards.py)):

- **`App/MayhemLiveCore`** — Pure Foundation primitives, declarative single-source registries (`MayhemItemTaxonomy`, `MayhemAugmentSemantics`, `MayhemChampionTraits`), build planner, reactive policies, and `AegisLocalConfig`.
- **`App/MayhemDomainCore`** — Pure domain scoring, situational augment evaluation, Champ Select advisor, Fight Clock tactics, and Match Review. Zero AppKit, SwiftUI, or capture imports.
- **`App/MayhemSubscriptionAI`** — Optional ChatGPT OAuth client and structured live/debrief codecs.
- **`App/RiftCore`** — Live Client API models, TLS pinning, and OCR/frame recognition primitives.
- **`App/RiftOverlay`** (`Aegis` executable) — Menu-bar app, click-through overlays, ScreenCaptureKit pipeline, and SwiftUI control window.

Run the full test suite (`850+` Swift & Python tests including all `16` architecture guards):

```bash
make test
```

---

<details>
<summary><strong>Advanced: Custom Paths, Signing Identity &amp; Local Overrides</strong></summary>

All personal preferences, credentials, logs, and machine-local build settings stay outside Git:

- **App preferences:** Stored in macOS `UserDefaults` (`local.aegis.app`).
- **Build & packaging overrides:** Copy [config/local.env.example](config/local.env.example) to `config/local.env` (gitignored) to customize `AEGIS_BUNDLE_ID`, `AEGIS_SIGNING_IDENTITY` (e.g. your Apple Developer ID certificate), `AEGIS_INSTALL_DIR`, `INSTALL_TO_APPLICATIONS`, or `AEGIS_OUTPUT_DIR`.
- **Runtime directory overrides:** Copy [config/local-config.example.json](config/local-config.example.json) to `~/Library/Application Support/Aegis/local-config.json` — or set `AEGIS_REPLAYS_DIR`, `AEGIS_LOGS_DIR`, `AEGIS_LCU_LOCKFILE`, `AEGIS_SUBSCRIPTION_DIR`, `AEGIS_DEBRIEFS_DIR`, `AEGIS_CACHE_DIR`, or `AEGIS_PREFERRED_MODEL`.
- **Package without installing:** Run `make package` (or `bash ./script/package_aegis.sh --no-install ./dist`).

</details>

---

## License & Disclaimer

Released under the [MIT License](LICENSE). See [docs/MAYHEM-README.txt](docs/MAYHEM-README.txt) for detailed mechanics, data boundaries, and limitations.

Aegis is an independent companion project and is not endorsed by, affiliated with, or approved by Riot Games. League of Legends and Riot Games are trademarks or registered trademarks of Riot Games, Inc. Riot's third-party application policies restrict tools that make live gameplay decisions; use at your own discretion.
