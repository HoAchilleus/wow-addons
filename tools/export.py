#!/usr/bin/env python3
"""Exports Profiteer's saved data to a SQLite database for analysis.

Reads every account's SavedVariables/Profiteer.lua under the game's WTF
folder, and the addon's recipe and item data, into data/profiteer.sqlite:

    python tools/export.py
    python tools/export.py --wtf "D:\\Games\\World of Warcraft\\_forever_\\WTF" --out other.sqlite

The game writes saved variables when you log out or /reload, so export after
one of those. Each export adds to the database rather than replacing it:
history the addon has since dropped (price days over a year old) stays, and
transactions are never counted twice. What's current (items held, characters'
gold and recipes) is refreshed each time.

Tables (money in copper; `day` counts days from 1 January 2020, as the addon
does, and `date` is that day):
    events          every transaction, with both profits on sales
    event_sources   where a sale's or craft's items came from (bought, farmed...)
    event_recipes   the recipes that made a sale's items, and their cost
    event_sessions  the runs and sessions a sale's items were looted in
    sessions        dungeon runs, raids, and questing and farming in the world: time and quests
    session_money   gold per session by source (looted, quests, repairs, flights, trades)
    prices          daily AH prices per auction house: low, high, quantity listed
    money           gold gained and spent per source per day
    gold            gold on all characters per day
    characters, known_recipes, lots, vendor_prices, recipe_status   current state
    recipes, reagents, items, professions                           the game's data
Views: v_sales, v_profit_by_day, v_profit_by_item, v_recipe_payback, v_gold_by_source.
"""
from __future__ import annotations

import argparse
import sqlite3
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from savedvars import as_list, parse_file  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
ADDON = REPO / "addons" / "Profiteer"
OUT = REPO / "data" / "profiteer.sqlite"
WTF = Path(r"C:\Program Files (x86)\World of Warcraft\_forever_\WTF")

DAY_ZERO = date(2020, 1, 1)
SALES = ("sell_ah", "sell_vendor")

