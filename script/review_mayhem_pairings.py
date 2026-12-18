#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["playwright>=1.50,<2", "xxhash>=3.4,<4"]
# ///
"""Compare a single saved Mayhem player's final augments with the public champion guide.

uv run script/review_mayhem_pairings.py matches.json --match-id NA1-123 --catalog catalogs/16.23.1
uv run script/review_mayhem_pairings.py draven-match-evidence.json --region kr --output review.json

The replay stays local. An isolated, signed-out Chrome window loads the public guide and
uses its search box for each held card. Install Google Chrome or Playwright Chromium.
"""

import argparse
import json
import re
import sys
import tempfile
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit

from public_origins import origin, public_card, public_champion


PLATFORMS = {"BR1": "br", "EUN1": "eune", "EUW1": "euw", "JP1": "jp", "KR": "kr",
             "LA1": "lan", "LA2": "las", "ME1": "me", "NA1": "na", "OC1": "oce",
             "RU": "ru", "SG2": "sg", "TR1": "tr", "TW2": "tw", "VN2": "vn"}
TIER = re.compile(r"OP|S\+?|[ABCDF][+-]?")
BASE = origin("pairingPage")
GUIDE_HOSTS = {urlsplit(origin(key)).netloc for key in ("pairingPage", "pairingRoot")}


def read_json(path):
    with path.open(encoding="utf-8") as data:
        return json.load(data)


def patch_family(value):
    if not isinstance(value, str) or not re.fullmatch(r"\d+\.\d+(?:\.\d+)*", value):
        raise ValueError("Expected a numeric game patch.")
    return ".".join(value.split(".")[:2])


def normalized(name):
    return "".join(ch for ch in name.casefold() if ch.isalnum())


def select_match(source, match_id):
    if not isinstance(source, dict):
        raise ValueError("Expected a normalized history export or match object.")
    matches = source.get("matches", [source])
    if not isinstance(matches, list) or not all(isinstance(m, dict) for m in matches):
        raise ValueError("Malformed normalized match list.")
    if match_id:
        matches = [m for m in matches if m.get("id") == match_id]
    if len(matches) != 1:
        raise ValueError("Select exactly one match using --match-id.")
    match = matches[0]
    if match.get("mode") != "KIWI":
        raise ValueError("Selected match is not ARAM Mayhem.")
    if not re.fullmatch(r"[A-Za-z0-9]+-\d+", match.get("id") or ""):
        raise ValueError("Expected a normalized match ID.")
    patch_family(match.get("patch"))
    players = [p for p in match.get("participants", []) if p.get("ref") == match.get("playerRef")]
    if len(players) != 1 or not match.get("playerRef"):
        raise ValueError("Expected one designated local player.")
    player = players[0]
    if not re.fullmatch(r"[A-Za-z0-9]+", player.get("championKey") or ""):
        raise ValueError("Missing or malformed champion key.")
    ids = player.get("finalAugments", [])
    if not isinstance(ids, list) or not 1 <= len(ids) <= 6 or any(type(i) is not int or i <= 0 for i in ids) or len(ids) != len(set(ids)):
        raise ValueError("Expected one to six unique positive held augment IDs.")
    return match, player


def names_from_catalog(match, player, path):
    key = player["championKey"]
    ids = player["finalAugments"]
    if path is None:
        definitions = match.get("dravenAugmentDefinitions")
        if normalized(key) != "draven" or not isinstance(definitions, dict):
            raise ValueError("Supply --catalog with the matching patch directory or decoded catalog JSON.")
        return "Draven", "Draven", {i: definitions.get(str(i), {}).get("name") for i in ids}
    if not path.is_dir():
        data = read_json(path)
        if patch_family(data["patch"]) != patch_family(match["patch"]):
            raise ValueError("Catalog and match patch families differ.")
        champion = data["champions"].get(normalized(key))
        if not champion:
            raise ValueError("Champion missing from this patch's catalog.")
        # A decoded catalog's key is normalized; replay championKey retains the public slug.
        return key, champion["name"], {i: data["augments"].get(str(i), {}).get("name") for i in ids}

    champions = read_json(path / "championData.json")
    if patch_family(champions["version"]) != patch_family(match["patch"]):
        raise ValueError("Catalog and match patch families differ.")
    champions = [c for c in champions["data"].values() if normalized(c["id"]) == normalized(key)]
    if len(champions) != 1:
        raise ValueError("Champion missing or ambiguous in this patch's catalog.")
    records = read_json(path / "kiwiData.json")
    lists = [v["AugmentList"] for v in records.values() if isinstance(v, dict) and "AugmentList" in v]
    if len(lists) != 1:
        raise ValueError("Expected a single KIWI augment pool.")
    entries = read_json(path / "stringData.json")["entries"]
    names = {}
    for ref in lists[0]:
        card = records.get(ref, {})
        ident = card.get("AugmentPlatformId")
        if ident not in ids or card.get("__type") != "AugmentData" or card.get("Enabled") is False:
            continue
        if ident in names:
            raise ValueError("Duplicate augment ID in the KIWI pool.")
        loc = (card.get("NameTra") or "").lower()
        name = entries.get(loc)
        if not name and loc:
            from xxhash import xxh3_64_intdigest
            name = entries.get("{%010x}" % (xxh3_64_intdigest(loc.encode()) & ((1 << 38) - 1)))
        names[ident] = name
    return champions[0]["id"], champions[0]["name"], {i: names.get(i) for i in ids}


