#!/usr/bin/env python3
"""Builds Profiteer's recipe database from the game's own data tables.

The game only tells an addon about recipes the current character knows, so to
price every recipe Profiteer ships a static copy of them all. This reads the
game's DB2 tables, exported as CSV from wago.tools, and writes Lua data files:

    addons/Profiteer/Data/Recipes.lua   every crafting recipe that makes an item
    addons/Profiteer/Data/Items.lua     names, quality, binding and vendor prices
                                        of every item those recipes use or make

To bring the data up to the game's latest build (downloads the CSVs into
tools/data/wago/<build>/ if they aren't there yet, and rewrites the data files
only if a recipe or item changed):

    python tools/recipes.py update

Or for a given build, or from CSVs you downloaded yourself:

    python tools/recipes.py update --build 1.60.1.71139
    python tools/recipes.py build --csv-dir <folder> --build 1.60.1.71139
"""
from __future__ import annotations

import argparse
import csv
import json
import sys
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT_DIR = REPO / "addons" / "Profiteer" / "Data"
CSV_ROOT = REPO / "tools" / "data" / "wago"

PRODUCT = "wowf"   # WoW: Forever
TABLES = [
    "SkillLine", "SkillLineAbility", "SpellEffect", "SpellReagents", "ItemSparse", "ItemEffect", "ItemXItemEffect",
    "SpellCooldowns", "SpellCategories", "SpellCategory", "SpellCastingRequirements", "SpellFocusObject",
]
CSV_URL = "https://wago.tools/db2/{table}/csv?build={build}"
LATEST_URL = "https://wago.tools/api/builds/{product}/latest"
USER_AGENT = "wow-addons recipe updater (tools/recipes.py)"

# Skill lines whose recipes make items. Mining is here for smelting (bars).
PROFESSIONS = {
    129: "First Aid",
    164: "Blacksmithing",
    165: "Leatherworking",
    171: "Alchemy",
    185: "Cooking",
    186: "Mining",
    197: "Tailoring",
    202: "Engineering",
    333: "Enchanting",
}

EFFECT_CREATE_ITEM = 24
ITEM_EFFECT_ON_LEARN = 6   # an item effect that teaches its spell when used
MAX_REAGENTS = 8

# Reagents that vendors sell. Vendor stock lists are server-side and not in the
# game's tables, so this list is kept by hand; the addon also learns prices
# from every merchant you open, which catches anything missing here.
VENDOR_ITEMS = {
    # Threads
    2320, 2321, 4291, 8343, 14341,
    # Dyes and bleach
    2324, 2325, 2604, 2605, 4340, 4341, 4342, 6260, 6261, 10290,
    # Vials
    3371, 3372, 8925, 18256,
    # Smithing
    2880, 3466, 3857, 18567,
    # Leatherworking
    4289,
    # Engineering
    4399, 4400, 10647, 10648,
    # Enchanting
    4470, 6217, 11291,
    # Cooking
    159, 1179, 2596, 2678, 2692, 2894, 3713, 17194,
}


@dataclass
class Recipe:
    spell: int
    profession: int
    item: int
    count: int
    yellow: int   # skill where it turns yellow (fewer skill-ups)
    grey: int     # skill where it gives no more skill-ups
    reagents: list[tuple[int, int]] = field(default_factory=list)
    taught_by: int | None = None   # the recipe item (pattern, plans...) that teaches it
    cooldown: int = 0              # seconds before it can be crafted again
    cooldown_group: str | None = None   # recipes sharing the cooldown, e.g. "Transmute - Alchemy"
    station: str | None = None     # where it must be crafted, e.g. "Anvil", "Moonwell"