SCHEMA = """
CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);

CREATE TABLE IF NOT EXISTS professions (id INTEGER PRIMARY KEY, name TEXT);
CREATE TABLE IF NOT EXISTS items (
    item INTEGER PRIMARY KEY, name TEXT, quality INTEGER, bind INTEGER,
    vendor_sell INTEGER, vendor_buy INTEGER);
CREATE TABLE IF NOT EXISTS recipes (
    spell INTEGER PRIMARY KEY, profession INTEGER, item INTEGER, count INTEGER,
    yellow INTEGER, grey INTEGER, cooldown INTEGER, cooldown_group TEXT, station TEXT, taught_by INTEGER);
CREATE TABLE IF NOT EXISTS reagents (spell INTEGER, item INTEGER, count INTEGER, PRIMARY KEY (spell, item));

CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY, key TEXT UNIQUE, account TEXT, ts INTEGER, time TEXT, day INTEGER, date TEXT,
    who TEXT, kind TEXT, item INTEGER, n INTEGER, money INTEGER, cash REAL, value REAL, estimated INTEGER,
    spell INTEGER, src TEXT, recipe_item INTEGER, cash_profit REAL, craft_profit REAL,
    partner TEXT, deposit INTEGER, session INTEGER, sold_at INTEGER);
CREATE TABLE IF NOT EXISTS event_sessions (event_id INTEGER, session INTEGER, n INTEGER);
CREATE TABLE IF NOT EXISTS sessions (
    account TEXT, id INTEGER, who TEXT, kind TEXT, label TEXT, place TEXT, start INTEGER, start_time TEXT,
    last INTEGER, active INTEGER, quests INTEGER, PRIMARY KEY (account, id));
CREATE TABLE IF NOT EXISTS session_money (account TEXT, id INTEGER, source TEXT, copper INTEGER,
    PRIMARY KEY (account, id, source));
CREATE INDEX IF NOT EXISTS events_by_day ON events (day);
CREATE INDEX IF NOT EXISTS events_by_item ON events (item);
CREATE TABLE IF NOT EXISTS event_sources (event_id INTEGER, src TEXT, n INTEGER);
CREATE TABLE IF NOT EXISTS event_recipes (event_id INTEGER, spell INTEGER, n INTEGER, cash REAL, value REAL);

CREATE TABLE IF NOT EXISTS prices (
    account TEXT, realm TEXT, item INTEGER, day INTEGER, date TEXT, low INTEGER, high INTEGER, available INTEGER,
    PRIMARY KEY (account, realm, item, day));
CREATE TABLE IF NOT EXISTS money (
    account TEXT, day INTEGER, date TEXT, source TEXT, gained INTEGER, spent INTEGER,
    PRIMARY KEY (account, day, source));
CREATE TABLE IF NOT EXISTS gold (account TEXT, day INTEGER, date TEXT, copper INTEGER, PRIMARY KEY (account, day));

CREATE TABLE IF NOT EXISTS characters (account TEXT, character TEXT, money INTEGER);
CREATE TABLE IF NOT EXISTS known_recipes (account TEXT, character TEXT, spell INTEGER);
CREATE TABLE IF NOT EXISTS lots (
    account TEXT, item INTEGER, n INTEGER, cash REAL, value REAL, src TEXT, spell INTEGER, ts INTEGER);
CREATE TABLE IF NOT EXISTS vendor_prices (account TEXT, item INTEGER, price REAL, limited INTEGER, ts INTEGER);
CREATE TABLE IF NOT EXISTS recipe_status (
    account TEXT, spell INTEGER, seen_profession TEXT, seen_trainer TEXT, seen_auction TEXT, seen_vendor TEXT,
    learn_skill INTEGER, trainer_cost INTEGER, yield_min INTEGER, yield_max INTEGER);

DROP VIEW IF EXISTS v_sales;
CREATE VIEW v_sales AS
    SELECT e.*, i.name AS item_name FROM events e LEFT JOIN items i USING (item)
    WHERE e.kind IN ('sell_ah', 'sell_vendor');

DROP VIEW IF EXISTS v_profit_by_day;
CREATE VIEW v_profit_by_day AS
    SELECT date, COUNT(*) AS sales, SUM(money) AS sold, SUM(cash_profit) AS cash_profit,
           SUM(craft_profit) AS craft_profit
    FROM events WHERE kind IN ('sell_ah', 'sell_vendor') GROUP BY date ORDER BY date;

DROP VIEW IF EXISTS v_profit_by_item;
CREATE VIEW v_profit_by_item AS
    SELECT e.item, i.name AS item_name, SUM(e.n) AS sold, SUM(e.money) AS revenue,
           SUM(e.cash_profit) AS cash_profit, SUM(e.craft_profit) AS craft_profit
    FROM events e LEFT JOIN items i USING (item)
    WHERE e.kind IN ('sell_ah', 'sell_vendor') GROUP BY e.item ORDER BY cash_profit DESC;

DROP VIEW IF EXISTS v_recipe_payback;
CREATE VIEW v_recipe_payback AS
    WITH learned AS (
        SELECT spell, SUM(COALESCE(value, cash)) AS learn_cost, SUM(cash) AS learn_cash
        FROM events WHERE kind = 'learn' GROUP BY spell),
    crafted AS (
        SELECT spell, COUNT(*) AS crafts, SUM(n) AS made FROM events WHERE kind = 'craft' GROUP BY spell),
    sold AS (
        SELECT r.spell, SUM(r.n) AS sold, SUM(e.money * 1.0 * r.n / e.n) AS revenue,
               SUM(e.money * 1.0 * r.n / e.n - r.cash) AS cash_profit,
               SUM(e.money * 1.0 * r.n / e.n - r.value) AS craft_profit
        FROM event_recipes r JOIN events e ON e.id = r.event_id GROUP BY r.spell),
    spares AS (
        SELECT rc.spell, SUM(e.n) AS spares_sold, SUM(e.money - COALESCE(e.cash, 0)) AS spare_profit
        FROM recipes rc JOIN events e ON e.item = rc.taught_by AND e.kind IN ('sell_ah', 'sell_vendor')
        WHERE rc.spell IN (SELECT spell FROM learned) GROUP BY rc.spell)
    SELECT rc.spell, i.name AS recipe, p.name AS profession, l.learn_cost, l.learn_cash,
           c.crafts, c.made, s.sold, s.revenue, s.cash_profit, s.craft_profit,
           sp.spares_sold, sp.spare_profit,
           COALESCE(s.cash_profit, 0) + COALESCE(sp.spare_profit, 0) - COALESCE(l.learn_cost, 0) AS net
    FROM recipes rc
    LEFT JOIN learned l ON l.spell = rc.spell
    LEFT JOIN crafted c ON c.spell = rc.spell
    LEFT JOIN sold s ON s.spell = rc.spell
    LEFT JOIN spares sp ON sp.spell = rc.spell
    LEFT JOIN items i ON i.item = rc.item
    LEFT JOIN professions p ON p.id = rc.profession
    WHERE l.spell IS NOT NULL OR c.spell IS NOT NULL OR s.spell IS NOT NULL
    ORDER BY net DESC;

DROP VIEW IF EXISTS v_gold_by_source;
CREATE VIEW v_gold_by_source AS
    SELECT source, SUM(gained) AS gained, SUM(spent) AS spent, SUM(gained) - SUM(spent) AS net
    FROM money GROUP BY source ORDER BY net DESC;
"""

