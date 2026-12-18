#!/usr/bin/env python3
"""Install a verified, previously downloaded ARAM Mayhem report. No network access."""
import argparse
import fcntl
import json
import os
import re
import shutil
import sys
import tempfile
import unicodedata
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

from public_origins import REPORT_ID, origin

SOURCE = origin("report")
WINDOW = "recent7"
SEASON = "season3"
CHAMPION_STATS = ("games", "winRate", "pickRate", "selectionRate", "shareRate",
                  "personalGames", "baseGames", "reverseSelectionRate")
ITEM_STATS = ("games", "winRate", "pickRate")
PAIR_STATS = ("games", "winRate", "pickRate", "pairLabel", "leftShareRate", "rightShareRate", "baseGames")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    return json.loads(path.read_bytes())


def timestamp(value):
    stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(stamp.tzinfo is not None, "Missing time zone in snapshot timestamp")
    return stamp


def normalized(name):
    return "".join(unicodedata.normalize("NFC", name).casefold().split())


def window_metadata(report, availability, meta, catalog):
    family = re.fullmatch(r"(\d+\.\d+)(?:\.\d+)?", catalog["patch"])
    require(family is not None, "Invalid catalog patch")
    require(meta["source"] == SOURCE and meta["siteGeneratedAt"] == report["generatedAt"],
            "Source metadata does not match the published report")
    require(availability["queueId"] == 2400 and availability["season"] == SEASON,
            "Expected a season 3 ARAM Mayhem availability snapshot")
    period = report["dailyReport"][WINDOW]
    start, end = (date.fromisoformat(period[k]) for k in ("currentStart", "currentEnd"))
    require(period["label"] == WINDOW and end - start == timedelta(days=6),
            "The report must explicitly cover seven consecutive days")
    require(report["dailyReport"]["latestDay"] == availability["endDay"] == end.isoformat(),
            "Availability and tier reports end on different dates")
    days, values = availability["days"], availability["patchByDay"]
    require(len(days) == len(values) == len(set(days)), "Ambiguous source patch calendar")
    calendar = dict(zip(days, values))
    patch = family[1]
    require(all(calendar.get((start + timedelta(days=i)).isoformat()) == patch for i in range(7)),
            f"These seven days do not all belong to catalog patch {patch}")
    published_patch = availability["windows"]["patch"]["R"]
    require(published_patch["patch"] == patch and
            date.fromisoformat(published_patch["from"]) <= start <= end <= date.fromisoformat(published_patch["to"]),
            "The source patch interval does not cover the selected report")
    return {"source": REPORT_ID, "queueID": 2400, "catalogPatch": patch, "window": WINDOW,
            "startDay": start.isoformat(), "endDay": end.isoformat(), "publishedAt": report["generatedAt"]}


def verified_pool(raw, filename_prefix, pool, metadata):
    block = read(raw / f"{filename_prefix}-{WINDOW}-{pool}-{SEASON}.json")
    require(block["ok"] is True and block["range"] == WINDOW and block["season"] == SEASON and block["poolKey"] == pool,
            f"{pool} has a mismatched source, season or window")
    # Endpoints are generated independently. Their reporting day is Korean local time.
    korea = timezone(timedelta(hours=9))
    report_day = timestamp(metadata["publishedAt"]).astimezone(korea).date()
    pool_day = timestamp(block["generatedAt"]).astimezone(korea).date()
    require(pool_day == report_day and pool_day >= date.fromisoformat(metadata["endDay"]),
            f"{pool} comes from another publication day")
    return block


