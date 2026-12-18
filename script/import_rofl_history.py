#!/usr/bin/env python3
"""Import only plaintext ROFL2 final metadata for one explicitly named account.

No networking, credentials, game process, payload decompression or decryption.
Output contains match-local participant references, never participant identities.
Keep the output directory outside a distributable source checkout.

Example:
  python3 script/import_rofl_history.py --replays /path/to/Replays \
    --riot-id 'Example#NA1' --region NA1 --output /private/scratch/history

Format reference (independently implemented bounded footer/header reader):
https://github.com/Toastaspiring/ROFL-X/blob/main/docs/ROFL_FORMAT.md
"""
from __future__ import annotations

import argparse
import collections
import datetime as dt
import hashlib
import json
import re
import struct
import unicodedata
from pathlib import Path

MAX_METADATA_BYTES = 2_000_000
CHRONOLOGY_LIMITATIONS = [
    "Only final aggregate scoreboard metadata was imported; no timestamped inventory or augment observations exist in this dataset.",
    "Final inventory slot order is not purchase order; final augment slots do not establish selection time or offered alternatives.",
    "Game start time is absent. File modification time is not treated as game time.",
    "KIWI mode is inferred from positive per-game Kiwi telemetry, two five-player teams and equipped augments; no explicit queue ID is exposed.",
    "Saved local replays are a selected subset, not a complete or representative account history.",
]


def canonical_name(text: str) -> str:
    # Remove only whitespace adjacent to the right-hand # delimiter.
    return unicodedata.normalize("NFC", text).rstrip().casefold()


def canonical_tag(text: str) -> str:
    return unicodedata.normalize("NFC", text).lstrip().casefold()


def read_plaintext_metadata(path: Path) -> tuple[str, dict, bytes]:
    """Read only documented header + bounded plaintext footer; skip all payload."""
    size = path.stat().st_size
    if size < 20:
        raise ValueError("File is too short")
    with path.open("rb") as stream:
        header = stream.read(15)
        if header[:6] != b"RIOT\x02\x00":
            raise ValueError("Only ROFL2 is supported")
        version_size = header[14]
        if not 5 <= version_size <= 64:
            raise ValueError("Invalid version length")
        version = stream.read(version_size).decode("ascii")
        if not re.fullmatch(r"\d{1,3}\.\d{1,3}\.\d{1,8}\.\d{1,8}", version):
            raise ValueError("Invalid version string")
        stream.seek(-4, 2)
        length = struct.unpack("<I", stream.read(4))[0]
        if not 2 <= length <= min(MAX_METADATA_BYTES, size - 4 - 15 - version_size):
            raise ValueError("Invalid or excessive metadata length")
        stream.seek(-4 - length, 2)
        payload = stream.read(length)
    metadata = json.loads(payload)
    if not isinstance(metadata, dict) or not isinstance(metadata.get("statsJson"), str):
        raise ValueError("Missing plaintext statsJson")
    return version, metadata, payload


def integer(row: dict, key: str, default: int = 0) -> int:
    value = row.get(key, str(default))
    if not isinstance(value, (str, int)) or isinstance(value, bool):
        raise ValueError("Noninteger scoreboard value")
    number = int(value)
    if number < 0 or number > 2**53:
        raise ValueError("Out-of-bounds scoreboard value")
    return number