@dataclass
class Item:
    id: int
    name: str
    quality: int
    bind: int
    sell: int            # what a vendor pays for one
    vendor_buy: int | None = None   # what a vendor charges for one, if sold


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def load_tables(csv_dir: Path) -> dict[str, list[dict[str, str]]]:
    missing = [t for t in TABLES if not (csv_dir / f"{t}.csv").exists()]
    if missing:
        raise SystemExit(f"missing in {csv_dir}: " + ", ".join(f"{t}.csv" for t in missing))
    return {t: read_csv(csv_dir / f"{t}.csv") for t in TABLES}


def num(value: str | None) -> int:
    """DB2 numbers, some exported as floats ("2.0") and some empty."""
    if not value:
        return 0
    return int(float(value))


def build(tables: dict[str, list[dict[str, str]]]) -> tuple[list[Recipe], dict[int, Item]]:
    items_by_id = {num(r["ID"]): r for r in tables["ItemSparse"]}

    # spell -> (effect index, item, count); a spell's first create-item effect wins.
    created: dict[int, tuple[int, int, int]] = {}
    for e in tables["SpellEffect"]:
        if num(e["Effect"]) != EFFECT_CREATE_ITEM:
            continue
        spell, index = num(e["SpellID"]), num(e["EffectIndex"])
        if spell not in created or index < created[spell][0]:
            created[spell] = (index, num(e["EffectItemType"]), num(e["EffectBasePointsF"]))

    reagents: dict[int, list[tuple[int, int]]] = {}
    for r in tables["SpellReagents"]:
        pairs = []
        for i in range(MAX_REAGENTS):
            item, count = num(r.get(f"Reagent_{i}")), num(r.get(f"ReagentCount_{i}"))
            if item > 0 and count > 0:
                pairs.append((item, count))
        reagents[num(r["SpellID"])] = pairs

    recipes: dict[int, Recipe] = {}
    for a in tables["SkillLineAbility"]:
        profession, spell = num(a["SkillLine"]), num(a["Spell"])
        if profession not in PROFESSIONS or spell in recipes or spell not in created:
            continue
        _, item, count = created[spell]
        parts = reagents.get(spell, [])
        # Recipes for items or reagents that aren't in the game are leftovers.
        if item not in items_by_id or not parts or any(p not in items_by_id for p, _ in parts):
            continue
        recipes[spell] = Recipe(
            spell=spell,
            profession=profession,
            item=item,
            count=max(count, 1),
            yellow=num(a["TrivialSkillLineRankLow"]),
            grey=num(a["TrivialSkillLineRankHigh"]),
            reagents=parts,
        )

    # Recipe items: patterns, plans, formulas... that teach a recipe when used.
    effects = {num(e["ID"]): e for e in tables["ItemEffect"]}
    for link in tables["ItemXItemEffect"]:
        effect = effects.get(num(link["ItemEffectID"]))
        if not effect or num(effect["TriggerType"]) != ITEM_EFFECT_ON_LEARN:
            continue
        recipe, item = recipes.get(num(effect["SpellID"])), num(link["ItemID"])
        if recipe and item in items_by_id and (recipe.taught_by is None or item < recipe.taught_by):
            recipe.taught_by = item

    # Cooldowns (transmutes, Mooncloth...). A category cooldown is shared by
    # every spell in the category, like all transmutes.
    category_names = {num(c["ID"]): c["Name_lang"] for c in tables["SpellCategory"]}
    categories = {num(c["SpellID"]): num(c["Category"]) for c in tables["SpellCategories"]
                  if num(c["DifficultyID"]) == 0}
    for c in tables["SpellCooldowns"]:
        recipe = recipes.get(num(c["SpellID"]))
        if not recipe or num(c["DifficultyID"]) != 0:
            continue
        own, shared = num(c["RecoveryTime"]), num(c["CategoryRecoveryTime"])
        recipe.cooldown = max(own, shared) // 1000
        if shared > 0 and categories.get(recipe.spell):
            recipe.cooldown_group = category_names.get(categories[recipe.spell]) or None

    # Crafting stations: anvils, forges, cooking fires, moonwells...
    station_names = {num(f["ID"]): f["Name_lang"] for f in tables["SpellFocusObject"]}
    for c in tables["SpellCastingRequirements"]:
        recipe = recipes.get(num(c["SpellID"]))
        focus = num(c.get("RequiresSpellFocus"))
        if recipe and focus > 0 and station_names.get(focus):
            recipe.station = station_names[focus]

    used = {r.item for r in recipes.values()} | {p for r in recipes.values() for p, _ in r.reagents}
    used |= {r.taught_by for r in recipes.values() if r.taught_by}
    items = {}
    for item_id in sorted(used):
        row = items_by_id[item_id]
        vendor_buy = None
        if item_id in VENDOR_ITEMS and num(row["BuyPrice"]) > 0:
            # BuyPrice is for a vendor stack (e.g. 5 vials), not one item.
            vendor_buy = max(1, round(num(row["BuyPrice"]) / max(1, num(row["VendorStackCount"]))))
        items[item_id] = Item(
            id=item_id,
            name=row["Display_lang"],
            quality=num(row["OverallQualityID"]),
            bind=num(row["Bonding"]),
            sell=num(row["SellPrice"]),
            vendor_buy=vendor_buy,
        )
    return sorted(recipes.values(), key=lambda r: r.spell), items


