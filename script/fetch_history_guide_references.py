#!/usr/bin/env python3
"""Freeze public item guides as comparison-only historical references.

Never sends account or match identifiers. Rejects pages whose displayed patch
does not match the requested family (a publisher may silently ignore older patches).
These pages are captured after the games and must not be fed into a replay as
information known at the historical decision time.
"""
import argparse
import concurrent.futures
import datetime as dt
import hashlib
import json
import re
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from public_origins import origin, public_champion


def valid_pair(champion, patch):
    return public_champion(champion) and isinstance(patch, str) and bool(re.fullmatch(r"[0-9]{1,3}\.[0-9]{1,3}", patch))


def fetch_reference(pair, output):
    champion, patch = pair
    if not valid_pair(champion, patch):
        raise ValueError("Unknown public champion or patch")
    slug = champion.lower()
    path = f"/lol/modes/aram-mayhem/{slug}/items?patch={patch}"
    url = origin("builds") + path
    entry = {"championKey": champion, "patch": patch, "sourceURL": "guide://builds" + path,
             "capturedAt": dt.datetime.now(dt.timezone.utc).isoformat(),
             "usedAsPlannerInput": False,
             "reason": "Captured after the game or game start time unknown; comparison reference only"}
    try:
        request = Request(url, headers={"User-Agent": "Mozilla/5.0", "Accept-Language": "en-US,en;q=0.9"})
        with urlopen(request, timeout=30) as response:
            data = response.read(8_000_001)
            entry.update(statusCode=response.status, redirected=response.url != url)
        if len(data) > 8_000_000:
            raise ValueError("Oversized public page")
        html = data.decode("utf-8")
        titles = re.findall(r"<title>(.*?)</title>", html, re.DOTALL)
        title = titles[0] if len(titles) == 1 else ""
        match = re.search(r"ARAM: Mayhem Build Patch (\d+\.\d+)\b", title)
        displayed_patch = match[1] if match else None
        path = output / f"{slug}-{patch}.html"
        path.write_bytes(data)
        entry.update(htmlPath=str(path.resolve()), bytes=len(data), sha256=hashlib.sha256(data).hexdigest(),
                     displayedPatch=displayed_patch,
                     status="matching_patch" if displayed_patch == patch else "excluded_patch_mismatch")
    except (HTTPError, URLError, TimeoutError, OSError, ValueError, UnicodeError) as error:
        entry.update(status="unavailable", errorType=type(error).__name__)
    return entry


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    dataset = json.loads(args.dataset.read_text())
    pairs = set()
    for match in dataset["matches"]:
        target = next(p for p in match["participants"] if p["ref"] == match["playerRef"])
        champion, patch = target.get("championKey", ""), match.get("patch", "")
        if valid_pair(champion, patch):
            pairs.add((champion, patch))
    if len(pairs) > 50:
        parser.error("Maximum 50 unique champion/patch references per bounded retrieval")
    args.output.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        entries = list(pool.map(lambda pair: fetch_reference(pair, args.output), sorted(pairs)))
    manifest = {"schemaVersion": 1, "entries": entries,
                "guides": [{key: e[key] for key in ["championKey", "patch", "sourceURL", "capturedAt", "htmlPath"]}
                           for e in entries if e["status"] == "matching_patch"]}
    (args.output / "guide-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps({"requested": len(entries), "matchingPatch": len(manifest["guides"]),
                      "excluded": [{"champion": e["championKey"], "patch": e["patch"], "status": e["status"],
                                    "displayedPatch": e.get("displayedPatch")} for e in entries if e["status"] != "matching_patch"]}))


if __name__ == "__main__":
    main()
