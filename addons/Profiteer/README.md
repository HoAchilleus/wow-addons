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
4. **Trade ledger** (recording): purchases, sales, expiries, crafts, farming
   and vendor trades on every character, with what each sale really made. See
   below.
5. **History and analysis** (done): profit over time in the game (the Graph
   tab), and everything exported to SQLite for deeper analysis (see below).

## Using it

Profiteer needs Auctionator for auction prices: scan the auction house with
Auctionator as usual. Profiteer copies Auctionator's prices 10 seconds after
login and a few seconds after you close the auction house.

- `/pf`, Ctrl+P, the £ button on the minimap, or Profiteer in the addon menu
  by the minimap: the profit browser. Ctrl+P is set at first login if the key
  is free; change it under Key Bindings, AddOns. Drag the £ button to move it round the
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
    For an Alchemy Lab, which you place yourself and which lasts about 10
    minutes, the recipe's details show what one costs (on the AH or to
    make), how many crafts cover it, and what the mats in your bags make
    after paying for it.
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

### The trade ledger

Profiteer keeps everything you own as batches, across all your characters,
each remembering where it came from and what it cost: bought (what you paid),
farmed (looted or gathered: free, but worth that day's AH price) or crafted
(the cost of its reagents). Crafting and selling use the oldest batches first.

It records:

- **Auction house** trades from the mailbox, as you collect each mail:
  purchases, sales (after the AH cut), and auctions that expired or were
  cancelled. Whatever window you buy and sell with, the mail is the same.
- **Vendor** purchases, items sold to a vendor (one by one, by the Sell junk
  button, or by an addon like Scrap), and items bought back.
- **Crafts**, using up their reagents and adding what they made.
- **Farmed**: everything you loot or gather, from your loot messages. Items
  without an AH price (grey loot, soulbound gear) are valued at what a vendor
  pays, so vendor trash shows up as profit too.
- **Learning recipes**: the fee at a trainer, or the recipe item it used up
  (when the ledger knows what that cost: bought or looted while recording).
- **Trades with players** that move gold: who with, and how much you gave or
  got. They don't count as sales, so they have no profit.
- **Gold** on each character, and the total across them each day.

Every sale has two profits:

- **Cash profit**: the gold you made. Farmed mats count as free.
- **Craft profit**: what you made over selling the mats instead. Farmed mats
  count at their AH value on the day you farmed them.

The browser's **Ledger** tab shows it. Pick a period (today, the last 7 or 30
days, or all time) and a view:

- **Transactions**: each one, newest first.
- **By item**: totals per item.
- **By recipe**: per recipe, what learning it cost, how often you crafted
  it, what its crafts sold for, both profits, and **Net**: cash profit less
  the learning cost. Above zero, the recipe has paid for itself. For a recipe
  item that dropped, the learning cost is what it would have sold for on the
  AH as you learned it, so Net says whether learning it beat selling it.
  Spare copies of a recipe you already know (another drop, say) that you sell
  count toward Net, so buying one and selling the next drop evens out.

- **Gold by source**: every change in your gold, trades or not, gained and
  spent per source: AH sales, purchases and deposits, vendor sales and
  purchases, quest rewards, looted gold, mail with other players (gold moved
  between your own characters is left out), player trades, repairs,
  flights, training, and other. The summary's **Gold, all sources** section
  gives the net over the period.
- **Runs & sessions**: each dungeon run, raid, and stretch of questing or
  farming out in the world: how long it took, its net, and its net per hour.
- **By activity**: the same grouped, each dungeon, raid and zone farmed on its
  own and questing as one, to compare gold per hour. Search "farming" to see
  only the zones.

### Runs and sessions

A **run** lasts from entering a dungeon or raid to leaving it. Running back in
after dying keeps the same run going; going back in alive starts a new one.

Out in the world, a **session** starts with the first thing that earns or costs
something (loot, a fight, a consumable) and ends on entering a capital city or
an instance. It's **questing** if it has quest progress (kills and items
towards a quest, hand-ins), and **farming** if not; herbing and mob loot along
the way count towards either. 15 minutes without quest progress splits farming
off from questing, and quest progress after 15 minutes of farming splits
questing off. Farming also starts a new session with the first loot or fight in
another zone; the way there counts for the zone you left. Quests handed in at a
city count for the last session out in the world, and repairs for the last
session of any kind. Pick a session to count it as the other kind if it's
wrong.

