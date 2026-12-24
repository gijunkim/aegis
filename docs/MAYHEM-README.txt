AEGIS 2.8.6 (43) · MAC ARAM MAYHEM COMPANION

The local engine ranks cards, suggests purchases and tracks return windows. Astra is optional. Initial game data and guide updates require an internet connection.

NO-GAME PREVIEW
Open Preview Aegis.command alongside the archive, or run `open /Applications/Aegis.app --args --preview`.
Use the In-Game HUD and Champ Select views to try sample compositions. The separate --snapshot-preview option exports Retina examples with synthetic game state and no sign-in.

BUILD INTENT
Auto reads your finished items and substantial components to recognize a build. Card ratings also consider confirmed augments, team roles, enemy equipment and time left to stack. Choose a plan for your current champion in Champ Select or in the In-Game HUD. A valid plan follows a swap and carries into the matching game only. Try Volibear in Preview.
The floating build panel accepts clicks through 0:55 and while dead. It becomes click-through when you respawn after 0:55. Press ⌥⌘B to cycle plans anytime. Global key monitoring may require macOS Input Monitoring access. Aegis only observes the shortcut and never sends game input.
CORE shows the first three intended purchases for your current pick. HUNT shows eligible early augments to look for. Hover over an icon for its name. Changing your champion or plan recalculates both rows. When artwork is unavailable, rarity-colored symbols stand in for augment icons.
The first three core purchases, card scores, Stat Anvils and optional Astra tips follow your plan. Committed recipes, confirmed conversions, actual purchases and enemy threats still matter. ON PLAN marks a good fit. PIVOT flags an exceptional alternative. A gold suffix shows the extra cost to finish the next core after component credit. A “strands” note flags components left unused by a slightly more expensive switch.
Shared parts keep your next core stable. A clearly stronger option, a different purchase, a new confirmed augment or a plan change can redirect it. In Champ Select, “Lose waveclear” warns when a swap removes the team's last reliable ranged waveclear.

LIVE TACTICS
- Green calls show an opening, amber calls ask you to wait or shop, and red calls warn of danger. The bar drains as a timed opportunity closes. Bright pips are alive, hollow pips are down, and the small timer shows the next return on that side. Open the main window for the reasoning and projected counts.
- Fight Clock audio cues are off by default. Turn them on in Overlay settings for a short sound on a new cut, gate-ready, reset-ready or team-low call. All four cues share a 20-second cooldown. Preview is silent.
- FOCUS marks a high-value opponent. WATCH flags a separate threat. Tanks and enchanters see LOCK or PEEL for divers. Portraits change when the live roster changes. These priorities use builds, levels, observed augments and combat results. They cannot tell whether a target is in range.
- Your health comes from the local game feed. At 40% HP or less with at least 1,100 gold, look for a safe reset unless the team can end on an ace or open Nexus.
- Squad health vision is on by default. Turn it off in Overlay settings to keep only your own HP, alive counts and timers. Aegis remembers your choice. When the four team frames are readable, living teammates appear in HUD order after your own pip. While dead, the filled pips show only living teammates. A green dot means the ultimate-ready marker appeared twice. Preview uses sample readings.
- BACK · TEAM LOW warns of a weakened squad. CLEANUP needs two or more visible low enemy gauges and a healthy team. GO · ULTS UP needs an advantage and at least two ready allies. Enemy health is a group estimate only. It is never tied to a portrait.
- Aegis reuses the card capture to read health bars, including the circular portraits above the minimap. The shop can leave teammates visible. Enemy estimates pause while shopping or dead. The scoreboard and augment picker clear both readings. Incomplete or unfamiliar layouts can leave the clock in counts-only mode. The local squad_vision record contains counts, confidence and scan duration. It contains no images, screen coordinates or player identifiers.
- Fight Clock shows alive counts, projected respawns and the next wave. The clock uses the first live spawn event or estimates from 0:45 when it is missing. An ≈ badge marks estimated timing.
- After a win near their base, let your wave draw pressure. Save a clear for the last minion in the next spawn, then reset if you can. A full cut can delay the next push by about 42 seconds. This assumes a four-second spawn stream and 21 seconds of travel. The clock cannot see positioning or predict an actual tower hit.
- While shopping, check the count when you return. HOLD GATE means the team is outnumbered at respawn or will be within four seconds. Wait for the displayed regroup, then check the exit. Respawns tell you who is alive. Travel time and positions are unknown.
- BUY NOW and HOLD GATE take priority while dead. If your inhibitor falls, clear supers on respawn. When the next core is out of reach, SHOP shows affordable parts in purchase order and their total cost, accounting for owned components and available slots.
- A Wounds component may appear while you shop against heavy healing if the team lacks reliable coverage. Check the cost, the next completed item and who can hit the healer. Thorns need an enemy attack.
- Stat Anvils show the estimated effect of the offered stat on a specified damage or survival channel. Caps, conversions and mixed damage can change the order. The percentages describe the modeled channel only.
- Small champion samples are pulled toward the champion’s baseline. The score also weighs kit interactions, confirmed pairs, owned items and augment timing. A letter grade is a comparative rating, never your personal odds.

