import sqlite3
import sys
from datetime import datetime
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import export  # noqa: E402
import savedvars  # noqa: E402

# --- The Lua reader -----------------------------------------------------------


def test_reads_the_values_saved_variables_use():
    text = '''
ProfiteerDB = {
	["version"] = 2,
	["ratio"] = -1.5,
	["big"] = 1e+20,
	["on"] = true,
	["off"] = false,
	["name"] = "Minor \\"Troll's\\" Elixir\\n\\233",
	[3170] = {
		1, -- [1]
		"two", -- [2]
	},
	bare = nil,
}
Other = "x"
'''
    values = savedvars.parse(text)
    db = values["ProfiteerDB"]
    assert db["version"] == 2 and db["ratio"] == -1.5 and db["big"] == 1e20
    assert db["on"] is True and db["off"] is False and db["bare"] is None
    assert db["name"] == 'Minor "Troll\'s" Elixir\né'
    assert savedvars.as_list(db[3170]) == [1, "two"]
    assert values["Other"] == "x"


def test_reads_generated_data_files_skipping_code():
    text = '''-- Generated
local _, ns = ...
ns.Data = ns.Data or {}

ns.Data.BUILD = "1.60.1.1"
ns.Data.Recipes = {
	[3170] = { 171, 3382, 1, 60, 100, 2447, 1 },
}
'''
    values = savedvars.parse(text)
    assert values["ns.Data.BUILD"] == "1.60.1.1"
    assert savedvars.as_list(values["ns.Data.Recipes"][3170]) == [171, 3382, 1, 60, 100, 2447, 1]
    assert "ns.Data" not in values


def test_reports_where_it_went_wrong():
    with pytest.raises(savedvars.LuaError, match="line 2"):
        savedvars._Parser('{\n ["a"] = @ }').value()


# --- The export ---------------------------------------------------------------

T1 = int(datetime(2026, 11, 30, 14, 0).timestamp())
T2 = int(datetime(2026, 12, 1, 9, 30).timestamp())
DAY = (datetime(2026, 12, 1).date() - export.DAY_ZERO).days


def saved_variables(day: int = DAY) -> str:
    return f'''
ProfiteerDB = {{
	["ledger"] = {{
		["events"] = {{
			{{ ["t"] = {T1}, ["who"] = "Crafter-5106", ["kind"] = "learn", ["item"] = 3382, ["n"] = 1,
			   ["money"] = -100, ["cash"] = 100, ["value"] = 100, ["spell"] = 3170, ["src"] = "trainer" }},
			{{ ["t"] = {T1}, ["who"] = "Crafter-5106", ["kind"] = "craft", ["item"] = 3382, ["n"] = 1,
			   ["money"] = 0, ["cash"] = 30, ["value"] = 60, ["spell"] = 3170 }},
			{{ ["t"] = {T2}, ["who"] = "Crafter-5106", ["kind"] = "sell_ah", ["item"] = 3382, ["n"] = 2,
			   ["money"] = 400, ["cash"] = 130, ["value"] = 160, ["est"] = true,
			   ["from"] = {{ ["craft"] = 1, ["auction"] = 1 }},
			   ["spells"] = {{ [3170] = {{ ["n"] = 1, ["cash"] = 30, ["value"] = 60 }} }} }},
			{{ ["t"] = {T2}, ["who"] = "Crafter-5106", ["kind"] = "farm", ["item"] = 999001, ["n"] = 3,
			   ["money"] = 0, ["value"] = 30 }},
		}},
		["lots"] = {{ [2447] = {{ {{ ["n"] = 4, ["cash"] = 0, ["value"] = 10, ["src"] = "farmed", ["t"] = {T2} }} }} }},
		["names"] = {{ ["Shiny Thing"] = 999001 }},
	}},
	["realms"] = {{ ["PvE Horde"] = {{ ["history"] = {{ [2447] = {{ [{day}] = "8:12:40", [{day - 1}] = "9:9:" }} }} }} }},
	["money"] = {{ [{day}] = {{ ["quest"] = {{ 500, 0 }}, ["repair"] = {{ 0, 120 }} }} }},
	["gold"] = {{ [{day}] = 150000 }},
	["characters"] = {{ ["Crafter-5106"] = {{ ["known"] = {{ [3170] = true }}, ["money"] = 150000 }} }},
	["vendor"] = {{ [3371] = {{ ["price"] = 4, ["time"] = {T1} }} }},
	["recipes"] = {{ [3170] = {{ ["seen"] = {{ ["trainer"] = {day} }}, ["learn"] = 15, ["cost"] = 100,
	                             ["yield"] = {{ 1, 1 }} }} }},
}}
'''


