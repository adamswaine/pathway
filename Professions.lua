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
    every = "about 4 days", unlock = "Pattern: Mooncloth, sold in Winterspring (Everlook)" },
  { prof = "Leatherworking", name = "Refined Deeprock Salt", product = 15409, reagents = { { 8150, 1 } }, skill = 250, item = 15846,
    every = "about 3 days", unlock = "a Salt Shaker (Engineering item, Auction House)" },
}
local EXTRA_VENDOR = { [14256] = 4000 }   -- Felcloth: Viel in Winterspring, 2 for 80s (user, 2026-11-26)

local function vendorPrice(id) return EXTRA_VENDOR[id] or (PW.VENDOR and PW.VENDOR[id]) end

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

local function itemName(id)
  local n = call(C_Item and C_Item.GetItemNameByID or GetItemInfo, id)
  return n or (PW.REAGENT_NAMES and PW.REAGENT_NAMES[id]) or ("item " .. id)
end
PW.itemName = itemName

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

-- what crafting it costs (materials priced for how many the whole route needs). While levelling: an intermediate
-- it makes (a bolt kept for later) is credited at its price, anything else at what a vendor pays for it.
local function craftCost(r, market, prof, credit, need)
  local total = 0
  for _, rg in ipairs(r.reagents) do
    local p = PW.UnitPrice(rg[1], market, prof, need and need[rg[1]])
    if not p then return nil end
    total = total + p * rg[2]
  end
  if credit then
    local made = PW.CREATES and PW.CREATES[prof] and PW.CREATES[prof][r.spell]
    if made then total = total - (PW.UnitPrice(made, market, prof, need and need[made]) or 0)
    else total = total - (vendorSell(r.product) or 0) end
  end
  return total
end

local function known(spell) return call(IsPlayerSpell, spell) and true or false end

-- your crafting professions: { name, rank, max, icon, data = has route data }
function PW:MyProfessions()
  local out = {}
  local a, b, c, d, e = call(GetProfessions)
  for _, idx in ipairs({ a, b, c, d, e }) do
    local name, icon, rank, max = call(GetProfessionInfo, idx)
    if name then out[#out + 1] = { name = name, icon = icon, rank = rank or 0, max = max or 0, data = PW.RECIPES[name] ~= nil,
      gather = PW.GATHER_KNOWN and PW.GATHER_KNOWN[name] or nil } end
  end
  return out
end

-- cooldown crafts (one every few days) can't be a levelling step (2026-12-04: Tailoring 230-250 was routed through
-- 20 Mooncloth, about 80 days of cooldowns)
local ON_COOLDOWN = {}
for _, cc in ipairs(PW.COOLDOWN_CRAFTS) do if cc.spell then ON_COOLDOWN[cc.spell] = true end end

