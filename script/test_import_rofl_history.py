"""Synthetic metadata tests; no personal replay fixture or network access."""
import json
import struct
import tempfile
import unittest
from pathlib import Path

from import_rofl_history import import_directory, read_plaintext_metadata


def fixture(path: Path, *, identity="synthetic-stable-id", kiwi=True, duplicate=False):
    players = []
    for i in range(10):
        target = i == 0 or (duplicate and i == 1)
        players.append({
            "RIOT_ID_GAME_NAME": "Example" if target else f"PrivateOpponent{i}",
            "RIOT_ID_TAG_LINE": "NA1", "PUUID": identity if target else f"private-id-{i}",
            "TEAM": "100" if i < 5 else "200", "SKIN": "Kayle", "LEVEL": "18",
            "CHAMPIONS_KILLED": "8", "ITEM0": "3115", "ITEM1": "3006",
            "PLAYER_AUGMENT_1": "1205", "WIN": "Win",
            "2026_Example_Kiwi_Takedowns": "8" if kiwi else "0",
        })
    metadata = json.dumps({"gameLength": 900000, "statsJson": json.dumps(players)}).encode()
    version = b"16.22.834.8910"
    header = b"RIOT\x02\x00" + bytes(8) + bytes([len(version)]) + version
    # The reader must skip rather than parse/decompress this opaque body.
    path.write_bytes(header + b"opaque-body-not-a-game-payload" + metadata + struct.pack("<I", len(metadata)))


class PlaintextImportTests(unittest.TestCase):
    def test_identity_minimization_and_no_false_chronology(self):
        with tempfile.TemporaryDirectory() as tmp:
            fixture(Path(tmp) / "NA1-123.rofl")
            data, manifest = import_directory(Path(tmp), "example #na1", "NA1")
            match = data["matches"][0]
            self.assertEqual(match["patch"], "16.22")
            self.assertEqual(match["observations"], [])
            self.assertEqual(match["chronology"]["kind"], "final_only")
            self.assertEqual(match["participants"][0]["finalItems"], [3115, 3006])
            self.assertNotIn("actualPurchaseOrder", match)
            self.assertNotIn("startedAt", match)
            encoded = json.dumps(data)
            for private in ["Example", "PrivateOpponent", "synthetic-stable-id", "private-id"]:
                self.assertNotIn(private, encoded)
            self.assertEqual(manifest["matchesIncluded"], 1)

    def test_account_region_and_mode_exclusions(self):
        with tempfile.TemporaryDirectory() as tmp:
            fixture(Path(tmp) / "NA1-123.rofl", kiwi=False)
            fixture(Path(tmp) / "EUW1-124.rofl")
            data, manifest = import_directory(Path(tmp), "Example#NA1", "NA1")
            self.assertEqual(data["matches"], [])
            self.assertEqual(len(manifest["files"]), 2)
            fixture(Path(tmp) / "NA1-125.rofl")
            other, _ = import_directory(Path(tmp), "AnotherAccount#NA1", "NA1")
            self.assertEqual(other["matches"], [])

    def test_duplicate_riot_id_and_identity_ambiguity_fail_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            fixture(Path(tmp) / "NA1-123.rofl", duplicate=True)
            data, _ = import_directory(Path(tmp), "Example#NA1", "NA1")
            self.assertEqual(data["matches"], [])
            fixture(Path(tmp) / "NA1-123.rofl", identity="identity-a")
            fixture(Path(tmp) / "NA1-124.rofl", identity="identity-b")
            with self.assertRaisesRegex(ValueError, "Ambiguous account"):
                import_directory(Path(tmp), "Example#NA1", "NA1")

    def test_unrelated_leading_name_space_is_not_normalized(self):
        with tempfile.TemporaryDirectory() as tmp:
            fixture(Path(tmp) / "NA1-123.rofl")
            data, _ = import_directory(Path(tmp), " Example#NA1", "NA1")
            self.assertEqual(data["matches"], [])

    def test_footer_length_is_bounded_before_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "NA1-123.rofl"
            fixture(path)
            with path.open("r+b") as f:
                f.seek(-4, 2)
                f.write(struct.pack("<I", 2**32 - 1))
            with self.assertRaisesRegex(ValueError, "metadata length"):
                read_plaintext_metadata(path)


if __name__ == "__main__":
    unittest.main()