CURRENT_TABLES = ("sessions", "session_money", "characters", "known_recipes", "lots", "vendor_prices", "recipe_status")


def day_date(day: int) -> str:
    return (DAY_ZERO + timedelta(days=int(day))).isoformat()


def time_text(ts: int) -> str:
    return datetime.fromtimestamp(ts).isoformat(sep=" ", timespec="seconds")


def find_saved_variables(wtf: Path) -> list[tuple[str, Path]]:
    """(account, path) for every account with Profiteer saved variables."""
    found = []
    for account in sorted((wtf / "Account").glob("*")):
        path = account / "SavedVariables" / "Profiteer.lua"
        if account.is_dir() and path.is_file():
            found.append((account.name, path))
    return found


def load_game_data(addon: Path) -> dict:
    data = {}
    for name in ("Recipes.lua", "Items.lua"):
        for key, value in parse_file(addon / "Data" / name).items():
            data[key.rsplit(".", 1)[-1]] = value
    return data


def export_game_data(db: sqlite3.Connection, data: dict) -> None:
    for table in ("professions", "items", "recipes", "reagents"):
        db.execute(f"DELETE FROM {table}")
    db.executemany("INSERT INTO professions VALUES (?, ?)", data.get("Professions", {}).items())
    db.executemany("INSERT INTO items VALUES (?, ?, ?, ?, ?, ?)", [
        (item, row[1], row[2], row[3], row[4], row[5] or None)
        for item, row in data.get("Items", {}).items()
    ])
    taught_by = {spell: item for item, spell in data.get("RecipeItems", {}).items()}
    cooldowns, stations = data.get("Cooldowns", {}), data.get("Stations", {})
    for spell, row in data.get("Recipes", {}).items():
        row = as_list(row)
        cooldown = as_list(cooldowns.get(spell, [0, False]))
        db.execute("INSERT INTO recipes VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (
            spell, row[0], row[1], row[2], row[3], row[4], cooldown[0], cooldown[1] or None,
            stations.get(spell), taught_by.get(spell)))
        for i in range(5, len(row), 2):
            db.execute("INSERT OR IGNORE INTO reagents VALUES (?, ?, ?)", (spell, row[i], row[i + 1]))


def profits(event: dict) -> tuple[float | None, float | None]:
    if event.get("kind") not in SALES:
        return None, None
    money = event.get("money", 0)
    return money - event.get("cash", 0), money - event.get("value", 0)