SETUP
1. Open Aegis.app on an Apple Silicon Mac running macOS 14 or later.
2. Quit older copies to avoid duplicate in-game panels.
3. Allow Screen Recording for Aegis and restart if macOS requires it. Keep your selected-augment panel visible. Aegis reads English augment names and never opens the panel for you.
4. For optional coaching, choose Continue with ChatGPT. Approve plan access in your browser, then choose a listed model such as gpt-6.3-astra. Aegis remembers your session, model, Death-screen tips and Post-game Astra settings across restarts and updates. No separate API key is needed.
5. Enable Death-screen tips for automatic coaching when you die with at least six seconds to shop. The HUD hides tips when you respawn or open a picker. Automatic tips are at least 45 seconds apart, with at most 12 per match. Ask Astra Now requests one tip independently. A usage limit pauses automatic tips. The local engine always scores augments and plans purchases. Older preferences cannot restart background Astra reviews.
6. Start ARAM Mayhem. The app reads Riot's local Live Client API and only activates for KIWI (Mayhem). It updates both teams, visible inventories, your level and gold. The overlay appears only over the foreground game window.
7. Pick augments normally in League. Aegis checks repeated HUD readings and observes your clicks to help identify picks. Open the scoreboard normally to show ally and enemy augment icons. Aegis never presses Tab. Shared or unreadable icons remain unknown unless supported by exact tooltip text. If a frame is missing or an offered card disappears, the app waits for evidence of a selection. Optional manual corrections are available in settings for troubleshooting.

MATCH REVIEW AND LOCAL COMFORT
- After a restart, Aegis can recover partial picks from one private unfinished session. It requires the same ten champions, catalog and inventory, with both clocks agreeing across a gap of at most 90 seconds. Check recovered picks in Match details. Clear HUD readings replace them.
- New local session headers include the release and build number. The offline audit groups replay results by build and patch. Older sessions without a build number remain untagged.
- Open Match Review for a three-part debrief, the Decisions audit and Trends. Unmatched debriefs are available even before you save a replay. Replay matching requires an unambiguous local lineup. Aegis excludes uncertain comparisons. Blank history cannot establish when you bought an item or spent gold.
- Aegis saves up to 200 compact reviews locally in Application Support/AegisMatchReview. After each game, Post-game Astra is on by default for a connected subscription. Turn it off in the Astra panel for on-device review only. It sends event categories, game minutes and points or gold amounts. Astra selects a moment and emphasis for each topic. Wording and names come from the Mac. A local review remains available if the request fails.
- Local comfort is off by default. Turn it on in Overlay settings to use your saved Mayhem results in Champ Select. After at least two linked replays establish the same player, a record requires two games on the champion and ten on other champions. Close ratings can move by up to 0.25 points per pick. The displayed champion win rate stays unchanged. Watch deaths compares your deaths per ten minutes with your own other games in that role.
- With Local comfort enabled, open Trends under All matched and choose Local replays to include saved games without telemetry in the role and death comparisons. Shopping metrics always require paired observations from matched games.
- The same-champion comparison uses games of at least five minutes on champions with both wins and losses. It needs three champions and ten qualifying games. More balanced records carry more weight. A rating gap, win rate or death correlation alone cannot tell you whether a different choice would have won the game.

