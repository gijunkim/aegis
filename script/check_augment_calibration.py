"""Verify the bundled estimates against offline game and observation exports. No network or writes."""

import argparse
import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "App/MayhemDomainCore/Resources"


def read(path):
    with path.open(encoding="utf-8") as stream:
        return json.load(stream)


def require(ok, label):
    if not ok:
        raise ValueError(label)


def verify_guide(catalog, rules, items):
    entries = read(RESOURCES / "augment-item-guide.json")["entries"]
    shop = read(ROOT / "Tests/MayhemAppTests/Fixtures/roster-shop-16.23.json")["items"]
    guide = {str(row["id"]): row for row in entries}
    require(len(guide) == len(entries), "Duplicate card identity")
    # The later card remains gated on the named live catalog entry.
    require(guide.keys() - catalog.keys() == {"2134"} and guide["2134"]["name"] == "Surge Field",
            "Unknown patch exception")
    for key, card in catalog.items():
        require(card["rule_id"] == rules[key]["AugmentNameId"], f"Rule identity mismatch for {key}")
        require(guide[key]["name"] == card["name_en"], f"Guide identity mismatch for {key}")
    references = {str(item) for row in entries for item in row["items"]}
    for key in references:
        require(items[key]["name"] == shop[key]["name"] and shop[key]["isMayhemShopVerified"],
                f"Unverified item reference {key}")
    return len(references)


def verify_champions(roster, priors):
    seen = set()
    for name, champion in roster.items():
        key = "wukong" if name == "monkeyking" else name
        for row in champion["augments"]:
            card = str(row["id"])
            delta, games, rate = priors[key][card]
            expected = (row["wr"] - row["base"]) * games / (games + 100)
            require(games == row["games"] and rate == row["wr"] and abs(delta - expected) <= 0.005001,
                    f"Champion estimate mismatch for {key}/{card}")
            seen.add((key, card))
    require(seen == {(key, card) for key, table in priors.items() for card in table}, "Unmatched champion rows")
    return len(seen)


def calibration(observations, priors, catalog):
    cards = {str(row["id"]): row for row in observations}
    require(len(cards) == len(observations), "Duplicate observations")
    rates = {}
    for key, card in cards.items():
        require(card["name"] == catalog[key]["name_en"], f"Sample identity mismatch for {key}")
        for partner in card["best_copicks"] + card["most_copicks"]:
            pair = "|".join(map(str, sorted([card["id"], partner["id"]])))
            if pair not in priors["empiricalPairs"]:
                continue
            delta, games = priors["empiricalPairs"][pair]
            require(abs(delta - partner["diff"] * games / (games + 180)) <= 0.005001, f"Pair lift mismatch {pair}")
            require(rates.setdefault(pair, partner["wr"]) == partner["wr"], f"Inconsistent outcomes {pair}")
    require(rates.keys() == priors["empiricalPairs"].keys(), "Unmatched pair rows")

    slots = {key: sorted(map(int, card["slots"])) for key, card in cards.items() if 0 < len(card["slots"]) < 4}
    centers = {i: statistics.median(card["slots"][str(i)]["diff"] for card in observations if len(card["slots"]) == 4)
               for i in range(1, 5)}
    timing = {}
    for key, observed in slots.items():
        card = cards[key]
        curve = [0.0] * 4
        for i in observed:
            row = card["slots"][str(i)]
            games = round(card["overall"]["games"] * row["share"] / 100)
            if games >= 1000 and row["share"] >= 10:
                curve[i - 1] = round((row["diff"] - centers[i]) * games / (games + 1000), 2)
        if max(map(abs, curve)) >= 0.75:
            timing[key] = curve
    return dict(patch=priors["patch"], names={k: c["name"] for k, c in cards.items()},
                observedSlots=slots, additionalTiming=timing, pairWinRates=rates)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("catalog", "rules", "items", "roster", "observations"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--emit", action="store_true", help="Print rebuilt calibration JSON instead of comparing it.")
    args = parser.parse_args()
    catalog = read(args.catalog)["augments"]
    rules = {str(row["AugmentPlatformId"]): row for row in read(args.rules).values()
             if isinstance(row, dict) and "AugmentPlatformId" in row}
    items = verify_guide(catalog, rules, read(args.items)["data"])
    priors = read(RESOURCES / "mayhem-meta-priors.json")
    count = verify_champions(read(args.roster), priors["championAugments"])
    result = calibration(read(args.observations), priors, catalog)
    if args.emit:
        print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False))
        return
    require(result == read(RESOURCES / "mayhem-augment-calibration.json"), "Calibration resource is stale")
    print(f"Verified {len(catalog)} cards, {items} items, {count} champion rows, "
          f"{len(result['pairWinRates'])} pairs and {len(result['additionalTiming'])} supplemental timing curves.")


if __name__ == "__main__":
    main()
