import json
import os
import unittest
from copy import deepcopy

from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from import_aram_snapshot import SOURCE, catalog_mapping, install, window_metadata, write_json


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.catalog = {"patch": "16.23.1", "augments": {"1238": {"id": 1238, "name": "Transmute: Prismatic"}}}
        self.report = {"generatedAt": "2026-11-24T12:00:00Z", "dailyReport": {"latestDay": "2026-11-24",
                       "recent7": {"label": "recent7", "currentStart": "2026-11-18", "currentEnd": "2026-11-24"}}}
        self.meta = {"source": SOURCE, "siteGeneratedAt": self.report["generatedAt"]}
        self.period = {"from": "2026-11-18", "to": "2026-11-24", "patch": "16.23"}
        self.availability = {"endDay": "2026-11-24", "season": "season3", "queueId": 2400,
                             "windows": {"patch": {"R": self.period}},
                             "days": [f"2026-11-{n:02d}" for n in range(18, 25)], "patchByDay": ["16.23"] * 7}
        self.good = {"id": 238, "value": 1238, "rawAugmentId": 1238, "rank": 1, "tier": "2", "name": "Transmute: Prismatic",
                     "games": 100, "wins": 50, "lowSample": False}

    def test_calendar_must_prove_each_day_even_if_window_is_called_patch(self):
        self.assertEqual(window_metadata(self.report, self.availability, self.meta, self.catalog)["catalogPatch"], "16.23")
        self.availability["patchByDay"][0] = "16.22"
        with self.assertRaisesRegex(ValueError, "do not all belong"):
            window_metadata(self.report, self.availability, self.meta, self.catalog)

    def test_only_verified_game_ids_receive_grades_and_low_sample_stays_ungraded(self):
        rare = dict(self.good, id=90, value=1090, rawAugmentId=1090, name="Sparse", lowSample=True, rank=None, tier="sample")
        self.catalog["augments"]["1090"] = {"id": 1090, "name": "Sparse"}
        rows = [self.good, rare]
        mapping, grades = catalog_mapping(rows, self.catalog, rows)
        self.assertEqual(mapping["238"], {"gameID": 1238, "name": "Transmute: Prismatic"})
        self.assertEqual(grades, {"1238": {"grade": "A", "sampleCount": 100, "rank": 1, "name": "Transmute: Prismatic"}})
        self.assertIn("90", mapping)
        renamed = deepcopy(self.catalog)
        renamed["augments"]["1238"]["name"] = "New effect"
        with self.assertRaisesRegex(ValueError, "match catalog ID and name"):
            catalog_mapping(rows, renamed, rows)

    def test_disagreement_between_raw_windows_does_not_publish(self):
        with self.assertRaisesRegex(ValueError, "Overall source mismatch"):
            catalog_mapping([self.good], self.catalog, [dict(self.good, games=102)])

    def test_optional_champion_totals_rotate_with_the_atomic_snapshot(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            raw, overlay = root / "raw", root / "overlay"
            raw.mkdir()
            overlay.mkdir()
            self.report["dailyReport"]["recent7"]["types"] = {"augment": {"rows": [self.good]}}
            write_json(raw / "report-public-all-season3.json", {"ok": True, "report": self.report})
            write_json(raw / "augment-availability-season3.json", self.availability)
            write_json(raw / "search-pool-recent7-observedAugments-season3.json", {
                "ok": True, "range": "recent7", "season": "season3", "poolKey": "observedAugments",
                "generatedAt": self.report["generatedAt"], "rows": [self.good]})
            catalog, dest = root / "catalog.json", root / "published"
            write_json(catalog, self.catalog)
            write_json(overlay / "meta.json", self.meta)
            totals = overlay / "champions_recent7.json"
            published = dest / totals.name

            # The three independent relation inputs stay identical throughout these rotations.
            def relation(raw, overlay, kind, pool, site_map, metadata):
                return kind + "_recent7.json", b"{}", 0

            with patch("import_aram_snapshot.relation_bytes", side_effect=relation):
                install(root, catalog, dest)
                original = dest.resolve()
                write_json(totals, {"jinx": {"games": 10, "wins": 4}})
                install(root, catalog, dest)
                first = dest.resolve()
                self.assertNotEqual(first, original)
                self.assertEqual(published.read_bytes(), totals.read_bytes())
                self.assertFalse((original / totals.name).exists())
                install(root, catalog, dest)
                self.assertEqual(dest.resolve(), first)

                write_json(totals, {"jinx": {"games": 10, "wins": 5}})
                replace = os.replace

                def observe_commit(link, target):
                    self.assertEqual(target, dest)
                    self.assertEqual(dest.resolve(), first)
                    self.assertEqual(json.loads(published.read_bytes())["jinx"]["wins"], 4)
                    staged = (link.parent.parent / os.readlink(link)).resolve()
                    self.assertEqual((staged / totals.name).read_bytes(), totals.read_bytes())
                    replace(link, target)

                with patch("import_aram_snapshot.os.replace", side_effect=observe_commit) as commit:
                    install(root, catalog, dest)
                    commit.assert_called_once()
                second = dest.resolve()
                self.assertNotEqual(second, first)
                self.assertEqual(published.read_bytes(), totals.read_bytes())

                for invalid in [[], {"jinx": {"games": 1, "wins": 2}}, {"jinx": {"games": True, "wins": 0}},
                                {"jinx": {"games": 0, "wins": 0}}, {"jinx": {"games": 1, "wins": -1}}]:
                    with self.subTest(invalid=invalid):
                        write_json(totals, invalid)
                        with self.assertRaises(ValueError):
                            install(root, catalog, dest)
                        self.assertEqual(dest.resolve(), second)
                        self.assertEqual(json.loads(published.read_bytes())["jinx"]["wins"], 5)

                totals.unlink()
                install(root, catalog, dest)
                self.assertNotEqual(dest.resolve(), second)
                self.assertFalse(published.exists())


if __name__ == "__main__":
    unittest.main()
