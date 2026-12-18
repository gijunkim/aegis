#!/usr/bin/env python3
"""Offline telemetry audit. No account argument, network calls or replay payloads.

Usage: python3 script/aegis_backtest.py [--cases /private/scratch/new-file.json]
Set AEGIS_CASES to this optional private file for the Swift replay test.
Separately, --picker-cases writes relative event traces with evaluation
labels for AEGIS_PICKER_CASES. Never use those labels as scoring inputs.
The scoring input contains only pre-decision game state. Results and replay
inventories are intentionally kept out of it. The earlier catalog is a fixed
simulation, not a reconstruction of unlogged servers, screens or purchases.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import random
import re
import statistics
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

from import_rofl_history import read_plaintext_metadata

ROOT = Path(__file__).resolve().parents[1]
ROSTER = json.loads((ROOT / 'Tests/MayhemAppTests/Fixtures/roster-shop-16.23.json').read_bytes())
ALIASES = dict(monkeyking='wukong', gnarbig='gnar', elisespider='elise', nidaleecougar='nidalee',
               shyvanadragon='shyvana', jaycehammer='jayce', kaynassassin='kayn',
               kaynslayer='kayn', kledrider='kled', kledskaarl='kled', quinnvalor='quinn')
EVENTS = {'match_start', 'match_end', 'build_changed', 'offer_scored', 'ocr_scan', 'scoreboard_scan',
          'live_coach', 'game_poll', 'champ_select', 'card_click', 'held_changed', 'selection_inference', 'picker_clear'}


def champion(value):
    if not isinstance(value, str):
        return None
    key = ALIASES.get(value.lower(), value.lower())
    return key if key in ROSTER['champions'] else None


def number(value, ceiling=1_000_000):
    return type(value) in (int, float) and 0 <= value <= ceiling


def ids(values):
    return [v for v in values if type(v) is int and 0 < v <= 1_000_000] if isinstance(values, list) else []


def array(value):
    return value if isinstance(value, list) else []


def card_rows(row):
    return [item for item in array(row.get('cards')) if isinstance(item, dict)]


def patch(value):
    return '.'.join(value.split('.')[:2]) if isinstance(value, str) and re.fullmatch(r'\d{1,3}(?:\.\d{1,5}){1,4}', value) else None


def quantiles(values):
    ordered = sorted(v for v in values if number(v))
    return [round(ordered[math.ceil(p * len(ordered)) - 1], 1) for p in (.5, .95, .99, 1)] if ordered else []


def records(folder, metrics):
    if folder.is_symlink():
        return
    for file in sorted(folder.glob('session-*.jsonl')):
        if file.is_symlink() or not file.is_file() or file.stat().st_size > 2_097_152:
            continue
        metrics['files'] += 1
        rows = []
        with file.open('rb') as fd:
            for line in fd:
                try:
                    row = json.loads(line) if len(line) <= 65_536 else None
                except (ValueError, RecursionError):
                    row = None
                if isinstance(row, dict) and isinstance(row.get('event'), str) and row['event'] in EVENTS:
                    rows.append(row)
                else:
                    metrics['ignoredLines'] += 1
        yield rows


def lineup(player, allies, enemies):
    if not player or len(enemies) != 5 or len(allies) not in (3, 4) or None in enemies + allies:
        return None
    if len(set([player] + allies + enemies)) != len(allies) + 6:
        return None
    return player, frozenset(allies), frozenset(enemies)


def read_games(folder, metrics):
    """Join on champion + teams, then check account agreement only in memory."""
    seen = set()
    if folder.is_symlink():
        return
    for path in sorted(folder.glob('*.rofl')):
        if path.is_symlink() or not path.is_file():
            continue
        metrics['files'] += 1
        try:
            version, meta, _ = read_plaintext_metadata(path)
            players = json.loads(meta['statsJson'])
            if len(players) != 10 or Counter(str(p['TEAM']) for p in players) != {'100': 5, '200': 5}:
                continue
            if not any('kiwi' in k.casefold() and str(v).isdigit() and int(v) > 0
                       for p in players for k, v in p.items()):
                continue
            duration = meta['gameLength'] / 1000
            if not 1 <= duration <= 86_400:
                continue
            group = []
            for p in players:
                picks = [int(p.get(f'PLAYER_AUGMENT_{i}', 0)) for i in range(1, 7)]
                own = champion(p['SKIN'])
                friends = [champion(a['SKIN']) for a in players if a is not p and a['TEAM'] == p['TEAM']]
                foes = [champion(a['SKIN']) for a in players if a['TEAM'] != p['TEAM']]
                key = lineup(own, friends, foes)
                identity = p.get('PUUID')
                deaths = int(p['NUM_DEATHS'])
                if key and identity and isinstance(identity, str) and p['WIN'] in ('Win', 'Fail', 'Loss', 'LeaverFail') and 0 <= deaths <= 500:
                    group.append((identity, key, set(ids(picks)), p['WIN'] == 'Win', deaths))
            if (len(group) != 10 or len({p[0] for p in group}) != 10 or len({p[1][0] for p in group}) != 10
                    or sum(p[3] for p in group) != 5 or not patch(version)
                    or any((p[1][0] in group[0][1][2]) == (p[3] == group[0][3]) for p in group)):
                metrics['unresolvedRosters'] += 1
                continue
            signature = (version, duration, frozenset((x[0], x[1][0]) for x in group))
            if signature in seen:
                metrics['duplicates'] += 1
                continue
            seen.add(signature)
            metrics['mayhem'] += 1
            yield patch(version), duration, group
        except (ValueError, TypeError, KeyError, OSError, AttributeError, RecursionError, OverflowError):
            metrics['malformed'] += 1


def holdout(games, anchors, priors):
    """Use one prediction per later-patch game, never one per participant.

    Measure team-average differences on the same scale. Final cards form
    a hindsight diagnostic only. They cannot be used in a draft forecast.
    """
    version = tuple(map(int, priors['patch'].split('.')))
    rows = []
    for family, _, players in games:
        if tuple(map(int, family.split('.'))) <= version:
            continue
        me = next((p for p in players if p[0] in anchors), None)
        if not me or not all(p[1][0] in priors['championWR'] for p in players):
            continue
        draft, final = 0.5, 0.5
        for _, (key, _, enemies), picks, _, _ in players:
            direction = 1 if enemies == me[1][2] else -1
            strength = priors['championWR'][key]['wr'] - 50
            effects = priors['championAugments'].get(key, {})
            observed = [effects[str(x)][0] for x in picks if str(x) in effects and effects[str(x)][1] >= 100]
            draft += direction * strength / 500
            final += direction * (strength + (statistics.mean(observed) if observed else 0)) / 500
        rows.append((me[3], min(1, max(0, draft)), min(1, max(0, final))))
    if not rows:
        return {}
    def summarize(i):
        losses = [(v[i] - v[0]) ** 2 for v in rows]
        rng = random.Random(230)
        paired = sorted(statistics.mean(rng.choices(losses, k=len(rows))) - .25 for _ in range(2000))
        return dict(brier=round(statistics.mean(losses), 5), correct=sum((v[i] > .5) == v[0] for v in rows if v[i] != .5),
                    ties=sum(v[i] == .5 for v in rows), deltaVsCoin95=[round(paired[k], 5) for k in (49, 1949)])
    return dict(n=len(rows), wins=sum(v[0] for v in rows), rosterOnly=summarize(1), finalCardsHindsight=summarize(2))


def comfort_holdout(personal, family):
    """Score the shrunken record on later patches, excluding unseen kits."""
    cutoff = tuple(map(int, family.split('.')))
    training = [(key, won) for tag, _, key, won, _ in personal if tuple(map(int, tag.split('.'))) <= cutoff]
    test = [(key, won) for tag, _, key, won, _ in personal if tuple(map(int, tag.split('.'))) > cutoff]
    forecasts = []
    for key, won in test:
        games = [outcome for k, outcome in training if k == key]
        other = [outcome for k, outcome in training if k != key]
        if len(games) < 2 or len(other) < 10:
            continue
        center = (sum(other) + 1) / (len(other) + 2)
        forecasts.append((won, center, statistics.mean(games), (sum(games) + 16 * center) / (len(games) + 16)))
    scores = [round(statistics.mean((r[0] - r[i]) ** 2 for r in forecasts), 5) if forecasts else None
              for i in (1, 2, 3)]
    return dict(train=len(training), test=len(test), eligible=len(forecasts), otherBrier=scores[0],
                rawBrier=scores[1], posteriorBrier=scores[2])


def picker_trace(rows):
    """Preserve delivery order, including click callbacks ahead of older frames.

    Earlier formats lack title coordinates. Use measured centers only for
    intact hands and flag every substitution. Never guess a partial layout.
    """
    centers = {3: [.309, .500, .691], 4: [.213, .404, .596, .787]}
    first, trace, last_visible = None, [], None
    scans = {r.get('ts') for r in rows if r['event'] == 'ocr_scan' and isinstance(r.get('ts'), str)}
    for row in rows:
        event = row.get('event')
        if event not in ('ocr_scan', 'card_click', 'scoreboard_scan', 'picker_clear'):
            continue
        try:
            now = datetime.fromisoformat(row['ts'].replace('Z', '+00:00')).timestamp()
        except (KeyError, TypeError, ValueError, AttributeError, OSError, OverflowError):
            continue
        if first is None:
            first = now
        if not -2 <= now - first <= 86_400:
            continue
        if event in ('scoreboard_scan', 'picker_clear'):
            # A logged Tab probe requires an empty hand on the same capture.
            # It can independently establish absence after OCR deduplication.
            if last_visible is not None and 0 < now - last_visible <= 15 and row['ts'] not in scans:
                scans.add(row['ts'])
                trace.append(dict(ms=round((now - first) * 1000), point=[], visible=False, width=3,
                                  estimated=False, down=False, cards=[], xs=[]))
            continue
        click = event == 'card_click'
        x, y = (row.get(k) for k in (('x', 'y') if click else ('pointerX', 'pointerY')))
        point = [round(x, 3), round(y, 3)] if number(x, 1) and number(y, 1) else []
        step = dict(ms=round((now - first) * 1000), point=point)
        if click:
            source = row.get('evidence', 'down')
            if point and source in ('down', 'release'):
                trace.append(dict(step, press=source))
            continue
        width = row.get('laneCount')
        visible = row.get('choiceVisible')
        if type(width) is not int or width not in centers or type(visible) is not bool:
            continue
        if visible:
            last_visible = now
        known, observed = ids(row.get('confirmedIDs')), ids(row.get('observedIDs'))
        xs = array(row.get('confirmedX'))
        estimated = False
        if not visible:
            known, observed, xs = [], [], []
        elif not xs and len(known) == width and known == observed:
            xs, estimated = centers[width], True
        if len(known) != len(xs) or len(known) > width or len(set(known)) != len(known) or not all(number(x, 1) for x in xs):
            continue
        cards = [(key, x) for key, x in zip(known, xs) if key in observed]
        trace.append(dict(step, visible=visible, width=width, estimated=estimated, down=row.get('leftMouseDown') is True,
                          cards=[a for a, _ in cards], xs=[x for _, x in cards]))
    return trace


def outcomes_by_release(rows):
    """Count a match once, including zero-win groups and the logging coverage.

    A release comparison needs one complete lineup, observed planning by two
    minutes and a closing poll within 30 seconds of the replay's finish. Keep
    mixed builds and unknown historical versions out of named build totals.
    """
    counts, groups = Counter(), defaultdict(list)
    for family, duration, won, segments in rows:
        versions = set()
        opened = closed = False
        for events in segments:
            for event in events:
                if event['event'] == 'match_start':
                    build = event.get('engineBuild')
                    versions.add(str(build) if type(build) is int and 1 <= build <= 9999 else 'untagged')
                elif event['event'] == 'build_changed':
                    opened |= number(event.get('gameTime'), 120)
                elif event['event'] == 'match_end':
                    end = event.get('lastGameTime')
                    closed |= number(end, 86400) and duration - 30 <= end <= duration + 20
        if len(versions) != 1:
            counts['mixed'] += 1
        elif not opened or not closed:
            counts['partial'] += 1
        else:
            groups[(versions.pop(), family)].append(int(won))
    result = []
    for (build, family), values in sorted(groups.items()):
        n, wins = len(values), sum(values)
        p, z = wins / n, 1.96
        center = (p + z * z / (2 * n)) / (1 + z * z / n)
        radius = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / (1 + z * z / n)
        result.append(dict(build=build, patch=family, games=n, wins=wins, rate=round(p, 4),
                           wilson95=[round(max(0, center - radius), 4), round(min(1, center + radius), 4)]))
    return dict(groups=result, excluded=dict(counts))


def band_upgrades(group):
    """Require one spell empower and its common marker on all ten players."""
    marks = {3170, 3171, 3172, 3173, 3176}
    return marks if len(group) == 10 and all(3176 in g[2] and len(marks & g[2]) == 2 for g in group) else set()


def death_patterns(personal):
    """Aggregate matched outcomes without exporting per-game or champion records."""
    roles, qualified = defaultdict(list), []
    for version, duration, key, won, deaths in personal:
        tags = ROSTER['champions'].get(key, {}).get('tags', [])
        role = next((d for d in tags if d in ('fighter', 'mage', 'marksman', 'assassin', 'tank', 'support')), None)
        if role is None or not (1 <= duration <= 86_400 and 0 <= deaths <= 500):
            continue
        rate = 600 * deaths / duration
        roles[role].append((won, rate))
        if duration >= 300:
            qualified.append((key, role, version, int(duration // 300), won, rate))

    def difference(fields):
        groups = defaultdict(lambda: ([], []))
        for row in qualified:
            groups[tuple(row[i] for i in fields)][int(row[-2])].append(row[-1])
        paired = [(len(loss) + len(win), len(loss) * len(win) / (len(loss) + len(win)),
                   statistics.mean(loss) - statistics.mean(win)) for loss, win in groups.values() if loss and win]
        n = sum(count for count, _, _ in paired)
        if len(paired) < 3 or n < 10:
            return None
        gap = sum(w * delta for _, w, delta in paired) / sum(w for _, w, _ in paired)
        return dict(games=n, mixedGroups=len(paired), higherInLosses=sum(d > 0 for _, _, d in paired),
                    lossMinusWin=round(gap, 3))

    def record(values):
        means = {}
        for outcome, name in [(True, 'win'), (False, 'loss')]:
            rates = [d for w, d in values if w == outcome]
            if rates:
                means[name] = round(statistics.mean(rates), 3)
        return dict(games=len(values), wins=sum(w for w, _ in values), deathsPer10=means)

    return dict(roles={role: record(values) for role, values in roles.items()},
                withinChampion=difference([0]), withinRoleAndLength=difference([1, 3]),
                withinRolePatchAndLength=difference([1, 2, 3]))


def replay_metrics(folder, sessions, picker_cases=None):
    stats = Counter()
    games = []
    links, anchors, used, exact = [], set(), Counter(), []
    for patch, duration, original in read_games(folder, stats):
        upgrades = band_upgrades(original)
        stats['bandGames'] += bool(upgrades)
        group = [(who, roster, picks - upgrades, won, d) for who, roster, picks, won, d in original]
        games.append((patch, duration, group))
        hits = []
        for identity, (key, allies, foes), picks, won, _ in group:
            matched = [i for i, (family, (champ, team, enemies), end, _) in enumerate(sessions)
                       if key == champ and family == patch and team <= allies and enemies == foes and end <= duration + 20]
            if matched and picks:
                hits.append((identity, picks, won, matched))
        if len(hits) == 1:
            links.append((patch, duration, upgrades, *hits[0]))
            used.update(hits[0][-1])
    for family, duration, upgrades, identity, picks, won, matched in links:
        if any(used[i] != 1 for i in matched):
            stats['ambiguous'] += 1
            continue
        anchors.add(identity)
        if any(len(sessions[i][1][1]) == 4 for i in matched):
            exact.append((family, duration, won, [sessions[i][-1] for i in matched]))
        stats['linked'] += 1
        stats['linkedWins'] += won
        rows = [row for i in matched for row in sessions[i][-1]]
        held = {n for i in matched for n in next((ids(r.get('heldIDs')) for r in reversed(sessions[i][-1])
                                                if r['event'] == 'held_changed'), [])}
        shown = set(ids([card.get('id') for r in rows if r['event'] == 'offer_scored' for card in card_rows(r)]))
        clicked = set(ids([r.get('matchedCardID') for r in rows if r['event'] == 'card_click']))
        stats['linkedBandSlots'] += 2 if upgrades else 0
        held -= upgrades
        clicked -= upgrades
        stats['picks'] += len(picks)
        stats['picksInScoredCards'] += len(picks & shown)
        stats['heldCorrect'] += len(picks & held)
        stats['heldExtra'] += len(held - picks)
        stats['picksInClicks'] += len(picks & clicked)
        stats['clickExtras'] += len(clicked - picks)
        if picker_cases is not None:
            picker_cases.append(dict(segments=[picker_trace(sessions[i][-1]) for i in matched],
                                     expected=sorted(picks), recorded=sorted(held)))
    if len(anchors) != 1 or len(exact) < 2:
        return dict(stats)
    personal = [(patch, duration, key[0], win, deaths) for patch, duration, group in games
                for identity, key, picks, win, deaths in group if identity in anchors and picks]
    by_key = Counter(p[2] for p in personal)
    priors = json.loads((ROOT / 'App/MayhemDomainCore/Resources/mayhem-meta-priors.json').read_bytes())
    deaths10 = [600 * d / t for _, t, _, _, d in personal]
    wins = [int(w) for _, _, _, w, _ in personal]
    r = None
    if len(wins) >= 10 and 3 <= sum(wins) <= len(wins) - 3 and len(set(deaths10)) > 1:
        r = round(statistics.correlation(deaths10, wins), 3)
    rates = {str(won): [600 * d / t for _, t, _, w, d in personal if w == won] for won in (True, False)}
    return dict(stats, personal=len(personal), wins=sum(p[3] for p in personal), champions=len(by_key),
                exactLinks=len(exact), releaseOutcomes=outcomes_by_release(exact),
                patches=dict(Counter(p[0] for p in personal)), repeatChampions=sum(n >= 2 for n in by_key.values()),
                maxGames=max(by_key.values(), default=0), deathWinCorrelation=r, laterPatch=holdout(games, anchors, priors),
                comfort=comfort_holdout(personal, priors['patch']),
                deathPatterns=death_patterns(personal),
                deathsPer10={k: round(statistics.mean(a), 3) for k, a in rates.items() if a})


def clean_side(values):
    result = []
    for row in array(values):
        raw = row if isinstance(row, dict) else {'champion': row}
        key = champion(raw.get('champion'))
        if key:
            result.append(dict(championKey=key, name=ROSTER['champions'][key]['name'],
                               level=int(raw['level']) if number(raw.get('level'), 40) else 1,
                               items=ids(raw.get('itemIDs')), augments=ids(raw.get('augments')),
                               kills=int(raw['kills']) if number(raw.get('kills'), 500) else None))
    return result


def decisions(rows, start, counts):
    build, held, previous = {}, [], None
    seen, last, last_time = set(), set(), -100
    last_row, last_spent, lanes = [], set(), 3
    def four(row):
        return any(len(values) == len(set(values)) == 4 for values in (
            ids(row.get("observedIDs")), ids(row.get("confirmedIDs")), ids([c.get('id') for c in card_rows(row)])))
    # Later OCR can invalidate an old recommendation for retrospective
    # auditing. It must never change what the simulated player saw earlier.
    widest = 4 if any(four(row) for row in rows) else 3
    for row in rows:
        event = row['event']
        if four(row):
            lanes = 4
        if event == 'held_changed':
            held = ids(row.get('heldIDs'))
        if event not in ('build_changed', 'offer_scored') or not number(row.get('gameTime'), 86400):
            continue
        if event == 'build_changed':
            build = row
            plan, inventory = ids(row.get('plannedItemIDs')), ids(row.get('ownedItemIDs'))
            counts['duplicatePlans'] += len(plan) != len(set(plan))
            counts['alreadyOwned'] += bool(set(plan) & set(inventory))
            counts['lateNewStack'] += row['gameTime'] >= 900 and bool(set(plan) & {3084, 6657, 6697, 126697})
            counts['sameRouteRefreshes'] += (inventory, plan) == previous
            previous = (inventory, plan)
        cards = card_rows(row)
        offers = ids([x.get('id') for x in cards])
        complete = (row.get('hasFreshCompleteOffer') is True and len(offers) == lanes
                    and len(set(offers)) == lanes and not row.get('pendingIDs'))
        historical = complete and len(offers) == widest
        spent = {n for n in array(row.get('spentLanes')) if type(n) is int and 0 <= n < lanes}
        replaced = None
        if complete:
            if len(last_row) != lanes or not last.intersection(offers) or not 0 <= row['gameTime'] - last_time < 60:
                seen.clear()
            else:
                changed = {i for i in range(lanes) if offers[i] != last_row[i]}
                if len(changed) == 1 and changed == spent - last_spent and last_spent <= spent:
                    # A position in the preceding observed hand, never a future card or result.
                    replaced = next(iter(changed))
                    counts['observedReplacements'] += 1
            last_row, last_spent = offers, spent
            last, last_time = set(offers), row['gameTime']
            seen.update(last)
        if event == 'offer_scored':
            star, reroll = row.get('bestCardID'), row.get('rerollCardID')
            counts['freshFullHands'] += historical
            counts['freshAtDecision'] += complete
            counts['stars'] += bool(star)
            counts['rerollAdvice'] += bool(row.get('shouldConsiderReroll'))
            counts['starOnPartial'] += bool(star and not historical)
            counts['starOnKnownPartial'] += bool(star and not complete)
            counts['rerollOnPartial'] += bool(reroll and not historical)
            counts['conflictingActions'] += bool(star and reroll)
            counts['rerollSpent'] += bool(reroll and reroll in offers and offers.index(reroll) in array(row.get('spentLanes')))
            counts['fourCardReads'] += len(offers) == 4
            valid = [c for c in cards if number(c.get('score'), 100)]
            counts['missingScore'] += len(valid) != len(cards)
            counts['lowerStar'] += any(c.get('id') == star and any(o['score'] > c['score'] for o in valid) for c in valid)
        key = champion(start.get('champion'))
        if not key:
            counts['unknownChampion'] += 1
            continue
        yield dict(champion=key, second=int(row['gameTime']), gold=int(build['gold']) if number(build.get('gold')) else 0,
                   level=int(build['level']) if number(build.get('level'), 40) else 1,
                   allies=clean_side(build.get('allies', start.get('allies', []))),
                   enemies=clean_side(build.get('enemies', start.get('enemies', []))),
                   owned=ids(build.get('ownedItemIDs')), held=ids(row.get('heldIDs', held)), offered=offers,
                   plan=ids(row.get('plannedItemIDs')), build=event == 'build_changed', fresh=complete,
                   seenEarlier=sorted(seen - set(offers)) if complete else [],
                   spent=sorted(spent), replacementLane=replaced,
                   rarities=[c['rarity'] if c.get('rarity') in ('Silver', 'Gold', 'Prismatic') else '' for c in cards])


def check_draft(row, counts):
    """Check the displayed top list without assuming that an unlogged bench was empty."""
    action = row.get('action')
    player, pick = champion(row.get('localKey')), champion(row.get('recommendedKey'))
    allies = {champion(k) for k in array(row.get('allyKeys'))}
    top = [p for p in array(row.get('topCandidates')) if isinstance(p, dict)]
    keys = [champion(p.get('key')) for p in top]
    scores = [p.get('score') for p in top]
    counts['displayedCandidates'] += len(top)
    counts['duplicateTop'] += len(set(keys)) != len(keys)
    counts['unknownTop'] += None in keys
    counts['unscoredTop'] += any(not number(score, 120) for score in scores)
    counts['invertedTop'] += any(number(a, 120) and number(b, 120) and a < b for a, b in zip(scores, scores[1:]))
    counts['incorrectKeep'] += action == 'keep' and (not player or player != pick)
    counts['selfSwap'] += action == 'swap' and player == pick
    counts['allyPick'] += pick is not None and pick in allies
    counts['noCandidate'] += not top
    counts['nonLeaderAction'] += action in ('swap', 'pick') and (not pick or not keys or keys[0] != pick)
    counts['swapOffBench'] += action == 'swap' and isinstance(row.get('benchKeys'), list) and (
        not pick or pick not in {champion(k) for k in row['benchKeys']})
    counts['warnedSwap'] += action == 'swap' and bool(row.get('swapWarning'))
    delta = row.get('benchDelta')
    if action in ('swap', 'keep') and type(delta) in (int, float) and -120 <= delta <= 120:
        counts['knownBenchMargin'] += 1
        counts['thresholdConflict'] += (action == 'swap' and delta < 1.4 - 1e-7) or (action == 'keep' and delta > 1.4 + 1e-7)


def audit(logs, replays, picker_cases=None):
    sessions, cases = [], []
    counts, events, findings, actions = Counter(), Counter(), Counter(), Counter()
    timings = defaultdict(list)
    phases = Counter()
    for folder in logs:
        for rows in records(folder, counts):
            previous_board = None
            consecutive = 0
            def flush_board(size):
                if size:
                    counts['boardWindows'] += 1
                    counts['singleScanWindows'] += size == 1
                    timings['boardWindowSamples'].append(size)
            for row in rows:
                event = row['event']
                events[event] += 1
                if event == 'ocr_scan':
                    timings['ocr'].append(row.get('ocrMs'))
                    timings['capture'].append(row.get('captureMs'))
                    counts['ocrFallback'] += bool(row.get('fallbackUsed'))
                    width = 4 if row.get('laneCount') == 4 else 3
                    counts['partialVisible'] += bool(row.get('choiceVisible') and len(ids(row.get('confirmedIDs'))) < width)
                    if row.get('choiceVisible') is True:
                        timings['picker'].append(row.get('ocrMs'))
                        counts['pickerFrames'] += 1
                        counts['pickerWithPointer'] += all(number(row.get('pointer' + axis), 1) for axis in 'XY')
                elif event == 'held_changed':
                    counts['unknownPanel'] += row.get('coverage') == 'unknown'
                    counts['missingKeys'] += str(row.get('status', '')).startswith('Selected augment HUD not located')
                    counts['inferredClick'] += row.get('source') == 'inferred_click'
                elif event == 'scoreboard_scan':
                    timings['board'].append(row.get('scanMs'))
                    counts['visibleBoard'] += bool(row.get('visible'))
                    counts['boardWithChampion'] += bool(row.get('matchedChampions'))
                    counts['boardWithAugment'] += bool(row.get('matchedAugments'))
                    # The gap is between logged samples, not Tab press length.
                    try:
                        now = datetime.fromisoformat(row['ts'].replace('Z', '+00:00')).timestamp()
                    except (KeyError, TypeError, ValueError, AttributeError, OSError, OverflowError):
                        now = None
                    gap = None if now is None or previous_board is None else now - previous_board
                    if gap is not None and 0 < gap < 30:
                        timings['boardCadence'].append(gap * 1000)
                    if not row.get('visible') or gap is None or not 0 < gap <= 2.5:
                        flush_board(consecutive)
                        consecutive = 0
                    previous_board = now
                    if now is not None and row.get('visible') is True:
                        consecutive += 1
                    if row.get('visible') is True:
                        phase = row.get('phase')
                        phases[phase if phase in ('throttled', 'layout', 'artwork', 'noGlyphs', 'unmatched', 'pending', 'confirmed')
                               else 'unclassified'] += 1
                        counts['boardWithTimers'] += number(row.get('relicTimers'), 4) and row['relicTimers'] > 0
                elif event == 'live_coach':
                    if row.get('outcome') == 'delivered':
                        counts['coachDelivered'] += 1
                        counts['coachHUD'] += row.get('reason') == 'hud'
                        timings['coach'].append(row.get('latencyMs'))
                        counts['coachOverFiveSeconds'] += number(row.get('latencyMs')) and row['latencyMs'] > 5000
                    counts['coachCancelled'] += row.get('reason') == 'cancelled'
                    counts['nonDeathTrigger'] += row.get('trigger') != 'death'
                elif event == 'selection_inference':
                    counts['committed'] += row.get('reason') == 'committed'
                    counts['noEvidence'] += row.get('reason') == 'no_pick_evidence'
                elif event == 'card_click':
                    counts['clickedCard'] += bool(row.get('matchedCardID'))
                    counts['rerollBandClicks'] += row.get('ignoredReason') == 'reroll_band'
                elif event == 'champ_select':
                    action = row.get('action')
                    actions[action if action in ('keep', 'swap', 'pick', 'wait') else 'other'] += 1
                    check_draft(row, counts)
            flush_board(consecutive)
            starts = [r for r in rows if r['event'] == 'match_start']
            if len(starts) != 1:
                continue
            start = starts[0]
            cases.extend(decisions(rows, start, findings))
            key = lineup(champion(start.get('champion')), list(map(champion, array(start.get('allies')))),
                         list(map(champion, array(start.get('enemies')))))
            if key and patch(start.get('catalogPatch')):
                end = max((v for r in rows if number(v := r.get('gameTime', r.get('lastGameTime')), 86400)), default=0)
                sessions.append((patch(start['catalogPatch']), key, end, rows))
    board_sizes = quantiles(timings.pop('boardWindowSamples', []))
    return dict(events={e: events[e] for e in sorted(EVENTS)}, observations=dict(counts), actions=dict(actions), boardPhases=dict(phases),
                boardWindowSamplesMedianP95P99Max=board_sizes,
                latencyMsMedianP95P99Max={k: quantiles(v) for k, v in timings.items()}, decisions=dict(findings),
                replays=replay_metrics(replays, sessions, picker_cases), scoringCases=len(cases)), cases


def write_cases(path, cases, sources):
    dest = path.resolve()
    if any(p.resolve() in dest.parents for p in [ROOT, *sources]):
        raise ValueError("Use a new private output outside the repo and input folders")
    with os.fdopen(os.open(dest, os.O_CREAT | os.O_WRONLY | os.O_EXCL, 0o600), 'w') as stream:
        json.dump(cases, stream, separators=(',', ':'), allow_nan=False)


def _expand_local_path(raw):
    return Path(raw).expanduser()


def _load_local_config():
    cfg = Path(os.environ.get('AEGIS_LOCAL_CONFIG', '').strip() or
               (Path.home() / 'Library/Application Support/Aegis/local-config.json')).expanduser()
    try:
        if cfg.is_symlink() or not cfg.is_file() or cfg.stat().st_size > 65536:
            return {}
        data = json.loads(cfg.read_text(encoding='utf-8'))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def default_local_paths():
    cfg = _load_local_config()
    primary_log = os.environ.get('AEGIS_LOGS_DIR', '').strip() or str(cfg.get('logsDir') or '').strip()
    extra_env = os.environ.get('AEGIS_ADDITIONAL_LOGS_DIRS')
    if extra_env is not None:
        extras = [item.strip() for item in extra_env.split(':') if item.strip()]
    elif isinstance(cfg.get('additionalLogsDirs'), list):
        extras = [str(item).strip() for item in cfg['additionalLogsDirs'] if str(item).strip()]
    else:
        extras = [str(Path.home() / 'Library/Logs/Aegis')]
    logs = [_expand_local_path(primary_log)] if primary_log else [Path.home() / 'Library/Logs/Aegis-v2']
    for item in extras:
        path = _expand_local_path(item)
        if path not in logs:
            logs.append(path)
    replays_raw = os.environ.get('AEGIS_REPLAYS_DIR', '').strip() or str(cfg.get('replaysDir') or '').strip()
    replays = _expand_local_path(replays_raw) if replays_raw else (Path.home() / 'Documents/League of Legends/Replays')
    return logs, replays


if __name__ == '__main__':
    default_logs, default_replays = default_local_paths()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cases', type=Path)
    parser.add_argument('--picker-cases', type=Path)
    parser.add_argument('--logs', type=Path, nargs='+', default=default_logs)
    parser.add_argument('--replays', type=Path, default=default_replays)
    args = parser.parse_args()
    traces = [] if args.picker_cases else None
    report, snapshots = audit(args.logs, args.replays, traces)
    if args.cases:
        write_cases(args.cases, snapshots, args.logs + [args.replays])
    if args.picker_cases:
        write_cases(args.picker_cases, traces, args.logs + [args.replays])
    print(json.dumps(report, indent=2, sort_keys=True))
