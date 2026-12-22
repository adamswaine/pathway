-- Professions (spec/SPEC-pw-professions.md): for each crafting profession you have, the cheapest levelling route to
-- your current cap (ported from tools/tailoring_route.py) and the money makers: crafts you know or can learn, ranked
-- by profit at current Auction House prices, plus cooldown crafts (Mooncloth, Salt Shaker) with what they need and
-- when they're ready. Recipe data: Data_Recipes.lua (generated). Prices: PW:PriceData() (own scan or Auctionator).
local _, NS = ...
local PW = NS.PW
local call = PW.call

local STICKY = 1.10      -- keep the current recipe while it costs at most 10% more than the cheapest
local AH_CUT = 0.95

-- cooldown crafts: big value every few days (Forever data in wow-forever-notes.md, 2026-11-26 / 2026-12-03)
PW.COOLDOWN_CRAFTS = {
  { prof = "Tailoring", name = "Mooncloth", product = 14342, reagents = { { 14256, 2 } }, skill = 230, spell = 18560,
    every = "about 4 days", unlock = "Pattern: Mooncloth, sold in Winterspring (Everlook)", unlockWhere = "a vendor in Everlook, Winterspring" },
  { prof = "Leatherworking", name = "Refined Deeprock Salt", product = 15409, reagents = { { 8150, 1 } }, skill = 250, item = 15846,
    every = "about 3 days", unlock = "a Salt Shaker (Engineering item, Auction House)", itemWhere = "made by Engineers; Auction House" },
}

-- and every other craft with a cooldown of a day or more in the Forever client (ForeverDB, 0.37.1: Arcanite and
-- Legionite every 2 days, the elemental transmutes daily). Their recipes come with the data: some drop only and
-- aren't in Pathway's recipe lists. Where to learn one: its pattern line (vendor, quest or drop) on the page.
do
  local have = {}
  for _, cc in ipairs(PW.COOLDOWN_CRAFTS) do if cc.spell then have[cc.spell] = true end end
  local list = {}
  for spell, c in pairs(PW.FDB and PW.FDB.COOLDOWN or {}) do
    if not have[spell] and c[5] and c[5] > 0 then list[#list + 1] = { spell, c } end
  end
  table.sort(list, function(a, b) return a[1] < b[1] end)
  for _, e in ipairs(list) do
    local spell, c = e[1], e[2]
    local days = c[1] / 24
    PW.COOLDOWN_CRAFTS[#PW.COOLDOWN_CRAFTS + 1] = { prof = c[2], name = c[3], skill = c[4], product = c[5], count = c[6],
      reagents = c[7], spell = spell, every = days >= 1.5 and ("about %d days"):format(math.floor(days + 0.5)) or "every day",
      unlock = "its recipe", unlockWhere = "see where to get its recipe", fdb = true }
  end
end

-- a vendor's price for a material; some are sold to one faction only (ForeverDB: Peacebloom from Horde vendors)
local function vendorPrice(id)
  local p = PW.VENDOR and PW.VENDOR[id]
  if p then return p end
  local sd = PW.VENDOR_SIDE and PW.VENDOR_SIDE[id]
  if sd then return sd[call(UnitFactionGroup, "player") == "Horde" and 2 or 1] end
end
PW.VendorPrice = vendorPrice
-- how many one craft makes (ForeverDB: Fire Oil 2, Thorium Grenade 3)
local function made(r) return r.count or 1 end
PW.CraftCount = made

-- the Auction House price per unit when buying qty: walks up the scan's price ladder (cheapest first), so 146
-- Runecloth isn't priced at the single cheapest stack. Second value false when not enough is listed.
local function ahPrice(id, market, qty)
  local ladder = market and market.depth and market.depth[id]
  if ladder and qty and qty > 1 then
    local got, cost = 0, 0
    for _, e in ipairs(ladder) do
      local take = math.min(e[2], qty - got)
      got, cost = got + take, cost + take * e[1]
      if got >= qty then return cost / got, true end
    end
    if got > 0 then return cost / got, false end
  end
  local p = market and market.prices and market.prices[id]
  return p, p ~= nil
end

-- unit price of an item when buying qty, and how: vendor, Auction House, or made from a cheaper material
-- market = PW:PriceData() (prices, and depth when the scan was Pathway's own)
function PW.UnitPrice(id, market, prof, qty)
  local best, how = nil, nil
  local v = vendorPrice(id)
  if v then best, how = v, "vendor" end
  local ah, enough = ahPrice(id, market, qty)
  if ah and (not best or ah < best) then best, how = ah, enough and "AH" or "AH (not enough listed)" end
  local make = prof and PW.MAKES and PW.MAKES[prof] and PW.MAKES[prof][id]
  if make then
    local from = ahPrice(make[1], market, (qty or 1) * make[2])
    if from and (not best or from * make[2] < best) then best, how = from * make[2], "make" end
  end
  return best, how
end

-- an item's name; "item 1234" until the game has the item (it's asked for, and GET_ITEM_INFO_RECEIVED follows)
local function itemName(id)
  local n = call(C_Item and C_Item.GetItemNameByID or GetItemInfo, id)
  if n then return n end
  n = PW.REAGENT_NAMES and PW.REAGENT_NAMES[id]
  if n then return n end
  call(C_Item and C_Item.RequestLoadItemDataByID, id)
  return "item " .. id
end
PW.itemName = itemName
-- "item 1234": a stand-in, never worth keeping (2026-12-05: the shopping list kept it for good)
function PW.IsStandInName(n) return type(n) == "string" and n:find("^item %d+$") ~= nil end

-- skill-up chances under this are avoided while another recipe does better (see the route builder)
local MIN_CHANCE = 0.25

local function chance(colors, s)
  local _, yellow, _, grey = colors[1], colors[2], colors[3], colors[4]
  if s >= grey then return 0 end
  if s < yellow then return 1 end
  return (grey - s) / (grey - yellow)
end

-- what an item sells to a vendor for (nil until the game has loaded it)
local sellMemo = {}
local function vendorSell(id)
  if not id then return nil end
  if sellMemo[id] then return sellMemo[id] end
  local name, _, _, _, _, _, _, _, _, _, sell = call(C_Item and C_Item.GetItemInfo or GetItemInfo, id)
  if not name then call(C_Item and C_Item.RequestLoadItemDataByID, id) return nil end
  sellMemo[id] = sell or 0
  return sell
end

-- true when the game says a vendor won't buy it (sell price 0: Forever's new kits, Mystic and Forceful Heavy Armor
-- Kit, user 2026-12-06); nil while the item isn't loaded
function PW.NoVendorPrice(id)
  local each = vendorSell(id)
  if each == nil then return nil end
  return each <= 0
end

-- what a route step's materials cost, before anything is made back (user 2026-12-05: "Costs X", "Make back X" on the
-- route); nil when one isn't priced. Kept: whether what it makes is used by later steps (a bolt)
function PW.StepCost(sg, prof, market)
  local r = sg and sg.r
  if not r then return nil end
  local total = 0
  for _, rg in ipairs(r.reagents) do
    local p = PW.UnitPrice(rg[1], market, prof)
    if not p then return nil end
    total = total + p * rg[2] * (sg.crafts or 0)
  end
  return total, (PW.CREATES and PW.CREATES[prof] and PW.CREATES[prof][r.spell]) ~= nil
end

-- ForeverDB (Data_ForeverDB.lua, bundled; user 2026-12-05): what a trainer asks to teach a recipe, and a vendor selling
-- its pattern to your faction (the cheapest), both as players saw them in WoW Forever. Shown with ForeverDB's credit.
function PW.TrainerCost(spell)
  return spell and PW.FDB and PW.FDB.TRAINER and PW.FDB.TRAINER[spell] or nil
end
-- a recipe only a few trainers teach (ForeverDB: 4 or fewer for your faction, as seen in Forever; user 2026-12-06:
-- Guardian Gloves said "learn from a trainer" when only Artisan and Master trainers teach it): the one to go to (seen
-- in your zone first), as a waypoint source, with how many there are. nil: any trainer of the profession teaches it.
-- a zone well above your level (user 2026-12-06: a level 34's route sent her to Everlook, Winterspring, 55-60, for a
-- pattern: "not advise it just because it saves some money"): its lowest level more than ZONE_SLACK above yours.
-- Returns the zone's { lowest, highest } then, else nil. Zones with no known range (cities, Forever's new ones): nil.
-- your level, or the level asked about (PW.ReachLevel: from which level a recipe comes within reach)
local levelAsked
function PW.MyLevel() return levelAsked or call(UnitLevel, "player") or 0 end
local ZONE_SLACK = 5
PW.ZONE_SLACK = ZONE_SLACK
function PW.TooHigh(map)
  local z = map and PW.ZONE_LEVEL and PW.ZONE_LEVEL[map]
  if z and z[1] > PW.MyLevel() + ZONE_SLACK then return z end
  return nil
