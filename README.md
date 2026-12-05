# Pathway

An in-game advisor for **World of Warcraft: Forever**: gear upgrades for your build, and profession levelling routes and money makers, worked out in the game.

## What it does

- **Upgrades** (a tab on the Character window, `/pw`): for each slot, the best upgrades for your spec and what you play, from an Auction House scan (or Auctionator's), vendors, quest rewards and boss drops. Try items on to see the difference, put Auction House items on a shopping list, or mark vendors and quest givers on your map.
- **Professions** (a tab in the profession window, `/pw prof`): the cheapest levelling route from Auction House prices, step by step, with the patterns to buy and the next rank to train; for gathering professions, where to go for your skill and what sells best. Each route step can go on the shopping list.
- **Shopping list** (`/pw shop`): opens beside the Auction House, in folders per profession, and counts what you've bought while it waits in your mailbox.
- **Auction House scan**: one full scan, with its progress on the Pathway Scan button.

## Install

Copy this folder into `World of Warcraft/_forever_/Interface/AddOns/Pathway`, then `/reload` (or restart the game the first time).

Optional, read in game when installed: [QuestieDB](https://github.com/Questie/QuestieDB) (vendors, quests, drops, trainers), [ForeverCore](https://github.com/cjber/forever-core) (the profession window tab), Auctionator (its scans).

## Commands

`/pw` upgrades · `/pw prof` professions · `/pw shop` shopping list · `/pw scan` scan the Auction House · `/pw settings` your spec and stat weights

## Data

Recipe and gathering data comes from Wowhead's WoW Forever recipe lists and profession guides. QuestieDB is only read while the game runs; none of its data is copied into Pathway.

## Licence

GPL-3.0-or-later; see [LICENSE](LICENSE).
