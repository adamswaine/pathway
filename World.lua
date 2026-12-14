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
-- vendors: ForeverDB's, bundled (Data_ForeverDB.lua; user 2026-12-05): seen in Forever, with prices, no QuestieDB needed
function W.HasVendors() return PW.FDB ~= nil and type(PW.FDB.GEAR) == "table" and next(PW.FDB.GEAR) ~= nil end
-- boss drops seen in Forever, bundled (ForeverDB's dungeon loot, 0.36.0): no QuestieDB needed
function W.HasDrops() return PW.FDB ~= nil and type(PW.FDB.DROPS) == "table" and next(PW.FDB.DROPS) ~= nil end
-- quest rewards players saw in Forever, bundled (ForeverDB answered our ask, 2026-12-10): no QuestieDB needed, and
-- QuestieDB's Classic reward lists aren't used when these are there
function W.HasQuests() return PW.FDB ~= nil and type(PW.FDB.QREWARD) == "table" and next(PW.FDB.QREWARD) ~= nil end
-- rares out in the world, bundled (ForeverDB's /creatures, 2026-12-10): QuestieDB's named mobs only when these are missing
function W.HasMobs() return PW.FDB ~= nil and type(PW.FDB.MOB_DROPS) == "table" and next(PW.FDB.MOB_DROPS) ~= nil end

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
  local _, classFile = call(UnitClass, "player")
  local m = { level = level, race = byId[raceID or 0], class = classID and 2 ^ (classID - 1) or nil, classFile = classFile,
    f = faction == "Horde" and "H" or "A", skyborne = raceID == 95 or raceID == 96, raceID = raceID, classID = classID }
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
-- Vendors come from ForeverDB (e.fdb: its { item level, required level, npc, price, ... } line), not QuestieDB, whose
-- vendor lists are Classic data without prices.
function W.Index(step, level)
  level = level or 0
  if index and indexLevel == level then return index end
  local out, byId = {}, {}
  local I = dbs()
  local ok, ids = false, nil
  if I then ok, ids = pcall(I.GetAllIds) end
  for _, id in ipairs(ok and ids or {}) do
    if step then step() end
    local class = get(I, id, "class")
    if class == 2 or class == 4 then   -- weapons and armour
      local ilvl = get(I, id, "itemLevel")
      if not (level > 0 and farFrom(ilvl or 0, level)) then
        local q, dr = get(I, id, "questRewards"), get(I, id, "npcDrops")
        if q or dr then
          local e = { id = id, req = get(I, id, "requiredLevel") or 0, ilvl = ilvl, quests = q, drops = dr }
          out[#out + 1] = e
          byId[id] = e
        end
      end
    end
  end
  for id, g in pairs(W.HasVendors() and PW.FDB.GEAR or {}) do
    if not (level > 0 and farFrom(g[1] or 0, level)) then
      local e = byId[id]
      if not e then
        e = { id = id, req = g[2] or 0, ilvl = g[1] }
        out[#out + 1] = e
        byId[id] = e
      end
      e.fdb = g
    end
  end
  -- quest rewards players saw in Forever (ForeverDB; e.fdbQuest: { item level, required level, quest, quest, ... })
  for id, q in pairs(W.HasQuests() and PW.FDB.QREWARD or {}) do
    if not (level > 0 and farFrom(q[1] or 0, level)) then
      local e = byId[id]
      if not e then
        e = { id = id, req = q[2] or 0, ilvl = q[1] }
        out[#out + 1] = e
        byId[id] = e
      end
      e.fdbQuest = q
    end
  end
  -- rares' drops players saw in Forever (ForeverDB; e.fdbMob: { item level, required level, npc, chance, ... })
  for id, d in pairs(W.HasMobs() and PW.FDB.MOB_DROPS or {}) do
    if not (level > 0 and farFrom(d[1] or 0, level)) then
      local e = byId[id]
      if not e then
        e = { id = id, req = d[2] or 0, ilvl = d[1] }
        out[#out + 1] = e
        byId[id] = e
      end
      e.fdbMob = d
    end
  end
  -- boss drops players saw in Forever (ForeverDB; e.fdbDrop: { item level, required level, dungeon, boss, chance, kills })
  for id, d in pairs(W.HasDrops() and PW.FDB.DROPS or {}) do
    if not (level > 0 and farFrom(d[1] or 0, level)) then
      local e = byId[id]
      if not e then
        e = { id = id, req = d[2] or 0, ilvl = d[1] }
        out[#out + 1] = e
        byId[id] = e
      end
      e.fdbDrop = d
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
  -- a quest you can't pick up within one level isn't shown; one level away shows greyed (user 2026-12-06: a level
  -- 42 quest from level 38 ranked number 1 for her, with nothing on the row saying so)
  if req > m.level + 1 then return nil end
  if not raceOK(get(Q, q, "requiredRaces"), m) or not classOK(get(Q, q, "requiredClasses"), m) then return nil end
  for _, x in ipairs(get(Q, q, "exclusiveTo") or {}) do if questDone(x) then return nil end end
  local name = get(Q, q, "name")
  if not name then return nil end
  local src = { kind = "quest", quest = q, name = name, level = get(Q, q, "questLevel"), req = req, inLog = inLog(q),
    before = before(Q, q), classic = true }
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

-- your standing with a faction (1 hated .. 8 exalted), or nil when the game doesn't say (a faction you haven't met)
local function standing(id)
  local f = C_Reputation and C_Reputation.GetFactionDataByID
  if f then
    local d = call(f, id)
    if type(d) == "table" and d.reaction then return d.reaction end
  end
  return select(3, call(GetFactionInfoByID, id))
end
W.standing = standing
-- a quest whose gear reward players saw in Forever (ForeverDB): nil if you've done it, it isn't for your side or class,
-- it's more than a level above you, or your reputation is outside what it needs. A faction you haven't met counts as
-- below Neutral's top: a quest needing more than Neutral waits (unknown is not "none needed").
local function inList(t, v)
  for _, x in ipairs(t) do if x == v then return true end end
  return false
end
local function fdbQuestSource(qid, m)
  local q = PW.FDB.QUEST_GEAR and PW.FDB.QUEST_GEAR[qid]
  if not q or questDone(qid) then return nil end
  if (q.r or 0) > m.level + 1 then return nil end
  if q.s and q.s ~= m.f then return nil end
  if q.c and m.classFile and q.c ~= m.classFile then return nil end
  -- races and classes Wowhead Forever lists for the quest (user 2026-12-12: a Horde quest's staff shown to Alliance)
  if q.ra and m.raceID and not inList(q.ra, m.raceID) then return nil end
  if q.cl and m.classID and not inList(q.cl, m.classID) then return nil end
  if q.rep then
    local st = standing(q.rep.id)
    if q.rep.min and (st or 4) < q.rep.min then return nil end
    if q.rep.max and st and st > q.rep.max then return nil end
  end
  local first = {}
  for _, p in ipairs(q.all or {}) do
    if #first >= 3 then break end
    if not questDone(p[1]) then first[#first + 1] = p[2] end
  end
  if q.any and #q.any > 0 then
    local any = false
    for _, p in ipairs(q.any) do if questDone(p[1]) then any = true break end end
    if not any and #first < 3 then first[#first + 1] = q.any[1][2] end
  end
  return { kind = "quest", quest = qid, name = q.n, level = q.l, req = q.r or 0, inLog = inLog(qid), before = first,
    giver = q.g, map = q.m, x = q.x, y = q.y, zone = q.z or mapName(q.m), classicPlace = q.cp, fromItem = q.fi,
    rep = q.rep, fdb = true }
end

-- a ForeverDB vendor friendly to you selling it, cheapest first (the line is sorted by price), and how many in all
local function fdbVendor(e, m)
  local g, V = e.fdb, PW.FDB and PW.FDB.VENDORS
  if not (g and V) then return nil, 0 end
  -- gear needing a reputation you haven't: not offered (user 2026-12-10, "hidden": Highlander's Cloth Girdle needs
  -- Honored with The League of Arathor). A faction you haven't met counts as Neutral at best. Since 2026-12-13 also
  -- what Wowhead Forever's tooltip says ForeverDB leaves out (Protector's Band, Silverwing Sentinels Honored), PvP rank
  -- and the rest: PW.MeetsReqs, the bundled layer (the game's tooltip is checked again once the item loads)
  if PW.MeetsReqs and not PW.MeetsReqs(nil, e.id) then return nil, 0 end
  local mine = m.f == "H" and "Horde" or "Alliance"
  local found, n = nil, 0
  for i = 3, #g - 1, 2 do
    local v = V[g[i]]
    if v and (v[3] == mine or v[3] == "both") then
      n = n + 1
      found = found or { kind = "vendor", npc = g[i], price = g[i + 1], name = v[1], title = v[2], map = v[4], x = v[5],
        y = v[6], zone = v[7], fdb = true }
    end
  end
  return found, n
end

local function vendorSource(N, npc, m)
  local friendly = get(N, npc, "friendlyToFaction")
  if type(friendly) ~= "string" or not friendly:find(m.f, 1, true) then return nil end
  local place = placeOf(get(N, npc, "spawns"))
  if not place then return nil end
  return { kind = "vendor", npc = npc, name = get(N, npc, "name"), title = get(N, npc, "subName"),
    map = place.map, x = place.x, y = place.y, zone = place.zone, classic = true }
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
      local src = { kind = "drop", npc = npc, name = get(N, npc, "name"), rank = RANKS[rank], level = get(N, npc, "maxLevel"),
        classic = true }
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

-- a boss drop players saw in Forever (ForeverDB): the boss, its dungeon, the drop chance and the kills it rests on; the
-- dungeon's entrance from QuestieDB when it's installed and knows the dungeon (by name; Forever's new ones it doesn't)
-- names differ a little ("Deadmines" / "The Deadmines", "Stormwind Stockade" / "The Stockade"): compared without "the",
-- case or punctuation, then one name inside the other
local entranceByName
local function plain(n) return (n:lower():gsub("^the ", ""):gsub("[^%a]", "")) end
local function entrance(name)
  if entranceByName == nil then
    entranceByName = {}
    local p = zoneData()
    for _, d in pairs(type(p and p.dungeons) == "table" and p.dungeons or {}) do
      local loc = type(d[4]) == "table" and d[4][1]
      if type(d[1]) == "string" and loc then entranceByName[plain(d[1])] = { map = uiMapOf(loc[1]), x = loc[2], y = loc[3] } end
    end
  end
  local k = plain(name)
  if entranceByName[k] then return entranceByName[k] end
  for n, at in pairs(entranceByName) do
    if #n >= 6 and #k >= 6 and (n:find(k, 1, true) or k:find(n, 1, true)) then return at end
  end
end
local function fdbDropSource(e)
  local d = e.fdbDrop
  local dg = d and PW.FDB.DUNGEONS and PW.FDB.DUNGEONS[d[3]]
  if not dg then return nil end
  local src = { kind = "drop", name = d[4], rank = "boss", dungeon = dg[1], raid = dg[2] == "raid" or nil,
    dungeonLevels = dg[3] and { dg[3], dg[4] } or nil, chance = d[5], kills = d[6], fdb = true }
  -- the entrance: ForeverDB's, from the Forever client (2026-12-10); else QuestieDB's (Classic) if it's installed
  if dg[5] and dg[6] then
    src.map, src.x, src.y, src.zone = dg[5], dg[6], dg[7], mapName(dg[5])
  else
    local at = entrance(dg[1])
    if at and at.map then src.map, src.x, src.y, src.zone, src.classicPlace = at.map, at.x, at.y, mapName(at.map), true end
  end
  return src
end
-- a rare out in the world dropping it, as players saw in Forever (ForeverDB): the best chance first; where it spawns
-- (seen in Forever, else Classic spawn data, said in its tooltip)
local function fdbMobSource(e)
  local d, M = e.fdbMob, PW.FDB.MOBS
  if not (d and M) then return nil, 0 end
  local best, bestCh, n = nil, -1, 0
  for i = 3, #d, 2 do
    local mob = M[d[i]]
    if mob then
      n = n + 1
      local ch = d[i + 1] or 0   -- (false: not known)
      if ch > bestCh then best, bestCh = i, ch end
    end
  end
  if not best then return nil, 0 end
  local mob = M[d[best]]
  return { kind = "drop", npc = d[best], name = mob[1], rank = mob[4] and "rare elite" or "rare", level = mob[3],
    map = mob[5], x = mob[6], y = mob[7], zone = mob[8] or mapName(mob[5]), classicPlace = not mob[9] or nil,
    chance = d[best + 1] or nil, fdb = true }, n
end

-- where you can get this item, among the kinds ticked in settings (want: { quest, vendor, drop }): a quest you can
-- still do first (it's free), then a friendly vendor, then a drop; nil if none. others = how many more places.
local function findSource(e, m, want)
  local _, N, Q = dbs()
  local found, n = nil, 0
  if want.quest and e.fdbQuest then
    for i = 3, #e.fdbQuest do
      local s = fdbQuestSource(e.fdbQuest[i], m)
      if s then n = n + 1; found = found or s end
    end
  elseif want.quest and N and not W.HasQuests() then
    -- (QuestieDB's Classic reward lists only for a Pathway without ForeverDB's)
    for _, q in ipairs(e.quests or {}) do
      local s = questSource(N, Q, q, m)
      if s then n = n + 1; found = found or s end
    end
  end
  if want.vendor then
    local s, k = fdbVendor(e, m)
    if s then n = n + k; found = found or s end
  end
  if want.drop and not found then
    -- a boss drop players saw in Forever first; else QuestieDB's named mobs out in the world (its dungeon lines are
    -- Classic loot: ForeverDB's seen-in-Forever loot covers the dungeons)
    local s, k = fdbDropSource(e), 1
    if not s then s, k = fdbMobSource(e) end
    if not s and N and not W.HasMobs() then
      -- (QuestieDB's named mobs only for a Pathway without ForeverDB's rares)
      s, k = dropSource(N, e.drops), 1
      if s and s.dungeon then s = nil end
    end
    if s then n = n + math.max(k or 1, 1); found = s end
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
-- quests too when QuestieDB is there; drops off until ticked. Without QuestieDB: the Auction House, vendors and boss
-- drops (both bundled from ForeverDB).
-- Vendors: ForeverDB's bundled vendors (user 2026-12-05), for every player, QuestieDB or not; QuestieDB's own vendor lists
-- (Classic data with no prices) aren't used.
function W.Sources()
  local cd = PW:CharData()
  local s = cd.sources or { ah = true, vendor = true, quest = true, drop = false }
  local has = W.Available()
  return { ah = s.ah ~= false, vendor = W.HasVendors() and s.vendor == true, quest = (has or W.HasQuests()) and s.quest == true,
    drop = (has or W.HasDrops()) and s.drop == true }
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
  local mark = src.classic and (" " .. PW.CLASSIC_ICON) or ""   -- (a Forever drop with a Classic entrance: in its tooltip only)
  if src.kind == "vendor" then return "Vendor: " .. (src.name or "?") .. where .. mark end
  if src.kind == "drop" then return "Drop: " .. (src.name or "?") .. (src.dungeon and (", " .. src.dungeon) or where) .. mark end
  return "Quest: " .. (src.name or "?") .. where .. mark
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
      .. (src.dungeonLevels and (" (" .. (src.raid and "raid, " or "") .. "levels " .. src.dungeonLevels[1] .. "-" .. src.dungeonLevels[2] .. ")") or "")
    if src.zone or not src.fdb then
      lines[#lines + 1] = (src.dungeon and "Entrance: " or "") .. (src.zone or "location unknown") .. coords(src)
    end
    lines[#lines + 1] = src.chance and ("Drop chance " .. src.chance .. "%" .. (src.kills and (", from " .. src.kills .. " kills seen in WoW Forever") or "") .. ".")
      or "Drop chance isn't known."
    if src.fdb then lines[#lines + 1] = "|cff9d9d9dDrop data from ForeverDB.net (https://foreverdb.net)|r" end
  elseif src.kind == "vendor" then
    title = "Sold by " .. (src.name or "a vendor")
    lines[#lines + 1] = (src.title and (src.title .. ", ") or "") .. (src.zone or "location unknown") .. (src.map and coords(src) or "")
    lines[#lines + 1] = src.price and ("Costs " .. PW.W.money(src.price) .. ", before any reputation discount.") or "The price shows at the vendor."
    if src.fdb then lines[#lines + 1] = "|cff9d9d9dVendor data from ForeverDB.net (https://foreverdb.net)|r" end
  else
    title = "Quest reward: " .. (src.name or "a quest")
    if src.level then
      local me = call(UnitLevel, "player") or 0
      local low = (src.req or 0) > me   -- a level you don't have yet: red (user, 2026-12-04)
      local hard = src.level > me + (PW.QUEST_ABOVE or 3)   -- well above you: red too, and why it's for later (2026-12-09)
      lines[#lines + 1] = (hard and "|cffff4040" or "") .. "Quest level " .. src.level .. (hard and "|r" or "")
        .. ((src.req or 0) > 0 and ("  (" .. (low and "|cffff4040" or "") .. "from level " .. src.req .. (low and "|r" or "") .. ")") or "")
      if hard and not low then lines[#lines + 1] = "|cffff4040Hard at your level: for later.|r" end
    end
    if src.inLog then lines[#lines + 1] = "|cff20ff20It's in your quest log.|r" end
    if src.giver then
      lines[#lines + 1] = "Given by " .. src.giver .. ", " .. (src.zone or "location unknown") .. (src.map and coords(src) or "")
    elseif src.fromItem then
      lines[#lines + 1] = "Starts from an item: " .. (call(C_Item and C_Item.GetItemNameByID or GetItemInfo, src.fromItem) or "an item")
    end
    if src.before and #src.before > 0 then lines[#lines + 1] = "|cffffd100Do these first:|r " .. table.concat(src.before, ", ") end
    if src.rep and src.rep.min and src.rep.min > 4 then
      local names = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
      lines[#lines + 1] = "Needs " .. (names[src.rep.min] or "?") .. " with " .. (src.rep.name or "a faction") .. "."
    end
    if src.fdb then lines[#lines + 1] = "|cff9d9d9dQuest data from ForeverDB.net (https://foreverdb.net)|r" end
  end
  if src.classic then lines[#lines + 1] = PW.CLASSIC_NOTE
  elseif src.classicPlace then
    lines[#lines + 1] = "|cff9d9d9d" .. PW.CLASSIC_ICON .. ((src.kind == "quest" and " Where the quest giver stands")
      or (src.kind == "drop" and not src.dungeon and " Where it spawns") or " The entrance")
      .. " is from Classic data: should match Forever, not yet confirmed.|r"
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
-- with a waypoint). No prices: QuestieDB has none. ForeverDB's vendor (PW.PatternVendor, bundled) comes first when it has one.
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


---------------------------------------------------------------------------
-- a profession trainer to go to (2026-12-04: "Train Artisan" gets a waypoint). QuestieDB's NPC titles say which
-- profession ("Tailoring Trainer", "Artisan Tailor"...) but not which rank they teach: one titled Artisan or Master is
-- preferred, then one in your zone, then any. Built once on first use.
---------------------------------------------------------------------------
local TRAINER_WORD = { Tailoring = "Tailor", Leatherworking = "Leatherwork", Blacksmithing = "Blacksmith", Alchemy = "Alchemist",
  Enchanting = "Enchant", Engineering = "Engineer", Cooking = "Cook", ["First Aid"] = "First Aid", Herbalism = "Herbalis",
  Mining = "Min", Skinning = "Skinn" }
local trainers = {}
-- who teaches the rank you train at this cap (75 Journeyman, 150 Expert, 225 Artisan): ForeverDB's rank trainers with
-- their places (Data_RankTrainers.lua, 0.35.8; was Wowhead Forever's "Taught by", 0.34.8; 2026-12-06: the QuestieDB
-- title guess below sent the user to Georgio Bolero, "Artisan Tailor", who teaches Expert only). Friendly to you; one
-- players saw teach the rank first, then one on your map.
-- a trainer's rank from their title (Apprentice 1 .. Master 5; a title with no rank word in the middle), and the rank
-- a cap is learned at (user 2026-12-06: Minor Mana Potion, learned at 25, named Ainethil the Artisan Alchemist, the
-- first of everyone who teaches Apprentice; it was the Journeyman who taught it). Among trainers otherwise alike, the
-- one whose rank is closest above what's needed: the Journeyman for early recipes, an Artisan only where it takes one.
local TITLE_RANK = { Apprentice = 1, Journeyman = 2, Expert = 3, Artisan = 4, Master = 5, Grand = 5 }
-- capital cities: among trainers otherwise alike, one in a city (not Dustwallow Marsh for an early rank)
local CITY = { [1453] = true, [1455] = true, [1457] = true, [1454] = true, [1456] = true, [1458] = true }
local function titleRank(title)
  for w in tostring(title or ""):gmatch("%a+") do if TITLE_RANK[w] then return TITLE_RANK[w] end end
  return 3
end
W.TitleRank = titleRank
W.CITY = CITY
-- need: the lowest rank on the list (who teaches it: Journeyman rank is taught by Expert Alchemists in Forever)
local function rankFit(title, need)
  local have = titleRank(title)
  if have < need then return 0 end
  return (6 - (have - need)) / 12   -- 0.5 for the lowest who teach it, less the further above; under 1 so seen/here decide
end

local function rankTrainer(prof, cap)
  local list = PW.RANK_TRAINERS and PW.RANK_TRAINERS[prof] and PW.RANK_TRAINERS[prof][cap]
  if not list then return nil end
  local _, N = dbs()
  local m = me(call(UnitLevel, "player") or 0)
  local here = call(C_Map and C_Map.GetBestMapForUnit, "player")
  local best, bestScore
  local need = 5
  for _, t in ipairs(list) do
    if (t[2] == "B" or t[2] == m.f) and t[4] and t[4] ~= "" then need = math.min(need, titleRank(t[4])) end
  end
  for _, t in ipairs(list) do
    if t[2] == "B" or t[2] == m.f then
      local src
      if t[5] then
        src = { npc = t[1], name = t[3] ~= "" and t[3] or nil, title = t[4] ~= "" and t[4] or nil, map = t[5], x = t[6],
          y = t[7], zone = t[8], fdb = true, seen = t[9], classic = not t[9] or nil }
      elseif N then   -- no place seen in Forever: QuestieDB's, if it's installed
        local place = placeOf(get(N, t[1], "spawns"))
        if place then
          src = { npc = t[1], name = (t[3] ~= "" and t[3]) or get(N, t[1], "name"), title = get(N, t[1], "subName"),
            map = place.map, x = place.x, y = place.y, zone = place.zone, classic = true }
        end
      end
      if not src and t[3] and t[3] ~= "" and t[8] then
        -- a name and zone but no map point (Annora, inside Uldaman: Wowhead Forever): said, without a waypoint
        src = { npc = t[1], name = t[3], title = t[4] ~= "" and t[4] or nil, zone = t[8] }
      end
      if src then
        local score = (src.seen and 4 or 0) + (src.map == here and 2 or 0) + (src.title and 1 or 0) + rankFit(src.title, need)
          + (CITY[src.map] and 0.05 or 0)
        if not best or score > bestScore then best, bestScore = src, score end
      end
    end
  end
  if best then best.kind, best.taught = "trainer", true end
  return best or false
end

-- a quest's giver and where, from QuestieDB when it's installed (read in game only): for quests ForeverDB knows but
-- hasn't seen the giver of in Forever (route audit 2026-12-06: the Imperial Plate quests in Tanaris)
function W.QuestGiver(q)
  local _, N, Q = dbs()
  if not (N and Q and q) then return nil end
  local by = get(Q, q, "startedBy") or {}
  for _, npc in ipairs(by[1] or {}) do
    local place = placeOf(get(N, npc, "spawns"))
    if place then return { giver = get(N, npc, "name"), map = place.map, x = place.x, y = place.y, zone = place.zone, classic = true } end
  end
end

-- what a rank costs at the trainer, as players saw it in Forever (ForeverDB), or nil
function W.RankCost(prof, cap)
  local r = PW.RANK_TRAINERS and PW.RANK_TRAINERS[prof] and PW.RANK_TRAINERS[prof][cap]
  return r and r.cost or nil
end

function W.Trainer(prof, cap)
  if cap and PW.RANK_TRAINERS and PW.RANK_TRAINERS[prof] and PW.RANK_TRAINERS[prof][cap] then
    local k = prof .. ":" .. cap .. ":" .. tostring(call(UnitFactionGroup, "player"))   -- (by faction: the route audit plans both)
    if trainers[k] == nil then trainers[k] = rankTrainer(prof, cap) end
    return trainers[k] or nil
  end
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
  if best then best.kind = "trainer" end   -- (vendorSource: QuestieDB's, so marked Classic)
  trainers[prof] = best or false
  return best
end