A run's time is from entering to leaving. Out in the world, time leaves out
gaps of over 5 minutes with nothing happening (AFK).

Net is the loot, plus gold looted and from quests, less consumables used (at
what they'd have sold for), repairs, flights and trades with players. Loot
counts at what it was worth as it dropped (its AH price, or a vendor's if it
has none) until it sells, then at what it sold for, after the AH cut. So a
run's net changes as its loot sells: gear valued at one overpriced listing
comes down to its real price. A run's details split its loot into sold and not
sold. When you sell some of a stack from several runs, the oldest count first.

**Consumables** (potions, elixirs, flasks, food, bandages, scrolls) count as
used when one leaves your bags without being sold, mailed, traded, listed,
banked or crafted with. The game doesn't show addons the button you press, so
destroying one counts as using it.

The game doesn't say why gold changed, so each change is put down to the best
evidence around it: a trade the ledger just recorded for that amount, a quest
just handed in or coin just looted, or else the window open at the time (at a
merchant, gold going out that isn't a purchase is a repair). Fees at a
trainer or flight master count as training or flights whatever else seems open,
and opening one NPC's window closes the last. What none of these explain is
Other. `/pf goldlog [n]` lists the last gold changes, each with where it was put
and the windows open then.

**Items** narrows to materials and crafted goods (the recipe data's items) or
the rest of your loot, and **Sold only** to sales. With nothing picked, the
details panel sums up the period, all time, and the gold on your characters;
pick a row to dig in. `/pf ledger [days]` gives a summary in chat.

Recipes learned from a recipe item bought before Profiteer was recording have
no learning cost. Items traded or mailed to other players, and items used up
in quests, stay in their batches; the gold side
of trades, mail and AH deposits shows in Gold by source. Items you owned before Profiteer was
recording are costed at the AH price when used, and marked as estimated.

### Graph

The **Graph** tab plots a value per day: **Profit per day** (cash profit from
sales), **Profit, running total** (everything you've made so far), **Gold in
and out per day** (every source: trades, quests, loot, repairs...), **Gold on
characters** or **Profit after costs**: the profit from sales less player
trades (net), flights, repairs, training, what quests took, consumables used (at
what they cost you) and AH deposits that weren't returned. Purchases aren't taken off: a sale's profit already allows for
what its item cost. Deposits count from the day after this was added. Pick 7, 30 or 90 days or all time. Bars are green for gains, red
for losses, gold for amounts held; hover one for its day. The details panel
gives the total, the average a day, and the best and worst days (or for a
running total or gold, where it stands and how it's changed).

### Sales by hour

**Sales by hour** in the Ledger tab shows when your AH sales happened, hour
by hour through the day: sales, items, revenue and each hour's share. Click
an hour for what sold most in it. The time comes from the sale's mail (how
long it has left of its 30 days), so sales while you're offline count at the
hour they sold, not when you collected them. The game gives that for gear,
recipes and the like, but seldom for anything that stacks: those sales are left
out, as are ones from before 14 December 2026.

### Shift-click

Shift-click a row on any tab to search for its item at the AH (in Auctionator's
Shopping tab, or the AH's own search box if that's showing). While you're typing
in chat it links the item there instead. The reagent lines in a recipe's
details work the same way.

### Flips

The **Flips** tab lists deals on the auction house: items Auctionator saw
listed today well under their normal price, to buy now and sell later.

- **AH flips**: the cheapest listing is at least 20% under the item's normal
  price (its 7-day median), and selling at normal still profits after the
  cut. Only items listed reliably count: on at least 10 of the last
  14 days, 3 or more up on average, with a normal price from 5+ days.
- **Vendor flips**: listed for less than a vendor pays: a sure profit.
- Each shows what to buy at, its normal price, the profit and return, how
  often it's listed, when it usually sells best (from the sell-timing
  patterns) and a confidence: **high** when it was listed on 12 or more of the last 14
  days with 10 or more up on average (and for vendor flips), otherwise
  **medium**. The details add a **buy up to** price (the most
  to pay and still make 15%) and how your past flips of the item went.
- Filter by **minimum profit** and **budget**, and search.
- **Send to Auctionator** makes (or replaces) the shopping list "Profiteer
  flips": each deal's exact name with its buy-up-to price as the most to pay.
  At the AH, Auctionator starts searching it.

Only the cheapest listing is known, so check how many are at that price
before buying a stack; the AH deposit, lost if it doesn't sell, isn't counted.
The deals are worked out in the background after each price sync and full
scan (the footer shows progress). The Ledger's **Flips** filter then shows how
they went: AH purchases, and sales of what was bought there.

### Item tooltips

Item tooltips say what to do with the item, and what one brings each way:

```
[icon] CRAFT Arcanite Bar (+120% vs AH)      22g
  AH, after cut                      10g
  Vendor                              1s
```

Crafting counts recipes one of your characters knows: what the craft sells
for, less the other reagents, for each one of this item it uses. The other
reagents count at what replacing them costs (on the AH, from a vendor, or
crafted). One you can't get more of counts at its best use elsewhere (sold, or
in another recipe you know), so a craft that would spend it gives way to the
next best option when that use is worth more.
A craft shows how it compares with selling the item the best way (`+2% vs AH`).
Bind-on-pickup items aren't offered for the AH. If a recipe nobody knows yet
(but the game has shown exists) would get more from the item, it's suggested
too, with what learning it costs and its profit a craft:

```
  Learn Arcanite Bar                 30g
    recipe 50g, 12g profit a craft
```

On items you crafted, **Break even** is what to list one at to get back the
gold you paid for its mats, after the AH cut (not the deposit). It's the average
over the crafted ones the ledger holds; farmed mats count as free, and "(est.)"
means a mat's cost wasn't known. It turns red when the AH price is below it.

Over a stack, hold **Shift** to see what the whole stack brings (the tooltip
says so when there's a stack). The game's own "Sell Price" line is left off, as
the vendor price is in Profiteer's lines. `/pf tooltip` turns all of this off.

Things too cheap to bother listing aren't sent to the AH: under 10s each, the
advice is a vendor instead, or a craft if it brings more than the AH would, and
the AH line says "under 10s".
Set the amount in Options > AddOns > Profiteer (or `/pf minah 25s`; a plain
number is silver, and `0` turns it off).

That settings page (`/pf settings` opens it) also turns the tooltip advice,
the profession window's profit tags, the vendor icons and the minimap
button on and off.

### Sell timing

Item tooltips also say whether now is a good time to sell, for what the
best option above sells: the item itself on the AH, or what the recommended
craft makes (`Sell Greater Arcane Elixir: ...`). There's no line when the best
option is a vendor, which pays the same whenever.

```
  Sell: good time, +18% vs usual
  Sell Greater Arcane Elixir: wait, usually +20% on Thu
  Sell: average time · you sell most on Tue
  Sell: learning (9 of 14 days)
```

- **Good** when the price now is 10% or more over its normal (7-day median);
  **poor** when it's 10% or more under.
- **Wait** when the item (or its kind) usually sells 10% or more higher at
  another time of the week.
- **Days of the week** are learnt from the daily price history (available as
  soon as there are 14 days), **times of day** from each full Auctionator scan
  (so they only cover the times you scan). A pattern only counts after four
  samples (four Wednesdays, say) and when it stands clear of the item's own
  noise. Until an item has its own, it borrows its kind's (all herbs, all
  potions...); items with fewer than 3 listed are too jumpy to learn from.
- **Your sales**: once you've sold an item 5 times, the day you sell it most.
- **Patches**: the days around one (3 before, a week after) are left out of
  the patterns, and the profit browser's title shows one coming up (two weeks
  ahead). Scheduled patches are listed by hand in
  `Data/Patches.lua`; a new game build is noticed by itself.

To learn all this, the price history now covers everything Auctionator scans,
not only the recipe data's items, so the saved variables grow with it.

### At a vendor or the AH

With a vendor open, the items in your bags best sold to one get a pink badge at
their top right: exactly those whose tooltip says **VENDOR**. It works on Baganator's bags, not
the game's own. `/pf vendor` turns it off.

At the AH, those whose tooltip says **SELL ON AH** get a light blue badge the
same way (not soulbound ones). `/pf ahmark` turns it off.

Alt+right-click an item in your bags to keep it: gear you wear, consumables
you use. It gets no badge anywhere, and its tooltip says it's kept.
Alt+right-click it again to undo. `/pf keep` lists what you keep, `/pf keep
<item link>` keeps or un-keeps one, and `/pf keep clear` un-keeps them all.

### Profession window

Each recipe in the game's profession window shows its profit a craft at the
right of its row, green or red, at current prices (`?` when a price is
missing). `/pf tags` turns it off.

### Which recipes are real

The game's tables also hold recipes that can't be got in Forever, so Profiteer
counts a recipe as real once the game shows it: learned by one of your
characters, offered by a trainer, or its recipe item (pattern, plans...) seen
on the auction house or at a merchant. Profession windows list every recipe in
the game's tables, obtainable or not, so being listed there doesn't count. Opening each character's professions also
records which recipes they know and how many items each craft makes, and
trainers tell Profiteer the skill needed to learn each recipe.

The window remembers where you dragged it and what it was showing (tab,
filters, view and sort) between sessions. Close it with its close button,
Escape, `/pf` or the £ button, in or out of combat.

## Analysis outside the game

`tools/export.py` copies everything Profiteer has saved, for every account,
into a SQLite database, `data/profiteer.sqlite` (not committed):

```powershell
python tools/export.py
```

The game writes saved variables when you log out or `/reload`, so export after
one of those. Each export adds to the database: transactions are never counted
twice, and price days the addon has since dropped (after a year) stay. Open it
with any SQLite tool (DB Browser for SQLite, `sqlite3`, Python...).

| Table | What's in it |
| ----- | ------------ |
| `events` | Every transaction: when, who, what, how many, gold in or out, cost, and both profits on sales. |
| `event_sources`, `event_recipes` | Where a sale's or craft's items came from, and the recipes that made them. |
| `prices` | Daily AH prices per auction house: low, high, quantity listed. |
| `sessions`, `session_money`, `event_sessions` | Dungeon runs, raids and questing and farming sessions: time, gold by source, and which sales sold their loot. Loot and consumables used carry `events.session`. |
| `money`, `gold` | Gold gained and spent per source per day; gold on all characters per day. |
| `characters`, `known_recipes`, `lots`, `vendor_prices`, `recipe_status` | What's true now. |
| `recipes`, `reagents`, `items`, `professions` | The game's data. |

Views for the usual questions: `v_sales`, `v_profit_by_day`,
`v_profit_by_item`, `v_recipe_payback` (learning cost against what each
recipe's crafts made), `v_gold_by_source`. Money is in copper; `day` counts
from 1 January 2020, as the addon does, and `date` is that day.

## Code layout

Files load in this order (see `Profiteer.toc`); each folder only uses the
ones above it.

| Folder   | What's in it |
| -------- | ------------ |
| `Data/`  | The generated recipe and item data (`tools/recipes.py`), and `Patches.lua`, the scheduled patches, kept by hand. |
| `Core/`  | `Events`: the event bus every module wires itself to (an error in one listener doesn't stop the rest). `Batches`: runs long jobs over thousands of items a slice per frame, in a shared time budget, so the game doesn't stall. `Store`: the saved variables and their upgrades. `Format`: money, durations, colours. `Glossary`: what each column and figure means, for hover tooltips. |
| `Model/` | Pure logic, no game API: `Recipes` (reads the data), `Calculator` (craft cost and profit), `History` (daily prices), `Ledger` (batches and profits), `Sheet` (the details panel's content), `Timing` (sell-timing patterns), `Flips` (is it a deal). |
| `Game/`  | Everything that talks to the game or Auctionator: `AuctionatorSource`, `Vendor` (merchant prices), `Seen` (which recipes are real, who knows them), `Prices` (a calculator on live prices), `Trades` (feeds the ledger), `MailTaken` (counts each mail once), `Sync` (copies Auctionator's history), `Money` (where gold comes from and goes), `Sessions` (dungeon runs and time in the world), `Consumables` (what you use up), `MarketTiming` (when to sell), `Flipping` (deals on the AH), `Advice` (the best use of an item). |
| `Views/` | What each tab shows, as rows and sheets: `RecipeList` (Crafts, Cooldowns), `LedgerView` (Ledger), `SessionView` (its runs and sessions), `Graph` (Graph), `FlipList` (Flips). |
| `UI/`    | `Widgets`, `Columns` (each view's table columns), `DetailsPanel` (draws a sheet), `Chart` (the bar chart), `Browser` (the window), `MinimapButton`, `Tooltip` (advice on item tooltips), `ProfessionTags` (profit in the profession window), `Options` (the page in the game's settings), `KeyBinding` (Ctrl+P), `Commands` (`/pf`). |

Modules announce changes on the bus (`PROFITEER_PRICES_UPDATED`,
`PROFITEER_LEDGER_UPDATED`) rather than calling the window, which listens and
redraws. Everything but `UI/` is tested without frames; `UI/` against the
shared WoW mock in `spec/helpers/wow.lua`.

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
