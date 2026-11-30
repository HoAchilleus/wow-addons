# Profiteer

In development. Finds the most profitable crafts in WoW: Forever, across every
profession and recipe, whether or not your characters know them, and keeps a
history of prices and your own trades so you can see what paid off.

Not released to CurseForge: its `.toc` has no `X-Curse-Project-ID`, so the
release workflow never uploads it. Install it with
`./scripts/link-addon.ps1 Profiteer`.

## Plan

1. **Recipe database** (done): every recipe that makes an item, generated from the
   game's data tables. See below.
2. **Prices**: auction prices come from Auctionator's scans. Vendor prices come
   from the database (crystal vials, threads, flux and so on) and from every
   merchant you open, which also catches reputation discounts.
3. **Profit browser**: a window listing every recipe by profit, margin and how
   well it sells, filtered by profession, skill, or what your characters know.
4. **Trade ledger**: posts, sales, expiries, purchases, crafts and vendor sales
   on every character, with what each craft cost to make.
5. **History and analysis**: daily price snapshots, profit over time, and which
   crafts were good investments, both in the game and exported to SQLite.

## Recipe data

The game only tells addons about recipes the current character knows, so
Profiteer ships its own copy of them all in `Data/`, generated from the game's
DB2 tables as exported by [wago.tools](https://wago.tools) (product `wowf`).

To update it to the game's latest build:

```powershell
python tools/recipes.py update
```

That looks up the latest build, downloads its tables into
`tools/data/wago/<build>/` (ignored by git) unless they're already there, and
rewrites `Data/` only if a recipe or item changed. A new build with the same
recipes leaves the files alone.

The **Recipe data** workflow (`.github/workflows/recipes.yml`) does this every
day at 06:17 UTC, and can also be run by hand from the Actions tab. When the data changes, it runs
the checks and opens a pull request (or updates the open one) on the
`recipe-data/update` branch. It needs **Allow GitHub Actions to create and
approve pull requests** turned on in the repo's Settings > Actions > General.

Vendor stock isn't in the game's tables, so the vendor-sold reagents are listed
by hand in `VENDOR_ITEMS` in `tools/recipes.py`.
