import collections
import json
import re
import stat
import struct
import tempfile
import unittest
from pathlib import Path

import aegis_backtest as audit


class DecisionAuditTests(unittest.TestCase):
    names = ['jinx', 'brand', 'ahri', 'garen', 'nami', 'morgana', 'ashe', 'lux', 'annie', 'kayle']

    def test_death_comparison_is_weighted_within_champion_and_keeps_exact_denominators(self):
        groups = [('lux', [4], [6]), ('sona', [3], [3, 5, 7]), ('jinx', [9, 5], [6, 6])]
        rows = [('16.24', 600, key, won, d) for key, wins, losses in groups
                for won, games in [(True, wins), (False, losses)] for d in games]
        self.assertIsNone(audit.death_patterns(rows[:-1])['withinChampion'])
        rows.extend([('16.24', 600, 'vayne', True, 8), ('16.24', 299, 'vayne', False, 3)])
        patterns = audit.death_patterns(rows)
        self.assertEqual(patterns['withinChampion'], dict(games=10, mixedGroups=3, higherInLosses=2, lossMinusWin=0.667))
        self.assertEqual(sum(r['games'] for r in patterns['roles'].values()), 12)
        self.assertNotIn('vayne', json.dumps(patterns))
        self.assertNotIn('16.24', json.dumps(patterns))

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.replays, self.logs = self.home / 'games', self.home / 'events'
        self.replays.mkdir()
        self.logs.mkdir()
        self.start = dict(event='match_start', catalogPatch='16.24.1', champion=self.names[0],
                          allies=self.names[1:5], enemies=self.names[5:])

    def write(self, name, rows):
        (self.logs / f'session-{name}.jsonl').write_text('\n'.join(map(json.dumps, rows)) + '\n{unfinished')

    def game(self, index, local='fixture-private', family='16.24', kiwi=True, swap=False):
        names = self.names.copy()
        if swap:
            names[1], names[6] = names[6], names[1]
        rows = [dict(SKIN=key, TEAM=100 if i < 5 else 200, NUM_DEATHS=2 + i, PLAYER_AUGMENT_1=1028,
                     WIN='Win' if i < 5 else 'LeaverFail' if i == 5 else 'Fail',
                     PUUID=local if i == 0 else f'private-{i}', KIWI_SCORE=int(kiwi))
                for i, key in enumerate(names)]
        version = (family + '.1.123').encode()
        metadata = json.dumps(dict(gameLength=600000 + 1000 * index, statsJson=json.dumps(rows))).encode()
        header = b'RIOT\x02\0' + bytes(8) + bytes([len(version)]) + version
        (self.replays / f'game-{index}.rofl').write_bytes(header + b'payload' + metadata + struct.pack('<I', len(metadata)))
        self.write(index, [dict(self.start, allies=names[1:5], enemies=names[5:]),
                           dict(event='held_changed', heldIDs=[1028], gameTime=450)])

    def test_anchor_consensus_only_uses_distinct_unambiguous_games(self):
        self.game(1)
        self.game(2, swap=True)
        self.game(3, kiwi=False)
        stats, cases = audit.audit([self.logs], self.replays)
        self.assertEqual(stats['replays']['personal'], 2)
        self.assertEqual(stats['replays']['linked'], 2)
        self.assertEqual(stats['replays']['heldCorrect'], 2)
        self.assertNotIn('private', json.dumps([stats, cases]))
        self.game(2, swap=True, local='other-private')
        self.assertNotIn('personal', audit.audit([self.logs], self.replays)[0]['replays'])

    def test_band_markers_are_filtered_only_with_ten_matching_pairs(self):
        def group(n):
            return [(None, None, {1028, 3176, 3170 + i % 4} if i < n else {3176, 1028}) for i in range(10)]
        complete = group(10)
        self.assertEqual(complete[0][2] - audit.band_upgrades(complete), {1028})
        self.assertFalse(audit.band_upgrades(group(9)))
        self.assertFalse(audit.band_upgrades(complete[1:]))
        complete[0][2].add(3171)
        self.assertFalse(audit.band_upgrades(complete))

    def test_missing_ally_can_link_but_cannot_establish_personal_history(self):
        self.game(1)
        self.game(2, swap=True)
        self.write(1, [dict(self.start, allies=self.names[1:4])])
        stats, _ = audit.audit([self.logs], self.replays)
        self.assertEqual(stats['replays']['linked'], 2)
        self.assertNotIn('personal', stats['replays'])

    def test_release_intervals_preserve_patch_and_exclude_mixed_or_truncated_sessions(self):
        def segment(build, start=120, end=570):
            return [dict(event='match_start', engineBuild=build), dict(event='build_changed', gameTime=start),
                    dict(event='match_end', lastGameTime=end)]
        rows = [('16.24', 600, True, [segment(29)]), ('16.24', 600, False, [segment(29), segment(29)]),
                ('16.25', 600, False, [segment(29)]), ('16.25', 600, False, [segment(28), segment(29)]),
                ('16.24', 600, True, [segment(29, 121)]), ('16.25', 600, False, [segment(29, end=569)]),
                ('16.25', 600, True, [segment('private')]), ('16.25', 600, True, [segment(True)])]
        result = audit.outcomes_by_release(rows)
        self.assertEqual(result['excluded'], {'mixed': 1, 'partial': 2})
        first, second, last = result['groups']
        self.assertEqual((first['games'], first['wins'], first['rate']), (2, 1, .5))
        self.assertEqual(first['wilson95'], [.0945, .9055])
        self.assertEqual((second['patch'], second['wins'], second['wilson95'][0]), ('16.25', 0, 0))
        self.assertEqual((last['build'], last['wins'], last['wilson95'][1]), ('untagged', 2, 1))
        self.assertNotIn('private', json.dumps(result))

    def test_local_release_marker_matches_packaged_application(self):
        source = (audit.ROOT / 'App/RiftOverlay/MayhemLiveApp.swift').read_text()
        packaging = (audit.ROOT / 'script/package_aegis.sh').read_text()
        release = re.search(r'enum AegisRelease \{([^}]+)\}', source).group(1)
        version = re.search(r'static let version = "(\d+\.\d+\.\d+)"', release).group(1)
        build = re.search(r'static let build = (\d+)', release).group(1)
        for key, value in [('CFBundleShortVersionString', version), ('CFBundleVersion', build)]:
            self.assertIn(f'<key>{key}</key><string>{value}</string>', packaging)

    def test_picker_trace_retains_out_of_order_frames_without_wall_time_or_labels(self):
        rows = [
            dict(event='ocr_scan', ts='2026-01-01T00:00:00.000Z', choiceVisible=True, laneCount=3,
                 confirmedIDs=[1100, 1101, 1102], observedIDs=[1100, 1101, 1102]),
            dict(event='card_click', ts='2026-01-01T00:00:00.500Z', x=.69999, y=.4,
                 matchedCardID=2021, evidence='down', private='private'),
            dict(event='ocr_scan', ts='2026-01-01T00:00:00.280Z', choiceVisible=False, laneCount=3),
            dict(event='ocr_scan', ts='2026-01-01T00:00:00.770Z', choiceVisible=True, laneCount=3,
                 confirmedIDs=[1100, 1101], observedIDs=[1101]),
            dict(event='card_click', ts='2026-01-01T00:00:00.780Z', x=False, y=.4),
            dict(event='card_click', ts='2026-01-01T00:00:00.790Z', x=.5, y=.4, evidence='private'),
        ]
        trace = audit.picker_trace(rows)
        self.assertEqual([s['ms'] for s in trace], [0, 500, 280])
        self.assertTrue(trace[0]['estimated'])
        self.assertEqual(trace[1], dict(ms=500, point=[.7, .4], press='down'))
        self.assertNotRegex(json.dumps(trace), '2026|private|2021')
        self.game(1)
        self.write(1, [self.start, *rows])
        cases = []
        _, decisions = audit.audit([self.logs], self.replays, cases)
        self.assertFalse(decisions)
        self.assertEqual(cases, [dict(segments=[trace], recorded=[], expected=[1028])])
        clear = dict(event='picker_clear', ts='2026-01-01T00:00:01.200Z')
        duplicate = dict(event='scoreboard_scan', ts=rows[2]['ts'])
        second = dict(event='scoreboard_scan', ts='2026-01-01T00:00:02.400Z')
        self.assertEqual([s['ms'] for s in audit.picker_trace(rows + [duplicate, clear, second])],
                         [0, 500, 280, 1200, 2400])

    def test_rematch_ambiguity_and_copy_do_not_inflate_sample(self):
        self.game(1)
        self.game(2)
        copy = self.replays / 'copy.rofl'
        copy.write_bytes((self.replays / 'game-1.rofl').read_bytes())
        stats, _ = audit.audit([self.logs], self.replays)
        self.assertEqual(stats['replays']['duplicates'], 1)
        self.assertEqual(stats['replays']['ambiguous'], 2)
        self.assertNotIn('personal', stats['replays'])

    def test_forecast_requires_strictly_later_patch(self):
        self.game(1)
        self.game(2, swap=True)
        self.game(3, family='16.23')
        stats = audit.audit([self.logs], self.replays)[0]['replays']
        self.assertEqual(stats['laterPatch']['n'], 2)
        self.assertEqual(stats['mayhem'], 3)
        self.assertEqual(stats['laterPatch'], audit.audit([self.logs], self.replays)[0]['replays']['laterPatch'])

    def test_comfort_never_trains_on_the_future_or_one_game(self):
        games = [('16.23', 800, 'jinx', True, 5)] * 2 + [('16.23', 900, 'ashe', False, 8)] * 10
        games += [('16.24', 900, 'jinx', False, 8), ('16.24', 900, 'lux', True, 5)]
        result = audit.comfort_holdout(games, '16.23')
        self.assertEqual(result['eligible'], 1)
        self.assertEqual(result['rawBrier'], 1.0)
        self.assertEqual(result['posteriorBrier'], round(((2 + 16 / 12) / 18) ** 2, 5))
        self.assertEqual(audit.comfort_holdout(games[1:], '16.23')['eligible'], 0)

    def test_export_only_state_before_decision_no_outcome_and_no_raw_strings(self):
        row = dict(event='offer_scored', gameTime=200, bestCardID=1, hasFreshCompleteOffer=True,
                   cards=[dict(id=i, rarity='private', name='private', score=i) for i in (1, 2, 3)])
        rows = [self.start, dict(event='build_changed', gameTime=185, gold=840,
                enemies=[dict(champion='lux', name='private', itemIDs=[3031, True, 0, -1, 'private'])]),
                row, dict(event='held_changed', heldIDs=[3]), dict(event='ocr_scan', confirmedIDs=[1, 2, 3, 4]),
                dict(event='build_changed', gameTime=550, gold=950, plannedItemIDs=[3031])]
        self.write('one', rows)
        stats, cases = audit.audit([self.logs], self.replays)
        self.assertEqual(stats['decisions']['starOnPartial'], 1)
        self.assertEqual(stats['decisions']['lowerStar'], 1)
        self.assertTrue(cases[1]['fresh'])
        self.assertEqual(stats['decisions']['starOnKnownPartial'], 0)
        self.assertEqual(list(audit.decisions(rows[:3], self.start, collections.Counter())), cases[:2])
        self.assertEqual(cases[1]['gold'], 840)
        self.assertEqual(cases[1]['held'], [])
        self.assertEqual(cases[-1]['held'], [3])
        self.assertEqual(cases[1]['enemies'][0]['items'], [3031])
        self.assertNotIn('private', json.dumps([stats, cases]))
        self.assertNotIn('bestCardID', cases[1])

    def test_chronological_width_and_spent_lane_evidence(self):
        def hand(t, values, spent):
            return dict(event="offer_scored", gameTime=t, bestCardID=1, hasFreshCompleteOffer=True,
                        cards=[dict(id=i) for i in values], spentLanes=spent)
        rows = [hand(0, [1, 2, 3], []), hand(1, [1, 4, 3], [1]), hand(2, [1, 4, 3], [1]),
                hand(3, [5, 4, 7], [0, 1, 2]), hand(70, [5, 4, 8], [2]),
                dict(event="ocr_scan", observedIDs=[8, 9, 10, 11]), hand(72, [8, 9, 10], []),
                hand(73, [8, 9, 10, 11], []), hand(74, [8, 9, 10, 12], [3])]
        counts = collections.Counter()
        result = list(audit.decisions(rows, self.start, counts))
        self.assertEqual([r['replacementLane'] for r in result], [None, 1, None, None, None, None, None, 3])
        self.assertEqual(counts['starOnKnownPartial'], 1)
        self.assertEqual(counts['freshAtDecision'], 7)
        self.assertEqual(counts['freshFullHands'], 2)
        self.assertEqual(result[6]['seenEarlier'], [])
        self.assertEqual(result[7]['seenEarlier'], [11])
        for end in range(len(rows) + 1):
            truncated = list(audit.decisions(rows[:end], self.start, collections.Counter()))
            self.assertEqual(truncated, result[:len(truncated)])

    def test_rejects_symlinks_bad_rows_and_overwrite(self):
        self.write('one', [None, {}, dict(event='match_start', champion='invalid'), dict(event='offer_scored', cards=1)])
        (self.logs / 'session-copy.jsonl').symlink_to(self.logs / 'session-one.jsonl')
        (self.replays / 'bad.rofl').write_bytes(b'bad')
        stats, cases = audit.audit([self.logs], self.replays)
        self.assertEqual(stats['observations']['files'], 1)
        self.assertEqual(stats['replays']['malformed'], 1)
        self.assertEqual(cases, [])
        for folder in (self.logs, self.replays, audit.ROOT):
            with self.assertRaises(ValueError):
                audit.write_cases(folder / 'forbidden-output.json', [], [self.replays, self.logs])
        dest = self.home / 'out.json'
        audit.write_cases(dest, [], [self.replays])
        self.assertEqual(stat.S_IMODE(dest.stat().st_mode), 0o600)
        with self.assertRaises(FileExistsError):
            audit.write_cases(dest, ['overwrite'], [])
        self.assertEqual(dest.read_text(), '[]')

    def test_bad_types_do_not_become_signals(self):
        self.assertEqual(audit.quantiles([None, True, float('inf'), float('nan'), -1, '1', 2, 4]), [2, 4, 4, 4])
        self.assertEqual(audit.champion('GnarBig'), 'gnar')
        self.assertIsNone(audit.lineup('jinx', self.names[:4], self.names[5:]))
        counts = collections.Counter()
        cases = list(audit.decisions([dict(event='offer_scored', gameTime=14, cards=[None, {'id': True, 'score': 'private'}],
                                           pendingIDs=None, spentLanes=None)], self.start, counts))
        self.assertFalse(cases[0]['fresh'])
        self.assertEqual(counts['missingScore'], 1)
        self.assertEqual(cases[0]['offered'], [])

    def test_tab_windows_break_on_hidden_samples_gaps_and_file_boundaries(self):
        def sample(t, visible=True):
            return dict(event="scoreboard_scan", visible=visible, ts=f"2026-10-01T00:00:{t:02d}Z")
        self.write("one", [sample(0), sample(1), sample(2, False), sample(3), sample(7)])
        self.write("two", [sample(8), sample(9), dict(event="scoreboard_scan", visible=True, ts="private")])
        stats, _ = audit.audit([self.logs], self.replays)
        self.assertEqual(stats["observations"]["boardWindows"], 4)
        self.assertEqual(stats["observations"]["singleScanWindows"], 2)
        self.assertEqual(stats["latencyMsMedianP95P99Max"]["boardCadence"][0], 1000)
        self.assertNotIn("private", json.dumps(stats))

    def test_draft_check_distinguishes_missing_margins_from_unsafe_actions(self):
        counts = collections.Counter()
        row = dict(action='swap', localKey='brand', recommendedKey='lux', benchKeys=['jinx'],
                   allyKeys=['lux'], benchDelta=.4, swapWarning='private',
                   topCandidates=[dict(key='jinx', score=50), dict(key='lux', score=51)])
        audit.check_draft(row, counts)
        for metric in ('thresholdConflict', 'warnedSwap', 'allyPick', 'swapOffBench', 'nonLeaderAction', 'invertedTop'):
            self.assertEqual(counts[metric], 1)
        audit.check_draft(dict(row, action='keep', recommendedKey='brand', benchDelta=None), counts)
        self.assertEqual(counts['knownBenchMargin'], 1)
        self.assertEqual(counts['incorrectKeep'], 0)
        self.assertNotIn('private', json.dumps(counts))

    def test_vision_diagnostics_are_aggregated_and_never_echo_ocr_text(self):
        self.write('metrics', [
            dict(event='scoreboard_scan', visible=True, phase='pending', relicTimers=2),
            dict(event='scoreboard_scan', visible=True, phase='private', relicTimers=0),
            dict(event='scoreboard_scan', visible=False, phase='confirmed'),
            dict(event='ocr_scan', choiceVisible=True, pointerX=0.4, pointerY=0.2, laneCount=4, confirmedIDs=[1, 2, 3]),
            dict(event='ocr_scan', choiceVisible=True, pointerX=True, pointerY=0.3, confirmedIDs=[1, 2, 3]),
            dict(event='held_changed', coverage='unknown', status='Selected augment HUD not located private'),
            dict(event='card_click', ignoredReason='reroll_band'),
            dict(event='live_coach', trigger='death', outcome='delivered', latencyMs=5001, reason='history_only')
        ])
        stats, _ = audit.audit([self.logs], self.replays)
        self.assertEqual(stats['boardPhases'], {'unclassified': 1, 'pending': 1})
        for key in ('partialVisible', 'pickerWithPointer', 'missingKeys', 'unknownPanel', 'rerollBandClicks',
                    'boardWithTimers', 'coachOverFiveSeconds'):
            self.assertEqual(stats['observations'][key], 1)
        self.assertNotIn('private', json.dumps(stats))
