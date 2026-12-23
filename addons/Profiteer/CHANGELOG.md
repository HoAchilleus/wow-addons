# Changelog

All notable changes to Profiteer. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- **Sales by hour** in the Ledger: when your AH sales happen through the day.
  Each sale's real time is worked out from its mail, so offline sales count
  at the hour they sold. Exported as `sold_at`.
- Recipes made at an Alchemy Lab (flasks) show what a lab costs, how many
  crafts cover it, and the batch profit of the mats in your bags after it.
- Alt+right-click an item in your bags to keep it: no sell badge on it at a
  vendor or the AH. `/pf keep` lists, adds or clears kept items.
- Selling a spare copy of a recipe you already know counts toward paying that
  recipe back in **By recipe**, and in `v_recipe_payback` in the export.
- Dungeon runs, raids, and questing and farming out in the world, each with
  its loot, gold, consumables used and time: **Runs & sessions** and **By
  activity** in the Ledger tab compare their gold per hour, with farming split
  by zone: looting or fighting in another zone starts a new session. A run's
  time is from entering the instance to leaving it. Loot counts at what it
  sold for once it sells, and at its worth as it dropped until then.
- Consumables you use up are recorded, as a cost of the run they were used in
  and in the "Profit after costs" graph.
- Items a quest gives you count as farmed.
- Trades with other players that move gold are listed in the Ledger's
  Transactions, with the player's name.
- A "Profit after costs" graph: sales profit less player trades, flights,
  repairs, training, quest costs and AH deposits.
- At the AH, the items in your bags (in Baganator) best sold there get a light
  blue badge. `/pf ahmark` turns it off.
- Shift-click a row in the profit browser, or a reagent in a recipe's details,
  to search for its item at the AH, or link it in chat while you're typing there.
- With a vendor open, the items in your bags (in Baganator) best sold to one
  get a pink badge at their top right. `/pf vendor` turns it off.
- Tooltips of items you crafted show the break-even price: what to list one at
  to get back what its mats cost, after the AH cut, and how the AH compares.

### Changed

- Recipe data from build 1.60.1.71346 (new vendor prices for six items, and a
  few engineering and cooking reagents).
- Opening a profession window reads each recipe's reagents as the server has
  them now, so a hotfix that changes a recipe is priced right before the data
  catches up.
- Vendor sell prices come from the game itself when it has the item loaded,
  so a price the server changed after the data was generated (Undeath Engine:
  2g 50s in the data, 50s in the game) no longer shows wrongly in tooltips,
  the sell-here badges, profit sums and junk sales.
- After a patch, the tooltip gives the usual line (how the price compares with
  normal) instead of "prices settling", and the browser no longer says so.
- The tooltip's advice stands out: a gap above it, and a headline with an icon
  and a colour for selling on the AH, vendoring or crafting.
- A Profiteer page in the game's settings (Options > AddOns, or `/pf settings`):
  the lowest AH price worth listing at, as a slider, and the tooltip advice,
  profit tags and minimap button as checkboxes.
- Tooltips don't advise the AH for items under 10s each (`/pf minah` changes
  it): a vendor or a craft instead, with the AH line marked "under 10s".
  A craft's output too cheap to list counts at its vendor price, with no AH
  sell-timing line. A craft still has to bring more than the AH would.
- Hovering a column header, or a figure in the details panel, says in a few
  words what it means (cash profit against craft profit, margin, listed...).
- Item tooltips in the profession window (a recipe's reagents and what it
  makes) get Profiteer's advice too.
- The profit tag in the profession window no longer overlaps long recipe
  names: the name is cut short ("...") to end before the tag.
- Losses on item tooltips are red: a craft worth less than nothing, a craft's
  edge below selling ("-5% vs AH"), and a recipe to learn whose craft loses money.

### Fixed

- AH mail asked for again before the game had emptied it (as happens when
  opening a lot of mail) was recorded twice.
- Sales by hour put sales whose time the game doesn't give at the hour their
  gold was collected; they're left out now.
- Profiteer's lines were missing from reagent tooltips in the profession
  window, with an error about `GetContainerItemInfo`.
- The sell badges follow prices found by searching at the AH straight away, so
  they no longer disagree with the tooltip until the AH is closed.
- Reagents in the profession window get Profiteer's tooltip lines (AH and
  vendor prices), however the game fills their tooltip in.
- A soulbound copy of an item that can usually be traded, such as a BoE you've
  equipped, no longer gets "Sell on AH" advice or the AH badge: the tooltip
  and the vendor badge treat it as vendor-only.
- Paying a trainer just after using the mailbox counted as mail: a trainer's
  or flight master's fee now counts as that, and opening one NPC's window (or
  its frame hiding) closes the last. Gold sent with the Send button to your
  own characters is left out too. `/pf goldlog` shows the last gold changes and
  where each went.
- Items sold with the merchant's Sell junk button are recorded as sales, and
  buying something back counts as buying it, not as a repair.
- Gold mailed between your own characters is left out of Gold by source: your
  gold hasn't changed.
- Times under a minute read "<1m", not "21s", which showed as silver.
- Gold a quest takes counts under Quests (it was Other), and the graph redraws as
  your gold changes.
- Sales whose invoice had no item name yet were put down to the wrong item, and
  its cost taken off them. They're now matched by subject or price, or shown as
  "Unknown item" with no profit or loss. Past ones are put right.