@pytest.fixture
def wtf(tmp_path):
    folder = tmp_path / "WTF" / "Account" / "MYACCOUNT" / "SavedVariables"
    folder.mkdir(parents=True)
    (folder / "Profiteer.lua").write_text(saved_variables(), encoding="utf-8")
    (tmp_path / "WTF" / "Account" / "SavedVariables").mkdir()   # the game's account-wide folder: no Profiteer
    return tmp_path / "WTF"


def rows(db_path, sql):
    db = sqlite3.connect(db_path)
    try:
        return db.execute(sql).fetchall()
    finally:
        db.close()


def test_finds_each_accounts_saved_variables(wtf):
    found = export.find_saved_variables(wtf)
    assert [account for account, _ in found] == ["MYACCOUNT"]


def test_exports_transactions_with_both_profits(wtf, tmp_path):
    out = tmp_path / "p.sqlite"
    report = export.export(out, export.find_saved_variables(wtf))
    assert report["new_events"] == 4
    sale = rows(out, "SELECT date, kind, money, cash_profit, craft_profit, estimated FROM events WHERE kind = 'sell_ah'")
    assert sale == [("2026-12-01", "sell_ah", 400, 270.0, 240.0, 1)]
    assert rows(out, "SELECT src, n FROM event_sources ORDER BY src") == [("auction", 1), ("craft", 1)]
    assert rows(out, "SELECT spell, n, cash FROM event_recipes") == [(3170, 1, 30.0)]


def test_exports_history_and_the_current_state(wtf, tmp_path):
    out = tmp_path / "p.sqlite"
    export.export(out, export.find_saved_variables(wtf))
    assert rows(out, "SELECT day, low, high, available FROM prices ORDER BY day") == [
        (DAY - 1, 9, 9, None), (DAY, 8, 12, 40)]
    assert rows(out, "SELECT source, gained, spent FROM money ORDER BY source") == [("quest", 500, 0), ("repair", 0, 120)]
    assert rows(out, "SELECT date, copper FROM gold") == [("2026-12-01", 150000)]
    assert rows(out, "SELECT character, money FROM characters") == [("Crafter-5106", 150000)]
    assert rows(out, "SELECT spell FROM known_recipes") == [(3170,)]
    assert rows(out, "SELECT item, n, src FROM lots") == [(2447, 4, "farmed")]
    assert rows(out, "SELECT spell, seen_trainer, learn_skill, trainer_cost FROM recipe_status") == [
        (3170, "2026-12-01", 15, 100)]


def test_includes_the_games_recipes_and_names_loot(wtf, tmp_path):
    out = tmp_path / "p.sqlite"
    export.export(out, export.find_saved_variables(wtf))
    assert rows(out, "SELECT name FROM items WHERE item = 3382") == [("Minor Troll's Blood Elixir",)]
    assert rows(out, "SELECT name FROM items WHERE item = 999001") == [("Shiny Thing",)]
    assert rows(out, "SELECT COUNT(*) FROM reagents WHERE spell = 3170") == [(3,)]
    assert rows(out, "SELECT cooldown, cooldown_group FROM recipes WHERE spell = 17187") == [
        (169200, "Transmute - Alchemy")]


def test_views_answer_the_usual_questions(wtf, tmp_path):
    out = tmp_path / "p.sqlite"
    export.export(out, export.find_saved_variables(wtf))
    assert rows(out, "SELECT date, sales, cash_profit FROM v_profit_by_day") == [("2026-12-01", 1, 270.0)]
    # The recipe's share of the sale: 1 of the 2 sold, 200 less its 30 cost, less 100 to learn.
    assert rows(out, "SELECT recipe, learn_cost, crafts, sold, cash_profit, net FROM v_recipe_payback") == [
        ("Minor Troll's Blood Elixir", 100, 1, 1, 170.0, 70.0)]
    assert rows(out, "SELECT source, net FROM v_gold_by_source") == [("quest", 500), ("repair", -120)]


