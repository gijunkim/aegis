# Offline history evaluation

`MayhemHistoryEval` runs the production `MayhemCoachEngine` with caller-selected local records and frozen public catalogs. It does not connect to League, read account credentials, automate gameplay, call an AI model or infer replay events from a final scoreboard. Individual exports belong outside this distributable checkout.

Build and run on this checkout's macOS toolchain:

```sh
script/swift_coach.sh build --product MayhemHistoryEval
.build/debug/MayhemHistoryEval \
  --dataset /private/work/history/matches.json \
  --sources /private/work/history/catalogs/sources.json \
  --json /private/work/history/results.json \
  --markdown /private/work/history/report.md
```

The wrapper's host-toolchain workaround applies to `build`/`test`; invoking the compiled binary avoids an unconfigured `swift run` on affected Command Line Tools installations.

`script/import_rofl_history.py` can import explicitly authorized local ROFL2 plaintext final metadata for an exact account. It reads bounded header/footer data only and strips identities and outcomes from the normalized match dataset. The separate private provenance manifest records selection and format limitations. Local replay files are a selected sample, not complete account history. This tool must never be used to imply that a final inventory list reveals purchase order.

## Compare a saved match with YOUR.GG

For a personal post-game review, select one match from the existing local export and its matching frozen catalog. This command requires `uv` and Google Chrome or Playwright Chromium. Replace the example match ID and paths with values from your export.

```sh
uv run script/review_yourgg_mayhem.py /private/work/history/matches.json \
  --match-id NA1-1234567890 \
  --catalog /private/work/history/catalogs/16.23.1 \
  --region kr --output /private/work/history/yourgg-review.json
```

The script opens the English champion guide in an isolated browser and searches for the player's final held augments by name. It keeps the replay, player identity and roster local. Omit `--region` to use the replay platform's site selector. The selector identifies the YOUR.GG page you visited. Its underlying match pool and date window are unspecified.

Each observed row includes the champion tier, displayed pick count, source link and listed augment partners. Use `heldPartners` to find where a card you actually held appears on another held card's list. The relationship is directional and a missing partner can fall outside the displayed list. A card's pick count gives no sample size for the pair. The output distinguishes unavailable rows from verified results. Use these pairings to choose mechanics to test in the offline planner.

`script/fetch_history_catalogs.py --dataset /private/work/history/matches.json --directory /private/work/history/catalogs` freezes the matching public Data Dragon and CommunityDragon sources. It selects an advertised Data Dragon release in each recorded patch family and requires all six mandatory source files from that same family. Champion kits and own-player exact spell sources are optional enrichments; any missing files are listed in its manifest. Public source content is parsed as data only. Downloads never use a player identifier. Optional frozen guides must be added to `sources.json` with their actual returned patch, capture time and URL; a requested patch parameter is not evidence that the page honors that patch.

The normalized schema is defined in `App/MayhemHistoryEvaluation/HistoryModels.swift`. Each participant uses a match-local `ref`, a champion key or numeric ID, a team, final item IDs and final augment IDs. `observations` must contain only state genuinely observed at their own timestamp. `chronology.kind` is `observed_snapshots` only when those observations exist; otherwise it is `final_only` or `events` (raw events are not silently reconstructed here). An optional `nextPurchase` is reserved for an independently recorded subsequent purchase, never an inventory-slot inference.

The evaluator distinguishes three uses of final-only records:

- **Controlled opening:** recorded champion composition, level 3, zero gold, empty inventories and no augments. It excludes every final item, augment, level, kill and result from planner inputs. Zero gold is a ranking control, not an assertion about starting gold.
- **Final-state description:** recorded final level, inventories and held augments. Owned equipment remains locked. This describes any remaining legal purchase, not a decision that could have been made earlier.
- **Controlled final-augment rebuild:** recorded final augments and opponent final state, but a hypothetical empty own inventory. This probes the planner's direction under the stated mechanics. It is not an affordable build path, an instruction to sell items or a claim that the result would improve.

Historical snapshots require a matching catalog family. A missing/unknown patch can use an explicitly configured `controlledCatalogPatch` only for a clearly labeled current-rules opening; it cannot become a historical replay or a historical final-state analysis. Within-patch hotfix alignment cannot be established from a patch-family archive alone.

A guide captured after the match, or with unknown temporal alignment, is comparison-only for historical snapshots and unguided controls. It never enters their route candidates or champion-affinity inputs. A pre-match guide can be an input prior, but its agreement is then explicitly not independent.

The separately labeled **retrospective guided rebuild** intentionally supplies the later guide's ordered routes and actual sample counts to the same final-augment conditions. This tests normal guide-enabled behavior with real selected augments, while explicitly acknowledging retrospective aggregate information. It is excluded from historical decision counts and independent guide-agreement metrics. Win-rate fields never enter any planner input. Cases without a matching frozen guide retain an explicit unavailable label.

Outputs measure catalog coverage, route availability, production-validator legality, exact set overlap, guide similarity and (only with real chronology) next-purchase agreement. None measures counterfactual match outcome, combat DPS, optimality or win-rate improvement. A clear bad-looking suggestion should be preserved as a model weakness, rather than hidden because the route is legal. The production validator is not an independent game-client legality oracle.

Validation:

```sh
script/swift_coach.sh test --filter HistoryEvaluationTests
python3 -m unittest discover -s script -p 'test_import_rofl_history.py'
```

The Swift tests check final-state nonleakage, future-guide exclusion, mismatched-patch behavior, unresolved source IDs, unsupported modes, contradictory champion IDs and the absence of final enemy state in observed snapshots. Actual static catalogs and real normalized records are execution evidence, not substitutes for these invariants.