def normalize_match(path: Path, region: str, name: str, tag: str) -> tuple[dict | None, dict]:
    evidence = {"file": path.name, "fileBytes": path.stat().st_size}
    match_id = re.fullmatch(r"([A-Z0-9]+)-(\d+)\.rofl", path.name)
    if not match_id or match_id[1] != region:
        return None, dict(evidence, status="excluded", reason="filename region mismatch or invalid match ID")
    version, metadata, payload = read_plaintext_metadata(path)
    participants = json.loads(metadata["statsJson"])
    if not isinstance(participants, list) or not 1 <= len(participants) <= 32 or not all(isinstance(p, dict) for p in participants):
        raise ValueError("Invalid participant array")
    targets = [p for p in participants if canonical_name(str(p.get("RIOT_ID_GAME_NAME", ""))) == name
               and canonical_tag(str(p.get("RIOT_ID_TAG_LINE", ""))) == tag]
    if not targets:
        return None, dict(evidence, status="excluded", reason="full requested Riot ID absent")
    if len(targets) != 1:
        return None, dict(evidence, status="excluded", reason="ambiguous duplicate requested Riot ID")
    target = targets[0]
    teams = collections.Counter(str(p.get("TEAM", "")) for p in participants)
    kiwi = {k: v for k, v in target.items() if "kiwi" in k.casefold() and str(v).isdigit() and int(v) > 0}
    augments = [integer(target, f"PLAYER_AUGMENT_{slot}") for slot in range(1, 7)]
    if teams != {"100": 5, "200": 5} or not kiwi or not any(augments):
        return None, dict(evidence, status="excluded", reason="insufficient KIWI five-versus-five evidence")
    output_participants = []
    player_ref = None
    for index, row in enumerate(participants, 1):
        ref = f"p{index}"
        if row is target:
            player_ref = ref
        champion = row.get("SKIN", "")
        if not isinstance(champion, str) or not re.fullmatch(r"[A-Za-z0-9]+", champion):
            raise ValueError("Missing or malformed champion key")
        output_participants.append({
            "ref": ref, "championKey": champion, "team": str(row["TEAM"]),
            "finalItems": [n for slot in range(7) if (n := integer(row, f"ITEM{slot}"))],
            "finalAugments": [n for slot in range(1, 7) if (n := integer(row, f"PLAYER_AUGMENT_{slot}"))],
            "finalLevel": integer(row, "LEVEL"), "finalKills": integer(row, "CHAMPIONS_KILLED"),
        })
    duration = metadata.get("gameLength")
    if not isinstance(duration, (int, float)) or isinstance(duration, bool) or not 0 < duration < 86_400_000:
        raise ValueError("Invalid game duration")
    result = {
        "id": path.stem, "patch": ".".join(version.split(".")[:2]), "mode": "KIWI",
        "durationSeconds": duration / 1000, "playerRef": player_ref,
        "participants": output_participants, "observations": [],
        "chronology": {"kind": "final_only", "limitations": CHRONOLOGY_LIMITATIONS},
    }
    identity = str(target.get("PUUID", ""))
    # Hash allows an ambiguity check without persisting a private Riot identifier.
    evidence.update({
        "status": "included", "gameVersion": version,
        "metadataBytes": len(payload), "metadataSHA256": hashlib.sha256(payload).hexdigest(),
        "matchedCanonicalRiotID": f"{target['RIOT_ID_GAME_NAME']}#{target['RIOT_ID_TAG_LINE']}",
        "matchedIdentitySHA256": hashlib.sha256(identity.encode()).hexdigest() if identity else None,
        "matchedIdentityPresent": bool(identity), "modeEvidence": {
            "kind": "inferred", "teamCounts": dict(teams), "positiveTargetKiwiStats": kiwi,
            "equippedTargetAugmentCount": sum(n > 0 for n in augments), "explicitQueueID": None,
        },
        "targetFinalOutcome": target.get("WIN"),
        "scoreboardKeys": sorted(set().union(*(p.keys() for p in participants))),
        "scoreboardValueTypes": sorted({type(v).__name__ for p in participants for v in p.values()}),
    })
    return result, evidence


def import_directory(replays: Path, riot_id: str, region: str) -> tuple[dict, dict]:
    if riot_id.count("#") != 1:
        raise ValueError("Riot ID must have one # delimiter")
    raw_name, raw_tag = riot_id.split("#")
    name, tag = canonical_name(raw_name), canonical_tag(raw_tag)
    if not name or not tag or not re.fullmatch(r"[A-Z0-9]+", region):
        raise ValueError("Invalid account or region")
    now = dt.datetime.now(dt.timezone.utc).isoformat()
    matches, files = [], []
    for path in sorted(replays.glob("*.rofl")):
        try:
            match, evidence = normalize_match(path, region, name, tag)
            if match:
                matches.append(match)
            files.append(evidence)
        except (ValueError, KeyError, UnicodeError, OSError, struct.error):
            files.append({"file": path.name, "status": "excluded", "reason": "invalid or unsupported plaintext metadata"})
    identities = {f["matchedIdentitySHA256"] for f in files if f.get("status") == "included" and f.get("matchedIdentitySHA256")}
    if len(identities) > 1:
        raise ValueError("Ambiguous account: matching Riot ID has multiple local identifiers")
    if len({m["id"] for m in matches}) != len(matches):
        raise ValueError("Duplicate match identifiers")
    source = {"url": "local:League-of-Legends-Replays/plaintext-final-metadata", "label": "Local saved ROFL2 replay final scoreboards"}
    dataset = {"schemaVersion": 1, "retrievedAt": now, "source": source, "matches": matches}
    manifest = {
        "schemaVersion": 1, "retrievedAt": now, "source": source,
        "sourceDirectory": str(replays.resolve()), "requestedRiotID": riot_id,
        "canonicalMatchingRule": "NFC normalization, case folding, and whitespace adjacent to the # delimiter only; region checked against filename prefix",
        "sourceFormatReference": "https://github.com/Toastaspiring/ROFL-X/blob/main/docs/ROFL_FORMAT.md",
        "readBoundary": "Only the ROFL2 fixed header/version and length-delimited plaintext JSON footer; no replay chunks, decompression, decryption or game access",
        "filesScanned": len(files), "matchesIncluded": len(matches), "files": files,
        "limitations": CHRONOLOGY_LIMITATIONS,
    }
    return dataset, manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--replays", required=True, type=Path)
    parser.add_argument("--riot-id", required=True)
    parser.add_argument("--region", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    repo = Path(__file__).resolve().parent.parent
    destination = args.output.resolve()
    if destination == repo or repo in destination.parents:
        parser.error("Individual match exports must be outside this distributable checkout")
    dataset, manifest = import_directory(args.replays, args.riot_id, args.region.upper())
    destination.mkdir(parents=True, exist_ok=True)
    for name, value in [("matches.json", dataset), ("source-manifest.json", manifest)]:
        path = destination / name
        path.write_text(json.dumps(value, indent=2) + "\n")
        path.chmod(0o600)
    print(json.dumps({"filesScanned": manifest["filesScanned"], "matchesIncluded": len(dataset["matches"]),
                      "patches": dict(collections.Counter(m["patch"] for m in dataset["matches"])),
                      "output": str(destination)}))


if __name__ == "__main__":
    main()