def catalog_mapping(rows, catalog, pool_rows):
    site_map, entries, used_ids, rank_order = {}, {}, set(), {}
    reference = {row["id"]: (row["games"], row["wins"], row["value"]) for row in pool_rows}
    require(len(reference) == len(pool_rows) and rows, "Missing or duplicate overall source observations")
    for row in rows:
        site_id, game_id = row["id"], row["value"]
        site_key, key = str(site_id), str(game_id)
        require(type(site_id) is int and type(game_id) is int and site_id > 0 and game_id > 0
                and site_key not in site_map and key not in used_ids and row.get("rawAugmentId", game_id) == game_id,
                f"Ambiguous augment identity at source ID {site_id}")
        official = catalog["augments"].get(key)
        require(official and official["id"] == game_id and normalized(official["name"]) == normalized(row["name"]),
                f"Augment {site_id} does not match catalog ID and name")
        require(reference.get(site_id) == (row["games"], row["wins"], game_id), f"Overall source mismatch at {site_id}")
        site_map[site_key] = {"gameID": game_id, "name": official["name"]}
        used_ids.add(key)
        # The publisher replaces grades on unreliable rows with a sample warning.
        require(type(row["lowSample"]) is bool, f"Unverified sample status at {site_id}")
        if row["lowSample"] or row["tier"] == "sample":
            continue
        tier, rank, count = str(row["tier"]), row["rank"], row["games"]
        require(tier in ("1", "2", "3", "4", "5") and type(rank) is int and 1 <= rank <= len(rows)
                and rank not in rank_order and type(count) is int and count > 0, f"Invalid tier or rank at {site_id}")
        rank_order[rank] = int(tier)
        entries[key] = {"name": official["name"], "grade": "SABCD"[int(tier) - 1], "sampleCount": count, "rank": rank}
    require(len(site_map) == len(reference) and entries, "Incomplete ranked report")
    tiers = [rank_order[rank] for rank in sorted(rank_order)]
    require(tiers == sorted(tiers), "Published grade order disagrees with published ranks")
    return site_map, entries


def slim_rows(block, columns):
    specs = {spec["n"]: (i, spec["t"]) for i, spec in enumerate(block["cols"])}
    require(block["format"] == "am-slim-1" and block["total"] == len(block["rows"])
            and len(specs) == len(block["cols"]), f"Incomplete {block['poolKey']} compact table")
    selected = [(col, *specs[col]) for col in columns]
    for row in block["rows"]:
        out = {}
        for col, i, mode in selected:
            value = row[i]
            if mode == "o":
                require(type(value) is int and 0 <= value < len(block["dict"]), f"Unknown object reference in {col}")
                value = block["dict"][value]["id"]
            else:
                require(mode == "v", f"Unknown column encoding {mode}")
            out[col] = value
        yield out


def relation_bytes(raw, overlay, kind, pool_name, site_map, metadata):
    filename = kind + "_" + WINDOW + ".json"
    payload = (overlay / filename).read_bytes()
    table = json.loads(payload)
    pairs = kind == "augment_pairs"
    block = verified_pool(raw, "search-pool" if pairs else "combo-full", pool_name, metadata)
    stats = PAIR_STATS if pairs else CHAMPION_STATS if kind == "champion_augment" else ITEM_STATS
    if pairs:
        rows = block["rows"]
    else:
        keys = ("championKey", "augmentKey", "augment") if kind == "champion_augment" else ("augmentKey", "augment", "itemKey", "item")
        rows = slim_rows(block, keys + stats)
    seen = set()
    for row in rows:
        expected = {field: row[field] for field in stats}
        if pairs:
            a, b = row["augmentKeys"]
            key = f"{a}|{b}"
            left, right = row["augments"]
            require(a in site_map and b in site_map and str(left["id"]) == a and str(right["id"]) == b
                    and a != b and key == row["key"], f"Unmapped or inconsistent augment pair {key}")
            expected.update(a=a, b=b, aName=left["localName"], bName=right["localName"])
            actual = table.get(key)
        else:
            augment = str(row["augment"])
            require(augment in site_map and augment == row["augmentKey"], f"Unknown relation augment {augment}")
            if kind == "champion_augment":
                a, b = row["championKey"], augment
            else:
                a, b = augment, str(row["item"])
                require(b == row["itemKey"], f"Inconsistent item ID at {a}|{b}")
            key, actual = (a, b), table.get(a, {}).get(b)
        require(actual == expected and key not in seen, f"{filename} disagrees with the raw report at {key}")
        seen.add(key)
    count = len(table) if pairs else sum(len(rows) for rows in table.values())
    require(seen and len(seen) == count, f"Unexpected extra or missing rows in {filename}")
    return filename, payload, count