def test_exporting_again_adds_only_whats_new_and_keeps_old_history(wtf, tmp_path):
    out = tmp_path / "p.sqlite"
    export.export(out, export.find_saved_variables(wtf))
    # Later: the addon has dropped the oldest price day, and a day has passed.
    path = wtf / "Account" / "MYACCOUNT" / "SavedVariables" / "Profiteer.lua"
    path.write_text(saved_variables(DAY + 1).replace(f"[{DAY}] = \"9:9:\"", ""), encoding="utf-8")
    report = export.export(out, export.find_saved_variables(wtf))
    assert report["new_events"] == 0
    assert rows(out, "SELECT COUNT(*) FROM events") == [(4,)]
    assert rows(out, "SELECT day FROM prices ORDER BY day") == [(DAY - 1,), (DAY,), (DAY + 1,)]
    assert rows(out, "SELECT COUNT(*) FROM characters") == [(1,)]   # current state: replaced, not added


def test_exporting_again_picks_up_a_corrected_transaction(wtf, tmp_path):
    out = tmp_path / "p.sqlite"
    export.export(out, export.find_saved_variables(wtf))
    path = wtf / "Account" / "MYACCOUNT" / "SavedVariables" / "Profiteer.lua"
    # The learned recipe turns out to have dropped: no cash cost, from farming.
    text = path.read_text(encoding="utf-8")
    text = text.replace('["money"] = -100, ["cash"] = 100, ["value"] = 100, ["spell"] = 3170, ["src"] = "trainer"',
                        '["money"] = -100, ["cash"] = 0, ["value"] = 100, ["spell"] = 3170, ["src"] = "farmed"')
    path.write_text(text, encoding="utf-8")
    report = export.export(out, export.find_saved_variables(wtf))
    assert report["new_events"] == 0
    assert rows(out, "SELECT cash, src FROM events WHERE kind = 'learn'") == [(0.0, "farmed")]
    assert rows(out, "SELECT COUNT(*) FROM event_sources") == [(2,)]   # a sale's sources aren't doubled


def test_says_how_to_get_saved_variables_when_there_are_none(tmp_path, capsys):
    (tmp_path / "Account").mkdir()
    assert export.main(["--wtf", str(tmp_path), "--out", str(tmp_path / "p.sqlite")]) == 1
    assert "log out or /reload" in capsys.readouterr().err


def test_adds_new_columns_to_an_older_database():
    db = sqlite3.connect(":memory:")
    db.execute("CREATE TABLE events (id INTEGER PRIMARY KEY, kind TEXT)")
    export.add_columns(db)
    export.add_columns(db)
    assert {"partner", "deposit"} <= {row[1] for row in db.execute("PRAGMA table_info(events)")}


def test_keeps_identical_transactions_in_the_same_second(tmp_path):
    db = sqlite3.connect(tmp_path / "x.sqlite")
    db.executescript(export.SCHEMA)
    export.add_columns(db)
    stack = {"t": 1796000000, "who": "Crafter-5106", "kind": "buy_ah", "item": 2447, "n": 20, "money": -200}
    assert export.export_events(db, "A", {"events": [stack, dict(stack)]}) == 2
    assert export.export_events(db, "A", {"events": [stack, dict(stack)]}) == 0


def test_exports_sessions_and_where_sold_loot_came_from(tmp_path):
    db = sqlite3.connect(tmp_path / "x.sqlite")
    db.executescript(export.SCHEMA)
    export.add_columns(db)
    sale = {"t": 1796000000, "who": "C", "kind": "sell_ah", "item": 2589, "n": 2, "money": 900, "sessions": {3: 2}}
    export.export_events(db, "A", {"events": [sale]})
    session = {"id": 3, "who": "C", "kind": "dungeon", "place": "Wailing Caverns", "start": 1796000000,
               "last": 1796001800, "active": 1500, "quests": 0, "money": {"loot": 500}}
    export.export_current(db, "A", {"sessions": [session]})
    assert db.execute("SELECT session, n FROM event_sessions").fetchall() == [(3, 2)]
    assert db.execute("SELECT kind, place, active FROM sessions").fetchall() == [("dungeon", "Wailing Caverns", 1500)]
    assert db.execute("SELECT source, copper FROM session_money").fetchall() == [("loot", 500)]
