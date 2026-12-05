-- Gear from vendors and quest rewards (2026-12-04), read from QuestieDB when it is installed (Questie's database,
-- built for Forever; it publishes ItemDB / NpcDB / QuestDB for other addons). Nothing of it is copied into
-- Pathway: it is only asked, in game. Without it, upgrades come from the Auction House only.
--   items:  vendors (NPC ids), questRewards (quest ids), npcDrops (NPC ids), class, requiredLevel, itemLevel
--   NPCs:   name, subName ("Armor Merchant"), spawns {[areaId] = {{x, y}, ...}} (0-100), friendlyToFaction "A"/"H"/"AH"
--   quests: name, questLevel, requiredLevel, requiredRaces / requiredClasses (masks), startedBy {npcs, objects, items},
--           preQuestSingle (one of them first), preQuestGroup (all of them first), exclusiveTo
local _, NS = ...
local PW = NS.PW
local call = PW.call

local W = {}
PW.World = W

local SOON = 5   -- as the advice: also items (and quests) within this many levels

local function dbs()
  local I, N, Q = rawget(_G, "ItemDB"), rawget(_G, "NpcDB"), rawget(_G, "QuestDB")
  if type(I) == "table" and type(N) == "table" and type(Q) == "table" and type(I.Get) == "function" and type(I.GetAllIds) == "function" then
    return I, N, Q
  end
end
function W.Available() return dbs() ~= nil end

local function get(db, id, field)
  local ok, v = pcall(db.Get, id, field)
  if ok then return v end
end

---------------------------------------------------------------------------
-- map ids: QuestieDB places things by zone (area) id; the game's map wants its own map id. QuestieDB carries the
-- table that turns one into the other (Forever's own, plus Questie's overrides), as Lua source text.
---------------------------------------------------------------------------
-- QuestieDB's zone data (its private part holds the tables we need), or nil
local function zoneData()
  local L = rawget(_G, "LibQuestieDB")
  local z = L and L.Support and type(L.Support.Get) == "function" and L.Support.Get("ZoneDB")
  local p = type(z) == "table" and z.private
  return type(p) == "table" and p or nil
end

local zoneMap
local function uiMapOf(areaId)
  if zoneMap == nil then
    zoneMap = false
    local p = zoneData()
    if p then
      local t = {}
      for _, src in ipairs({ p.areaIdToUiMapId, p.areaIdToUiMapIdOverride }) do
        if type(src) == "string" then
          local fn = (loadstring or load)(src)
          local ok, r = false, nil
          if fn then ok, r = pcall(fn) end
          src = ok and r or nil
        end
        if type(src) == "table" then for k, v in pairs(src) do t[k] = v end end
      end
      zoneMap = t
    end
  end
  local m = zoneMap and zoneMap[areaId]
  if m and m ~= 0 then return m end
end
W.uiMapOf = uiMapOf

-- dungeons: their area ids (main and alternatives) -> { name, map, x, y } of the entrance outside
local dungeonAt
local function dungeonOf(areaId)
  if dungeonAt == nil then
    dungeonAt = {}
    local p = zoneData()
    local list = p and p.dungeons
    for id, d in pairs(type(list) == "table" and list or {}) do
      local loc = type(d[4]) == "table" and d[4][1]
      local entry = { name = d[1] }
      if loc then entry.map, entry.x, entry.y = uiMapOf(loc[1]), loc[2], loc[3] end
      dungeonAt[id] = entry
      for _, alt in ipairs(type(d[2]) == "table" and d[2] or {}) do dungeonAt[alt] = entry end
    end
  end
  return dungeonAt[areaId]
end

local mapNames = {}
local function mapName(map)
  if not map then return nil end
  if mapNames[map] == nil then
    local info = call(C_Map and C_Map.GetMapInfo, map)
    mapNames[map] = info and info.name or false
  end
  return mapNames[map] or nil
end
W.mapName = mapName

-- the first place something stands that the map can show: { map, x, y, zone }
local function placeOf(spawns)
  if type(spawns) ~= "table" then return nil end
  local best
  for areaId, list in pairs(spawns) do
    local map = uiMapOf(areaId)
    for _, s in ipairs(type(list) == "table" and list or {}) do
      local x, y = tonumber(s[1]), tonumber(s[2])
      if x and y and x >= 0 and y >= 0 then
        local p = { map = map, x = x, y = y, zone = mapName(map) }
        if map then return p end
        best = best or p
      end
    end
  end
  return best
end

