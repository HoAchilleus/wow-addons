import csv
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import recipes  # noqa: E402


def write_csv(path: Path, header: list[str], rows: list[list]) -> None:
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(header)
        w.writerows(rows)


ITEM_HEADER = ["ID", "Display_lang", "OverallQualityID", "Bonding", "SellPrice", "BuyPrice", "VendorStackCount"]


@pytest.fixture
def csv_dir(tmp_path):
    """A tiny slice of the game's tables: a few alchemy recipes and their items."""
    write_csv(tmp_path / "SkillLine.csv", ["ID", "DisplayName_lang"], [[171, "Alchemy"]])
    sla = ["ID", "SkillLine", "Spell", "TrivialSkillLineRankLow", "TrivialSkillLineRankHigh"]
    write_csv(tmp_path / "SkillLineAbility.csv", sla, [
        [1, 171, 3170, 60, 100],    # Weak Troll's Blood Elixir
        [2, 171, 3170, 60, 100],    # the same spell listed twice
        [3, 171, 25124, 45, 65],    # Minor Wizard Oil, yield 0 in the data
        [4, 171, 9999, 1, 10],      # makes an item that isn't in the game
        [5, 171, 2330, 55, 95],     # no create-item effect
        [6, 999, 4000, 1, 10],      # not a profession
    ])
    write_csv(tmp_path / "SpellEffect.csv", ["ID", "SpellID", "EffectIndex", "Effect", "EffectItemType", "EffectBasePointsF"], [
        [10, 3170, 0, 24, 3382, "1"],
        [11, 25124, 0, 24, 20744, "0"],
        [12, 9999, 0, 24, 123456, "1"],
        [13, 2330, 0, 6, 0, "0"],
        [14, 4000, 0, 24, 3382, "1"],
    ])
    reag = ["ID", "SpellID"] + [f"Reagent_{i}" for i in range(8)] + [f"ReagentCount_{i}" for i in range(8)]
    write_csv(tmp_path / "SpellReagents.csv", reag, [
        [1, 3170, 2447, 2449, 3371, 0, 0, 0, 0, 0, 1, 2, 1, 0, 0, 0, 0, 0],
        [2, 25124, 10940, 17034, 3371, 0, 0, 0, 0, 0, 2, 1, 1, 0, 0, 0, 0, 0],
        [3, 9999, 2447, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0],
    ])
    write_csv(tmp_path / "ItemSparse.csv", ITEM_HEADER, [
        [3382, "Weak Troll's Blood Elixir", 1, 0, 6, 25, 1],
        [20744, 'Minor "Wizard" Oil', 1, 0, 100, 400, 1],
        [2447, "Peacebloom", 1, 0, 1, 4, 1],
        [2449, "Earthroot", 1, 0, 2, 8, 1],
        [3371, "Empty Vial", 1, 0, 1, 20, 5],      # vendor sells 5 for 20c
        [10940, "Strange Dust", 1, 0, 20, 80, 1],
        [17034, "Maple Seed", 1, 0, 3, 15, 1],
        [8925, "Crystal Vial", 1, 0, 125, 2500, 5],  # not used by these recipes
        [6000, "Recipe: Minor Wizard Oil", 2, 0, 250, 1000, 1],
        [6001, "Elixir That Casts Wizard Oil", 1, 0, 1, 4, 1],
    ])
    effect = ["ID", "LegacySlotIndex", "TriggerType", "SpellID"]
    write_csv(tmp_path / "ItemEffect.csv", effect, [
        [70, 1, 6, 25124],   # learn Minor Wizard Oil
        [71, 0, 0, 25124],   # an on-use effect casting the same spell: not a recipe item
    ])
    write_csv(tmp_path / "ItemXItemEffect.csv", ["ID", "ItemEffectID", "ItemID"], [
        [1, 70, 6000],
        [2, 71, 6001],
    ])
    cooldowns = ["ID", "DifficultyID", "CategoryRecoveryTime", "RecoveryTime", "SpellID"]
    write_csv(tmp_path / "SpellCooldowns.csv", cooldowns, [
        [1, 0, 82800000, 0, 3170],    # a shared 23-hour cooldown
        [2, 0, 0, 3600000, 25124],    # its own 1-hour cooldown
    ])
    write_csv(tmp_path / "SpellCategories.csv", ["ID", "DifficultyID", "Category", "SpellID"], [
        [1, 0, 310, 3170],
        [2, 0, 5, 25124],
    ])
    write_csv(tmp_path / "SpellCategory.csv", ["ID", "Name_lang"], [[310, "Transmute - Alchemy"], [5, "Other"]])
    write_csv(tmp_path / "SpellCastingRequirements.csv", ["ID", "SpellID", "RequiresSpellFocus"], [
        [1, 3170, 9],   # needs an Alchemy Lab
        [2, 25124, 0],
    ])
    write_csv(tmp_path / "SpellFocusObject.csv", ["ID", "Name_lang"], [[9, "Alchemy Lab"]])
    return tmp_path


def test_build_keeps_real_recipes_once(csv_dir):
    built, _ = recipes.build(recipes.load_tables(csv_dir))
    assert [r.spell for r in built] == [3170, 25124]
    elixir = built[0]
    assert (elixir.profession, elixir.item, elixir.count, elixir.yellow, elixir.grey) == (171, 3382, 1, 60, 100)
    assert elixir.reagents == [(2447, 1), (2449, 2), (3371, 1)]