def lua_string(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


HEADER = "-- Generated by tools/recipes.py from build {build}. Don't edit by hand.\nlocal _, ns = ...\nns.Data = ns.Data or {{}}\n"


def render_recipes(recipes: list[Recipe], build_id: str) -> str:
    lines = [HEADER.format(build=build_id), f'ns.Data.BUILD = "{build_id}"\n', "ns.Data.Professions = {"]
    for pid, name in sorted(PROFESSIONS.items()):
        lines.append(f"\t[{pid}] = {lua_string(name)},")
    lines += [
        "}\n",
        "-- [spell] = { profession, item, count, yellow, grey, reagent, count, reagent, count, ... }",
        "ns.Data.Recipes = {",
    ]
    for r in recipes:
        fields = [r.profession, r.item, r.count, r.yellow, r.grey] + [n for pair in r.reagents for n in pair]
        lines.append(f"\t[{r.spell}] = {{ {', '.join(map(str, fields))} }},")
    lines += ["}\n", "-- [recipe item] = the spell it teaches", "ns.Data.RecipeItems = {"]
    for r in sorted((r for r in recipes if r.taught_by), key=lambda r: r.taught_by):
        lines.append(f"\t[{r.taught_by}] = {r.spell},")
    lines += ["}\n", "-- [spell] = { cooldown in seconds, shared cooldown group or false }", "ns.Data.Cooldowns = {"]
    for r in recipes:
        if r.cooldown > 0:
            group = lua_string(r.cooldown_group) if r.cooldown_group else "false"
            lines.append(f"\t[{r.spell}] = {{ {r.cooldown}, {group} }},")
    lines += ["}\n", "-- [spell] = the station it must be crafted at", "ns.Data.Stations = {"]
    for r in recipes:
        if r.station:
            lines.append(f"\t[{r.spell}] = {lua_string(r.station)},")
    lines.append("}\n")
    return "\n".join(lines)


def render_items(items: dict[int, Item], build_id: str) -> str:
    lines = [
        HEADER.format(build=build_id),
        "-- [item] = { name, quality, bind, vendor sell price, vendor buy price or false }",
        "ns.Data.Items = {",
    ]
    for item in items.values():
        buy = item.vendor_buy if item.vendor_buy is not None else "false"
        lines.append(
            f"\t[{item.id}] = {{ {lua_string(item.name)}, {item.quality}, {item.bind}, {item.sell}, {buy} }},"
        )
    lines.append("}\n")
    return "\n".join(lines)


def without_build(text: str, build_id: str) -> str:
    """The data in a rendered file, ignoring which build it was made from."""
    return "\n".join(line for line in text.splitlines() if build_id not in line)


def current_build(out_dir: Path = OUT_DIR) -> str | None:
    path = out_dir / "Recipes.lua"
    if not path.exists():
        return None
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("ns.Data.BUILD = "):
            return line.split('"')[1]
    return None


def write(recipes: list[Recipe], items: dict[int, Item], build_id: str, out_dir: Path = OUT_DIR,
          only_if_changed: bool = False) -> bool:
    """Writes the data files. With only_if_changed, leaves them alone (and
    returns False) when no recipe or item differs from what's there, so a new
    build with the same recipes doesn't make a change to commit."""
    files = {"Recipes.lua": render_recipes(recipes, build_id), "Items.lua": render_items(items, build_id)}
    if only_if_changed:
        old_build = current_build(out_dir)
        if old_build and all(
            (out_dir / name).exists()
            and without_build((out_dir / name).read_text(encoding="utf-8"), old_build)
            == without_build(text, build_id)
            for name, text in files.items()
        ):
            return False
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, text in files.items():
        (out_dir / name).write_text(text, encoding="utf-8", newline="\n")
    return True


def fetch(url: str, timeout: int = 120) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read()


def latest_build(product: str = PRODUCT) -> str:
    return json.loads(fetch(LATEST_URL.format(product=product)))["version"]


def download(build_id: str, csv_root: Path = CSV_ROOT) -> Path:
    """Downloads the build's CSVs into csv_root/<build>/, skipping any already there."""
    folder = csv_root / build_id
    folder.mkdir(parents=True, exist_ok=True)
    for table in TABLES:
        path = folder / f"{table}.csv"
        if path.exists():
            continue
        data = fetch(CSV_URL.format(table=table, build=build_id))
        partial = path.with_suffix(".part")
        partial.write_bytes(data)
        partial.replace(path)   # only complete files get the .csv name
        print(f"downloaded {table}.csv ({len(data):,} bytes)")
    return folder


def summary(recipes: list[Recipe], items: dict[int, Item]) -> str:
    by_prof: dict[str, int] = {}
    for r in recipes:
        by_prof[PROFESSIONS[r.profession]] = by_prof.get(PROFESSIONS[r.profession], 0) + 1
    lines = [f"{len(recipes)} recipes, {len(items)} items"]
    lines += [f"  {name}: {n}" for name, n in sorted(by_prof.items())]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    urls = sub.add_parser("urls", help="list the CSV download links for a build")
    urls.add_argument("--build", required=True)
    b = sub.add_parser("build", help="write the Lua data files from downloaded CSVs")
    b.add_argument("--csv-dir", type=Path, required=True)
    b.add_argument("--build", required=True, help="the build the CSVs are from, e.g. 1.60.1.71139")
    b.add_argument("--out", type=Path, default=OUT_DIR)
    u = sub.add_parser("update", help="download a build's CSVs (default: the latest) and update the data if it changed")
    u.add_argument("--build", help="default: the latest build of the game")
    u.add_argument("--out", type=Path, default=OUT_DIR)
    sub.add_parser("latest", help="print the game's latest build")
    args = parser.parse_args(argv)

    if args.command == "urls":
        for t in TABLES:
            print(f"{t}.csv  {CSV_URL.format(table=t, build=args.build)}")
        return 0
    if args.command == "latest":
        print(latest_build())
        return 0
    if args.command == "update":
        build_id = args.build or latest_build()
        print(f"build {build_id} (data is from {current_build(args.out) or 'nothing yet'})")
        recipes, items = build(load_tables(download(build_id)))
        if write(recipes, items, build_id, args.out, only_if_changed=True):
            print(f"updated {args.out}\n" + summary(recipes, items))
        else:
            print("no recipe or item changes; data files left as they are")
        return 0

    recipes, items = build(load_tables(args.csv_dir))
    write(recipes, items, args.build, args.out)
    print(f"wrote {args.out}\n" + summary(recipes, items))
    return 0


if __name__ == "__main__":
    sys.exit(main())