---------------------------------------------------------------------------
-- who you are, for the quest and vendor checks
---------------------------------------------------------------------------
-- race masks reach bit 33 on Forever (Skyborne), past the game's 32-bit bit library: plain arithmetic instead
local function hasBit(mask, b) return b ~= nil and b > 0 and math.floor(mask / b) % 2 == 1 end
local function me(level)
  local L = rawget(_G, "LibQuestieDB")
  local byId = L and L.Enum and L.Enum.raceMaskById or {}
  local _, _, raceID = call(UnitRace, "player")
  local _, _, classID = call(UnitClass, "player")
  local faction = call(UnitFactionGroup, "player")
  local m = { level = level, race = byId[raceID or 0], class = classID and 2 ^ (classID - 1) or nil,
    f = faction == "Horde" and "H" or "A", skyborne = raceID == 95 or raceID == 96 }
  -- an "all of the old faction" mask counts for Skyborne too, in case a quest still carries the pre-Skyborne mask
  local old = faction == "Horde" and { 2, 16, 32, 128 } or { 1, 4, 8, 64 }
  m.oldFaction = old
  return m
end
W.Me = me

local function raceOK(mask, m)
  if not mask or mask == 0 or not m.race then return true end
  if hasBit(mask, m.race) then return true end
  if m.skyborne then
    for _, b in ipairs(m.oldFaction) do if not hasBit(mask, b) then return false end end
    return true
  end
  return false
end
local function classOK(mask, m)
  if not mask or mask == 0 or not m.class then return true end
  return hasBit(mask, m.class)
end

local function questDone(id)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return call(C_QuestLog.IsQuestFlaggedCompleted, id) == true end
  return call(IsQuestFlaggedCompleted, id) == true
end
W.questDone = questDone
local function inLog(id)
  local i = call(C_QuestLog and C_QuestLog.GetLogIndexForQuestID, id) or call(GetQuestLogIndexByID, id)
  return i ~= nil and i ~= 0
end

