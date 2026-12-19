# Pathway

An in-game advisor for **World of Warcraft: Forever**: gear upgrades for your build, and profession levelling routes and money makers, worked out in the game.

## What it does

- **Upgrades** (a tab on the Character window, `/pw`): for each slot, the best upgrades for what you play (questing, dungeons, AoE, raids), each with its own spec or specs, from an Auction House scan (or Auctionator's), vendors, quest rewards and boss drops. Try items on to see the difference, put Auction House items on a shopping list, or mark vendors and quest givers on your map.
- **Professions** (a Pathway tab in the profession window, `/pw prof`): the cheapest levelling route from Auction House prices, step by step, to the usual next cap or a skill you type in, with the patterns to buy and the next rank to train; **What makes money**: the crafts and cooldown crafts that sell for more than their materials cost to buy now, with waypoints to the patterns you'd need; for gathering professions, where to go for your skill and what sells best (herbs by the zone they grow in most). Each route step can go on the shopping list.
- **Waypoint tracker** (`/pw tracker`): a small list of the vendors, drops, trainers and quest rewards you've marked. Each quest shows the whole chain before it, numbered, with what's done, where each step starts, what it asks and where to hand it in; click a diamond for the game's waypoint arrow.
- **Shopping list** (`/pw shop`): opens beside the Auction House, in folders per profession, and counts what you've bought while it waits in your mailbox.
- **Auction House scan**: one full scan, with its progress on the Pathway Scan button.

## Install

With the game closed, paste this into PowerShell (it downloads the latest version into your AddOns folder; change the path first if WoW is installed somewhere else). Run it again to update; your settings and scans are kept.

```powershell
$a = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns"; $t = Join-Path $env:TEMP "pathway-install"; Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $t | Out-Null; Invoke-WebRequest "https://github.com/adamswaine/pathway/archive/refs/heads/main.zip" -OutFile "$t\p.zip"; Expand-Archive "$t\p.zip" $t; Remove-Item "$a\Pathway" -Recurse -Force -ErrorAction SilentlyContinue; Copy-Item "$t\pathway-main" "$a\Pathway" -Recurse; Remove-Item $t -Recurse -Force; "Pathway installed in $a\Pathway"
```

Or by hand: download the ZIP (Code > Download ZIP), and put its folder in `World of Warcraft/_forever_/Interface/AddOns/`, renamed to `Pathway`.

Optional, read in game when installed: [QuestieDB](https://github.com/Questie/QuestieDB) (a fallback for quest givers and places ForeverDB lacks), [ForeverCore](https://github.com/cjber/forever-core) (Pathway adds its own profession window tab without it), Auctionator (its scans).

## Commands

`/pw` upgrades · `/pw prof` professions · `/pw shop` shopping list · `/pw scan` scan the Auction House · `/pw settings` your spec and stat weights

## Data

Data from ForeverDB.net (https://foreverdb.net): trainers, recipe and rank prices, pattern vendors and quests, quest rewards and requirements, vendor gear and its reputation, rare mobs and their loot, dungeon loot and entrances, zone levels, gathering zones. Recipe, zone, pattern and herb node details also come from Wowhead's WoW Forever pages. QuestieDB is only read while the game runs; none of its data is copied into Pathway.

## Licence

GPL-3.0-or-later; see [LICENSE](LICENSE).