WHAT THE ADVISOR DOES
- The local planner fills available slots in recipe order. Stacked consumables occupy one shop slot each, and Poro-Snax use the trinket slot. The overlay shows “Inventory full” when occupied slots block a recommendation.
- For a tank or support building AP, the planner checks completed AP purchases and the champion’s spell scaling. It compares the damage from flat magic penetration with ability haste and defensive boot options. Visible enemy attack-speed, crit and on-hit investments affect the value of Plated Steelcaps.
- Champion guides can list Muramana, the item that Manamune becomes after stacking. The build overlay uses the current patch’s item data to recommend buying Manamune for that slot. If you already own either form, it moves on to the next purchase.
- Each rated card shows its Aegis letter tier. Its rating accounts for champion performance, augment slot and confirmed held pairs. A dash means a rating is unavailable. A clear winner can receive the pick label. Open match details for the reasoning.
- The optional local report uses the site's dated seven-day overall augment grades when every included day matches the game catalog's patch. A site tier from 1 through 5 maps to S through D. The app checks the game augment ID and name. A matching user-pasted grade takes precedence. The installed report count and dates appear under Import ARAM Mayhem tiers….
- A pick count belongs to the individual card on that champion. The source does not give the sample size for a pair. Published partner lists can be identical across champions. The KR site selector does not establish which regions contributed games.
- Champion guide requests contain the champion’s public identifier. The app caches the champion guide in memory for six hours. Use the ✦ menu to open the guide or choose Import ARAM Mayhem tiers… and paste visible tier rows from the site. Set the patch and scope to match the table. Saved rows work across launches. Champion rows take priority over overall rows, and old-patch rows expire from use when the catalog moves on.
- The adaptive panel shows the next item and up to six item icons in purchase order. “Ready” appears when you can afford the next purchase. A check marks equipment you own. Below the icons are the build concept and one short reason for the next item.
- For ADAPt and escAPADe, the planner reads the conversion rate and available stat amplification from the chosen catalog. It projects equipment bonus AD and AP separately from on-hit effects, passive scaling and defenses. Offered augments remain hypothetical until confirmed. These are equipment comparisons, not a prediction of damage dealt or the winner.
- Purist – Caster converts equipment attack speed to haste. With Haste grants movement speed from haste. Eureka grants haste from AP. Recursion adds a fixed amount of haste. Marksmage has an on-attack physical damage term from AP. Shrink Engine uses a stack count only when explicitly observed. Per-item projections keep fixed bonuses separate.
- Selected item upgrades and quests can favor an item named by the patch's effect, including Stormsurge, Zhonya's Hourglass and Heartsteel. Stasis, stacking progress, attack frequency and movement caps affect the combat value. Champion guide sample counts are a limited tie-break in close comparisons.
- When the public patch files resolve them, named Q/W/E/R scaling terms identify how a specific spell uses AP, base AD, bonus AD or total AD. Individual spell ratios do not account for hit rate or how often the spell is used.
- Shows an icon-based top-left build panel with owned equipment, the next purchase and the remaining build, up to six final equipment slots. Later purchases are provisional and update with the match. It preserves owned items, recipe components, slot capacity and mutually exclusive groups; it does not assume a sale or potion consumption to invent room.
- The item order updates as your team, visible enemy equipment, and confirmed augments change. Open match details for full explanations, alternatives and recognition status.
- Vulnerability identifies eligible item damage and damage over time. No Mana, No Problem calculates AP from listed item mana. Steadfaster Presence calculates the additional armor and magic resist from equipped items. Ability-haste cards use the identified spell and its mechanics. An unreadable or duplicate card still requires a fresh reading.
- The local coach checks sourced Q/W/E ability haste against the actual spell, item haste against identified cooldowns, and summoner effects against your visible spell loadout when available. Unknown ability assignments, draws and quest progress can keep a hand under review. Mind to Matter can identify the extra health attributable to owned mana gear. Stackosaurus Rex checks for a spell that gains permanent power from last hits.
- For cast-triggered defense such as Can't Touch This, the coach reads the champion's separately identified R. It compares the protection window against an engage, channel, remote cast or overlapping protective effect where the kit supports that distinction. Rank and source base cooldown can qualify the reasoning. Actual incoming damage, positions and R readiness remain unknown.
- Shows concise comparison badges over offered augment cards. Selected-augment recognition uses the standard Q/W/E/R labels to locate the five-slot HUD. Small, muted letters can blend into ability art and nearby mana costs. When the row is ambiguous, Aegis skips that reading and can still infer picks from clicks. Shared art may need your normal hover for an exact English tooltip title. Recognition accuracy still needs a live-match check.
- Uses patch-matched items, champion kits, Mayhem augments and shop data. Champion guides supply build routes, grades, pick counts and listed partners. Players can also import a table of augment tiers.
- Match details contain the reasons and tradeoffs for each route. The local estimates are heuristic.
- Suggests future purchases only. It never clicks, buys, casts, changes runes or spells, or injects into the game.

