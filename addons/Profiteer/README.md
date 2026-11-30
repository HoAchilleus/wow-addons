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
2. **Prices** (done): auction prices come from Auctionator's scans, and its
   daily history is copied into Profiteer's own, kept for a year (Auctionator
   keeps 21 days). Vendor prices come from the database (crystal vials,
   threads, flux and so on) and from every merchant you open, which also
   catches reputation discounts. Profiteer also notes which recipes really
   exist in Forever (see below).
3. **Profit browser** (done): a window listing every recipe by profit, margin
   and how often it's listed, filtered by profession, search, or what your
   characters know, with each recipe's costs in detail.
4. **Trade ledger**: posts, sales, expiries, purchases, crafts and vendor sales
   on every character, with what each craft cost to make.
5. **History and analysis**: daily price snapshots, profit over time, and which
   crafts were good investments, both in the game and exported to SQLite.

## Using it

Profiteer needs Auctionator for auction prices: scan the auction house with
Auctionator as usual. Profiteer copies Auctionator's prices 10 seconds after
login and a few seconds after you close the auction house.

- `/pf`, the £ button on the minimap, or Profiteer in the addon menu by the
  minimap: the profit browser. Drag the £ button to move it round the
  minimap; `/pf minimap` hides it or brings it back.
  - Click a column to sort by it, and again to reverse. Scroll with the mouse
    wheel.
  - **Profession** and **Show** are dropdowns. Show is recipes seen in the
    game, known by any of your characters, every recipe, or one character's.
  - **Crafts** and **Cooldowns** tabs: recipes you can repeat, and ones with
    a cooldown (transmutes, Mooncloth...), which shows the cooldown instead of
    Listed, and **Shared with** instead of the profession: recipes showing the
    same group (like Transmute) share one cooldown.
  - **Station** is where a recipe must be crafted: an anvil, forge, cooking
    fire, moonwell and so on.
  - **Recipe** is what learning a recipe nobody knows costs: the trainer's
    fee, or its recipe item at a vendor or on the AH.
  - **Listed** is how many of the last 14 days the item was on the auction
    house: a rough guide to whether it sells.
  - Click a recipe for the details: each reagent's price and where it comes
    from (AH, vendor or crafted), whether it's cheap or dear today against its
    normal price, the sale, and for recipes nobody knows, what learning it
    costs and how many crafts pay that back.
- `/pf top [n] [all|seen|known] [profession]`: the most profitable crafts per
  craft, after the auction house cut. `seen` (the default) is recipes the game
  has shown to exist, `known` is recipes one of your characters knows, and `all`
  is every recipe in the data. For example, `/pf top 20 all tailoring`.
- `/pf history <item ID or link>`: the last two weeks of daily auction prices,
  and the normal price (the median low of the last 7 days).
- `/pf status`: how many prices, days of history, vendor prices and seen recipes
  Profiteer has so far.
- `/pf sync`: copy Auctionator's prices now.
- `/pf scan`: read the open profession window again, and say how many recipes
  it lists and how many are learned.

### Which recipes are real

The game's tables also hold recipes that can't be got in Forever, so Profiteer
counts a recipe as real once the game shows it: learned by one of your
characters, offered by a trainer, or its recipe item (pattern, plans...) seen
on the auction house or at a merchant. Profession windows list every recipe in
the game's tables, obtainable or not, so being listed there doesn't count. Opening each character's professions also
records which recipes they know and how many items each craft makes, and
trainers tell Profiteer the skill needed to learn each recipe.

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