- A purchase that came as several stacks in one mail was charged in full for
  each stack. Past ones are put right, with what was made from them.

## [0.1.0] - unreleased

### Added

- Recipe database for every crafting profession, generated from the game's data
  tables by `tools/recipes.py`.
- Profit calculator: buys each reagent the cheapest way (auction house, vendor,
  or crafting it), takes the auction house cut, and sells bind-on-pickup items
  to a vendor.
- Auction prices from Auctionator, and a daily price history copied from it
  and kept for a year.
- Vendor prices learned from every merchant you open.
- Notes which recipes exist in the game (profession windows, trainers, recipe
  items on the auction house or at merchants), which each character knows, the
  skill to learn them, and how many items each craft makes.
- `/pf top`, `/pf history`, `/pf status`, `/pf sync` and `/pf scan`.
- The profit browser (`/pf`, or the addon menu by the minimap): every recipe
  sortable by profit, margin, cost and days listed, filtered by profession,
  search, scope and character, with a details panel for each recipe.
- A £ button on the minimap opens the profit browser; drag it to move it, and
  `/pf minimap` hides it.
- Profession and Show (including one character's recipes) are dropdowns.
- Crafts and Cooldowns tabs, with each cooldown and the recipes that share it
  (from the game's data).
- A Recipe column with what learning each unknown recipe costs.
- A Station column with where each recipe must be crafted, and on the
  Cooldowns tab, which recipes share a cooldown.
- The trade ledger: AH purchases, sales and returned auctions from the
  mailbox, vendor trades, crafts and farmed materials, kept as batches across
  your characters. Each sale records a cash profit (farmed mats free) and a
  craft profit (farmed mats at their AH value). The browser's Ledger tab lists
  transactions, totals per item, or totals per recipe (with whether learning
  it paid off) over a period, filtered to mats and crafted goods, other loot,
  or sales; `/pf ledger [days]` sums it up in chat.
- Everything looted is recorded, valued at the vendor price when it has no AH
  price; learning recipes and the gold on each character are recorded too.
- The details panel sets out the numbers as labelled rows under headings, with
  the headline figure larger and profits in green or red, instead of prose.
- The window remembers where it was dragged to and what it was showing.
- Item tooltips say the best thing to do with an item (sell on the AH, sell to
  a vendor, or craft with a recipe you know) and what one brings each way.
  `/pf tooltip` turns it off.
- Every change in your gold is put down to a source: AH sales, purchases and
  deposits, vendors, quest rewards, looted gold, mail, player trades, repairs,
  flights, training or other. The Ledger tab's Gold by source view and its
  summary show what came in and went out.
- A recipe learned from an item is weighed against what that item would have
  sold for on the AH as you learned it, so a dropped recipe's Net says whether
  learning it beat selling it.

- Money shows with coin icons in the window and on tooltips.
- Ctrl+P opens the profit browser (set at first login if the key is free; change it
  under Key Bindings, AddOns).

- Profit a craft against each recipe in the game's profession window. `/pf tags`
  turns it off.
- Item tooltips suggest a recipe nobody knows yet when it would get more from
  the item, with what learning it costs and its profit a craft.

- A Graph tab: profit per day, profit as a running total, gold in and out per
  day, or gold on your characters, over 7, 30 or 90 days or all time.

- Hold Shift over a stack for what the whole stack brings; the game's own Sell
  Price line is left off tooltips, as Profiteer shows the vendor price.

- `tools/export.py` exports everything to SQLite for analysis outside the game.

- Tooltips say whether now is a good time to sell an item on the AH, from
  patterns by day of the week (price history) and time of day (each full
  Auctionator scan), pooled across items of the same kind, with your own sales
  and patches (scheduled in `Data/Patches.lua`, or a new game build) taken into
  account. The price history now covers everything Auctionator scans.
  The line is for what the best use sells: the item on the AH, or what the
  recommended craft makes; none when the best use is a vendor.
- A craft on a tooltip shows how it compares with selling the item (`+2% vs AH`).
- A patch coming up shows in the profit browser's title rather than on tooltips.

- A Flips tab: deals on the AH (well under normal, or under what a vendor pays)
  among items listed reliably, with profit, return, buy-up-to price, when
  to sell and confidence, filtered by profit and budget, and sent to an
  Auctionator shopping list in one click. The Ledger's Items filter gains
  Flips, to see how they went.

### Fixed

- No more short freeze on the first item tooltip: the sell-timing patterns for
  item groups are worked out in the background, 50 items a frame.
- No more lag spikes after leaving the auction house, after a full scan, or
  shortly after login. The price sync and the full-scan recording ran over
  every item in one go (about half a second on 9,000 items). Now they, the
  sell-timing patterns and the deal finder share one background runner, with
  4ms of work a frame between them (the slowest frame measured on real data
  is about 6ms, 9ms just after a full scan). The sync reads Auctionator's
  records directly, and after an item's first copy only the days since the
  last sync. Old days are pruned once a day, not on every sync. `/pf sync`
  says when it's finished.

- Tooltip advice no longer suggests a craft that would use up a mat you can't
  get more of when that mat is worth more elsewhere (sold, or in another recipe
  you know); the next best option shows instead. Mats you can buy count at
  their price.

- Gold sent by mail (to your other characters, say) counts as Mail, not Other.
- Items sold to a vendor have their names recorded, for items Profiteer never saw looted.

- The window's close button works in combat.