def guide_url(region, champion, card=None):
    params = {"champion": champion}
    if card is not None:
        params["q"] = card
    return f"{BASE}/en/{region}/mayhem?{urlencode(params)}"


def guide_target(url, region, champion, card):
    target = urlsplit(url)
    return (target.scheme == "https" and target.netloc in GUIDE_HOSTS
            and target.path.rstrip("/") == f"/en/{region}/mayhem"
            and parse_qs(target.query) == {"champion": [champion], "q": [card]})


def parse_card(raw, region, champion, name):
    if not guide_target(raw["url"], region, champion, name) or raw["title"] != name:
        raise ValueError("The displayed card does not match the champion filter and card name.")
    if not TIER.fullmatch(raw["tier"] or ""):
        raise ValueError("Champion tier group is missing or unreadable.")
    if not re.fullmatch(r"\d+|\d{1,3}(?:,\d{3})+", raw["picks"] or ""):
        raise ValueError("Published champion pick count is missing or unreadable.")
    partners = []
    if not raw["partners"]:
        raise ValueError("No published partner links or badges could be verified.")
    for item in raw["partners"]:
        partner, badge = item["name"], item["badge"]
        if not partner or not TIER.fullmatch(badge or "") or not guide_target(item["url"], region, champion, partner):
            raise ValueError("One or more synergy names, badges or links could not be verified.")
        partners.append({"name": partner, "badge": badge})
    if len(partners) != len({p["name"] for p in partners}):
        raise ValueError("Duplicate published synergy partners.")
    return {"championTier": raw["tier"], "picks": int(raw["picks"].replace(",", "")), "partners": partners}


# These labels and hierarchy come from the rendered English mobile guide.
# The adjacent section h2 is the champion tier, while the card also has an Overall badge.
READ_CARD = """row => {
    const dl = Array.from(row.querySelectorAll("dt")).find(d => d.textContent.trim() === "Picks");
    const synergies = Array.from(row.querySelectorAll("h4")).find(h => h.textContent.trim() === "Best augment synergies");
    if (!synergies) return null;
    return {url: location.href, title: row.querySelector("h3")?.textContent.trim() || "",
        tier: row.closest("section")?.querySelector("h2")?.textContent.trim() || "",
        picks: dl?.nextElementSibling?.textContent.trim() || "",
        partners: Array.from(synergies.parentElement.querySelectorAll("a")).map(a => {
            const labels = Array.from(a.children).filter(c => c.tagName === "SPAN").map(s => s.textContent.trim());
            return {name: labels[0] || "", badge: labels[1] || "", url: a.href};
        })};
}"""