def export_events(db: sqlite3.Connection, account: str, ledger: dict) -> int:
    """Adds transactions not already there, and refreshes those that are.
    Returns how many were new."""
    new, seen = 0, {}
    for e in as_list(ledger.get("events", {})):
        ts = int(e.get("t", 0))
        key = "|".join(str(x) for x in (account, ts, e.get("who"), e.get("kind"), e.get("item"), e.get("n"),
                                        e.get("money"), e.get("spell")))
        # Identical transactions in the same second (several stacks bought at
        # once) are each their own: the second is "#1", and so on.
        seen[key] = seen.get(key, -1) + 1
        if seen[key]:
            key += f"#{seen[key]}"
        cash_profit, craft_profit = profits(e)
        day = (datetime.fromtimestamp(ts).date() - DAY_ZERO).days
        row = (account, ts, time_text(ts), day, day_date(day), e.get("who"), e.get("kind"), e.get("item"),
               e.get("n"), e.get("money"), e.get("cash"), e.get("value"), 1 if e.get("est") else 0, e.get("spell"),
               e.get("src"), e.get("recipeItem"), cash_profit, craft_profit,
               e.get("partner"), e.get("deposit"), e.get("session"), e.get("soldAt"))
        existing = db.execute("SELECT id FROM events WHERE key = ?", (key,)).fetchone()
        if existing:
            # Already exported: refresh it, in case it was changed since (corrected by hand, say).
            event_id = existing[0]
            db.execute(
                "UPDATE events SET account = ?, ts = ?, time = ?, day = ?, date = ?, who = ?, kind = ?, item = ?,"
                " n = ?, money = ?, cash = ?, value = ?, estimated = ?, spell = ?, src = ?, recipe_item = ?,"
                " cash_profit = ?, craft_profit = ?, partner = ?, deposit = ?, session = ?, sold_at = ? WHERE id = ?", (*row, event_id))
            db.execute("DELETE FROM event_sources WHERE event_id = ?", (event_id,))
            db.execute("DELETE FROM event_recipes WHERE event_id = ?", (event_id,))
            db.execute("DELETE FROM event_sessions WHERE event_id = ?", (event_id,))
        else:
            event_id = db.execute(
                "INSERT INTO events (key, account, ts, time, day, date, who, kind, item, n, money, cash, value,"
                " estimated, spell, src, recipe_item, cash_profit, craft_profit, partner, deposit, session, sold_at)"
                " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (key, *row)).lastrowid
            new += 1
        for src, n in (e.get("from") or {}).items():
            db.execute("INSERT INTO event_sources VALUES (?, ?, ?)", (event_id, src, n))
        for spell, part in (e.get("spells") or {}).items():
            db.execute("INSERT INTO event_recipes VALUES (?, ?, ?, ?, ?)",
                       (event_id, spell, part.get("n"), part.get("cash"), part.get("value")))
        for session, n in (e.get("sessions") or {}).items():
            db.execute("INSERT INTO event_sessions VALUES (?, ?, ?)", (event_id, session, n))
    return new


def export_item_names(db: sqlite3.Connection, ledger: dict) -> None:
    """Names the ledger learned for items the recipe data doesn't have (loot,
    flips), so every item has one."""
    for name, item in (ledger.get("names") or {}).items():
        db.execute("INSERT OR IGNORE INTO items (item, name) VALUES (?, ?)", (item, name))


def export_history(db: sqlite3.Connection, account: str, saved: dict) -> None:
    for realm, data in (saved.get("realms") or {}).items():
        for item, days in (data.get("history") or {}).items():
            for day, packed in days.items():
                low, high, available = (str(packed).split(":") + ["", "", ""])[:3]
                db.execute("INSERT OR REPLACE INTO prices VALUES (?, ?, ?, ?, ?, ?, ?, ?)", (
                    account, realm, item, day, day_date(day), int(low), int(high),
                    int(available) if available else None))
    for day, sources in (saved.get("money") or {}).items():
        for source, totals in sources.items():
            totals = as_list(totals)
            db.execute("INSERT OR REPLACE INTO money VALUES (?, ?, ?, ?, ?, ?)",
                       (account, day, day_date(day), source, totals[0], totals[1]))
    for day, copper in (saved.get("gold") or {}).items():
        db.execute("INSERT OR REPLACE INTO gold VALUES (?, ?, ?, ?)", (account, day, day_date(day), copper))


def export_current(db: sqlite3.Connection, account: str, saved: dict) -> None:
    for table in CURRENT_TABLES:
        db.execute(f"DELETE FROM {table} WHERE account = ?", (account,))
    for s in as_list(saved.get("sessions") or {}):
        db.execute("INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (
            account, s.get("id"), s.get("who"), s.get("kind"), s.get("label"), s.get("place"), s.get("start"),
            time_text(int(s.get("start", 0))), s.get("last"), s.get("active"), s.get("quests")))
        for source, copper in (s.get("money") or {}).items():
            db.execute("INSERT INTO session_money VALUES (?, ?, ?, ?)", (account, s.get("id"), source, copper))
    for character, data in (saved.get("characters") or {}).items():
        db.execute("INSERT INTO characters VALUES (?, ?, ?)", (account, character, data.get("money")))
        for spell, known in (data.get("known") or {}).items():
            if known:
                db.execute("INSERT INTO known_recipes VALUES (?, ?, ?)", (account, character, spell))
    for item, lots in ((saved.get("ledger") or {}).get("lots") or {}).items():
        for lot in as_list(lots):
            db.execute("INSERT INTO lots VALUES (?, ?, ?, ?, ?, ?, ?, ?)", (
                account, item, lot.get("n"), lot.get("cash"), lot.get("value"), lot.get("src"), lot.get("spell"),
                lot.get("t")))
    for item, info in (saved.get("vendor") or {}).items():
        db.execute("INSERT INTO vendor_prices VALUES (?, ?, ?, ?, ?)",
                   (account, item, info.get("price"), 1 if info.get("limited") else 0, info.get("time")))
    for spell, info in (saved.get("recipes") or {}).items():
        seen = info.get("seen") or {}
        yields = as_list(info.get("yield") or [None, None])
        db.execute("INSERT INTO recipe_status VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (
            account, spell, *(day_date(seen[how]) if how in seen else None
                              for how in ("profession", "trainer", "auction", "vendor")),
            info.get("learn"), info.get("cost"), yields[0], yields[1]))