end

-- zones named in a route (the gathering bands: "The Hinterlands, Searing Gorge or Badlands") that are well above your
-- level, as "The Hinterlands (43-50)"; nil if none (user 2026-12-11: a warning in the tooltip when Pathway sends you
-- somewhere too high to farm)
function PW.ZonesTooHigh(text)
  if not (text and PW.ZONE_BY_NAME) then return nil end
  local out = {}
  for z in (text:gsub("%s*%b()", "")):gmatch("[^,;]+") do
    z = z:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^or%s+", "")
    for part in (z .. " or "):gmatch("(.-)%s+or%s+") do
      local hi = PW.TooHigh(PW.ZONE_BY_NAME[part])
      if hi then out[#out + 1] = ("%s (%d-%d)"):format(part, hi[1], hi[2]) end
    end
  end
  return #out > 0 and table.concat(out, ", ") or nil
end

function PW.RecipeTrainer(spell)
  local rows = spell and PW.FDB and PW.FDB.FEW_TRAINERS and PW.FDB.FEW_TRAINERS[spell]
  if not rows then return nil end
  local mine = call(UnitFactionGroup, "player") == "Horde" and "H" or "A"
  local here = call(C_Map and C_Map.GetBestMapForUnit, "player")
  local best, n
  n = 0
  for _, t in ipairs(rows) do
    if t[1] == mine then
      n = n + 1
      -- seen in Forever before Classic's, then one in your zone, then one with a map point
      local function score(x) return (x[9] and 0 or 4) + (x[5] and x[5] == here and 2 or 0) + (x[5] and 1 or 0) end
      if not best or score(t) > score(best) then best = t end
    end
  end
  if not best then return nil end
  -- which of them: the one seen teaching it in Forever where known (PW.StepTrainer; route audit 2026-12-06)
  local own = PW.StepTrainer and PW.StepTrainer(spell)
  if own then own.count = n return own end
  return { kind = "trainer", npc = best[2], name = best[3], title = best[4] ~= "" and best[4] or nil, map = best[5], x = best[6],
    y = best[7], zone = best[8], fdb = true, count = n, classic = best[9] or nil }
end

-- the trainer to name for a trainer recipe (user 2026-12-06: Minor Mana Potion named Ainethil the Artisan, the first
-- of everyone teaching the Apprentice rank; the Journeyman taught it): from who ForeverDB says teaches this recipe on
-- your side, those seen teaching it in Forever when known; then one in your zone, then the lowest rank of trainer who
-- teaches it (a Journeyman for an early recipe), then one in a city. nil when ForeverDB has no list for it.
function PW.StepTrainer(spell)
  local T, N = PW.FDB and PW.FDB.TEACH, PW.FDB and PW.FDB.TEACHER_NPC
  local e = spell and T and T[spell]
  if not (e and N) then return nil end
  local tag = call(UnitFactionGroup, "player") == "Horde" and "H" or "A"
  local ids = e[tag]
  if not ids then return nil end
  local W = PW.World
  local here = call(C_Map and C_Map.GetBestMapForUnit, "player")
  -- those seen teaching it in Forever come first; the lowest rank among them (else among all) is the one to match
  local seen = {}
  for _, id in ipairs(e[tag .. "c"] or {}) do seen[id] = true end
  local anySeen = next(seen) ~= nil
  local need = 5
  for _, id in ipairs(ids) do
    local t = N[id]
    if t and t[2] ~= "" and (seen[id] or not anySeen) then need = math.min(need, W.TitleRank(t[2])) end
  end
  local best, bestScore
  for _, id in ipairs(ids) do
    local t = N[id]
    if t and t[1] ~= "" and (t[3] or t[6] ~= "") then
      local rank = W.TitleRank(t[2])
      local score = (PW.TooHigh(t[3]) and -20 or 0) + (seen[id] and 8 or 0) + (t[7] and 0 or 4) + (t[3] and t[3] == here and 2 or 0) + (t[3] and 1 or 0)
        + (rank >= need and (6 - (rank - need)) / 12 or 0) + (W.CITY[t[3]] and 0.05 or 0)
      if not best or score > bestScore then best, bestScore = { id, t }, score end
    end
  end
  if not best then return nil end
  local id, t = best[1], best[2]
  return { kind = "trainer", npc = id, name = t[1], title = t[2] ~= "" and t[2] or nil, map = t[3], x = t[4], y = t[5],
    zone = t[6], fdb = true, classic = t[7] or nil, confirmed = seen[id] or nil, count = #ids }
end

-- nil: ForeverDB doesn't know the pattern. { none = true, drop }: it does, and no vendor was seen selling it to your
-- faction in Forever (user 2026-12-05: Raptor Hide Harness sent an Alliance hunter to Arathi, to a Horde vendor)
-- the quest that gives a pattern to your faction (user 2026-12-05: name it, and a waypoint to its giver): { id, name,
-- level, req, giver, map, x, y, zone } from ForeverDB (the giver and where: only as players saw them in Forever);
-- nil when no quest gives it to your faction
function PW.PatternQuest(e, side)
  local Q = PW.FDB and PW.FDB.QUEST
  if not (e and type(e.quest) == "table" and Q) then return nil end
  for _, id in ipairs(e.quest) do
    local q = Q[id]
    if q and (q[4] == "both" or q[4] == side) then
      local out = { id = id, name = q[1], level = q[2], req = q[3], giver = q[5], map = q[6], x = q[7], y = q[8], zone = q[9],
        classic = q[10] or nil }
      -- what it asks: items to hand in, a reputation, a quest to complete first (PW.QUEST_REQ; user 2026-12-06)
      local rq = PW.QUEST_REQ and PW.QUEST_REQ[id]
      if rq then out.items, out.rep, out.prev, out.skill = rq.items, rq.rep, rq.prev, rq.skill end
      -- the whole chain before it (user 2026-12-18: only one quest back was known; ForeverDB's chains, PW.FDB.QCHAIN)
      if PW.FDB.QCHAIN and PW.FDB.QCHAIN[id] and PW.World and PW.World.QuestChain then
        out.chain = PW.World.QuestChain(id, nil, side == "alliance" and "A" or (side == "horde" and "H") or nil)
      end
      if not out.map then
        -- the giver not seen in Forever yet: QuestieDB's, if it's installed
        local g = PW.World and PW.World.QuestGiver and PW.World.QuestGiver(id)
        if g then out.giver, out.map, out.x, out.y, out.zone, out.questie, out.classic = g.giver, g.map, g.x, g.y, g.zone, true, true end
      end
      return out
    end
  end
end

function PW.PatternVendor(spell)
  local e = spell and PW.FDB and PW.FDB.PATTERN and PW.FDB.PATTERN[spell]
  if not e then return nil end
  local side = call(UnitFactionGroup, "player") == "Horde" and "horde" or "alliance"
  local best
  -- the cheapest in a zone fit for your level, else the cheapest (user 2026-12-06)
  for _, v in ipairs(e[side] or {}) do
    local bad, bestBad = PW.TooHigh(v[2]) and 1 or 0, best and (PW.TooHigh(best[2]) and 1 or 0)
    if not best or bad < bestBad or (bad == bestBad and v[5] < best[5]) then best = v end
  end
  if not best then return { item = e.item, none = true, drop = e.drop, quest = PW.PatternQuest(e, side) } end
  return { item = e.item, price = best[5],
    src = { kind = "vendor", npc = best[1], map = best[2], x = best[3], y = best[4], name = best[6], zone = best[7], fdb = true } }
end

local planMarket   -- the prices a route is being planned with (PW.Route's market), while it is
-- a pattern on the Auction House (user 2026-12-06: Tailoring 280-300 had no route in Forever, its patterns all drops,
-- yet Runecloth Headband's was listed for 1g 74s): its price in your own scan (or Auctionator's), nil when not listed
function PW.PatternAH(spell, market)
  local e = spell and PW.FDB and PW.FDB.PATTERN and PW.FDB.PATTERN[spell]
  if not (e and e.item) then return nil end
  market = market or planMarket or PW:PriceData()
  local p = market and market.prices and market.prices[e.item]
  return p, e.item
end
-- how you'd get a pattern now: a vendor in a zone fit for you, a quest you can do, else the Auction House if it's listed.
-- pv (PatternVendor's), how ("vendor", "quest", "ah", or nil: not now), price (what it costs you)
function PW.PatternBuy(spell)
  local pv = PW.PatternVendor(spell)
  if not pv then return nil end
  if pv.src and not PW.TooHigh(pv.src.map) then return pv, "vendor", pv.price or 0 end
  if pv.none and pv.quest and not PW.QuestBlock(pv.quest, true) then return pv, "quest", 0 end
  local ah = PW.PatternAH(spell)
  if ah then return pv, "ah", ah end
  return pv, nil
end

-- Sell price (user 2026-12-08, was a list of modes under Sell price options since 2026-12-06): what a route's crafts
-- fetch, shown three ways side by side in the Shopping list's Sell columns, as Crafter's Journal does: a vendor's price (sure), half of what's made on the
-- Auction House (somewhere in the middle; no fixed "sell 5" or "sell 20"), and all of it on the AH (the best case).
-- The AH price is less its 5% cut, never under the vendor's; an item with no AH price is the vendor's. The route
-- isn't picked with any of them (Default: what you buy now).
local AH_CUT = 0.95
PW.SELL_WAYS = {
  { key = "vendor", label = "Vendor", share = 0, tip = "All sold to a vendor" },
  { key = "half", label = "Vendor + AH", share = 0.5, tip = "Half on the AH, half to a vendor" },
  { key = "ah", label = "AH", share = 1, tip = "All on the AH, if they sell" },
}
-- the hidden "Sell what you make" route mode (tests only) credits up to this many of each thing at the AH price
local BIG_CAP = 20
-- an AH price to sell at: only with a few listed (user 2026-12-06: one Minor Mana Potion listed at 25g made a route
-- step "sell" 52 of them for 475g). With the scan's depth (Pathway's own scan): nil when fewer than MIN_LISTED are up,
-- with how many and at what. Without depth (Auctionator's prices) the price as it is.
local MIN_LISTED = 3
PW.MIN_LISTED = MIN_LISTED
function PW.AHSellPrice(id, market)
  local p = id and market and market.prices and market.prices[id]
  if not p then return nil end
  local ladder = market.depth and market.depth[id]
  if ladder then
    local n = 0
    for _, e in ipairs(ladder) do n = n + (e[2] or 0) end
    if n < MIN_LISTED then return nil, n, p end
  elseif market.listed and PW.PRODUCT_IDS[id] then
    -- a crafted item: how many the scan saw (0.37.68+; user 2026-12-08: a bag "sells" for 1000g off one listing)
    local n = market.listed[id] or 0
    if n < MIN_LISTED then return nil, n, p end
  end
  return p
end
local ahSell = PW.AHSellPrice

-- what crafts make: the scan counts their listings (Scan.lua), so a lone listing isn't taken as a sell price
PW.PRODUCT_IDS = {}
for _, list in pairs(PW.RECIPES or {}) do
  for _, r in ipairs(list) do if r.product then PW.PRODUCT_IDS[r.product] = true end end
end

-- the extra over the vendor for n made when a share of them (0 to 1) sells at the AH price, and how many that is
local function ahExtra(id, market, n, share)
  if not share or share <= 0 then return 0, 0 end
  local p = ahSell(id, market)
  if not p then return 0, 0 end
  local gap = p * AH_CUT - (vendorSell(id) or 0)
  if gap <= 0 then return 0, 0 end
  local sold = n * share
  return gap * sold, sold
end

-- what a route step makes back: a vendor's price for each made, plus the AH extra for a share of them (0 vendor, the
-- default; 0.5 half; 1 all). nil for an intermediate kept for later steps (a bolt), or while the game hasn't loaded
-- the item. Also: the vendor's price each, and how many count at the AH price.
function PW.SellBack(sg, prof, market, share)
  local r = sg and sg.r
  if not r or not r.product or (sg.crafts or 0) <= 0 then return nil end
  if PW.CREATES and PW.CREATES[prof] and PW.CREATES[prof][r.spell] then return nil end
  local each = vendorSell(r.product)
  local n = sg.crafts * made(r)
  local extra, sold = ahExtra(r.product, market or (PW.PriceData and PW:PriceData()), n, share)
  if (not each or each <= 0) and extra <= 0 then return nil end
  return (each or 0) * n + extra, each, sold
end

-- what crafting it costs (materials priced for how many the whole route needs). While levelling: an intermediate
-- it makes (a bolt kept for later) is credited at its price, anything else at what it makes back (above; crafts: how
-- many of it the last plan made, for the AH estimate's share)
-- "On a budget" (user 2026-12-06: Alchemy 40-75 at 42g "seems crazy high" for a new player): the route is picked by
-- what you pay up front; what you could sell (the Sell price option) is still shown, but doesn't pick the route
-- (Within my gold plans the same way: what you can afford is what you pay now, not what you'd sell later)
-- Route mode (user 2026-12-06: "at its core the add on should by default try and work on a budget"): On a budget (the
-- default), Within my gold, Big baller (was Best value: levels by making things to sell, can need thousands up front).
-- PathwayDB.routeMode: nil (budget), "afford" or "big". Simplify is a separate tick (PathwayDB.routeSimple) that goes
-- with any mode. Older saved choices carry over once: Best value was nil, so it becomes On a budget; Simple becomes On a
-- budget with Simplify; the 0.37.14-0.37.23 checkboxes likewise.
-- 2026-12-07 (user): On a budget is named Default; Big baller is out of the menu (it levelled by what crafts sell for:
-- ~8,500g up front to end ~1,200g ahead, only if hundreds of crafts all sold; money-making is the Make profit tab).
-- The planner keeps it as a hidden mode ("big", for tests that compare the two ways of picking); a saved Big baller
-- choice moves to Default once.
PW.ROUTE_MODES = {
  { key = "budget", label = "Default", short = "cheapest to buy now",
    tip = nil },   -- (its short words say it: user 2026-12-18)
  { key = "afford", label = "Within my gold", short = "only as far as your gold goes",
    tip = nil },
}
local HIDDEN_BIG = { key = "big", label = "Sell what you make", short = "", tip = "" }
local ROUTE_MODE = {}
for _, m in ipairs(PW.ROUTE_MODES) do ROUTE_MODE[m.key] = m end
ROUTE_MODE.big = HIDDEN_BIG
function PW.RouteMode()
  local db = PathwayDB
  if not db then return ROUTE_MODE.budget end
  if db.routeMode == nil and (db.profAfford or db.profBudget or db.profSimple) then
    db.routeMode = db.profAfford and "afford" or nil
    if db.profSimple then db.routeSimple = true end
  end
  db.profAfford, db.profBudget, db.profSimple = nil, nil, nil
  if db.routeMode == "simple" then db.routeMode, db.routeSimple = nil, true
  elseif db.routeMode == "budget" then db.routeMode = nil end
  if db.routeMode == "big" and not db.routeBigGone then db.routeMode = nil end   -- (once: Big baller left the menu)
  db.routeBigGone = true
  return ROUTE_MODE[db.routeMode] or ROUTE_MODE.budget
end
function PW.SetRouteMode(k)
  if PathwayDB and ROUTE_MODE[k] then
    PathwayDB.routeMode = (k ~= "budget") and k or nil
    PathwayDB.profAfford, PathwayDB.profBudget, PathwayDB.profSimple = nil, nil, nil
  end
end
function PW.ProfBudget() return PW.RouteMode().key ~= "big" end

-- Goal (user 2026-12-08: "i want to get to 250 and then the route will adapt"): the skill the route plans to, per
-- character and profession. Without one: the rank's cap (at the cap, the next 25; not learned, the whole way).
-- A goal reached (or at or below your skill) is dropped.
function PW.ProfGoal(prof, rank)
  local cd = PW.CharData and PW:CharData()
  local g = cd and cd.profGoals and cd.profGoals[prof]
  if g and rank and g <= rank then cd.profGoals[prof] = nil; g = nil end
  return g
end
function PW.SetProfGoal(prof, g)
  local cd = PW.CharData and PW:CharData()
  if not cd or not prof then return end
  g = tonumber(g)
  if g then g = math.floor(g) end
  if g and (g < 2 or g > 300) then g = math.max(2, math.min(300, g)) end
  cd.profGoals = cd.profGoals or {}
  cd.profGoals[prof] = g
end
-- the skill the route plans to for a profession entry p ({ name, rank, max, unlearned }), and whether it's the usual
function PW.RouteTarget(p)
  local usual = p.max
  if p.rank >= p.max then usual = math.min(300, p.rank + 25) end
  if p.unlearned then usual = 300 end
  local g = PW.ProfGoal(p.name, p.rank)
  if g and g > p.rank then return g, false end
  return usual, true
end
-- Simplify (user 2026-12-06: "suggesting like 4 crafts when one might be enough"): fewer changes of craft. The current
-- craft is kept while it still levels you at least 1 time in 3 and costs at most 3x the cheapest (or 3s a point more); a
-- change picks, among those near the cheapest, the one that stays useful longest (its grey highest)
function PW.ProfSimple() PW.RouteMode() return PathwayDB ~= nil and PathwayDB.routeSimple == true end
function PW.SetSimple(on) if PathwayDB then PathwayDB.routeSimple = on and true or nil end end

-- "Within my gold" (user 2026-12-06: even On a budget, a player was told to buy what she couldn't afford): the route as far
-- as your gold goes now. Steps in order, each with its materials to buy and its recipe or pattern to learn; the step
-- your gold runs out in is cut to the crafts you can pay for (its skill reach in proportion); nothing after it.
-- Returns the steps you can afford, the skill they reach, what the whole route would have cost, and what they cost.
function PW.ProfAfford() return PW.RouteMode().key == "afford" end
function PW.AffordCut(route, prof, market, gold)
  local out, used, spent, reach, whole = {}, {}, 0, nil, 0
  local learned, stopped = {}, false
  for _, sg in ipairs(route and route.segments or {}) do
    if not sg.r then
      if not stopped then out[#out + 1] = sg end
    else
      local learn = 0
      if not sg.known and not learned[sg.r.spell] then
        if sg.r.src == "V" then
          local _, _, price = PW.PatternBuy(sg.r.spell)
          learn = price or 0
        else
          learn = PW.TrainerCost(sg.r.spell) or 0
        end
      end
      local probe = {}
      for id, n in pairs(used) do probe[id] = n end
      local _, mats = PW.RouteShopping({ sg }, prof, market, probe)
      whole = whole + learn + (mats or 0)
      if not stopped then
        if spent + learn + (mats or 0) <= gold then
          PW.RouteShopping({ sg }, prof, market, used)
          learned[sg.r.spell] = true
          spent = spent + learn + (mats or 0)
          out[#out + 1] = sg
          reach = sg.to
        else
          -- part of it: as many crafts as the gold left buys, once the recipe is paid for
          local left = gold - spent - learn
          local per = (sg.crafts or 0) > 0 and (mats or 0) / sg.crafts or nil
          local n = (left > 0 and per and per > 0) and math.floor(left / per) or 0
          if n >= 1 and sg.to > sg.from then
            local to = sg.from + math.floor((sg.to - sg.from) * n / sg.crafts)
            if to > sg.from then
              local part = {}
              for k, v in pairs(sg) do part[k] = v end
              part.crafts, part.to, part.cost, part.partOf = n, to, (sg.cost or 0) * n / sg.crafts, sg
              local _, pm = PW.RouteShopping({ part }, prof, market, used)
              spent = spent + learn + (pm or 0)
              out[#out + 1] = part
              reach = to
            end
          end
          stopped = true
        end
      end
    end
  end
  return out, reach, whole, spent
end

-- noAH: a vendor's price only (the planner adds the AH share itself, for the first few of each item)
local function craftCost(r, market, prof, credit, need, crafts, noAH)
  local total = 0
  for _, rg in ipairs(r.reagents) do
    local p = PW.UnitPrice(rg[1], market, prof, need and need[rg[1]])
    if not p then return nil end
    total = total + p * rg[2]
  end
  if credit then
    local mk = PW.CREATES and PW.CREATES[prof] and PW.CREATES[prof][r.spell]
    if mk then total = total - (PW.UnitPrice(mk, market, prof, need and need[mk]) or 0) * (r.count or 1)
    else
      total = total - (vendorSell(r.product) or 0) * (r.count or 1)
    end
  end
  return total
end

local function known(spell) return call(IsPlayerSpell, spell) and true or false end
PW._CraftCost = function(...) return craftCost(...) end   -- (for tests and the route audit)

-- your crafting professions: { name, rank, max, icon, data = has route data }
function PW:MyProfessions()
  local out = {}
  -- (one per slot, nil where a slot is empty: a numeric loop, not ipairs, which stopped at the first empty slot and
  -- missed Cooking on a character with no main profession, and Fishing/Cooking behind the empty Archaeology slot;
  -- user 2026-12-17)
  local slots = { call(GetProfessions) }
  for i = 1, 8 do
    local idx = slots[i]
    local name, icon, rank, max
    if idx then name, icon, rank, max = call(GetProfessionInfo, idx) end
    if name then out[#out + 1] = { name = name, icon = icon, rank = rank or 0, max = max or 0, data = PW.RECIPES[name] ~= nil,
      gather = PW.GATHER_KNOWN and PW.GATHER_KNOWN[name] or nil } end
  end
  return out
end

-- every profession, for the ones you haven't learned (user 2026-12-06: someone who dropped one, or is curious what
-- another costs from scratch). Secondary ones (Cooking, First Aid, Fishing) can always be learned on top of your two
-- main ones: shown with yours, marked not learned; main ones you don't have go under Not learned.
PW.ALL_PROFESSIONS = {
  { name = "Alchemy", icon = "Interface\\Icons\\Trade_Alchemy" },
  { name = "Blacksmithing", icon = "Interface\\Icons\\Trade_BlackSmithing" },
  { name = "Enchanting", icon = "Interface\\Icons\\Trade_Engraving" },
  { name = "Engineering", icon = "Interface\\Icons\\Trade_Engineering" },
  { name = "Leatherworking", icon = "Interface\\Icons\\INV_Misc_ArmorKit_17" },
  { name = "Tailoring", icon = "Interface\\Icons\\Trade_Tailoring" },
  { name = "Herbalism", icon = "Interface\\Icons\\Spell_Nature_NatureTouchGrow" },
  { name = "Mining", icon = "Interface\\Icons\\Trade_Mining" },
  { name = "Skinning", icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" },
  { name = "Cooking", icon = "Interface\\Icons\\INV_Misc_Food_15", secondary = true },
  { name = "First Aid", icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", secondary = true },
  { name = "Fishing", icon = "Interface\\Icons\\Trade_Fishing", secondary = true },
}
-- your professions, then the secondary ones you haven't learned (active); the main ones you don't have (inactive).
-- One not learned is a preview from skill 1: { unlearned = true, rank = 1, max = 0 }. mains = how many main
-- professions you have (two is the limit).
function PW:ProfessionList()
  local mine, have, mains = PW:MyProfessions(), {}, 0
  local active, inactive = {}, {}
  for _, p in ipairs(mine) do
    have[p.name] = true
    active[#active + 1] = p
  end
  for _, a in ipairs(PW.ALL_PROFESSIONS) do
    if have[a.name] then
      if not a.secondary then mains = mains + 1 end
    else
      local p = { name = a.name, icon = a.icon, rank = 1, max = 0, unlearned = true, secondary = a.secondary,
        data = PW.RECIPES[a.name] ~= nil, gather = PW.GATHER_KNOWN and PW.GATHER_KNOWN[a.name] or nil }
      if a.secondary then active[#active + 1] = p else inactive[#inactive + 1] = p end
    end
  end
  return active, inactive, mains
end

-- cooldown crafts (one every few days) can't be a levelling step (2026-12-04: Tailoring 230-250 was routed through
-- 20 Mooncloth, about 80 days of cooldowns)
local ON_COOLDOWN = {}
for _, cc in ipairs(PW.COOLDOWN_CRAFTS) do if cc.spell then ON_COOLDOWN[cc.spell] = true end end

-- one pass: for each skill point, the recipe with the cheapest expected cost per point
-- a pattern recipe you don't know, no vendor sells you in Forever and no quest gives: not a route step (user 2026-12-05)
-- whether a quest that gives a pattern is for you now (user 2026-12-06, after Talra and Wild Leather Helmet: "if someone
-- cannot pick the quest up at their level, we do not show it; if they can but it's a high level quest we should not
-- advise it just because it saves some money"; every quest judged the same way). Returns nil when it's fine, else why:
--   "level"  you can't pick it up yet (its required level, or its own level where that isn't known)
--   "prev"   a quest to complete first that you haven't and couldn't do yet either (ForeverDB's chain, Classic data;
--            the game says if you've done it)
--   "rep"    it needs a reputation you haven't (ForeverDB's faction and standing; a faction you haven't met counts as
--            Neutral at best; with no standing given, not counted on)
--   "skill"  it needs more skill in a profession than you have (ForeverDB, Classic data until seen in Forever: Nat
--            Pagle's Angler Extreme needs Fishing 225, as the user found in game)
--   "high"   you could pick it up, but it's above your level: not one to send you on to save a little (routes only)
--   "zone"   its giver is in a zone well above your level (PW.TooHigh; routes only)
function PW.QuestBlock(q, forRoute)
  if not q then return nil end
  local lvl = PW.MyLevel()
  local need = q.req or q.level
  if need and lvl < need then return "level" end
  if q.chain then
    -- quests to do first (the whole chain): only a bar when you couldn't do one of them either (as below)
    for _, st in ipairs(q.chain) do
      if (st.req and st.req > 0 and lvl < st.req) or (forRoute and st.level and st.level > lvl) then return "prev" end
    end
  elseif q.prev then
    -- a quest to do first: only a bar when you couldn't do that one either (route audit 2026-12-06: blocking it outright
    -- left Blacksmithing 260-300 empty at 60, the Imperial Plate quests all after "A Blue Light Bargain"). Otherwise the
    -- pattern line says to do it first.
    local done = call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, q.prev[1])
    local pq = not done and PW.FDB and PW.FDB.QUEST and PW.FDB.QUEST[q.prev[1]]
    if pq then
      local pneed = pq[3] or pq[2]
      if (pneed and lvl < pneed) or (forRoute and pq[2] and pq[2] > lvl) then return "prev" end
    end
  end
  if q.rep then
    local need = q.rep[2]
    if not need then return "rep" end
    local st = PW.Standing(q.rep[1], q.rep[4])
    if (st or 0) < need and not (st == nil and need <= 4) then return "rep" end
  end
  if q.skill and q.skill[2] then
    local want = tostring(q.skill[1]):lower():gsub("[^%a]", "")
    local have
    for _, p in ipairs(PW:MyProfessions()) do
      if tostring(p.name):lower():gsub("[^%a]", "") == want then have = p.rank end
    end
    if (have or 0) < q.skill[2] then return "skill" end
  end
  if forRoute and q.level and q.level > lvl then return "high" end
  if forRoute and PW.TooHigh(q.map) then return "zone" end
  return nil
end

-- a recipe only a specialisation teaches, and you haven't that specialisation (user 2026-12-06: a leatherworker's route
-- mixed Elemental and Dragonscale recipes): ForeverDB's trainers' titles, the game for whether you have it
-- (and a pattern that says so on its tooltip: PW.PATTERN_REQ, Wowhead Forever)
local function needsSpec(r)
  local sp = (PW.FDB and PW.FDB.SPEC and PW.FDB.SPEC[r.spell]) or (PW.PATTERN_REQ and PW.PATTERN_REQ[r.spell] and PW.PATTERN_REQ[r.spell].spec)
  return sp ~= nil and not call(IsPlayerSpell, sp)
end
PW.NeedsSpec = needsSpec

-- your standing with a faction, by name (1 Hated .. 8 Exalted; nil: not met yet), from the game; read again when your
-- reputation changes
local standings
local function readStandings()
  standings = {}
  local R = C_Reputation
  local n = call(R and R.GetNumFactions or GetNumFactions) or 0
  for i = 1, n do
    if R and R.GetFactionDataByIndex then
      local d = call(R.GetFactionDataByIndex, i)
      if d and d.name and not d.isHeader then standings[d.name] = d.reaction end
    else
      local name, _, standing, _, _, _, _, _, isHeader = call(GetFactionInfo, i)
      if name and not isHeader then standings[name] = standing end
    end
  end
end
-- by the faction's ID when it's known (any language; ForeverDB, 2026-12-10), else by its English name
function PW.Standing(faction, id)
  if id and PW.World and PW.World.standing then
    local st = PW.World.standing(id)
    if st then return st end
  end
  if not standings then readStandings() end
  return standings[faction]
end
PW:On("UPDATE_FACTION", function() standings = nil end)
-- a pattern needing a standing you haven't (user 2026-12-06: Heavy Timbermaw Belt, Honored with Timbermaw Hold)
local function needsRep(r)
  local q = PW.PATTERN_REQ and PW.PATTERN_REQ[r.spell]
  return q ~= nil and q.rep ~= nil and (PW.Standing(q.rep[1], q.rep[4]) or 0) < q.rep[2]
end
PW.NeedsRep = needsRep

local function allTrainersTooHigh(spell)
  local T, N = PW.FDB and PW.FDB.TEACH, PW.FDB and PW.FDB.TEACHER_NPC
  local ids = T and N and T[spell] and T[spell][call(UnitFactionGroup, "player") == "Horde" and "H" or "A"]
  if not ids or #ids == 0 then return false end
  for _, id in ipairs(ids) do
    local t = N[id]
    if not t or not t[3] or not PW.TooHigh(t[3]) then return false end
  end
  return true
end

-- a trainer's gear recipe before your level (user 2026-12-06: a level 34 player sent to train Turtle Scale Breastplate, which
-- her trainer wouldn't teach before 36): r.lvl, the level to use what it makes (ForeverDB). The trainer's own level isn't
-- in any data; going by the item's errs a level late rather than early.
local function tooLowToTrain(r)
  return r.src == "T" and not r.auto and r.lvl ~= nil and PW.MyLevel() < r.lvl
end
PW.TooLowToTrain = tooLowToTrain

local function outOfReach(r, knownMemo)
  -- a trainer recipe no trainer teaches your faction (ForeverDB; route audit 2026-12-06: Alliance routes used Horde-only
  -- Discolored Healing Potions)
  local nt = r.src == "T" and PW.FDB and PW.FDB.NO_TRAINER and PW.FDB.NO_TRAINER[r.spell]
  if (nt and nt == (call(UnitFactionGroup, "player") == "Horde" and "H" or "A")) or needsSpec(r) or tooLowToTrain(r) then
    local k = knownMemo[r.spell]
    if k == nil then k = known(r.spell); knownMemo[r.spell] = k end
    return not k
  end
  -- a trainer recipe whose trainers (for your faction) are all in zones well above your level
  if r.src == "T" and allTrainersTooHigh(r.spell) then
    local k = knownMemo[r.spell]
    if k == nil then k = known(r.spell); knownMemo[r.spell] = k end
    return not k
  end
  if r.src ~= "V" then return false end
  local k = knownMemo[r.spell]
  if k == nil then k = known(r.spell); knownMemo[r.spell] = k end
  if k then return false end
  if needsRep(r) then return true end
  -- no way to get the pattern now: no vendor in a zone fit for you, no quest you can do (PW.QuestBlock), and none on
  -- the Auction House at your last scan (PW.PatternBuy)
  local pv, how = PW.PatternBuy(r.spell)
  return pv ~= nil and how == nil
end
PW._OutOfReach = function(r) return outOfReach(r, {}) end   -- (for tests)

-- a stretch of a route with nothing in reach (route audit 2026-12-06: First Aid 210-225 at level 20, its manuals sold in
-- zones well above): the lowest level at which a recipe for skill s comes within reach, nil if none by 60
function PW.ReachLevel(prof, s)
  local best
  for lv = PW.MyLevel() + 1, 60 do
    levelAsked = lv
    for _, r in ipairs(PW.RECIPES[prof] or {}) do
      if r.learn <= s and chance(r.colors, s) > 0 and not outOfReach(r, {}) then best = lv break end
    end
    if best then break end
  end
  levelAsked = nil
  return best
end

-- the same stretch, when no level opens it: the easiest reputation that does (route audit 2026-12-06: Tailoring 280-300
-- in Forever is Cenarion Circle patterns; Venomspew Gloves at Friendly). { faction, standing, standing name, recipe }
-- (over a stretch from s to upto: the easiest anywhere in it)
function PW.ReachRep(prof, s, upto)
  local best
  for _, r in ipairs(PW.RECIPES[prof] or {}) do
    local q = PW.PATTERN_REQ and PW.PATTERN_REQ[r.spell]
    if q and q.rep and r.learn <= (upto or s) and r.colors[4] > s and not needsSpec(r) then
      local pv = PW.PatternVendor(r.spell)
      if pv and pv.src and not PW.TooHigh(pv.src.map) and (not best or q.rep[2] < best[2]) then
        best = { q.rep[1], q.rep[2], q.rep[3], r.name }
      end
    end
  end
  return best
end

-- can't be had at all yet, for Make profit and cooldown uses (which, unlike routes, still show patterns that only drop,
-- with where): no trainer of your faction teaches it, or its pattern only comes from a quest above your level
local function cantGet(r, memo)
  local k = memo[r.spell]
  if k == nil then k = known(r.spell); memo[r.spell] = k end
  if k then return false end
  local nt = r.src == "T" and PW.FDB and PW.FDB.NO_TRAINER and PW.FDB.NO_TRAINER[r.spell]
  if nt and nt == (call(UnitFactionGroup, "player") == "Horde" and "H" or "A") then return true end
  if needsSpec(r) or tooLowToTrain(r) then return true end
  if r.src ~= "V" then return false end
  if needsRep(r) then return true end
  local pv = PW.PatternVendor(r.spell)
  -- (Make profit: a quest you can't pick up, or haven't unlocked; one needing reputation is shown, said)
  local why = pv and pv.none and pv.quest and PW.QuestBlock(pv.quest, false)
  return why == "level" or why == "prev"
end

-- follow: { [skill point] = spell } a route the player is on (user 2026-12-05: keep showing it rather than jumping to
-- a new one); its recipe is taken at each point it can still be made, the cheapest wherever it can't
local function plan(recipes, market, prof, rank, target, need, follow, craftsBy, usedPts)
  local steps, cur = {}, nil
  local knownMemo, reach = {}, {}
  -- a recipe costs the same at every skill point: price it once per pass (was once per point: ~230 ms per route)
  -- what each craft costs, a vendor's price credited; the AH share (Sell price option) only for the first few of each
  -- item the route makes (user 2026-12-06: credited over the whole route and recomputed per pass, Cerulean Dye
  -- flipped between "pays for itself" and "dear" and the route ended on 42g of it), and none On a budget
  local costs, gaps, sold = {}, {}, {}
  local cap = (not PW.ProfBudget()) and BIG_CAP or 0
  local simple = PW.ProfSimple()
  local function costOf(r)
    local c = costs[r]
    if c == nil then c = craftCost(r, market, prof, true, need, nil, true) or false; costs[r] = c end
    if not c then return nil end
    if cap <= 0 or not r.product or (PW.CREATES and PW.CREATES[prof] and PW.CREATES[prof][r.spell]) then return c end
    local g = gaps[r]
    if g == nil then
      local p = PW.AHSellPrice(r.product, market)
      g = p and math.max(0, p * AH_CUT - (vendorSell(r.product) or 0)) or 0
      gaps[r] = g
    end
    if g <= 0 then return c end
    local left = math.max(0, cap - (sold[r.product] or 0))
    return c - g * math.min(made(r), left)
  end
  -- what learning it costs (a pattern you don't know: the vendor's or the Auction House's price), spread over the skill
  -- points it can still give you (user 2026-12-06: an AH pattern can cost hundreds of gold; it only pays where it's used)
  local learnAt = {}
  local function learnCost(r)
    local v = learnAt[r]
    if v == nil then
      v = 0
      if r.src == "V" then
        local k = knownMemo[r.spell]
        if k == nil then k = known(r.spell); knownMemo[r.spell] = k end
        if not k then
          local _, _, price = PW.PatternBuy(r.spell)
          v = price or 0
        end
      end
      learnAt[r] = v
    end
    return v
  end
  -- only the recipes that can level you somewhere in rank..target, in the data's order (ties go to the first, as before);
  -- at each skill point only those whose learn..grey covers it (2026-12-06: 757 more recipes made a 1-300 route
  -- ~100 ms going through all of them at every point; see spec/PERF-pw.md)
  local elig = {}
  for _, r in ipairs(recipes) do
    reach[r] = not outOfReach(r, knownMemo)
    if reach[r] and not ON_COOLDOWN[r.spell] and r.learn < target and r.colors[4] > rank then elig[#elig + 1] = r end
  end
  local active, nextChange, ent = {}, -1, {}
  for s = rank, target - 1 do
    if s >= nextChange then
      -- the recipes in play from s on, and the next point where one starts or stops
      active, nextChange = {}, math.huge
      for _, r in ipairs(elig) do
        local lo, hi = r.learn, r.colors[4]
        if lo <= s and s < hi then
          active[#active + 1] = r
          if hi < nextChange then nextChange = hi end
        elseif lo > s and lo < nextChange then nextChange = lo end
      end
    end
    local best, bestOk, cands = nil, nil, {}
    for _, r in ipairs(active) do
      do
        local ch = chance(r.colors, s)
        if ch > 0 then
          local c = costOf(r)
          if c then
            local lc = learnCost(r)
            -- (one entry per recipe, reused at every point: only this point's are read)
            local e = ent[r]
            if not e then e = { r = r }; ent[r] = e end
            -- a pattern's price over the points it can still give, or (after a first pass) the points the route
            -- really used it for (user 2026-12-06: a 151g Belt of the Archmage bought for 4 points)
            local pts = (usedPts and usedPts[r]) or (r.colors[4] - s)
            e.per, e.ch, e.cost = c / ch + (lc > 0 and lc / math.max(1, pts) or 0), ch, c
            cands[r.spell] = e
            if not best or e.per < best.per then best = e end
            if ch >= MIN_CHANCE and (not bestOk or e.per < bestOk.per) then bestOk = e end
          end
        end
      end
    end
    -- a recipe deep in its green (under 1 in 4 a craft) only when nothing better is there (user 2026-12-09: Simple
    -- Poultice planned for First Aid 150-160, ~205 crafts for 10 points, because its materials are cheap)
    if bestOk then
      best = bestOk
      for k, e in pairs(cands) do if e.ch < MIN_CHANCE then cands[k] = nil end end
    end
    if best then
      local pick = best
      if simple then
        local c = cur and cands[cur]
        if c and c.ch >= 1 / 3 and c.per <= best.per + math.max(math.abs(best.per) * 2, 300) then
          pick = c
        else
          -- a change: of those near the cheapest, the one that lasts longest
          local near = best.per + math.max(math.abs(best.per) * 0.5, 200)
          for _, e in pairs(cands) do
            if e.per <= near and (e.r.colors[4] > pick.r.colors[4] or (e.r.colors[4] == pick.r.colors[4] and e.per < pick.per)) then
              pick = e
            end
          end
        end
      elseif cur and cands[cur] and cands[cur].per <= best.per + math.abs(best.per) * (STICKY - 1) then pick = cands[cur] end
      if follow and follow[s] and cands[follow[s]] then pick = cands[follow[s]] end
      cur = pick.r.spell
      steps[#steps + 1] = { s = s, r = pick.r, crafts = 1 / pick.ch, cost = pick.cost }
      if pick.r.product then sold[pick.r.product] = (sold[pick.r.product] or 0) + made(pick.r) / pick.ch end
    else
      steps[#steps + 1] = { s = s }
      cur = nil
    end
  end
  return steps
end

-- materials a list of { r, crafts } uses, intermediates it makes taken off (can be negative: made, not needed)
local function materials(list, prof)
  local need = {}
  for _, st in ipairs(list) do
    if st.r then
      for _, rg in ipairs(st.r.reagents) do need[rg[1]] = (need[rg[1]] or 0) + rg[2] * st.crafts end
      local made = PW.CREATES and PW.CREATES[prof] and PW.CREATES[prof][st.r.spell]
      if made then need[made] = (need[made] or 0) - st.crafts * (st.r.count or 1) end
    end
  end
  return need
end

-- how many of each material to price a planned route at (whole numbers, at least one)
local function needsOf(steps, prof)
  local need = materials(steps, prof)
  for id, q in pairs(need) do need[id] = math.max(1, math.ceil(q)) end
  return need
end

-- the cheapest route from rank to target: segments { from, to, r, crafts, cost, known } and a shopping list.
-- Planned, then re-priced at the quantities it needs and planned again (three times), like the PC planner.
function PW.Route(prof, rank, target, market, follow)
  local recipes = PW.RECIPES[prof]
  if not recipes then return nil end
  planMarket = market
  local ok, route = pcall(PW._RouteWith, prof, recipes, rank, target, market, follow)
  planMarket = nil
  if not ok then error(route, 0) end
  return route
end
function PW._RouteWith(prof, recipes, rank, target, market, follow)
  local steps = plan(recipes, market, prof, rank, target, nil, follow)
  -- the points each recipe was used for, kept from pass to pass (a pattern dropped keeps its count, so it isn't
  -- brought back by the next pass and dropped again)
  local usedPts = {}
  for _ = 1, 3 do
    -- how many of each recipe the last plan made, for the AH estimate's share (user 2026-12-06)
    local craftsBy, pts = {}, {}
    for _, st in ipairs(steps) do
      if st.r then
        craftsBy[st.r.spell] = (craftsBy[st.r.spell] or 0) + (st.crafts or 0)
        pts[st.r] = (pts[st.r] or 0) + 1
      end
    end
    for r, n in pairs(pts) do usedPts[r] = math.min(n, usedPts[r] or n) end
    steps = plan(recipes, market, prof, rank, target, needsOf(steps, prof), follow, craftsBy, usedPts)
  end
  -- segments; a new one at each rank's cap (75, 150, 225), where its training comes first (user 2026-12-06: a
  -- preview from skill 1 crosses every cap)
  local segs = {}
  for _, st in ipairs(steps) do
    local last = segs[#segs]
    if last and last.r == st.r and not (st.s == 75 or st.s == 150 or st.s == 225) then
      last.to, last.crafts, last.cost = st.s + 1, last.crafts + (st.crafts or 0), last.cost + (st.crafts or 0) * (st.cost or 0)
    else
      segs[#segs + 1] = { from = st.s, to = st.s + 1, r = st.r, crafts = st.crafts or 0, cost = (st.crafts or 0) * (st.cost or 0) }
    end
  end
  -- shopping list: whole crafts, intermediates made along the way taken off, materials bought the cheapest way
  for _, sg in ipairs(segs) do
    if sg.r then
      sg.crafts = math.ceil(sg.crafts - 0.05)
      -- learned with the profession counts as known (ForeverDB "automatic"): nothing to learn in a preview
      sg.known = known(sg.r.spell) or sg.r.auto == true
    end
  end
  local list, total = PW.RouteShopping(segs, prof, market)
  return { segments = segs, shopping = list, total = total }
end

-- the route a player is on, saved per character and profession (PathwayDB, their own choice: user 2026-12-05):
-- { sig, segs = { { from, to, spell }, ... } }; FollowOf turns it back into a recipe per skill point for PW.Route
function PW.RouteSig(route)
  local out = {}
  for _, sg in ipairs(route and route.segments or {}) do if sg.r then out[#out + 1] = sg.r.spell end end
  return table.concat(out, ",")
end
function PW.RouteSave(route, old)
  local segs = {}
  -- the steps already behind you are kept, so it's the same route from wherever you are on it
  for _, sg in ipairs(old and old.segs or {}) do
    if sg[2] <= ((route.segments[1] or {}).from or 0) then segs[#segs + 1] = sg end
  end
  for _, sg in ipairs(route.segments) do if sg.r then segs[#segs + 1] = { sg.from, sg.to, sg.r.spell } end end
  return { sig = PW.RouteSig(route), segs = segs, dismissed = old and old.dismissed or nil }
end
function PW.FollowOf(saved)
  local f = {}
  for _, sg in ipairs(saved and saved.segs or {}) do for s = sg[1], sg[2] - 1 do f[s] = sg[3] end end
  return f
end
-- what learning a route's recipes costs: the patterns to buy and what trainers ask, once each (recipes you know: none)
function PW.RouteLearnCost(route)
  local total, seen = 0, {}
  for _, sg in ipairs(route and route.segments or {}) do
    local r = sg.r
    if r and not sg.known and not seen[r.spell] then
      seen[r.spell] = true
      if r.src == "V" then
        local _, _, price = PW.PatternBuy(r.spell)
        total = total + (price or 0)
      else
        total = total + (PW.TrainerCost(r.spell) or 0)
      end
    end
  end
  return total
end

-- what a set of route steps needs to buy (the whole route, or one step on the professions page). used: what earlier
-- steps already counted from your bags (so one stack isn't counted for every step); updated here.
function PW.RouteShopping(segs, prof, market, used)
  local need = materials(segs, prof)
  -- what you already have (bags, and the bank once you've opened it this session) comes off first; intermediates
  -- cheaper to make than buy become their raw material (bolts -> cloth), added to what's there
  -- (bought and still in the mailbox counts too: user 2026-12-06, so a step doesn't ask you to buy it again)
  local taken = {}   -- what this call has already counted from your stock
  local function owned(id)
    local mail = PW.Shop and PW.Shop.InMail and PW.Shop.InMail(id) or 0
    return math.max(0, (call(GetItemCount, id, true) or 0) + mail - (used and used[id] or 0) - (taken[id] or 0))
  end
  -- made[raw] = { { id = intermediate, n = how many to make, per = raw for each, have = how many of it you have } }:
  -- every raw line says what it's for, so a step never shows "Runecloth x160" for a recipe that takes bolts without
  -- saying so (user 2026-12-19: 8 Brightcloth Cloaks read as 20 Runecloth each; it's 4 bolts of 5)
  local buy, have, made, viaRaw = {}, {}, {}, {}
  for id, qty in pairs(need) do
    local h = math.min(qty, owned(id))
    if h > 0 then have[id] = h; taken[id] = (taken[id] or 0) + h end
    qty = qty - h
    if qty > 0 then
      local _, how = PW.UnitPrice(id, market, prof, qty)
      if how == "make" then
        local from, n = PW.MAKES[prof][id][1], PW.MAKES[prof][id][2]
        buy[from] = (buy[from] or 0) + qty * n
        viaRaw[from] = (viaRaw[from] or 0) + qty * n
        made[from] = made[from] or {}
        table.insert(made[from], { id = id, n = qty, per = n, have = h > 0 and h or nil })
      else
        buy[id] = (buy[id] or 0) + qty
      end
    end
  end
  local list, total, listed, inMade = {}, 0, {}, {}
  for _, ms in pairs(made) do for _, m in ipairs(ms) do inMade[m.id] = true end end
  for id, qty in pairs(buy) do
    -- the raw material for what you make: your own stock counts too (what the recipe itself takes came off above)
    local madeHave = 0
    if made[id] then
      local h = math.min(viaRaw[id], owned(id))
      if h > 0 then
        have[id] = (have[id] or 0) + h; taken[id] = (taken[id] or 0) + h
        madeHave, qty = h, qty - h
      end
    end
    local p, how = PW.UnitPrice(id, market, prof, math.max(qty, 1))
    if how == "make" then p, how = ahPrice(id, market, math.max(qty, 1)), "AH" end
    if qty > 0 then
      local cost = p and p * qty or nil
      total = total + (cost or 0)
      list[#list + 1] = { id = id, name = itemName(id), qty = qty, unit = p, cost = cost, how = how or "not on the AH", have = have[id],
        made = made[id], madeBuy = made[id] and (viaRaw[id] - madeHave) or nil, madeHave = made[id] and madeHave or nil }
      listed[id] = true
    elseif made[id] then
      list[#list + 1] = { id = id, name = itemName(id), qty = 0, unit = p, have = have[id], cost = 0, how = "you have them",
        made = made[id], madeBuy = 0, madeHave = madeHave }
      listed[id] = true
    end
  end
  -- "you have them" only when none are left to buy: some to buy is one line, what you have in its tooltip (user
  -- 2026-12-08: Bottle of Dalaran Noir x20 and "covered" both shown, some of them in the mailbox). An intermediate
  -- you're making more of: what you have of it is on its made line instead.
  for id, h in pairs(have) do
    if not listed[id] and not inMade[id] then list[#list + 1] = { id = id, name = itemName(id), qty = 0, have = h, cost = 0, how = "you have them" } end
  end
  if used then for id, h in pairs(have) do used[id] = (used[id] or 0) + h end end
  table.sort(list, function(a, b) return (a.cost or 0) > (b.cost or 0) end)
  return list, total
end

-- a step's shopping lines as rows in the recipe's own terms: what you make (Bolt of Runecloth x32, costing the cloth
-- it takes) on its own row, from = the raw material, how many and what it costs; the raw material's own row only for
-- what the recipe takes of it directly. Every list shown to a player goes through here, never RouteShopping's raw
-- lines, so a material is never shown without what it's for (user 2026-12-19).
function PW.ShoppingRows(items)
  local rows = {}
  for _, it in ipairs(items or {}) do
    if it.made then
      local viaRaw = 0
      for _, m in ipairs(it.made) do viaRaw = viaRaw + m.n * m.per end
      for _, m in ipairs(it.made) do
        local share = viaRaw > 0 and m.n * m.per / viaRaw or 0
        local rawBuy = (it.madeBuy or 0) * share
        local cost
        if it.unit then cost = it.unit * rawBuy elseif rawBuy <= 0 then cost = 0 end
        rows[#rows + 1] = { id = m.id, qty = m.n, have = m.have, cost = cost,
          from = { id = it.id, qty = m.n * m.per, buy = rawBuy, have = (it.madeHave or 0) * share, unit = it.unit, how = it.how } }
      end
      local directBuy = it.qty - (it.madeBuy or 0)
      local directHave = (it.have or 0) - (it.madeHave or 0)
      if directBuy > 0.0001 or directHave > 0 then
        rows[#rows + 1] = { id = it.id, qty = math.max(0, directBuy), have = directHave > 0 and directHave or nil,
          cost = it.unit and it.unit * math.max(0, directBuy) or nil, unit = it.unit, how = it.how }
      end
    else
      rows[#rows + 1] = { id = it.id, qty = it.qty, have = it.have, cost = it.cost, unit = it.unit, how = it.how }
    end
  end
  return rows
end

-- what one craft's materials cost to buy now, less what you have (bags, bank, mailbox) (user 2026-12-07: "the material
-- cost should say the exact amount it will cost to buy them right now, excluding what they have"): the cost to buy, and
-- what the ones you have would have cost. skip: a material left out (a cooldown craft's own, counted apart). nil when one
-- has no price.
function PW.BuyCost(reagents, prof, market, skip)
  local buy, have = 0, 0
  for _, rg in ipairs(reagents or {}) do
    if rg[1] ~= skip then
      local mail = PW.Shop and PW.Shop.InMail and PW.Shop.InMail(rg[1]) or 0
      local own = math.min(rg[2], (call(GetItemCount, rg[1], true) or 0) + mail)
      local toBuy = rg[2] - own
      local p = PW.UnitPrice(rg[1], market, prof, toBuy > 0 and toBuy or rg[2])
      if not p then return nil end
      buy, have = buy + p * toBuy, have + p * own
    end
  end
  return buy, have
end

-- crafts worth making for money: profit after the AH cut, less what the materials cost to buy now, best first
function PW.MoneyMakers(prof, rank, market)
  local prices = market and market.prices
  local out = {}
  -- (only what you can get: not a pattern from a quest above your level, nor a recipe no trainer of your faction
  -- teaches; user 2026-12-06, as routes)
  local memo = {}
  for _, r in ipairs(PW.RECIPES[prof] or {}) do
    if r.product and r.learn <= rank and not cantGet(r, memo) then
      local sell = ahSell(r.product, market)
      local cost, have = PW.BuyCost(r.reagents, prof, market)
      if sell and cost then
        -- a craft making several sells several (user 2026-12-05: Fire Oil makes 2)
        local profit = sell * made(r) * AH_CUT - cost
        if profit > 0 then
          out[#out + 1] = { r = r, sell = sell, count = made(r), cost = cost, have = have, profit = profit, known = known(r.spell),
            margin = cost > 0 and profit / cost or 1 }
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.profit > b.profit end)
  return out
end

-- what to make with a cooldown craft's material instead of selling it (user 2026-12-06: "the materials the big
-- professions make on cooldown are sometimes better spent making items with them, then selling those"): the recipes
-- of your professions that use it, each worth what it sells for after the 5% cut, less its other materials, against
-- selling the cooldown material it uses as it is. Only those worth more, best per cooldown material first.
function PW.CooldownUses(cc, market, max)
  local prices = market and market.prices
  local raw = ahSell(cc.product, market)
  local out = {}
  local memo = {}
  for _, p in ipairs(PW:MyProfessions()) do
    for _, r in ipairs(PW.RECIPES[p.name] or {}) do
      local n
      for _, rg in ipairs(r.reagents or {}) do if rg[1] == cc.product then n = rg[2] end end
      if n and cantGet(r, memo) then n = nil end   -- (can't be had yet: skipped)
      local sell = n and r.product and r.spell ~= cc.spell and ahSell(r.product, market)
      if sell then
        -- its other materials: what they cost to buy now, less what you have (user 2026-12-07)
        local other, haveOther = PW.BuyCost(r.reagents, p.name, market, cc.product)
        if other then
          local value = sell * made(r) * AH_CUT - other
          local rawValue = (raw or 0) * AH_CUT * n
          if value > rawValue then
            out[#out + 1] = { r = r, prof = p.name, n = n, sell = sell, count = made(r), other = other, have = haveOther, value = value,
              rawValue = rawValue, raw = raw, extra = value - rawValue, perUnit = (value - rawValue) / n, known = known(r.spell),
              skillOK = p.rank >= (r.learn or 0) }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.perUnit > b.perUnit end)
  for i = #out, (max or 3) + 1, -1 do out[i] = nil end
  return out
end

-- the cooldown crafts for a profession: what they're worth now and what's still needed (or when they're ready)
function PW.CooldownCrafts(prof, rank, market)
  local prices = market and market.prices
  local out = {}
  for _, cc in ipairs(PW.COOLDOWN_CRAFTS) do
    if cc.prof == prof then
      local sell = ahSell(cc.product, market)
      -- its materials: what they cost to buy now, less what you have (user 2026-12-07)
      -- (a material with no price: no value, rather than counting it free; review 2026-12-07)
      local mats, have = PW.BuyCost(cc.reagents, prof, market)
      local e = { cc = cc, sell = sell, mats = mats, have = have, value = (sell and mats) and (sell * AH_CUT - mats) or nil }
      -- what's still needed first, each its own line on the page (user 2026-12-05: one long status line was cut off)
      e.needSkill = rank < cc.skill or nil
      e.needPattern = (cc.spell and not known(cc.spell)) or nil
      e.needItem = (cc.item and (call(GetItemCount, cc.item) or 0) == 0) or nil
      if rank < cc.skill then
        e.status = ("Needs %s %d (you have %d), then %s"):format(prof, cc.skill, rank, cc.unlock)
      elseif cc.spell and not known(cc.spell) then
        e.status = "Learn it: " .. cc.unlock
      elseif cc.item and (call(GetItemCount, cc.item) or 0) == 0 then
        local p = prices and prices[cc.item]
        e.status = "Get " .. cc.unlock .. (p and (" (" .. PW.W.money(p) .. " now)") or "")
      else
        local start, dur
        if cc.spell then
          local cd = call(C_Spell and C_Spell.GetSpellCooldown, cc.spell)
          if type(cd) == "table" then start, dur = cd.startTime, cd.duration else start, dur = call(GetSpellCooldown, cc.spell) end
        else
          start, dur = call(C_Container and C_Container.GetItemCooldown, cc.item)
          if not start then start, dur = call(GetItemCooldown, cc.item) end
        end
        -- the game's clock wraps every 2^32 ms (~1193 h): a cooldown started before the wrap reads as starting in
        -- the future, so take the wrap off, as Blizzard's cooldown code does (user 2026-12-08: Mooncloth "Ready in 1252h")
        if start and start > GetTime() then start = start - 2 ^ 32 / 1000 end
        local left = (start and dur and dur > 1.5) and (start + dur - GetTime()) or 0
        if left > 0 then
          e.status = ("Ready in %dh %02dm"):format(math.floor(left / 3600), math.floor(left % 3600 / 60))
        else
          e.status, e.ready = "Ready now", true
        end
      end
      out[#out + 1] = e
    end
  end
  return out
end
