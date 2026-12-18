import json
import io
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path

import review_mayhem_pairings as review
import fetch_history_guide_references as references
import public_origins


class ReviewTests(unittest.TestCase):
    def setUp(self):
        self.player = {"ref": "p1", "championKey": "Draven", "finalAugments": [10, 20]}
        self.match = {"id": "NA1-321", "mode": "KIWI", "patch": "16.23", "playerRef": "p1",
                      "participants": [self.player, {"ref": "p2", "championKey": "Shen", "finalAugments": [99]}],
                      "dravenAugmentDefinitions": {"10": {"name": "Soul"}, "20": {"name": "Rhythm"}}}

    def test_exact_match_local_player_and_unique_ids(self):
        with self.assertRaises(ValueError):
            review.select_match({"matches": [self.match, self.match]}, None)
        with self.assertRaises(ValueError):
            review.select_match({"matches": [self.match]}, "NA1-123")
        self.assertEqual(review.select_match(self.match, None)[1], self.player)
        self.player["finalAugments"] = [10, 10]
        with self.assertRaises(ValueError):
            review.select_match(self.match, None)

    def test_raw_catalog_only_reads_enabled_held_names_from_matching_patch(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            (root / "championData.json").write_text(json.dumps({"version": "16.23.1", "data": {
                "Draven": {"id": "Draven", "name": "Draven"}}}))
            (root / "stringData.json").write_text(json.dumps({"entries": {"foo": "Soul"}}))
            record = {"__type": "AugmentData", "NameTra": "FOO", "AugmentPlatformId": 10}
            (root / "kiwiData.json").write_text(json.dumps({"r": {"AugmentList": ["a", "b"]}, "a": record,
                "b": {**record, "Enabled": False, "AugmentPlatformId": 20}}))
            self.assertEqual(review.names_from_catalog(self.match, self.player, root), ("Draven", "Draven", {10: "Soul", 20: None}))
            self.match["patch"] = "16.22"
            with self.assertRaises(ValueError):
                review.names_from_catalog(self.match, self.player, root)

    def test_unrelated_display_and_missing_badges_are_rejected(self):
        data = {"url": review.guide_url("kr", "Draven", "Soul"), "title": "Soul", "tier": "B", "picks": "1,240",
                "partners": [{"name": "Test & trial", "badge": "S", "url": review.guide_url("kr", "Draven", "Test & trial")}]}
        self.assertEqual(review.parse_card(data, "kr", "Draven", "Soul")["picks"], 1240)
        for key, val in [("url", review.guide_url("na", "Draven", "Soul")), ("title", "Other card"),
                         ("picks", "12.4k"), ("tier", "Unknown"), ("partners", []),
                         ("partners", [{"name": "Test & trial", "badge": "A", "url": review.guide_url("kr", "Ashe", "Test & trial")}])]:
            with self.subTest(key=key):
                with self.assertRaises(ValueError):
                    review.parse_card({**data, key: val}, "kr", "Draven", "Soul")

    def test_report_only_attributes_published_direction(self):
        def inspect(region, champion, display_name, cards):
            for card in cards:
                partners = [{"name": "Soul", "badge": "S"}] if card["id"] == 20 else [{"name": "Third card", "badge": "A"}]
                card.update(status="observed", partners=partners, picks=100, championTier="C")

        champion, name, names = review.names_from_catalog(self.match, self.player, None)
        report = review.make_report(self.match, self.player, "kr", champion, name, names, inspect)
        self.assertEqual(report["status"], "complete")
        a, b = report["cards"]
        self.assertEqual(a["heldPartners"], [])
        self.assertEqual(b["heldPartners"], [{"id": 10, "name": "Soul", "badge": "S"}])
        self.assertIsNone(report["source"]["statsPatch"])
        self.assertNotIn("winRate", json.dumps(report))
        self.assertNotIn(review.BASE, json.dumps(report))
        self.assertNotIn(self.match["id"], json.dumps(report))

    def test_partial_and_unavailable_stay_explicit(self):
        def inspect(region, champion, display, cards):
            for c in cards:
                if c["status"] == "pending":
                    c.update(status="observed", partners=[{"name": "Third card", "badge": "A"}], picks=2, championTier="C")

        partial = review.make_report(self.match, self.player, "kr", "Draven", "Draven", {10: "Soul", 20: None}, inspect)
        self.assertEqual(partial["status"], "partial")
        self.assertEqual(partial["cards"][1]["status"], "unavailable")
        unavailable = review.make_report(self.match, self.player, "kr", "Draven", "Draven", {10: "Clash", 20: "Clash"},
                                         lambda *args: self.fail("No site queries for ambiguous IDs"))
        self.assertEqual(unavailable["status"], "unavailable")

    def test_unavailable_cannot_replace_previously_written_output(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "review.json"
            review.write_report({"status": "complete", "cards": [1, 2]}, path)
            with redirect_stderr(io.StringIO()):
                review.write_report({"status": "unavailable"}, path)
            self.assertEqual(json.loads(path.read_text()), {"status": "complete", "cards": [1, 2]})
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_unknown_replay_fields_never_reach_an_external_search(self):
        self.assertTrue(public_origins.public_card(1129, "Marksmage"))
        self.assertTrue(public_origins.public_champion("MonkeyKing"))
        self.assertTrue(references.valid_pair("Aatrox", "16.23"))
        for champion in ("PrivateAlias", "Player#TEST", "/Users/example", "Ｋayle", None):
            with self.assertRaises(ValueError):
                review.inspect_cards("kr", champion, "ignored", [])
            with self.assertRaises(ValueError):
                references.fetch_reference((champion, "16.23"), None)
        for patch in ("16.23/Users", "1.12345678", "16.٢٣", None):
            self.assertFalse(references.valid_pair("Ahri", patch))
        cards = [{"status": "pending", "id": i, "name": name} for i, name in
                 [(1129, "PrivateAlias"), (99999, "Marksmage"), (1129, "Marksmage#TEST")]]
        review.inspect_cards("kr", "Kayle", "ignored", cards)
        self.assertTrue(all(c["status"] == "unavailable" and c["name"] is None for c in cards))

    def test_only_fixed_tls_origins_can_supply_public_queries(self):
        for key in public_origins._ORIGINS:
            self.assertRegex(public_origins.origin(key), r"^https://[a-z0-9.-]+\.[a-z]{2,}$")
        with self.assertRaises(KeyError):
            public_origins.origin("unrecognized")


if __name__ == "__main__":
    unittest.main()