def add_columns(db: sqlite3.Connection) -> None:
    """Adds the columns a database from an earlier version doesn't have."""
    existing = {row[1] for row in db.execute("PRAGMA table_info(events)")}
    for name, kind in (("partner", "TEXT"), ("deposit", "INTEGER"), ("session", "INTEGER"), ("sold_at", "INTEGER")):
        if name not in existing:
            db.execute(f"ALTER TABLE events ADD COLUMN {name} {kind}")


def export(out: Path, saved_files: list[tuple[str, Path]], addon: Path = ADDON) -> dict:
    """Writes everything into the database at `out`. Returns counts for a report."""
    out.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(out)
    try:
        db.executescript(SCHEMA)
        add_columns(db)
        data = load_game_data(addon)
        export_game_data(db, data)
        report = {"accounts": [], "new_events": 0}
        for account, path in saved_files:
            saved = parse_file(path).get("ProfiteerDB") or {}
            report["new_events"] += export_events(db, account, saved.get("ledger") or {})
            export_item_names(db, saved.get("ledger") or {})
            export_history(db, account, saved)
            export_current(db, account, saved)
            report["accounts"].append(account)
        for key, value in (("exported_at", datetime.now().isoformat(timespec="seconds")),
                           ("data_build", data.get("BUILD")),
                           ("accounts", ", ".join(report["accounts"]))):
            db.execute("INSERT OR REPLACE INTO meta VALUES (?, ?)", (key, value))
        db.commit()
        for table in ("events", "prices", "money", "gold"):
            report[table] = db.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        return report
    finally:
        db.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--wtf", type=Path, default=WTF, help="the game's WTF folder")
    parser.add_argument("--out", type=Path, default=OUT, help="the database to write")
    args = parser.parse_args(argv)
    saved = find_saved_variables(args.wtf)
    if not saved:
        print(f"No Profiteer saved variables under {args.wtf / 'Account'}. Log in with Profiteer, then log out or "
              "/reload so the game writes them.", file=sys.stderr)
        return 1
    report = export(args.out, saved)
    print(f"Exported {', '.join(report['accounts'])} to {args.out}")
    print(f"  {report['new_events']} new transactions ({report['events']} in all), "
          f"{report['prices']} price days, {report['money']} gold-by-source days, {report['gold']} gold days")
    return 0


if __name__ == "__main__":
    sys.exit(main())