def test_build_treats_zero_yield_as_one(csv_dir):
    built, _ = recipes.build(recipes.load_tables(csv_dir))
    assert built[1].count == 1


def test_items_cover_outputs_and_reagents_only(csv_dir):
    _, items = recipes.build(recipes.load_tables(csv_dir))
    assert sorted(items) == [2447, 2449, 3371, 3382, 6000, 10940, 17034, 20744]


def test_cooldowns(csv_dir, tmp_path):
    built, items = recipes.build(recipes.load_tables(csv_dir))
    assert [(r.cooldown, r.cooldown_group) for r in built] == [(82800, "Transmute - Alchemy"), (3600, None)]
    recipes.write(built, items, "1.60.1.1", tmp_path)
    text = (tmp_path / "Recipes.lua").read_text(encoding="utf-8")
    assert '\t[3170] = { 82800, "Transmute - Alchemy" },' in text
    assert "\t[25124] = { 3600, false }," in text


def test_stations(csv_dir, tmp_path):
    built, items = recipes.build(recipes.load_tables(csv_dir))
    assert [r.station for r in built] == ["Alchemy Lab", None]
    recipes.write(built, items, "1.60.1.1", tmp_path)
    assert '\t[3170] = "Alchemy Lab",' in (tmp_path / "Recipes.lua").read_text(encoding="utf-8")


def test_recipe_items_teach_their_recipe(csv_dir, tmp_path):
    built, items = recipes.build(recipes.load_tables(csv_dir))
    assert [r.taught_by for r in built] == [None, 6000]   # the elixir is from a trainer
    recipes.write(built, items, "1.60.1.1", tmp_path)
    assert "\t[6000] = 25124," in (tmp_path / "Recipes.lua").read_text(encoding="utf-8")


def test_vendor_price_is_per_item(csv_dir):
    _, items = recipes.build(recipes.load_tables(csv_dir))
    assert items[3371].vendor_buy == 4        # 20c for a stack of 5
    assert items[2447].vendor_buy is None     # herbs aren't sold by vendors
    assert items[3382].sell == 6


def test_missing_tables_are_named(tmp_path):
    with pytest.raises(SystemExit, match="SkillLine.csv"):
        recipes.load_tables(tmp_path)


def test_rendered_lua(csv_dir, tmp_path):
    built, items = recipes.build(recipes.load_tables(csv_dir))
    out = tmp_path / "out"
    recipes.write(built, items, "1.60.1.1", out)
    text = (out / "Recipes.lua").read_text(encoding="utf-8")
    assert 'ns.Data.BUILD = "1.60.1.1"' in text
    assert "[3170] = { 171, 3382, 1, 60, 100, 2447, 1, 2449, 2, 3371, 1 }," in text
    item_text = (out / "Items.lua").read_text(encoding="utf-8")
    assert '[20744] = { "Minor \\"Wizard\\" Oil", 1, 0, 100, false },' in item_text
    assert '[3371] = { "Empty Vial", 1, 0, 1, 4 },' in item_text


def test_urls(capsys):
    assert recipes.main(["urls", "--build", "1.60.1.1"]) == 0
    assert "https://wago.tools/db2/SpellReagents/csv?build=1.60.1.1" in capsys.readouterr().out


def test_write_only_if_changed_ignores_the_build(csv_dir, tmp_path):
    built, items = recipes.build(recipes.load_tables(csv_dir))
    out = tmp_path / "out"
    assert recipes.write(built, items, "1.60.1.1", out, only_if_changed=True)   # nothing there yet
    assert recipes.current_build(out) == "1.60.1.1"
    # A new build with the same recipes leaves the files (and their build) alone.
    assert not recipes.write(built, items, "1.60.1.2", out, only_if_changed=True)
    assert recipes.current_build(out) == "1.60.1.1"
    # A changed recipe rewrites them.
    built[0].count = 5
    assert recipes.write(built, items, "1.60.1.3", out, only_if_changed=True)
    assert recipes.current_build(out) == "1.60.1.3"


@pytest.fixture
def fake_wago(csv_dir, monkeypatch):
    """Serves the fixture CSVs and a latest build, recording what was fetched."""
    fetched = []

    def fetch(url, timeout=120):
        fetched.append(url)
        if "/api/builds/" in url:
            return b'{"product": "wowf", "version": "1.60.1.9"}'
        table = url.split("/db2/")[1].split("/csv")[0]
        return (csv_dir / f"{table}.csv").read_bytes()

    monkeypatch.setattr(recipes, "fetch", fetch)
    return fetched


def test_download_skips_files_already_there(fake_wago, tmp_path):
    folder = recipes.download("1.60.1.9", tmp_path / "wago")
    assert sorted(p.name for p in folder.iterdir()) == sorted(f"{t}.csv" for t in recipes.TABLES)
    assert len(fake_wago) == len(recipes.TABLES)
    recipes.download("1.60.1.9", tmp_path / "wago")
    assert len(fake_wago) == len(recipes.TABLES)


def test_update_uses_the_latest_build(fake_wago, tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(recipes, "CSV_ROOT", tmp_path / "wago")
    out = tmp_path / "out"
    assert recipes.main(["update", "--out", str(out)]) == 0
    assert recipes.current_build(out) == "1.60.1.9"
    assert "updated" in capsys.readouterr().out
    assert recipes.main(["update", "--out", str(out)]) == 0
    assert "no recipe or item changes" in capsys.readouterr().out