def inspect_cards(region, champion, display_name, cards):
    if not public_champion(champion) or region not in PLATFORMS.values():
        raise ValueError("Unknown public champion or region")
    # A replay export and even its embedded catalog can contain arbitrary
    # strings. Never put one in a search box unless the shipped ID agrees.
    for card in cards:
        if card["status"] == "pending" and not public_card(card["id"], card["name"]):
            card.update(status="unavailable", name=None, reason="Unverified public card name.")
    if not any(card["status"] == "pending" for card in cards):
        return
    from playwright.sync_api import Error as BrowserError, TimeoutError as BrowserTimeout, sync_playwright

    with sync_playwright() as engine:
        try:
            browser = engine.chromium.launch(channel="chrome")
        except BrowserError:
            browser = engine.chromium.launch()
        try:
            page = browser.new_context(locale="en-US").new_page()
            page.set_default_timeout(8000)
            page.goto(guide_url(region, champion), wait_until="domcontentloaded", timeout=20000)
            page.get_by_text(f"{display_name} tier · by score", exact=True).wait_for()
            search = page.get_by_placeholder("Search augment name...", exact=True)
            for it in cards:
                if it["status"] != "pending":
                    continue
                try:
                    search.fill(it["name"])
                    page.wait_for_url(lambda url: guide_target(url, region, champion, it["name"]))
                    title = page.get_by_role("heading", name=it["name"], exact=True)
                    title.wait_for()
                    row = title.locator("xpath=ancestor::li[1]")
                    if row.get_by_role("button", name="Expand", exact=True).is_visible():
                        row.get_by_role("button", name="Expand", exact=True).click()
                    row.get_by_role("heading", name="Best augment synergies", exact=True).wait_for()
                    data = parse_card(row.evaluate(READ_CARD), region, champion, it["name"])
                    it.update(status="observed", **data)
                except BrowserTimeout:
                    it.update(status="unavailable", reason="The matching rendered card or synergy section did not become available.")
                except (ValueError, BrowserError) as exc:
                    it.update(status="unavailable", reason=str(exc) if isinstance(exc, ValueError) else "The visible card layout could not be verified.")
        finally:
            browser.close()


def make_report(match, player, region, champion, display_name, names, inspect=inspect_cards):
    counts = Counter(name for name in names.values() if isinstance(name, str) and name.strip())
    cards = []
    for ident in player["finalAugments"]:
        name = names.get(ident)
        if isinstance(name, str) and name.strip() and counts[name] == 1:
            cards.append({"id": ident, "name": name, "status": "pending"})
        else:
            cards.append({"id": ident, "name": None, "status": "unavailable", "reason": "Missing or ambiguous patch-local augment name."})
    if any(c["status"] == "pending" for c in cards):
        inspect(region, champion, display_name, cards)
    ids = {c["name"]: c["id"] for c in cards if c["name"]}
    for card in cards:
        card.pop("url", None)
        if card["status"] == "observed":
            card["heldPartners"] = [{"id": ids[p["name"]], **p} for p in card["partners"] if p["name"] in ids and ids[p["name"]] != card["id"]]
    observed = sum(c["status"] == "observed" for c in cards)
    status = "complete" if observed == len(cards) else "partial" if observed else "unavailable"
    return {"status": status, "gamePatch": match["patch"], "champion": display_name,
            "source": {"kind": "pairings", "regionSelector": region, "retrievedAt": datetime.now(timezone.utc).isoformat(),
                       "statsPatch": None, "sampleWindow": None, "sampleRegion": None, "pairCounts": None,
                       "note": "Picks is the displayed champion-card count. Partner badges follow the published order. The site does not specify the underlying region, period, pair denominator or badge formula here."},
            "cards": cards}


def write_report(report, destination):
    result = json.dumps(report, indent=2, ensure_ascii=False) + "\n"
    if destination is None:
        print(result, end="")
        return
    if report["status"] == "unavailable" and destination.exists():
        print(result, end="", file=sys.stderr)
        print("Source unavailable. The previous output was preserved.", file=sys.stderr)
        return
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=destination.parent, prefix=".pairings-",
                                         encoding="utf-8", delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(result)
        temporary.replace(destination)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("history", type=Path)
    parser.add_argument("--match-id")
    parser.add_argument("--catalog", type=Path)
    parser.add_argument("--region", choices=sorted(PLATFORMS.values()))
    parser.add_argument("--output", type=Path, help="Write JSON here instead of standard output.")
    args = parser.parse_args()
    try:
        match, player = select_match(read_json(args.history), args.match_id)
        region = args.region or PLATFORMS.get(match["id"].split("-")[0].upper())
        if not region:
            raise ValueError("Select one of the public guide regions with --region.")
        champion, display_name, names = names_from_catalog(match, player, args.catalog)
        report = make_report(match, player, region, champion, display_name, names)
        write_report(report, args.output)
        return 2 if report["status"] == "unavailable" else 0
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print(f"Could not review this match: {exc}", file=sys.stderr)
    except Exception as exc:
        from playwright.sync_api import Error
        if not isinstance(exc, Error):
            raise
        print("Could not load the signed-out champion guide. Check network access, the selected champion, and the Chrome installation.", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
