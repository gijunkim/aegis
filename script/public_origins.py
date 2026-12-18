"""Read the app's fixed public origins for the offline comparison utilities."""
import json
import plistlib
import re
from functools import lru_cache
from pathlib import Path

REPORT_ID = "aggregate-v1"
_PATH = Path(__file__).resolve().parents[1] / "App/RiftCore/Resources/PublicOrigins.plist"
_ORIGINS = plistlib.loads(_PATH.read_bytes())
_RESOURCES = Path(__file__).resolve().parents[1] / "App/MayhemDomainCore/Resources"


def origin(key):
    value = _ORIGINS[key]
    if not re.fullmatch(r"https://[a-z0-9.-]+\.[a-z]{2,}", value):
        raise ValueError("Invalid public data origin")
    return value


@lru_cache(maxsize=1)
def _vocabulary():
    roster = json.loads((_RESOURCES / "mayhem-meta-priors.json").read_bytes())["championWR"]
    augments = json.loads((_RESOURCES / "augment-item-guide.json").read_bytes())["entries"]
    return frozenset(roster) | {"monkeyking"}, {a["id"]: a["name"] for a in augments}


def public_champion(value):
    return (isinstance(value, str) and value.isascii() and value.isalnum()
            and value.lower() in _vocabulary()[0])


def public_card(ident, name):
    return type(ident) is int and isinstance(name, str) and _vocabulary()[1].get(ident) == name