-- one pass: for each skill point, the recipe with the cheapest expected cost per point
local function plan(recipes, market, prof, rank, target, need)
  local steps, cur = {}, nil
  -- a recipe costs the same at every skill point: price it once per pass (was once per point: ~230 ms per route)
  local costs = {}
  local function costOf(r)
    local c = costs[r]
    if c == nil then c = craftCost(r, market, prof, true, need) or false; costs[r] = c end
    return c or nil
  end
  for s = rank, target - 1 do
    local best, cands = nil, {}
    for _, r in ipairs(recipes) do
      if r.learn <= s and not ON_COOLDOWN[r.spell] then
        local ch = chance(r.colors, s)
        if ch > 0 then
          local c = costOf(r)
          if c then
            local e = { per = c / ch, ch = ch, cost = c, r = r }
            cands[r.spell] = e
            if not best or e.per < best.per then best = e end
          end
        end
      end
    end
    if best then
      local pick = best
      if cur and cands[cur] and cands[cur].per <= best.per + math.abs(best.per) * (STICKY - 1) then pick = cands[cur] end
      cur = pick.r.spell
      steps[#steps + 1] = { s = s, r = pick.r, crafts = 1 / pick.ch, cost = pick.cost }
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
      if made then need[made] = (need[made] or 0) - st.crafts end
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
function PW.Route(prof, rank, target, market)
  local recipes = PW.RECIPES[prof]
  if not recipes then return nil end
  local steps = plan(recipes, market, prof, rank, target, nil)
  for _ = 1, 3 do steps = plan(recipes, market, prof, rank, target, needsOf(steps, prof)) end
  -- segments
  local segs = {}
  for _, st in ipairs(steps) do
    local last = segs[#segs]
    if last and last.r == st.r then
      last.to, last.crafts, last.cost = st.s + 1, last.crafts + (st.crafts or 0), last.cost + (st.crafts or 0) * (st.cost or 0)
    else
      segs[#segs + 1] = { from = st.s, to = st.s + 1, r = st.r, crafts = st.crafts or 0, cost = (st.crafts or 0) * (st.cost or 0) }
    end
  end
  -- shopping list: whole crafts, intermediates made along the way taken off, materials bought the cheapest way
  for _, sg in ipairs(segs) do
    if sg.r then
      sg.crafts = math.ceil(sg.crafts - 0.05)
      sg.known = known(sg.r.spell)
    end
  end
  local list, total = PW.RouteShopping(segs, prof, market)
  return { segments = segs, shopping = list, total = total }
end

-- what a set of route steps needs to buy (the whole route, or one step on the professions page). used: what earlier
-- steps already counted from your bags (so one stack isn't counted for every step); updated here.
function PW.RouteShopping(segs, prof, market, used)
  local need = materials(segs, prof)
  -- what you already have (bags, and the bank once you've opened it this session) comes off first; intermediates
  -- cheaper to make than buy become their raw material (bolts -> cloth), added to what's there
  local function owned(id) return math.max(0, (call(GetItemCount, id, true) or 0) - (used and used[id] or 0)) end
  local buy, have = {}, {}
  for id, qty in pairs(need) do
    local h = math.min(qty, owned(id))
    if h > 0 then have[id] = h end
    qty = qty - h
    if qty > 0 then
      local _, how = PW.UnitPrice(id, market, prof, qty)
      if how == "make" then
        local from, n = PW.MAKES[prof][id][1], PW.MAKES[prof][id][2]
        buy[from] = (buy[from] or 0) + qty * n
      else
        buy[id] = (buy[id] or 0) + qty
      end
    end
  end
  local list, total = {}, 0
  for id, qty in pairs(buy) do
    if need[id] == nil then   -- raw material added by making intermediates: your own stock counts too
      local h = math.min(qty, owned(id))
      if h > 0 then have[id] = (have[id] or 0) + h; qty = qty - h end
    end
    if qty > 0 then
      local p, how = PW.UnitPrice(id, market, prof, qty)
      if how == "make" then p, how = ahPrice(id, market, qty), "AH" end
      local cost = p and p * qty or nil
      total = total + (cost or 0)
      list[#list + 1] = { id = id, name = itemName(id), qty = qty, unit = p, cost = cost, how = how or "not on the AH", have = have[id] }
    end
  end
  for id, h in pairs(have) do
    if not buy[id] or buy[id] <= h then list[#list + 1] = { id = id, name = itemName(id), qty = 0, have = h, cost = 0, how = "you have them" } end
  end
  if used then for id, h in pairs(have) do used[id] = (used[id] or 0) + h end end
  table.sort(list, function(a, b) return (a.cost or 0) > (b.cost or 0) end)
  return list, total
end

-- crafts worth making for money: profit after the AH cut, best first
function PW.MoneyMakers(prof, rank, market)
  local prices = market and market.prices
  local out = {}
  for _, r in ipairs(PW.RECIPES[prof] or {}) do
    if r.product and r.learn <= rank then
      local sell = prices and prices[r.product]
      local cost = craftCost(r, market, prof, false)
      if sell and cost then
        local profit = sell * AH_CUT - cost
        if profit > 0 then
          out[#out + 1] = { r = r, sell = sell, cost = cost, profit = profit, known = known(r.spell),
            margin = cost > 0 and profit / cost or 1 }
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.profit > b.profit end)
  return out
end

-- the cooldown crafts for a profession: what they're worth now and what's still needed (or when they're ready)
function PW.CooldownCrafts(prof, rank, market)
  local prices = market and market.prices
  local out = {}
  for _, cc in ipairs(PW.COOLDOWN_CRAFTS) do
    if cc.prof == prof then
      local sell = prices and prices[cc.product]
      local mats = 0
      for _, rg in ipairs(cc.reagents) do mats = mats + (PW.UnitPrice(rg[1], market, prof) or 0) * rg[2] end
      local e = { cc = cc, sell = sell, mats = mats, value = sell and (sell * AH_CUT - mats) or nil }
      if rank < cc.skill then
        e.status = ("Needs %s %d (you have %d), then %s"):format(prof, cc.skill, rank, cc.unlock)
      elseif cc.spell and not known(cc.spell) then
        e.status = "Learn it: " .. cc.unlock
      elseif cc.item and (call(GetItemCount, cc.item) or 0) == 0 then
        local p = prices and prices[cc.item]
        e.status = "Get " .. cc.unlock .. (p and (" (" .. PW.coins(p) .. " now)") or "")
      else
        local start, dur
        if cc.spell then
          local cd = call(C_Spell and C_Spell.GetSpellCooldown, cc.spell)
          if type(cd) == "table" then start, dur = cd.startTime, cd.duration else start, dur = call(GetSpellCooldown, cc.spell) end
        else
          start, dur = call(C_Container and C_Container.GetItemCooldown, cc.item)
          if not start then start, dur = call(GetItemCooldown, cc.item) end
        end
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