def champion_totals_bytes(path):
    payload = path.read_bytes()
    totals = json.loads(payload)
    require(isinstance(totals, dict), f"Expected a champion map in {path.name}")
    for key, row in totals.items():
        require(key.strip() and isinstance(row, dict), f"Invalid champion totals for {key!r}")
        games, wins = row.get("games"), row.get("wins")
        require(type(games) is int and type(wins) is int and games > 0 and 0 <= wins <= games,
                f"Invalid champion totals for {key!r}")
    return path.name, payload, len(totals)


def write_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False), encoding="utf-8")


def install(source, catalog_path, destination):
    raw, overlay = source / "raw", source / "overlay"
    public = read(raw / f"report-public-all-{SEASON}.json")
    require(public["ok"] is True, "Failed source report")
    report, catalog = public["report"], read(catalog_path)
    metadata = window_metadata(report, read(raw / f"augment-availability-{SEASON}.json"), read(overlay / "meta.json"), catalog)
    observed = verified_pool(raw, "search-pool", "observedAugments", metadata)
    site_map, entries = catalog_mapping(report["dailyReport"][WINDOW]["types"]["augment"]["rows"], catalog, observed["rows"])
    relations = [relation_bytes(raw, overlay, kind, pool, site_map, metadata) for kind, pool in
                 [("champion_augment", "observedChampionAugments"), ("augment_pairs", "observedAugmentPairs"),
                  ("augment_item", "observedAugmentItems")]]
    totals = overlay / f"champions_{WINDOW}.json"
    has_totals = totals.exists()
    if has_totals:
        relations.append(champion_totals_bytes(totals))
    manifest = {**metadata, "augmentMap": site_map}
    rankings = {**metadata, "entries": entries}
    summary = len(entries), {name: n for name, _, n in relations}
    destination.parent.mkdir(parents=True, exist_ok=True)
    library = destination.parent / ("." + destination.name + "-snapshots")
    library.mkdir(mode=0o700, exist_ok=True)
    require(library.is_dir() and not library.is_symlink(), "Expected a real snapshot library directory")
    with (library / ".install.lock").open("a") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        if os.path.lexists(destination):
            require(destination.is_symlink() and destination.resolve().parent == library.resolve(),
                    f"Preserved an existing unmanaged destination: {destination}")
            previous = read(destination / "manifest.json")
            require(timestamp(previous["publishedAt"]) <= timestamp(metadata["publishedAt"]),
                    f"Preserved a newer snapshot at {destination}")
            if (previous == manifest and read(destination / "overall-tiers.json") == rankings and
                    (destination / totals.name).exists() == has_totals and
                    all((destination / filename).read_bytes() == payload for filename, payload, _ in relations)):
                return summary
        snapshot = Path(tempfile.mkdtemp(prefix="snapshot-", dir=library))
        published = False
        try:
            write_json(snapshot / "manifest.json", manifest)
            write_json(snapshot / "overall-tiers.json", rankings)
            for filename, payload, _ in relations:
                (snapshot / filename).write_bytes(payload)
            with tempfile.TemporaryDirectory(dir=destination.parent) as link_dir:
                link = Path(link_dir) / "current"
                link.symlink_to(os.path.relpath(snapshot, destination.parent), target_is_directory=True)
                os.replace(link, destination)
                published = True
        finally:
            if not published:
                shutil.rmtree(snapshot)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Local directory containing raw/ and overlay/")
    parser.add_argument("--catalog", required=True, type=Path, help="Mayhem Coach catalog JSON for the active patch")
    parser.add_argument("--destination", required=True, type=Path, help="Local path read by Mayhem Coach")
    args = parser.parse_args()
    try:
        grades, counts = install(args.source, args.catalog, args.destination)
    except (OSError, ValueError, TypeError, KeyError, IndexError) as error:
        sys.exit(f"Import failed: {error}")
    print(f"Installed {grades} overall grades at {args.destination}")
    for filename, count in counts.items():
        print(f"  {filename}: {count:,} records")


if __name__ == "__main__":
    main()
