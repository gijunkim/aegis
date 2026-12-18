#!/usr/bin/env python3
"""Freeze only public static game assets needed by a normalized offline dataset.

No account/game endpoints. A failed family is omitted atomically and recorded;
no mixture of patch families is substituted. Existing files must parse as JSON.
"""
import argparse
import concurrent.futures
import datetime
import hashlib
import json
import pathlib
import urllib.request


def fetch(url, target):
    target = pathlib.Path(target)
    if target.exists():
        if not 0 < target.stat().st_size <= 40_000_000:
            raise ValueError(f"Oversize cached file: {target}")
        data = target.read_bytes()
        json.loads(data)
        return data
    request = urllib.request.Request(url, headers={"User-Agent": "Aegis-offline-history-eval/1"})
    with urllib.request.urlopen(request, timeout=45) as response:
        if response.status != 200:
            raise ValueError(f"HTTP {response.status}: {url}")
        data = response.read(40_000_001)
    if len(data) > 40_000_000:
        raise ValueError(f"Oversize response: {url}")
    json.loads(data)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", required=True, type=pathlib.Path)
    parser.add_argument("--directory", required=True, type=pathlib.Path)
    args = parser.parse_args()
    directory = args.directory.resolve()
    directory.mkdir(parents=True, exist_ok=True)
    dataset = json.loads(args.dataset.read_text())
    versions_url = "https://ddragon.leagueoflegends.com/api/versions.json"
    versions = json.loads(fetch(versions_url, directory / "versions.json"))
    catalogs, failures, optional_failures, files = [], [], [], []
    families = sorted({".".join(m["patch"].split(".")[:2]) for m in dataset["matches"] if m.get("patch")})
    for family in families:
        patches = [p for p in versions if ".".join(p.split(".")[:2]) == family]
        if not patches:
            failures.append({"family": family, "error": "No exact Data Dragon patch family"})
            continue
        patch = patches[0]
        dd = f"https://ddragon.leagueoflegends.com/cdn/{patch}/data/en_US/"
        cd = f"https://raw.communitydragon.org/{family}/game/"
        urls = {"itemData": dd + "item.json", "championData": dd + "champion.json",
                "kiwiData": cd + "maps/modespecificdata/kiwi.bin.json",
                "stringData": cd + "en_us/data/menu/en_us/lol.stringtable.json",
                "mapData": cd + "data/maps/shipping/map12/map12.bin.json", "shopData": cd + "items.cdtb.bin.json"}
        spec = {"patch": patch, "assetPatch": family, "championDetails": {}, "championBins": {}, "sourceURLs": {}}
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
                jobs = {key: pool.submit(fetch, url, directory / patch / (key + ".json")) for key, url in urls.items()}
                data = {key: future.result() for key, future in jobs.items()}
            for key, raw in data.items():
                path = f"{patch}/{key}.json"
                spec[key] = path; spec["sourceURLs"][path] = urls[key]
                files.append({"path": path, "url": urls[key], "sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)})
            for key in ["itemData", "championData"]:
                if json.loads(data[key])["version"] != patch:
                    raise ValueError(f"Data Dragon content version mismatch: {patch}")
        except Exception as error:
            failures.append({"family": family, "error": str(error)})
            print(f"Incomplete {family}: {error}", flush=True)
            continue
        champions = json.loads(data["championData"])["data"]
        by_key = {name.lower(): name for name in champions}
        by_id = {int(record["key"]): name for name, record in champions.items()}
        matches = [m for m in dataset["matches"] if ".".join(m.get("patch", "").split(".")[:2]) == family]
        def champion_file(p):
            return by_key.get(p.get("championKey", "").lower()) or by_id.get(p.get("championID"))
        roster = {champion_file(p) for m in matches for p in m["participants"]} - {None}
        own = {champion_file(p) for m in matches for p in m["participants"] if p["ref"] == m["playerRef"]} - {None}
        optional = [(name, "championDetails", dd + f"champion/{name}.json", f"{patch}/champions/{name}.json") for name in sorted(roster)]
        optional += [(name, "championBins", cd + f"data/characters/{name.lower()}/{name.lower()}.bin.json", f"{patch}/bins/{name}.json") for name in sorted(own)]
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            jobs = [(job, pool.submit(fetch, job[2], directory / job[3])) for job in optional]
            for (name, kind, url, path), future in jobs:
                try:
                    raw = future.result()
                    spec[kind][name] = path; spec["sourceURLs"][path] = url
                    files.append({"path": path, "url": url, "sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)})
                except Exception as error:
                    optional_failures.append({"patch": patch, "champion": name, "kind": kind, "error": str(error)})
        catalogs.append(spec)
        print(f"Frozen {patch}: {len(spec['championDetails'])} champion kits, {len(spec['championBins'])} own spell sources", flush=True)
        # Write progress so an interrupted optional later family does not lose prior results.
        (directory / "sources.json").write_text(json.dumps({"catalogs": catalogs, "guides": [], "controlledCatalogPatch": catalogs[-1]["patch"]}, indent=2))
    manifest = {"retrievedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(), "completeCatalogs": [s["patch"] for s in catalogs], "failures": failures, "optionalFailures": optional_failures, "files": files}
    (directory / "fetch-manifest.json").write_text(json.dumps(manifest, indent=2))
    if not catalogs:
        raise SystemExit("No complete catalog family could be frozen")


if __name__ == "__main__":
    main()
