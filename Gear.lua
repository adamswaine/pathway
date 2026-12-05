-- Gear scoring (spec/SPEC-pw-gear.md): for the character you're playing, each slot's worn item against every priced
-- Auction House version it can wear, scored with each of its chosen builds (Builds.lua). Stats come from the game
-- (GetItemStats plus the tooltip's Equip: lines, which carry spell power, healing, attack power, hit, crit, mp5 and
-- defense on classic-style items). Runs in the background.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local SOON = 5   -- also show items you can wear within this many levels

local GROUP = {
  INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
  INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
  INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "ring",
  INVTYPE_TRINKET = "trinket", INVTYPE_2HWEAPON = "twohand", INVTYPE_WEAPON = "onehand",
  INVTYPE_WEAPONMAINHAND = "onehand", INVTYPE_HOLDABLE = "offhand", INVTYPE_SHIELD = "offhand",
  INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}
local GROUP_SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, back = { 15 }, chest = { 5 }, wrist = { 9 },
  hands = { 10 }, waist = { 6 }, legs = { 7 }, feet = { 8 }, ring = { 11, 12 }, trinket = { 13, 14 },
  offhand = { 17 }, ranged = { 18 } }
PW.ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "ring",
  "trinket", "weapons", "offhand", "ranged" }
PW.SLOT_NAMES = { head = "Head", neck = "Neck", shoulder = "Shoulders", back = "Back", chest = "Chest",
  wrist = "Wrists", hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", ring = "Ring",
  trinket = "Trinket", weapons = "Weapon", offhand = "Off hand", ranged = "Ranged" }
local NO_ARMOR_TYPE = { neck = true, ring = true, trinket = true, back = true }
local RELIC = { PALADIN = 7, DRUID = 8, SHAMAN = 9 }   -- libram, idol, totem (armour subclasses)

-- can this class wear it? (armour type by level, weapon types, shields, held items, relics; cloaks for everyone)
local function usable(gear, class, group, classID, subID, level)
  if not group then return false end
  if classID == 4 then
    if NO_ARMOR_TYPE[group] then return subID == 0 or subID == 1 end
    if group == "offhand" then return (subID == 6 and gear.shield) or (subID == 0 and gear.holdable) or false end
    if group == "ranged" then return RELIC[class] ~= nil and RELIC[class] == subID end
    return gear.armor(level)[subID] == true
  elseif classID == 2 then
    if group == "ranged" then return gear.ranged[subID] == true end
    return gear.weapons[subID] == true
  end
  return false
end