---------------------------------------------------------------------------
-- the gear QuestieDB knows a vendor or quest for (worked out once per session, a little each frame)
---------------------------------------------------------------------------
-- Only gear whose item level is near yours is kept (the same window as W.Near): its item level is read first, and
-- vendors, quests and drops only for those (2026-12-04: reading every weapon's and armour's sources took ~0.5-0.7 s
-- and ~24 MB of garbage once a session). Worked out again when you level.
local index, indexLevel
function W.IndexReady() return index ~= nil end
local function farFrom(ilvl, level) return ilvl > 0 and (ilvl < level - 8 or ilvl - 5 > level + SOON) end
function W.Index(step, level)
  level = level or 0
  if index and indexLevel == level then return index end
  local I = dbs()
  if not I then return {} end
  local ok, ids = pcall(I.GetAllIds)
  local out = {}
  for _, id in ipairs(ok and ids or {}) do
    if step then step() end
    local class = get(I, id, "class")
    if class == 2 or class == 4 then   -- weapons and armour
      local ilvl = get(I, id, "itemLevel")
      if not (level > 0 and farFrom(ilvl or 0, level)) then
        local v, q, dr = get(I, id, "vendors"), get(I, id, "questRewards"), get(I, id, "npcDrops")
        if v or q or dr then
          out[#out + 1] = { id = id, req = get(I, id, "requiredLevel") or 0, ilvl = ilvl, vendors = v, quests = q, drops = dr }
        end
      end
    end
  end
  index, indexLevel = out, level
  return out
end

-- names of the quests still to do before this one (a few)
local function before(Q, q)
  local out = {}
  local single = get(Q, q, "preQuestSingle")
  if type(single) == "table" and #single > 0 then
    local any = false
    for _, p in ipairs(single) do if questDone(p) then any = true break end end
    if not any then out[#out + 1] = get(Q, single[1], "name") end
  end
  for _, p in ipairs(get(Q, q, "preQuestGroup") or {}) do
    if #out >= 3 then break end
    if not questDone(p) then out[#out + 1] = get(Q, p, "name") end
  end
  return out
end

local function questSource(N, Q, q, m)
  if questDone(q) then return nil end
  local req = get(Q, q, "requiredLevel") or 0
  if req > m.level + SOON then return nil end
  if not raceOK(get(Q, q, "requiredRaces"), m) or not classOK(get(Q, q, "requiredClasses"), m) then return nil end
  for _, x in ipairs(get(Q, q, "exclusiveTo") or {}) do if questDone(x) then return nil end end
  local name = get(Q, q, "name")
  if not name then return nil end
  local src = { kind = "quest", quest = q, name = name, level = get(Q, q, "questLevel"), req = req, inLog = inLog(q),
    before = before(Q, q) }
  local by = get(Q, q, "startedBy") or {}
  for _, npc in ipairs(by[1] or {}) do
    local place = placeOf(get(N, npc, "spawns"))
    if place then
      src.giver, src.map, src.x, src.y, src.zone = get(N, npc, "name"), place.map, place.x, place.y, place.zone
      break
    end
  end
  if not src.giver then
    local O = rawget(_G, "ObjectDB")
    for _, obj in ipairs(by[2] or {}) do
      local place = O and type(O.Get) == "function" and placeOf(get(O, obj, "spawns"))
      if place then
        src.giver, src.map, src.x, src.y, src.zone = get(O, obj, "name"), place.map, place.x, place.y, place.zone
        break
      end
    end
  end
  if not src.giver and by[3] and by[3][1] then src.fromItem = by[3][1] end
  return src
end

local function vendorSource(N, npc, m)
  local friendly = get(N, npc, "friendlyToFaction")
  if type(friendly) ~= "string" or not friendly:find(m.f, 1, true) then return nil end
  local place = placeOf(get(N, npc, "spawns"))
  if not place then return nil end
  return { kind = "vendor", npc = npc, name = get(N, npc, "name"), title = get(N, npc, "subName"),
    map = place.map, x = place.x, y = place.y, zone = place.zone }
end

-- near your level: QuestieDB has required level 0 for many items (Chausses of Westfall: 0, item level 24), so the
-- item level counts too: from 8 below your level, and wearable within SOON levels (required level about item level - 5)
function W.Near(e, level)
  local ilvl = e.ilvl or 0
  if ilvl > 0 and ilvl < level - 8 then return false end
  return math.max(e.req or 0, ilvl - 5) <= level + SOON
end

-- a drop from a boss or named mob (an item many mobs drop is a random world drop: QuestieDB has no drop chances, so
-- those are left out). In a dungeon the place is its entrance outside.
local MAX_DROPPERS = 3
local RANKS = { [1] = "elite", [2] = "rare elite", [3] = "boss", [4] = "rare" }
local function dropSource(N, npcs)
  if type(npcs) ~= "table" or #npcs == 0 or #npcs > MAX_DROPPERS then return nil end
  for _, npc in ipairs(npcs) do
    local rank = get(N, npc, "rank") or 0
    if rank > 0 or #npcs == 1 then
      local spawns = get(N, npc, "spawns")
      local src = { kind = "drop", npc = npc, name = get(N, npc, "name"), rank = RANKS[rank], level = get(N, npc, "maxLevel") }
      for areaId in pairs(type(spawns) == "table" and spawns or {}) do
        local dg = dungeonOf(areaId)
        if dg then
          src.dungeon, src.map, src.x, src.y = dg.name, dg.map, dg.x, dg.y
          src.zone = mapName(dg.map)
          return src
        end
      end
      local place = placeOf(spawns)
      if place then
        src.map, src.x, src.y, src.zone = place.map, place.x, place.y, place.zone
        return src
      end
    end
  end
end

-- where you can get this item, among the kinds ticked in settings (want: { quest, vendor, drop }): a quest you can
-- still do first (it's free), then a friendly vendor, then a drop; nil if none. others = how many more places.
local function findSource(e, m, want)
  local _, N, Q = dbs()
  if not N then return nil end
  local found, n = nil, 0
  if want.quest then
    for _, q in ipairs(e.quests or {}) do
      local s = questSource(N, Q, q, m)
      if s then n = n + 1; found = found or s end
    end
  end
  if want.vendor then
    for _, npc in ipairs(e.vendors or {}) do
      local s = vendorSource(N, npc, m)
      if s then n = n + 1; found = found or s end
    end
  end
  if want.drop and not found then
    local s = dropSource(N, e.drops)
    if s then n = n + 1; found = s end
  end
  if found then found.others = n - 1 end
  return found
end

-- each item's source is remembered: reading it from QuestieDB is slow, and it only changes when you level, hand in a
-- quest or change where to look (2026-12-04: worked out again on every recompute, it lagged the game)
local memo, memoKey = {}, nil
function W.Source(e, m, want)
  want = want or { quest = true, vendor = true, drop = true }
  local k = tostring(m and m.level) .. ":" .. tostring(PW:CharData().questsDone or 0) .. ":"
    .. (want.quest and "q" or "") .. (want.vendor and "v" or "") .. (want.drop and "d" or "")
  if k ~= memoKey then memo, memoKey = {}, k end
  local v = memo[e.id]
  if v == nil then v = findSource(e, m, want) or false; memo[e.id] = v end
  return v or nil
end
function W.Forget() memo, memoKey = {}, nil end

-- where to look for upgrades, per character (settings: "Where to look"): the Auction House on by default; vendors and
-- quests too when QuestieDB is there; drops off until ticked. Without QuestieDB only the Auction House counts.
function W.Sources()
  local cd = PW:CharData()
  local s = cd.sources or { ah = true, vendor = true, quest = true, drop = false }
  local has = W.Available()
  return { ah = s.ah ~= false, vendor = has and s.vendor == true, quest = has and s.quest == true, drop = has and s.drop == true }
end
function W.SetSources(s)
  PW:CharData().sources = { ah = s.ah == true, vendor = s.vendor == true, quest = s.quest == true, drop = s.drop == true }
end

---------------------------------------------------------------------------
-- words for the panel
---------------------------------------------------------------------------
-- the short line under an option: "Vendor: Kurdram Stonehammer, Ironforge"
function W.Short(src)
  local where = src.zone and (", " .. src.zone) or ""
  if src.kind == "vendor" then return "Vendor: " .. (src.name or "?") .. where end
  if src.kind == "drop" then return "Drop: " .. (src.name or "?") .. (src.dungeon and (", " .. src.dungeon) or where) end
  return "Quest: " .. (src.name or "?") .. where
end

-- "  (42, 66)" for a place on the map, or ""
local function coords(src)
  if not (src.x and src.y) then return "" end
  return "  (" .. math.floor(src.x + 0.5) .. ", " .. math.floor(src.y + 0.5) .. ")"
end

-- tooltip lines: title, then lines
function W.Describe(src, marked)
  local lines = {}
  local title
  if src.kind == "drop" then
    title = "Dropped by " .. (src.name or "a creature")
    lines[#lines + 1] = ((src.level and ("Level " .. src.level .. " ")) or "") .. (src.rank or "creature")
      .. (src.dungeon and (" in " .. src.dungeon) or "")
    lines[#lines + 1] = (src.dungeon and "Entrance: " or "") .. (src.zone or "location unknown") .. coords(src)
    lines[#lines + 1] = "Drop chance isn't known."
  elseif src.kind == "vendor" then
    title = "Sold by " .. (src.name or "a vendor")
    lines[#lines + 1] = (src.title and (src.title .. ", ") or "") .. (src.zone or "location unknown") .. (src.map and coords(src) or "")
    lines[#lines + 1] = "The price shows at the vendor."
  else
    title = "Quest reward: " .. (src.name or "a quest")
    if src.level then
      local low = (src.req or 0) > (call(UnitLevel, "player") or 0)   -- a level you don't have yet: red (user, 2026-12-04)
      lines[#lines + 1] = "Quest level " .. src.level .. ((src.req or 0) > 0 and ("  (" .. (low and "|cffff4040" or "") .. "from level " .. src.req .. (low and "|r" or "") .. ")") or "")
    end
    if src.inLog then lines[#lines + 1] = "|cff20ff20It's in your quest log.|r" end
    if src.giver then
      lines[#lines + 1] = "Given by " .. src.giver .. ", " .. (src.zone or "location unknown") .. (src.map and coords(src) or "")
    elseif src.fromItem then
      lines[#lines + 1] = "Starts from an item: " .. (call(C_Item and C_Item.GetItemNameByID or GetItemInfo, src.fromItem) or "an item")
    end
    if src.before and #src.before > 0 then lines[#lines + 1] = "|cffffd100Do these first:|r " .. table.concat(src.before, ", ") end
  end
  if (src.others or 0) > 0 then lines[#lines + 1] = "|cff9d9d9d(also " .. src.others .. " other place" .. (src.others == 1 and "" or "s") .. ")|r" end
  if src.map then
    lines[#lines + 1] = marked and "Click to take the pin off your map." or
      ("Click to mark " .. ((src.kind == "drop" and src.dungeon and "the entrance") or (src.kind ~= "quest" and "them") or (src.giver and "the quest giver" or "it"))
        .. " on your map, with the arrow on screen.")
  end
  return title, lines
end

---------------------------------------------------------------------------
-- a recipe's pattern (plans, formula...) and a vendor selling it (2026-12-04: the professions page shows "Buy pattern"
-- with a waypoint). QuestieDB has no prices: those are seen at vendors (PW.VendorPrice).
---------------------------------------------------------------------------
local PREFIX = { Tailoring = "Pattern", Leatherworking = "Pattern", Blacksmithing = "Plans", Alchemy = "Recipe",
  Cooking = "Recipe", Enchanting = "Formula", Engineering = "Schematic", ["First Aid"] = "Manual" }
local recipeIds   -- recipe items by name, built once on first use (only recipe items: class 9)
local patterns = {}
function W.Pattern(prof, recipeName)
  local key = tostring(prof) .. ":" .. tostring(recipeName)
  if patterns[key] ~= nil then return patterns[key] or nil end
  local I, N = dbs()
  if not (I and PREFIX[prof]) then return nil end
  if not recipeIds then
    recipeIds = {}
    local ok, ids = pcall(I.GetAllIds)
    for _, id in ipairs(ok and ids or {}) do
      if get(I, id, "class") == 9 then
        local n = get(I, id, "name")
        if n then recipeIds[n] = id end
      end
    end
  end
  local name = PREFIX[prof] .. ": " .. recipeName
  local id = recipeIds[name]
  if not id then patterns[key] = false return nil end
  local out = { id = id, name = name }
  local m = me(call(UnitLevel, "player") or 0)
  for _, npc in ipairs(get(I, id, "vendors") or {}) do
    local src = vendorSource(N, npc, m)
    if src then out.src = src break end
  end
  patterns[key] = out
  return out
end

-- what vendors charge, as seen at them (any vendor you open: every item it sells, per item)
local function recordPrices()
  local n = call(GetMerchantNumItems) or 0
  if n == 0 then return end
  PathwayDB.vendorPrices = PathwayDB.vendorPrices or {}
  local mf = rawget(_G, "C_MerchantFrame")
  for i = 1, n do
    local link = call(GetMerchantItemLink, i)
    local id = link and tonumber(link:match("item:(%d+)"))
    local price, qty
    if mf and type(mf.GetItemInfo) == "function" then
      local ok, info = pcall(mf.GetItemInfo, i)
      if ok and type(info) == "table" then price, qty = info.price, info.stackCount end
    end
    if not price then
      local _, _, p, q = call(GetMerchantItemInfo, i)
      price, qty = p, q
    end
    if id and price and price > 0 then PathwayDB.vendorPrices[id] = math.floor(price / math.max(1, qty or 1) + 0.5) end
  end
end
PW:On("MERCHANT_SHOW", function() pcall(recordPrices) end)
function PW.VendorPrice(id) return PathwayDB and PathwayDB.vendorPrices and PathwayDB.vendorPrices[id] end

---------------------------------------------------------------------------
-- a profession trainer to go to (2026-12-04: "Train Artisan" gets a waypoint). QuestieDB's NPC titles say which
-- profession ("Tailoring Trainer", "Artisan Tailor"...) but not which rank they teach: one titled Artisan or Master is
-- preferred, then one in your zone, then any. Built once on first use.
---------------------------------------------------------------------------
local TRAINER_WORD = { Tailoring = "Tailor", Leatherworking = "Leatherwork", Blacksmithing = "Blacksmith", Alchemy = "Alchemist",
  Enchanting = "Enchant", Engineering = "Engineer", Cooking = "Cook", ["First Aid"] = "First Aid", Herbalism = "Herbalis",
  Mining = "Min", Skinning = "Skinn" }
local trainers = {}
function W.Trainer(prof)
  if trainers[prof] ~= nil then return trainers[prof] or nil end
  local _, N = dbs()
  local word = TRAINER_WORD[prof]
  if not (N and word and type(N.GetAllIds) == "function") then return nil end
  local m = me(call(UnitLevel, "player") or 0)
  local here = call(C_Map and C_Map.GetBestMapForUnit, "player")
  local best, bestScore
  local ok, ids = pcall(N.GetAllIds)
  for _, npc in ipairs(ok and ids or {}) do
    local title = get(N, npc, "subName")
    if type(title) == "string" and title:find(word, 1, true) and not title:find("Suppl", 1, true) then
      local src = vendorSource(N, npc, m)   -- friendly, and somewhere the map can show
      if src then
        local score = ((title:find("Artisan", 1, true) or title:find("Master", 1, true)) and 2 or 0) + (src.map == here and 1 or 0)
        if not best or score > bestScore then best, bestScore = src, score end
      end
    end
  end
  if best then best.kind = "trainer" end
  trainers[prof] = best or false
  return best
end