DATA AND LIMITS
Screenshots stay local and are not saved. Live tips use champion and equipment labels, levels, gold, game time, confirmed augments, pending purchases, combat threats and the wave, structure and respawn outlook. Player names, Riot IDs and screenshots are excluded. Match Review reads local session logs and replay metadata on this Mac. Those files are excluded from AI requests.

The app rechecks the public patch list when a new match starts. If the newest version lacks a complete matching Mayhem catalog, the loader tries the preceding patch family and labels the version in the overlay. If the patch check is offline, it identifies the last loaded catalog. Historical decision checks cannot establish a win-rate gain. A legal purchase can still be a weak strategic choice.

The Live Client API does not verify the running patch. The UI warns that catalog alignment is unverified. Static augment formulas that cannot be resolved remain explicitly unknown. Items requiring unverified unlocks or special purchase conditions are excluded. Visible scoreboard icons can reveal enemy augments. Class and item-based damage tendencies remain estimates. The advisor cannot promise an optimal choice. Initial game-data loading requires an Internet connection and downloads the current public catalogs.

Aegis saves its own ChatGPT tokens in a separate, unencrypted session.json file in Application Support. Only your macOS user has file access by default. Keep this file private. Registration metadata stays separate. Aegis uses no Keychain or browser credentials. Disconnect clears local tokens, turns off live coaching and attempts remote revocation. ChatGPT app access and limits can also be managed in ChatGPT settings.

This is an independent companion tool, not Riot-approved. Removing win rates and automated input does not guarantee account safety: Riot's policy also restricts live software that makes decisions for players. No claim of ban-proof operation is made. No approval request has been sent to Riot.

SOURCE AND BUILD
Riot game assets remain subject to Riot's terms; they are fetched from public data sources.
Build: ./script/swift_coach.sh build --product Aegis -j 4
Tests: ./script/swift_coach.sh test -j 4 --disable-xctest --enable-swift-testing
Package: bash ./script/package_aegis.sh /path/to/output-directory (set INSTALL_TO_APPLICATIONS=1 to install into /Applications)
No-game preview: switch Kayle/Jinx, the held conversion and enemy team to compare the actual compact overlay.
Launch the preview: open 'Aegis.app' --args --preview

REFERENCES
https://developers.openai.com/cookbook/articles/sign-in-with-chatgpt
https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference
https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations
https://developer.riotgames.com/docs/lol#game-policy
https://developer.riotgames.com/docs/lol#developer-api-policy_game-integrity