---------------------------------------------------------------------------
-- one item's details, cached for the session: nil while the game is still loading it
---------------------------------------------------------------------------
local STAT_KEYS = {
  ITEM_MOD_STAMINA_SHORT = "sta", ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi",
  ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_SPELL_POWER_SHORT = "sp",
  ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
  ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
  ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
  ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def", RESISTANCE0_NAME = "armor",
}
-- Equip: lines, most specific first (spell hit/crit before melee, ranged AP before AP)
local EQUIP = {
  { "damage and healing done by magical spells and effects by up to (%d+)", "sp" },
  { "healing done by spells and effects by up to (%d+)", "heal" },
  -- one school only (Forever's "of Frozen/Fiery/Arcane/Shadow/Holy Wrath" suffixes, seen on the AH 2026-12-04)
  { "damage done by Arcane spells and effects by up to (%d+)", "sp_arcane" },
  { "damage done by Fire spells and effects by up to (%d+)", "sp_fire" },
  { "damage done by Frost spells and effects by up to (%d+)", "sp_frost" },
  { "damage done by Shadow spells and effects by up to (%d+)", "sp_shadow" },
  { "damage done by Nature spells and effects by up to (%d+)", "sp_nature" },
  { "damage done by Holy spells and effects by up to (%d+)", "sp_holy" },
  { "chance to hit with spells by (%d+)%%", "hit" }, { "critical strike with spells by (%d+)%%", "crit" },
  { "%+(%d+) [Rr]anged [Aa]ttack [Pp]ower", "rap" }, { "[Ii]ncreases ranged attack power by (%d+)", "rap" },
  { "%+(%d+) [Aa]ttack [Pp]ower", "ap" }, { "[Ii]ncreases attack power by (%d+)", "ap" },
  { "critical strike by (%d+)%%", "crit" }, { "chance to hit by (%d+)%%", "hit" },
  { "(%d+) mana per 5 sec", "mp5" }, { "Increased Defense %+(%d+)", "def" },
}

local scanTip
-- an item's tooltip text, two ways: the game's tooltip data (C_TooltipInfo: a table per line with colours and more)
-- and a hidden tooltip's text lines. Compared by /pw bench (2026-12-04: ~24 KB of garbage per item read)
local function tipLinesInfo(link)
  local data = call(C_TooltipInfo and C_TooltipInfo.GetHyperlink, link)
  if not (type(data) == "table" and type(data.lines) == "table") then return nil end
  local out = {}
  for _, ln in ipairs(data.lines) do if type(ln.leftText) == "string" then out[#out + 1] = ln.leftText end end
  return out, data.lines[1] and data.lines[1].leftText
end
local function tipLinesScan(link)
  local out = {}
  if not scanTip then scanTip = CreateFrame("GameTooltip", "PathwayScanTip", nil, "GameTooltipTemplate") end
  if not (scanTip.SetOwner and scanTip.SetHyperlink and scanTip.NumLines) then return out end
  scanTip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE")
  scanTip:ClearLines()
  pcall(scanTip.SetHyperlink, scanTip, link)
  for i = 1, (scanTip:NumLines() or 0) do
    local fs = _G["PathwayScanTipTextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" then out[#out + 1] = t end
  end
  scanTip:Hide()
  return out, out[1]
end
local function tooltipLines(link)
  local out, title = tipLinesInfo(link)
  if out then return out, title end
  return tipLinesScan(link)
end

-- /pw bench: the same items read each way, 3 rounds: time and Lua memory made (garbage)
function PW.Bench(max)
  local clock = debugprofilestop or function() return GetTime() * 1000 end
  local links = {}
  for key in pairs(PathwayDB and PathwayDB.itemCache and PathwayDB.itemCache.items or {}) do
    local link = PW.linkOf(key)
    if link and call(C_Item and C_Item.GetItemInfo or GetItemInfo, link) then links[#links + 1] = link end
    if #links >= (max or 200) then break end
  end
  local ways = {
    { "tooltip data (now)", function(l) return tipLinesInfo(l) end },
    { "hidden tooltip", function(l) return tipLinesScan(l) end },
    { "stats only", function(l) return call(C_Item and C_Item.GetItemStats or GetItemStats, l) end },
  }
  local out = { n = #links, ways = {} }
  for _, w in ipairs(ways) do
    local r = { name = w[1], ms = {}, kb = {} }
    for round = 1, 3 do
      local k0, t0 = collectgarbage("count"), clock()
      for _, l in ipairs(links) do w[2](l) end
      r.ms[round] = math.floor((clock() - t0) * 10 + 0.5) / 10
      r.kb[round] = math.floor(collectgarbage("count") - k0)
    end
    out.ways[#out.ways + 1] = r
  end
  -- do both tooltip ways give the same text?
  local same, differ = 0, 0
  for _, l in ipairs(links) do
    local a, b = tipLinesInfo(l), tipLinesScan(l)
    if a and table.concat(a, "|") == table.concat(b, "|") then same = same + 1 else differ = differ + 1
      if not out.example and a then out.example = { info = table.concat(a, " / "), scan = table.concat(b, " / ") } end
    end
  end
  out.same, out.differ = same, differ
  -- Pathway's memory in game (mostly its saved data), the baseline for trimming what it saves
  local upd = (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage
  local get = (C_AddOns and C_AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage
  call(upd)
  out.memKB = math.floor(call(get, "Pathway") or 0)
  PathwayDB.bench = out
  return out
end

-- Item details are kept between sessions in PathwayDB.itemCache (2026-12-04: after a /reload every candidate's
-- tooltip was read again, part of a ~5 s wait for the Upgrades tab). An item's stats never change; ITEM_CACHE_V is
-- raised whenever what's read from an item changes, which starts the saved cache afresh. Items skipped because the
-- game never loaded them (skip) aren't saved: they may load next session.
local ITEM_CACHE_V = 2   -- 2: spell damage for one school (2026-12-04)
local cache, tries, skip = {}, {}, {}
local GIVE_UP = 3   -- an item the game hasn't loaded after this many asks is skipped (some versions never load)
local function savedItems()
  local db = PathwayDB
  if not db then return {} end
  if type(db.itemCache) ~= "table" or db.itemCache.v ~= ITEM_CACHE_V or type(db.itemCache.items) ~= "table" then
    db.itemCache = { v = ITEM_CACHE_V, items = {} }
  end
  return db.itemCache.items
end
-- saved without what the game gives back instantly (link, icon, slot group: ~4.3 MB of the 12 MB the item details
-- took in memory, measured 2026-12-04). They are filled in only when something reads them: filling them in for every
-- item on the session's first search took ~0.4 s and ~34 MB of garbage (measured 2026-12-04), and most of those
-- items are never shown. _k is the item's key, kept so the fields can be worked out.
local SAVED_FIELDS = { "name", "q", "req", "stats", "classes", "needs" }
local LAZY = { __index = function(t, f)
  if f ~= "link" and f ~= "icon" and f ~= "group" then return nil end
  local key = rawget(t, "_k")
  if not key then return nil end
  local _, _, _, equipLoc, icon = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, tonumber(key:match("^(%d+)")))
  rawset(t, "link", PW.linkOf(key)); rawset(t, "icon", icon); rawset(t, "group", GROUP[equipLoc or ""])
  rawset(t, "_k", nil)
  return rawget(t, f)
end }
local function complete(key, c)
  if rawget(c, "link") == nil and getmetatable(c) == nil then
    c._k = tostring(key)
    setmetatable(c, LAZY)
  end
  return c
end
PW:On("PLAYER_LOGOUT", function()
  local db = PathwayDB
  if not (db and db.itemCache and type(db.itemCache.items) == "table") then return end
  -- copies, so the item tables still in use (the saved upgrade list shows links and icons) keep their fields
  local out = {}
  for key, c in pairs(db.itemCache.items) do
    local t = {}
    for _, f in ipairs(SAVED_FIELDS) do t[f] = c[f] end
    out[key] = t
  end
  db.itemCache.items = out
end)

function PW.ForgetItems()
  tries, skip = {}, {}
  if PathwayDB then PathwayDB.itemCache = nil end
  cache = savedItems()
end
PW:On("ADDON_LOADED", function(name)
  if name ~= "Pathway" then return end
  local saved = savedItems()
  for k, v in pairs(cache) do if saved[k] == nil then saved[k] = v end end   -- anything looked up before it loaded
  cache = saved
end)

-- Loading vendor and quest items the game hasn't seen (2026-12-04: asking for ~190 at once every few seconds left
-- 186 never loaded). Asked the way Char Ledger's lookup does, which loaded everything it was given: 50 at a time a
-- quarter second apart, then rounds 2 seconds apart for what is still missing; after the last round an item counts as
-- not loadable. The server's answers (GET_ITEM_INFO_RECEIVED) are kept for /pw world.
local LOAD_BATCH, LOAD_TICK, LOAD_WAIT, LOAD_ROUNDS = 50, 0.25, 2, 6
local loader = { want = {}, failed = {}, running = false, asked = 0, loaded = 0, rounds = 0 }
PW.itemLoader = loader
PW.itemAnswers = {}
PW:On("GET_ITEM_INFO_RECEIVED", function(id, ok) if id and loader.want[id] ~= nil then PW.itemAnswers[id] = ok and true or false end end)
-- background re-runs only while the upgrades are on screen; otherwise the next open works it out (2026-12-04: a
-- re-run once a second with the window closed stuttered the game)
local function onScreen() return PW:IsShown() or (PW.CharacterTabActive and PW.CharacterTabActive()) end
local function againLater()
  if onScreen() then PW:Recompute(true) else PW.stale = true end
end
local function infoOf(id)
  return call(C_Item and C_Item.GetItemInfo or GetItemInfo, PW.linkOf(tostring(id)))
end
local function runLoader()
  if loader.running or not (C_Timer and C_Timer.After) then return end
  loader.running = true
  local todo, missing, pos, round = {}, {}, 1, 1
  local loadedBefore = loader.loaded
  local function step()
    local n = 0
    while pos <= #todo and n < LOAD_BATCH do
      local id = todo[pos]; pos = pos + 1; n = n + 1
      if infoOf(id) then loader.want[id] = "ok"; loader.loaded = loader.loaded + 1
      else call(C_Item and C_Item.RequestLoadItemDataByID, id); missing[#missing + 1] = id end
    end
    if pos <= #todo then C_Timer.After(LOAD_TICK, step); return end
    loader.rounds = round
    -- items asked for while this ran join the next round
    for id, state in pairs(loader.want) do
      if state == "wait" then local seen = false
        for _, t in ipairs(todo) do if t == id then seen = true break end end
        if not seen then missing[#missing + 1] = id end
      end
    end
    if #missing > 0 and round < LOAD_ROUNDS then
      todo, missing, pos, round = missing, {}, 1, round + 1
      C_Timer.After(LOAD_WAIT, step)
      return
    end
    for _, id in ipairs(missing) do
      if infoOf(id) then loader.want[id] = "ok"; loader.loaded = loader.loaded + 1
      else loader.want[id] = "failed"; loader.failed[id] = true end
    end
    loader.running = false
    loader.doneAt = time and time()
    -- only when something new came: a re-run with nothing new would ask again, and so on for ever
    if loader.loaded > loadedBefore then againLater() end
  end
  -- starts on the next tick, so everything one recompute asks for is in the first round
  C_Timer.After(0, function()
    for id, state in pairs(loader.want) do if state == "wait" then todo[#todo + 1] = id end end
    if #todo == 0 then loader.running = false return end
    table.sort(todo)
    step()
  end)
end
-- nil while it is still being loaded, false once the rounds are over and it never came
local function loadLater(id)
  local state = loader.want[id]
  if state == "failed" then return false end
  -- loaded once but the game has nothing for it now: asked again twice, then given up
  if state == "ok" then
    loader.reask = loader.reask or {}
    loader.reask[id] = (loader.reask[id] or 0) + 1
    if loader.reask[id] > 2 then loader.want[id] = "failed"; loader.failed[id] = true; return false end
    loader.want[id] = "wait"
  end
  if state == nil then loader.want[id] = "wait"; loader.asked = loader.asked + 1; call(C_Item and C_Item.RequestLoadItemDataByID, id) end
  runLoader()
  return nil
end

-- items that never loaded get another go: on /pw refresh and when what the advice depends on changes (2026-12-04
-- review: they stayed skipped for the whole session)
function PW.RetryItems()
  for id in pairs(loader.failed) do loader.want[id] = nil end
  for key in pairs(skip) do
    if loader.failed[tonumber(tostring(key):match("^(%d+)"))] then skip[key] = nil end
  end
  loader.failed, loader.reask = {}, nil
end

-- { name, q, req, group, classID, subID, icon, stats, classes, needs, link } for a key ("6268" or "6268:12743")
function PW.ItemDetails(key, link, patient)
  local c = cache[key]
  if c then return complete(key, c) end
  if skip[key] then return false end
  link = link or PW.linkOf(key)
  local itemID = tonumber(tostring(key):match("^(%d+)"))
  local name, _, quality, _, req, _, _, _, equipLoc, icon, _, classID, subID = call(C_Item and C_Item.GetItemInfo or GetItemInfo, link)
  if not name then
    -- vendor and quest items (patient) go to the loader above, which asks in small batches over a few rounds
    if patient and itemID then
      local r = loadLater(itemID)
      if r == false then skip[key] = true end
      return r
    end
    tries[key] = (tries[key] or 0) + 1
    -- false: skip it from now on
    if tries[key] >= GIVE_UP then skip[key] = true return false end
    call(C_Item and C_Item.RequestLoadItemDataByID, itemID)
    return nil
  end
  local stats = {}
  for k, v in pairs(call(C_Item and C_Item.GetItemStats or GetItemStats, link) or {}) do
    local s = STAT_KEYS[k]
    if s and type(v) == "number" then stats[s] = (stats[s] or 0) + v end
  end
  local fromStats = {}
  for k in pairs(stats) do fromStats[k] = true end
  local lines, title = tooltipLines(link)
  local classes, needs
  for i, t in ipairs(lines) do
    if i > 1 then
      if t:find("^Equip:") then
        for _, e in ipairs(EQUIP) do
          local n = t:match(e[1])
          if n then
            if not fromStats[e[2]] then stats[e[2]] = (stats[e[2]] or 0) + tonumber(n) end
            break
          end
        end
      elseif not fromStats.armor and t:match("^(%d+) Armor$") then
        stats.armor = tonumber(t:match("^(%d+)"))   -- for the stat changes when trying items on (not scored)
      elseif t:find("^Classes:") then
        classes = t:sub(9)
      else
        local prof, rank = t:match("^Requires (.+) %((%d+)%)$")
        if prof then needs = { prof, tonumber(rank) } end
      end
    end
  end
  PW.detailReads = (PW.detailReads or 0) + 1
  c = { name = (type(title) == "string" and title ~= "" and title) or name, q = quality, req = req or 0,
    group = GROUP[equipLoc or ""], classID = classID, subID = subID, icon = icon, stats = stats, classes = classes,
    needs = needs, link = link }
  cache[key] = c
  return c
end

-- points for an item in a build; weapon damage counts on weapons (melee) and the ranged slot
local function score(stats, w, group)
  local s = 0
  for k, v in pairs(w) do if k ~= "rdps" and k ~= "mdps" then s = s + (stats[k] or 0) * v end end
  if group == "ranged" and w.rdps then s = s + (stats.dps or 0) * w.rdps end
  if (group == "weapons" or group == "twohand" or group == "onehand") and w.mdps then s = s + (stats.dps or 0) * w.mdps end
  return s
end

local LABELS = { { "sp", "SP" }, { "sp_arcane", "Arcane SP" }, { "sp_fire", "Fire SP" }, { "sp_frost", "Frost SP" },
  { "sp_shadow", "Shadow SP" }, { "sp_nature", "Nature SP" }, { "sp_holy", "Holy SP" }, { "heal", "Healing" }, { "agi", "Agi" }, { "str", "Str" }, { "int", "Int" },
  { "sta", "Sta" }, { "spi", "Spi" }, { "ap", "AP" }, { "rap", "RAP" }, { "crit", "% crit" }, { "hit", "% hit" },
  { "mp5", "MP5" }, { "def", "Def" } }
function PW.statText(stats, ranged)
  local parts = {}
  if (ranged or stats.dps) and stats.dps then parts[#parts + 1] = ("%.1f DPS"):format(stats.dps) end
  for _, l in ipairs(LABELS) do
    local v = stats[l[1]]
    if v and v ~= 0 then parts[#parts + 1] = v .. (l[2]:sub(1, 1) == "%" and "" or " ") .. l[2] end
  end
  return #parts > 0 and table.concat(parts, ", ") or "no stats"
end

---------------------------------------------------------------------------
-- the advice
---------------------------------------------------------------------------
-- your professions by name -> skill (for gear that needs one)
local function myProfessions()
  local out = {}
  for _, p in ipairs(PW:MyProfessions()) do out[p.name] = p.rank end
  return out
end

local function isTwoHand(d) return d and d.group == "twohand" end

-- the Auction House listings this character could wear (slot, armour/weapon type), worked out once per price scan,
-- class and level: { [group] = { key, ... } } (one list per slot: a small table per listing took 1.3 MB). Measured 2026-12-04: going through all 24,614 gear listings on every
-- search took ~1.8 s over ~27 frames of ~67 ms each and made ~15 MB of garbage. Saved with the character, so a
-- /reload reuses it too (the scan it comes from is saved as well); a new scan or a level up works it out again.
local function usableListings(scan, gear, class, level, step)
  local cd = PW:CharData()
  local u = cd.ahUsable
  if type(u) == "table" and u.groups and u.at == scan.at and u.source == scan.source and u.class == class and u.level == level then
    return u.groups
  end
  local groups = {}
  for key in pairs(scan.gear or {}) do
    step()
    local itemID = tonumber(key:match("^(%d+)"))
    local _, _, _, equipLoc, _, classID, subID = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, itemID)
    local group = GROUP[equipLoc or ""]
    if group and usable(gear, class, group, classID, subID, level) then
      groups[group] = groups[group] or {}
      table.insert(groups[group], key)
    end
  end
  cd.ahUsable = { groups = groups, at = scan.at, source = scan.source, class = class, level = level }
  return groups
end

local running, again = false, false
-- everything the advice depends on, as one string: when it hasn't changed, the last result is reused (2026-12-04:
-- opening the Upgrades tab used to re-score every Auction House item each time, which lagged)
-- bumped when the advice itself changes, so a saved list from older code isn't reused (2026-12-04: after an update
-- the old list was kept, as nothing it depends on had changed)
local ADVICE_V = 9
local function inputsKey(class, level, builds, profs)
  local at, source = PW:PriceAge()
  local parts = { "v" .. ADVICE_V, tostring(class), tostring(level), tostring(at), tostring(source) }
  for slot = 1, 18 do parts[#parts + 1] = call(GetInventoryItemLink, "player", slot) or "-" end
  for _, b in ipairs(builds) do
    parts[#parts + 1] = b.key
    local ks = {}
    for k in pairs(b.w) do ks[#ks + 1] = k end
    table.sort(ks)
    for _, k in ipairs(ks) do parts[#parts + 1] = k .. "=" .. tostring(b.w[k]) end
  end
  local ps = {}
  for name, rank in pairs(profs) do ps[#ps + 1] = name .. "=" .. tostring(rank) end
  table.sort(ps)
  parts[#parts + 1] = table.concat(ps, ",")
  -- vendors and quests (QuestieDB installed, and each quest handed in can change what's on offer)
  parts[#parts + 1] = (PW.World and PW.World.Available() and "w" or "-") .. tostring(PW:CharData().questsDone or 0)
  local src = PW.World.Sources()
  parts[#parts + 1] = (src.ah and "a" or "") .. (src.vendor and "v" or "") .. (src.quest and "q" or "") .. (src.drop and "d" or "")
  return table.concat(parts, "|")
end

-- force: work it out even if nothing changed (retries for items the game hadn't loaded)
function PW:Recompute(force)
  if running then again = true return end
  if PW.stale then force, PW.stale = true, nil end
  local className, class = call(UnitClass, "player")
  local level = call(UnitLevel, "player") or 1
  local money = call(GetMoney) or 0
  local builds = PW:ActiveBuilds()
  local profs = myProfessions()
  local key = inputsKey(class, level, builds, profs)
  local last = PW.result
  -- after a /reload: the list saved last session, if nothing it depends on has changed since (2026-12-04)
  if not last then
    local saved = PW:CharData().upgrades
    -- its items were saved without their icon and link (worked out when read, never stored): give them back the way to
    -- work them out (2026-12-04: after a /reload the Upgrades showed "?" icons)
    if type(saved) == "table" and not saved.revived then
      for _, st in ipairs(saved.sets or {}) do
        for _, row in ipairs(st.rows or {}) do
          for _, u in ipairs(row.ups or {}) do if type(u.d) == "table" and u.key then complete(u.key, u.d) end end
        end
      end
      saved.revived = true
    end
    -- not when it was saved while vendor or quest items were still loading. Items that never loaded get another go
    -- when something changes or with /pw refresh, not on every reload (2026-12-04: that lagged each reload ~15 s)
    local incomplete = type(saved) == "table" and (saved.worldPending or 0) > 0
    if type(saved) == "table" and saved.key == key and not incomplete then PW.result, last = saved, saved end
    -- shown while the new one is worked out (even an incomplete one is better than an empty panel)
    if type(saved) == "table" and saved.class == class and not PW.lastDone then PW.lastDone = saved end
  end
  if last and last.key ~= key then PW.RetryItems() end
  if not force and last and last.key == key and not last.working and not last.failed
      and ((last.pending or 0) == 0 or (last.retries or 0) >= (last.worldPending and 9 or 3)) then
    last.money = money   -- only your gold moved: what's affordable is worked out when it's shown
    PW:Changed()
    return
  end
  running = true
  PW.recomputes = (PW.recomputes or 0) + 1
  local clock = debugprofilestop or function() return GetTime() * 1000 end
  local started = clock()
  local gear = PW:ClassGear(class)
  local res = { key = key, class = class, level = level, money = money, pending = 0, sets = {}, working = true,
    rangedName = gear.rangedName, needBuild = #builds == 0, hasOffhand = gear.shield or gear.holdable }
  PW.result = res
  if #builds == 0 then
    res.working, running = false, false
    PW:Changed()
    return
  end

  local function wearable(d)
    if d.classes and className and not d.classes:find(className, 1, true) then return false end
    if d.needs then return (profs[d.needs[1]] or 0) >= d.needs[2] end
    return true
  end

  -- per part: wall time, frames it was spread over, Lua memory allocated (garbage the game has to collect)
  local phases, mark = {}, nil
  do
    local t0, f0, k0, w0
    mark = function(name)
      local t, f, k = clock(), PW.frames or 0, collectgarbage and collectgarbage("count") or 0
      if phases.current then
        phases[#phases + 1] = { name = phases.current, ms = math.floor(t - t0), frames = f - f0, kb = math.floor(k - k0) }
      end
      phases.current, t0, f0, k0 = name, t, f, k
    end
  end
  local firstSearch = PW.World.IndexReady and not PW.World.IndexReady()
  local reads0 = PW.detailReads or 0
  PW.Background(function()
    local budgetStep = PW.Budget()
    -- items read for the first time (tooltip and stats) make ~19 KB of garbage each (measured 2026-12-04): at most
    -- READS_PER_FRAME of them a frame, so no single frame makes much
    local READS_PER_FRAME = 10
    local readsAt = PW.detailReads or 0
    local function step()
      local now = PW.detailReads or 0
      if now - readsAt >= READS_PER_FRAME then
        readsAt = now
        coroutine.yield()
      end
      budgetStep()
    end
    mark("prices")
    local scan = PW:PriceData(coroutine.yield)
    mark("ah")
    res.scanAt, res.source = scan and scan.at, scan and scan.source
    local worn = {}
    for slot = 1, 18 do
      local link = call(GetInventoryItemLink, "player", slot)
      if link then
        local d = PW.ItemDetails(PW.keyOf(link), link)
        if d then worn[slot] = d elseif d == nil then res.pending = res.pending + 1 end
      end
    end
    -- candidates by advice row (one- and two-handers share the weapons row), filtered cheaply first by slot,
    -- armour/weapon type and level
    local cands = {}
    local function addCand(c)
      local row = (c.group == "twohand" or c.group == "onehand") and "weapons" or c.group
      cands[row] = cands[row] or {}
      table.insert(cands[row], c)
    end
    local want = PW.World.Sources()
    -- items the game hasn't loaded go to the batched loader, as vendor and quest items do (2026-12-04: asking for them
    -- again on each search made the 2nd and 3rd searches of a session take 1.2-1.3 s in ~170 ms frames)
    local listings = (want.ah and scan and scan.gear) and usableListings(scan, gear, class, level, step) or {}
    for group, keys in pairs(listings) do
      for _, key in ipairs(keys) do
        step()
        local price = scan.gear[key]
        local d = price and PW.ItemDetails(key, nil, true)
        if price and d == nil then
          res.pending = res.pending + 1
          res.ahWaiting = (res.ahWaiting or 0) + 1
        elseif d and d.req <= level + SOON and wearable(d) then
          addCand({ key = key, price = price, d = d, group = group })
        end
      end
    end
    coroutine.yield()
    -- gear from vendors and quest rewards (QuestieDB): price 0 here (a quest is free; a vendor's price shows at the
    -- vendor), so a vendor or quest wins over the same item on the Auction House
    -- how many got through each step, for /pw world (2026-12-04: none showed in game)
    local ws = { available = PW.World and PW.World.Available() or false, index = 0, level = 0, usable = 0, source = 0,
      notLoaded = 0, wearable = 0, offered = 0 }
    res.world = ws
    if ws.available then res.worldBest = {} end
    if ws.available and (want.vendor or want.quest or want.drop) then
      local m = PW.World.Me(level)
      ws.race, ws.faction = m.race, m.f
      mark("index")
      local idx = PW.World.Index(step, level)
      ws.index = #idx
      mark("world")
      for _, e in ipairs(idx) do
        step()
        if PW.World.Near(e, level) then
          ws.level = ws.level + 1
          local _, _, _, equipLoc, _, classID, subID = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, e.id)
          local group = GROUP[equipLoc or ""]
          if group and usable(gear, class, group, classID, subID, level) then
            ws.usable = ws.usable + 1
            local src = PW.World.Source(e, m, want)
            step()
            if src then
              ws.source = ws.source + 1
              local key = tostring(e.id)
              local d = PW.ItemDetails(key, nil, true)
              if d == nil then
                res.pending = res.pending + 1
                res.worldPending = (res.worldPending or 0) + 1
                ws.notLoaded = ws.notLoaded + 1
              elseif d == false then
                ws.gaveUp = (ws.gaveUp or 0) + 1
                if PW.itemAnswers[e.id] == false then ws.unknown = (ws.unknown or 0) + 1
                elseif PW.itemAnswers[e.id] == nil then ws.silent = (ws.silent or 0) + 1
                  ws.silentIds = ws.silentIds or {}
                  if #ws.silentIds < 5 then ws.silentIds[#ws.silentIds + 1] = e.id end
                end
              elseif d and d.req <= level + SOON and wearable(d) then
                ws.wearable = ws.wearable + 1
                addCand({ key = key, price = 0, d = d, group = group, src = src })
              end
            end
          end
        end
      end
      coroutine.yield()
    end

    mark("score")
    for _, set in ipairs(builds) do
      local w = set.w
      local wornScore = {}
      for s, d in pairs(worn) do wornScore[s] = score(d.stats, w, s == 18 and "ranged" or ((s == 16) and "weapons" or d.group)) end
      -- the whole gear's score for this build: an upgrade's size is its share of it (2026-12-04, user: "+12 vs +10"
      -- meant nothing at a glance; a share reads the same at any level and for any class). A floor so a fresh
      -- character with almost nothing worn doesn't turn every item into a huge upgrade.
      local total = 0
      for s, v in pairs(wornScore) do if s ~= 4 and s ~= 19 then total = total + math.max(0, v) end end
      local whole = math.max(total, 20)
      local rows = {}
      for _, g in ipairs(PW.ORDER) do
        if g ~= "offhand" or (res.hasOffhand and not isTwoHand(worn[16])) then
          -- what an upgrade replaces: the slot's item (rings/trinkets: the weaker one)
          local cur, curItem, curSlot = 0, nil, nil
          if g == "weapons" then
            curItem, curSlot = worn[16], 16
            cur = wornScore[16] or 0
          else
            local slots, have, best, empty = GROUP_SLOTS[g], 0, nil, nil
            for _, s in ipairs(slots) do
              if worn[s] then
                have = have + 1
                if not best or wornScore[s] < best then best, curItem, curSlot = wornScore[s], worn[s], s end
              elseif not empty then
                empty = s
              end
            end
            cur = (have == #slots) and best or 0
            if have < #slots then curItem, curSlot = nil, empty end
          end
          local ups, seen = {}, {}
          for _, c in ipairs(cands[g] or {}) do
            step()
            local base = cur
            -- a two-hander replaces main hand and off hand together
            if c.group == "twohand" then base = (wornScore[16] or 0) + (isTwoHand(worn[16]) and 0 or (wornScore[17] or 0)) end
            local gain = score(c.d.stats, w, g == "weapons" and c.group or g) - base
            if gain > 0.5 then
              local prev = seen[c.d.name]
              if not prev or c.price < prev.price then
                local u = { key = c.key, d = c.d, price = c.price, gain = math.floor(gain * 10 + 0.5) / 10,
                  pct = math.floor(gain / whole * 1000 + 0.5) / 10, now = c.d.req <= level, src = c.src }
                if prev then for i, x in ipairs(ups) do if x == prev then ups[i] = u end end else ups[#ups + 1] = u end
                seen[c.d.name] = u
              end
            end
          end
          table.sort(ups, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.price < b.price end)
          -- the best five you can use now, and one for later; the best vendor or quest upgrade always gets a place
          -- (2026-12-04: a full AH scan filled every slot's five with Auction House items, hiding quest rewards)
          local keep, later, world = {}, nil, nil
          for _, u in ipairs(ups) do
            if u.now and #keep < 5 then keep[#keep + 1] = u elseif not u.now and not later then later = u end
            if u.src and not world then world = u end
          end
          if world then
            res.worldBest = res.worldBest or {}
            res.worldBest[#res.worldBest + 1] = { set = set.title, group = g, name = world.d.name, gain = world.gain,
              where = PW.World.Short(world.src), req = world.d.req }
            local shown = (world == later)
            for _, k in ipairs(keep) do if k == world then shown = true end end
            if not shown then
              if world.now and #keep >= 5 then keep[5] = world elseif world.now then keep[#keep + 1] = world else later = world end
            end
          end
          if later then keep[#keep + 1] = later end
          rows[#rows + 1] = { group = g, worn = curItem, slot = curSlot, score = cur, ups = keep }
        end
      end
      res.sets[#res.sets + 1] = { key = set.key, title = set.title, rows = rows, build = set.build, total = total, w = w }
      coroutine.yield()
    end
  end, function()
    res.working = false
    running = false
    PW.lastDone = res
    -- kept for the next session; and how long it took, to check the speed in game
    res.revived = nil
    PW:CharData().upgrades = res
    local offered = 0
    for _, st in ipairs(res.sets) do for _, row in ipairs(st.rows) do for _, u in ipairs(row.ups) do if u.src then offered = offered + 1 end end end end
    if res.world then res.world.offered = offered end
    mark(nil)
    phases.current = nil
    PathwayDB.lastRecompute = { at = time(), ms = math.floor(clock() - started), pending = res.pending,
      retries = res.retries, source = res.source, world = res.world }
    local log = PathwayDB.perfLog or {}
    table.insert(log, 1, { at = time(), first = firstSearch, phases = phases, ahWaiting = res.ahWaiting or 0,
      worldWaiting = res.worldPending or 0, reads = (PW.detailReads or 0) - reads0 })
    while #log > 5 do table.remove(log) end
    PathwayDB.perfLog = log
    PW:Changed()
    if again then again = false; PW:Recompute()
    -- items waiting on the item loader don't need a retry every 3 seconds: the loader asks for one when it is done
    -- (2026-12-04: retrying every 3 seconds blanked the panel and lagged slot clicks)
    elseif res.pending > 0 and not loader.running and (res.retries or 0) < 3 then
      local tries = (res.retries or 0) + 1
      C_Timer.After(3, function()
        if PW.result ~= res then return end
        if onScreen() then PW:Recompute(true); PW.result.retries = tries else PW.stale = true end
      end)
    end
  end, function()
    res.working, res.failed, running, again = false, true, false, false
    PW:Changed()
  end)
end

-- gear, level or talents changed: work it out again if the upgrades are on screen (the window or the Character
-- window's Upgrades tab); otherwise the next open notices the change
PW:On("PLAYER_EQUIPMENT_CHANGED", function() if onScreen() then PW:Recompute() end end)
PW:On("PLAYER_LEVEL_UP", function() if onScreen() then PW:Recompute() end end)
PW:On("CHARACTER_POINTS_CHANGED", function() if onScreen() then PW:Recompute() end end)
PW:On("QUEST_TURNED_IN", function()
  local cd = PW:CharData()
  cd.questsDone = (cd.questsDone or 0) + 1
  if onScreen() then PW:Recompute() end
end)
