-- Gear scoring (spec/SPEC-pw-gear.md): for the character you're playing, each slot's worn item against every priced
-- Auction House version it can wear, scored with each of its chosen builds (Builds.lua). Stats come from the game
-- (GetItemStats plus the tooltip's Equip: lines, which carry spell power, healing, attack power, hit, crit, mp5 and
-- defense on classic-style items). Runs in the background.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local SOON = 5   -- also show items you can wear within this many levels
-- a quest more than this many levels above you is for later, even if you can pick it up (2026-12-09: Bloodband Bracers,
-- a level 47 quest, showed as "now" at level 37; Forever Leveling BiS hides quests over 3 levels above you)
local QUEST_ABOVE = 3
PW.QUEST_ABOVE = QUEST_ABOVE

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
  trinket = "Trinket", weapons = "Weapon", offhand = "Off hand", ranged = "Ranged",
  ring1 = "Ring 1", ring2 = "Ring 2", trinket1 = "Trinket 1", trinket2 = "Trinket 2" }
-- the advice rows: one per slot group, but rings and trinkets one per slot (user 2026-12-09: with a trinket slot
-- empty, a single Trinket row compared against the weaker of your two hid a big upgrade). Each: its key, the item
-- group it takes and, for those two, its own slot
local ROWS = {}
PW.ROW_ORDER = {}
for _, g in ipairs(PW.ORDER) do
  local slots = GROUP_SLOTS[g]
  if slots and #slots == 2 then
    for i = 1, 2 do ROWS[#ROWS + 1] = { key = g .. i, g = g, slot = slots[i] } end
  else
    ROWS[#ROWS + 1] = { key = g, g = g }
  end
end
for i, r in ipairs(ROWS) do PW.ROW_ORDER[i] = r.key end
-- a ring or trinket pair (user 2026-12-11: both slots offered the same item; bought and worn in one, the other kept
-- offering a second copy): neither offers what the other slot already has, and an item both would show as a pick (the
-- top one, the top one you can use now, the top one you can use and afford, each source's best) goes to the slot it
-- gains more in (the weaker one), the other showing its next best. a, b: { ups (best first), curItem }
-- the best from each source, for the all-slots table (user 2026-12-09: one column per source): the best you can use
-- now, else the best for later
local function bestBySource(ups)
  local out = {}
  for _, u in ipairs(ups) do
    local k = u.src and u.src.kind or "ah"
    local b = out[k]
    if not b or (u.now and not b.now) then out[k] = u end
  end
  return out
end
local function pickKeys(ups, money)
  local out, now, afford = {}, nil, nil
  for _, u in ipairs(ups) do
    if u.now and not now then now = u end
    if u.now and u.price <= money and not afford then afford = u end
  end
  if ups[1] then out[ups[1].d.name] = true end
  if now then out[now.d.name] = true end
  if afford then out[afford.d.name] = true end
  for _, u in pairs(bestBySource(ups)) do out[u.d.name] = true end
  return out
end
local function splitPair(a, b, money)
  local function drop(p, name)
    local keep = {}
    for _, u in ipairs(p.ups) do if u.d.name ~= name then keep[#keep + 1] = u end end
    p.ups = keep
  end
  if b.curItem and b.curItem.name then drop(a, b.curItem.name) end
  if a.curItem and a.curItem.name then drop(b, a.curItem.name) end
  -- until no pick is shared (each pass drops one item, so it ends)
  while true do
    local ka, kb = pickKeys(a.ups, money), pickKeys(b.ups, money)
    local clash
    for name in pairs(ka) do if kb[name] then clash = name break end end
    if not clash then return end
    -- the slot it gains less in lets it go (a tie: the second slot)
    local function gainIn(p) for _, u in ipairs(p.ups) do if u.d.name == clash then return u.gain end end return 0 end
    if gainIn(a) >= gainIn(b) then drop(b, clash) else drop(a, clash) end
  end
end
PW.SplitPair = splitPair   -- (for tests)
local NO_ARMOR_TYPE = { neck = true, ring = true, trinket = true, back = true }
local SOURCE_LIST = 14  -- per source in a slot's lists (the all-slots table's one-slot view): this many now, one later
local RELIC = { PALADIN = 7, DRUID = 8, SHAMAN = 9 }   -- libram, idol, totem (armour subclasses)

local STANDING = { Hated = 1, Hostile = 2, Unfriendly = 3, Neutral = 4, Friendly = 5, Honored = 6, Revered = 7, Exalted = 8 }
-- specialisations by their name in a tooltip: the spell a player has once they've chosen it
PW.SPEC_SPELL = { ["Dragonscale Leatherworking"] = 10656, ["Elemental Leatherworking"] = 10658,
  ["Tribal Leatherworking"] = 10660, Armorsmith = 9788, Weaponsmith = 9787, ["Master Swordsmith"] = 17039,
  ["Master Hammersmith"] = 17040, ["Master Axesmith"] = 17041, ["Gnomish Engineer"] = 20219, ["Goblin Engineer"] = 20222 }

-- your PvP rank, 0 none .. 14 (UnitPVPRank: 0, or 5 for the first rank)
local function pvpRank()
  local r = call(UnitPVPRank, "player")
  return (type(r) == "number" and r >= 5) and (r - 4) or 0
end
-- a reputation you're short of (faction you haven't met: Neutral at best; unknown is not "none needed")
local function repShort(fac, need, id)
  return need and (PW.Standing and PW.Standing(fac, id) or 4) < need
end
-- does the player meet everything the item needs besides level, class and profession skill (user 2026-12-13, after
-- Illiyana Moonblaze's Protector's Band, Silverwing Sentinels Honored, was offered with no warning)? Two layers, the
-- stricter wins: the bundled sweep of Wowhead Forever's tooltips (PW.GEAR_REQ, tools/fetch_gear_reqs.py; ForeverDB's
-- item data leaves some out) and ForeverDB's own (F.GEAR_REP), then the game's tooltip as read in ItemDetails (d).
-- A "Requires" line Pathway doesn't understand blocks the item. Returns ok, reason.
function PW.MeetsReqs(d, key)
  local id = key and tonumber(tostring(key):match("^(%d+)"))
  local b = id and PW.GEAR_REQ and PW.GEAR_REQ[id]
  local f = id and PW.FDB and PW.FDB.GEAR_REP and PW.FDB.GEAR_REP[id]
  if b and b.rep and repShort(b.rep[3], b.rep[2], b.rep[1]) then return false, b.rep[3] .. " " .. b.rep[4] end
  if f and not (b and b.repside) and repShort(f[3], f[2], f[1]) then return false, tostring(f[3]) .. " " .. tostring(f[4]) end
  -- (ForeverDB, 2026-12-13) one side only, and a reputation that differs by side
  if b and (b.side or b.repside) then
    local fac = call(UnitFactionGroup, "player")
    local me = fac == "Alliance" and "A" or (fac == "Horde" and "H") or nil
    if b.side and me and b.side ~= me then return false, (b.side == "A" and "Alliance" or "Horde") .. " only" end
    local r = b.repside and me and b.repside[me]
    if r and repShort(r[3], r[2], r[1]) then return false, tostring(r[3]) .. " " .. tostring(r[4]) end
  end
  if d and d.rep and repShort(d.rep[1], d.rep[2]) then return false, d.rep[1] end
  local rank = math.max(b and b.rank or 0, d and d.rank or 0)
  if rank > 0 and pvpRank() < rank then return false, "PvP rank " .. rank end
  local spec = (d and d.spec) or (b and b.spec)
  if spec and not call(IsPlayerSpell, spec) then return false, "specialisation" end
  local races = (d and d.races) or (b and b.races)
  if races then
    local race = call(UnitRace, "player")
    if race and not races:find(race, 1, true) then return false, "race" end
  end
  if b and b.classes then
    local className = call(UnitClass, "player")
    if className and not b.classes:find(className, 1, true) then return false, "class" end
  end
  if (d and d.other) or (b and b.other) then return false, "other" end
  return true
end

-- your standing with every faction some gear needs, and your PvP rank: part of the saved list's key, so reaching a
-- standing offers what it opens (and the list is worked out again)
local reqFactions
function PW.ReqsSignature()
  if not reqFactions then
    reqFactions = {}
    local seen = {}
    for _, r in pairs(PW.GEAR_REQ or {}) do
      if r.rep and not seen[r.rep[3]] then seen[r.rep[3]] = true; reqFactions[#reqFactions + 1] = { r.rep[3], r.rep[1] } end
      for _, x in pairs(r.repside or {}) do
        if x[3] and not seen[x[3]] then seen[x[3]] = true; reqFactions[#reqFactions + 1] = { x[3], x[1] } end
      end
    end
    for _, r in pairs(PW.FDB and PW.FDB.GEAR_REP or {}) do
      if r[3] and not seen[r[3]] then seen[r[3]] = true; reqFactions[#reqFactions + 1] = { r[3], r[1] } end
    end
    table.sort(reqFactions, function(a, b) return a[1] < b[1] end)
  end
  local out = { tostring(pvpRank()) }
  for _, f in ipairs(reqFactions) do out[#out + 1] = tostring(PW.Standing and PW.Standing(f[1], f[2]) or "-") end
  return table.concat(out, "")
end

-- a weapon your class can use but you haven't trained (user 2026-12-19: a friend was offered one he couldn't equip; he
-- liked seeing it, so it's shown with a warning). Each weapon type is a spell a weapon master teaches (Classic's spell
-- ids). Only said when you know at least one of them, so a client where these ids differ never warns about everything.
local WEAPON_SKILL = { [0] = { 196, "One-Handed Axes" }, [1] = { 197, "Two-Handed Axes" }, [2] = { 264, "Bows" },
  [3] = { 266, "Guns" }, [4] = { 198, "One-Handed Maces" }, [5] = { 199, "Two-Handed Maces" }, [6] = { 200, "Polearms" },
  [7] = { 201, "One-Handed Swords" }, [8] = { 202, "Two-Handed Swords" }, [10] = { 227, "Staves" },
  [13] = { 15590, "Fist Weapons" }, [15] = { 1180, "Daggers" }, [16] = { 2567, "Thrown" }, [18] = { 5011, "Crossbows" },
  [19] = { 5009, "Wands" } }
PW.WEAPON_SKILL = WEAPON_SKILL
function PW.WeaponSkillMissing(classID, subID)
  local w = classID == 2 and WEAPON_SKILL[subID]
  if not w or type(IsPlayerSpell) ~= "function" then return nil end
  if call(IsPlayerSpell, w[1]) then return nil end
  for _, o in pairs(WEAPON_SKILL) do
    if call(IsPlayerSpell, o[1]) then return w[2] end   -- the check works here, and this one isn't known
  end
  return nil
end
-- the warning line, the same everywhere an item's tooltip shows Pathway's lines
function PW.WeaponSkillLine(classID, subID)
  local skill = PW.WeaponSkillMissing(classID, subID)
  return skill and ("|cffff4040You haven't learned " .. skill .. ": a weapon master trains it.|r") or nil
end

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
  -- one school's spell damage as a stat (2026-12-13: Forever returns these from GetItemStats, ~720 items in Char
  -- Ledger; the Equip: line was the only way in before)
  ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = "sp_arcane", ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = "sp_fire",
  ITEM_MOD_FROST_DAMAGE_DONE_SHORT = "sp_frost", ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = "sp_shadow",
  ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = "sp_nature", ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = "sp_holy",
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
  -- (percentages may have a decimal: Forever writes "Improves your chance to hit by 1.0%." (2026-12-13: read as no hit))
  { "chance to hit with spells by (%d+%.?%d*)%%", "hit" }, { "critical strike with spells by (%d+%.?%d*)%%", "crit" },
  { "%+(%d+) [Rr]anged [Aa]ttack [Pp]ower", "rap" }, { "[Ii]ncreases ranged attack power by (%d+)", "rap" },
  { "%+(%d+) [Aa]ttack [Pp]ower", "ap" }, { "[Ii]ncreases attack power by (%d+)", "ap" },
  { "critical strike by (%d+%.?%d*)%%", "crit" }, { "chance to hit by (%d+%.?%d*)%%", "hit" },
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
local ITEM_CACHE_V = 4   -- 4: hit/crit with a decimal, school damage stats (2026-12-13); 2: spell damage for one school (2026-12-04); 3: reputation, PvP rank, races, other
-- "Requires" lines (2026-12-13, Protector's Band offered without its Silverwing Sentinels Honored)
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
local SAVED_FIELDS = { "name", "q", "req", "stats", "classes", "needs", "rep", "rank", "races", "spec", "other" }
-- classID and subID too (2026-12-05: without them a saved item failed the can-you-use-it check, so a staff in your
-- bags seen on the Auction House in an earlier session never counted as yours, and the same staff was offered to buy)
local LAZY_FIELDS = { link = true, icon = true, group = true, classID = true, subID = true }
local LAZY = { __index = function(t, f)
  if not LAZY_FIELDS[f] then return nil end
  local key = rawget(t, "_k")
  if not key then return nil end
  local _, _, _, equipLoc, icon, classID, subID = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, tonumber(key:match("^(%d+)")))
  rawset(t, "link", PW.linkOf(key)); rawset(t, "icon", icon); rawset(t, "group", GROUP[equipLoc or ""])
  rawset(t, "classID", classID); rawset(t, "subID", subID)
  rawset(t, "_k", nil)
  return rawget(t, f)
end }
local revivedThisSession   -- (the saved upgrade list given its icons and links back this session)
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
-- the saved upgrade lists, smaller (2026-12-09: 233 KB for one character). Each item there is saved without what's
-- worked out again when read (link, icon, slot group, type: the item's key brings them back), and each slot's best per
-- source (bySource) isn't saved at all: it's the first of that source's list, put back on load. At logout only: the
-- lists in use this session keep everything.
local LAZY_LIST = { "link", "icon", "group", "classID", "subID" }
PW:On("PLAYER_LOGOUT", function()
  local cd = PW.CharData and PW:CharData()
  local up = cd and cd.upgrades
  if type(up) ~= "table" or type(up.sets) ~= "table" then return end
  local function copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
  local done = {}   -- (one item in several lists: slimmed once)
  local function slim(u)
    if type(u) ~= "table" or type(u.d) ~= "table" or not u.key then return u end
    if done[u] then return done[u] end
    local c, d = copy(u), copy(u.d)
    for _, f in ipairs(LAZY_LIST) do d[f] = nil end
    d._k = nil
    c.d = d
    done[u] = c
    return c
  end
  local out = copy(up)
  out.sets = {}
  for i, st in ipairs(up.sets) do
    local s2 = copy(st)
    s2.rows = {}
    for j, row in ipairs(st.rows or {}) do
      local r2 = copy(row)
      r2.ups = {}
      for k, u in ipairs(row.ups or {}) do r2.ups[k] = slim(u) end
      if row.sourceLists then
        r2.sourceLists = {}
        for k, l in pairs(row.sourceLists) do
          local l2 = {}
          for n, u in ipairs(l) do l2[n] = slim(u) end
          r2.sourceLists[k] = l2
        end
        r2.bySource = nil
      end
      s2.rows[j] = r2
    end
    out.sets[i] = s2
  end
  cd.upgrades = out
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
PW.UpgradesOnScreen = onScreen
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
  local classes, needs, rep, rank, races, spec, other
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
        stats.armor = tonumber(t:match("^(%d+)"))   -- scored outside raids (PW.BuildFor), shown when trying items on
      elseif t:find("^Classes:") then
        classes = t:sub(9)
      elseif t:find("^Races:") then
        races = t:sub(8)
      elseif t:find("^Requires ") then
        -- every requirement line the game shows (user 2026-12-13: "holistically"): a profession, a reputation, a PvP
        -- rank, a specialisation; a line not understood is kept in other and the item is not offered
        local req = t:sub(10)
        local prof, n = req:match("^(.+) %((%d+)%)$")
        local fac, st = req:match("^(.+) %- (%a+)$")
        if req:find("^Level %d+$") then
          -- (the level comes from GetItemInfo)
        elseif fac and STANDING[st] then
          if not rep or STANDING[st] > rep[2] then rep = { fac, STANDING[st] } end
        elseif req:match("%(Rank (%d+)%)$") then
          rank = math.max(rank or 0, tonumber(req:match("%(Rank (%d+)%)$")))
        elseif prof and not prof:find(" / ", 1, true) then
          needs = { prof, tonumber(n) }
        elseif PW.SPEC_SPELL and PW.SPEC_SPELL[req] then
          spec = PW.SPEC_SPELL[req]
        else
          other = other or {}
          other[#other + 1] = req
        end
      end
    end
  end
  PW.detailReads = (PW.detailReads or 0) + 1
  c = { name = (type(title) == "string" and title ~= "" and title) or name, q = quality, req = req or 0,
    group = GROUP[equipLoc or ""], classID = classID, subID = subID, icon = icon, stats = stats, classes = classes,
    needs = needs, rep = rep, rank = rank, races = races, spec = spec, other = other, link = link }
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

-- an item with no stats of its own besides armour: a random-bonus item ("<Random enchantment>"), whose stats come
-- with the bonus it rolls
local function bare(d)
  for k, v in pairs(d.stats or {}) do if k ~= "armor" and v ~= 0 then return false end end
  return true
end
-- A random-bonus drop or quest reward (2026-12-09, user: Revelosh's Gloves were never offered: the plain item has no
-- stats). No source lists which bonuses an item can roll, but your own Auction House scan shows the ones it does roll:
-- each listing is the item with its bonus. Scored for a build as the average of the bonuses seen that suit it (within
-- SUITS of the best one), so a drop that only rolls a good bonus now and then doesn't rank as if it always did.
local SUITS = 0.75
local function randomScore(c, w, g, scoreOf)
  local list = {}
  for _, v in ipairs(c.variants) do list[#list + 1] = { d = v, s = scoreOf(v.stats, w, g) } end
  table.sort(list, function(a, b) return a.s > b.s end)
  local best = list[1] and list[1].s or 0
  if best <= 0 then return 0, nil end
  local sum, names = 0, {}
  for _, e in ipairs(list) do
    if e.s >= best * SUITS then sum = sum + e.s; names[#names + 1] = e.d.name end
  end
  -- (names only: this is saved with the list)
  return sum / #names, { suit = #names, seen = #list, names = names }
end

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

-- What you own, and the best of it for a build: one place for the Upgrades list and for item tooltips (user 2026-12-22:
-- a hunter's tooltip measured boots against the pair worn at level 24, three levels and a new pair ago).
-- can you wear it: class line, profession line, reputation and rank
local function wearableBy(d, key, className, profs)
  if d.classes and className and not d.classes:find(className, 1, true) then return false end
  if d.needs and (profs[d.needs[1]] or 0) < d.needs[2] then return false end
  return PW.MeetsReqs(d, key or rawget(d, "_k") or (d.link and PW.keyOf(d.link)))
end
-- everything you own that you could wear now: worn, in your bags, in your bank (as last seen). Each set is compared
-- with the best of these for it, not with what you happen to wear (2026-12-05, user: wearing the AoE legs, the
-- Dungeon set was offered legs worse than the Dungeon pair in the bags). Also how many the game hasn't loaded yet.
local function ownedNow(gear, class, level, className, profs)
  local owned, waiting = {}, 0
  for slot = 1, 18 do
    local link = call(GetInventoryItemLink, "player", slot)
    if link then
      local d = PW.ItemDetails(PW.keyOf(link), link)
      if d == nil then waiting = waiting + 1
      elseif d and d.group then owned[#owned + 1] = { d = d, where = "worn", slot = slot } end
    end
  end
  for _, o in ipairs(PW.OwnedGear and PW.OwnedGear() or {}) do
    local d = PW.ItemDetails(PW.keyOf(o.link), o.link)
    if d == nil then waiting = waiting + 1
    elseif d and d.group and d.req <= level and wearableBy(d, nil, className, profs) and usable(gear, class, d.group, d.classID, d.subID, level) then
      owned[#owned + 1] = { d = d, where = o.where }
    end
  end
  return owned, waiting
end
-- the best of it for one build's weights: top(group, i), the weapon setup, and the whole gear's score
local function ownedBest(owned, w, hasOffhand)
  -- best first, per row ("onehand" and "twohand" kept apart for the weapons row)
  local mine, B = {}, {}
  for _, o in ipairs(owned) do
    local g = o.d.group
    mine[g] = mine[g] or {}
    table.insert(mine[g], { score = score(o.d.stats, w, g), o = o })
  end
  for _, l in pairs(mine) do table.sort(l, function(a, b) return a.score > b.score end) end
  function B.top(g, i) local l = mine[g]; return l and l[i or 1] end
  -- weapons: the better of your best two-hander and your best one-hander (with your best off hand, if you use one)
  B.oh = hasOffhand and B.top("offhand") or nil
  B.best1, B.best2 = B.top("onehand"), B.top("twohand")
  local setup1 = (B.best1 and B.best1.score or 0) + (B.oh and B.oh.score or 0)
  B.twoHand = B.best2 and B.best2.score > setup1
  B.setup = B.twoHand and B.best2.score or setup1
  -- the whole gear's score for this build: an upgrade's size is its share of it (2026-12-04, user: "+12 vs +10"
  -- meant nothing at a glance; a share reads the same at any level and for any class)
  B.total = math.max(0, B.setup)
  for g, l in pairs(mine) do
    if g ~= "onehand" and g ~= "twohand" and g ~= "offhand" then
      local n = (g == "ring" or g == "trinket") and 2 or 1
      for i = 1, math.min(n, #l) do B.total = B.total + math.max(0, l[i].score) end
    end
  end
  return B
end
-- a pair's best two and their slots: each stays in the slot it's worn in; the other takes the free one
local function pairSlots(B, g)
  local slots = GROUP_SLOTS[g]
  local a, b = B.top(g, 1), B.top(g, 2)
  local function wornSlotOf(x) return x and x.o.where == "worn" and x.o.slot or nil end
  local sa, sb = wornSlotOf(a), wornSlotOf(b)
  if not sa then sa = (sb == slots[1]) and slots[2] or slots[1] end
  if b and (not sb or sb == sa) then sb = (sa == slots[1]) and slots[2] or slots[1] end
  return a, sa, b, sb
end
-- what an upgrade in a row replaces, your best for it (rings/trinkets: what your best two put in this slot; an empty
-- one has nothing to beat): its score, the item, the slot, where it is
local function rowNow(rd, B)
  local g = rd.g
  if g == "weapons" then
    local b = B.twoHand and B.best2 or B.best1
    return B.setup, b and b.o.d, 16, b and b.o.where
  elseif rd.slot then
    local a, sa, b, sb = pairSlots(B, g)
    local here = (a and sa == rd.slot and a) or (b and sb == rd.slot and b) or nil
    return here and here.score or 0, here and here.o.d, rd.slot, here and here.o.where
  end
  local a = B.top(g, 1)
  return a and a.score or 0, a and a.o.d, GROUP_SLOTS[g][1], a and a.o.where
end
-- the gear you have now, as one string: a list worked out with other gear (or at another level) is out of date.
-- By item, not by link: a link carries your level. Kept until your gear, bags, bank or level change.
local gearSig
local function gearNow()
  if gearSig then return gearSig end
  local parts = { tostring(call(UnitLevel, "player") or 1) }
  for slot = 1, 18 do
    local link = call(GetInventoryItemLink, "player", slot)
    parts[#parts + 1] = link and PW.keyOf(link) or "-"
  end
  local own = {}
  for _, o in ipairs(PW.OwnedGear and PW.OwnedGear() or {}) do own[#own + 1] = o.where .. tostring(PW.keyOf(o.link)) end
  table.sort(own)
  gearSig = table.concat(parts, "|") .. "|" .. table.concat(own, ",")
  return gearSig
end
local liveSets = {}   -- [set] = the set as your gear is now (see setNow)
local function gearMoved() gearSig = nil; liveSets = {} end
for _, ev in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "UPDATE_FACTION", "SKILL_LINES_CHANGED" }) do
  PW:On(ev, gearMoved)
end

local running, again = false, false
-- everything the advice depends on, as one string: when it hasn't changed, the last result is reused (2026-12-04:
-- opening the Upgrades tab used to re-score every Auction House item each time, which lagged)
-- bumped when the advice itself changes, so a saved list from older code isn't reused (2026-12-04: after an update
-- the old list was kept, as nothing it depends on had changed)
local ADVICE_V = 22   -- 22: ForeverDB's published weights, item requirements and quest limits (2026-12-14); 21: each set keeps its off hand's score (oh) for item tooltips (2026-12-13); 20: ForeverDB stat weights for every spec it rates (2026-12-13); 19: hit/crit "1.0%" lines and school damage stats read (2026-12-13); 18: item requirements (reputation, PvP rank, races; 2026-12-13: the old list still offered Silverwing bracers after a reload); 17: rings and trinkets one row per slot; 16: lists up to 14 + 1 (one per row of the table); 15: each source's list per row (sourceLists, the expanded view's one-slot view; user 2026-12-09 saw one per source from the saved older list); 14: each row's best per source; 10: each set compared with the best gear you own for it; 11: and that gear per slot (bestOwned); 12: saved items keep their type; 13: random-bonus drops, quests far above you for later, caster crit and mp5
local function inputsKey(class, level, builds, profs)
  local at, source = PW:PriceAge()
  local parts = { "v" .. ADVICE_V, tostring(class), tostring(level), tostring(at), tostring(source) }
  for slot = 1, 18 do parts[#parts + 1] = call(GetInventoryItemLink, "player", slot) or "-" end
  parts[#parts + 1] = PW.OwnedSignature and PW.OwnedSignature() or ""   -- gear in your bags and bank
  parts[#parts + 1] = PW.ReqsSignature and PW.ReqsSignature() or ""   -- standings and PvP rank that gate gear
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
  parts[#parts + 1] = (PW.World and PW.World.Available() and "w" or "-") .. (PW.World.HasVendors() and "f" or "") .. (PW.World.HasDrops() and "b" or "") .. (PW.World.HasQuests() and "r" or "") .. (PW.World.HasMobs() and "m" or "")
    .. tostring(PW:CharData().questsDone or 0)
  local src = PW.World.Sources()
  parts[#parts + 1] = (src.ah and "a" or "") .. (src.vendor and "v" or "") .. (src.quest and "q" or "") .. (src.drop and "d" or "")
  return table.concat(parts, "|")
end

-- force: work it out even if nothing changed (retries for items the game hadn't loaded)
function PW:Recompute(force)
  if not PW.UpgradesOn() then return end   -- (Upgrades turned off: no gear search)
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
    -- Once per session, not once ever (user 2026-12-07: "?" icons again, nothing on hover): the "done" mark was saved
    -- with the list, so after the next reload it was skipped. Every saved item table (upgrades, what you wear, your best
    -- owned) that still has its key gets the way back.
    if type(saved) == "table" and revivedThisSession ~= saved then
      local function revive(d, key)
        if type(d) ~= "table" then return end
        key = key or rawget(d, "_k")
        if key then complete(key, d) end
      end
      for _, st in ipairs(saved.sets or {}) do
        for _, row in ipairs(st.rows or {}) do
          for _, u in ipairs(row.ups or {}) do revive(u.d, u.key) end
          for _, u in pairs(row.bySource or {}) do revive(u.d, u.key) end
          for _, l in pairs(row.sourceLists or {}) do for _, u in ipairs(l) do revive(u.d, u.key) end end
          -- each source's best: the first of its list (not saved)
          if not row.bySource and row.sourceLists then
            row.bySource = {}
            for k, l in pairs(row.sourceLists) do row.bySource[k] = l[1] end
          end
          revive(row.worn)
        end
        for _, b in pairs(st.bestOwned or {}) do if type(b) == "table" then revive(b.d) end end
      end
      saved.revived = nil
      revivedThisSession = saved
    end
    -- not when it was saved while vendor or quest items were still loading. Items that never loaded get another go
    -- when something changes or with /pw refresh, not on every reload (2026-12-04: that lagged each reload ~15 s)
    local incomplete = type(saved) == "table" and (saved.worldPending or 0) > 0
    if type(saved) == "table" and saved.key == key and not incomplete then
      PW.result, last = saved, saved
      PW.settledAt = saved.priceAt   -- (a finished list from before the reload: nothing to wait for)
    end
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
    priceAt = PW:PriceAge(), startedAt = GetTime and GetTime() or 0,
    rangedName = gear.rangedName, needBuild = #builds == 0, hasOffhand = gear.shield or gear.holdable }
  PW.result = res
  -- (the grey "working out upgrades" cover gives up after a minute and a half: a repaint then, if nothing else came)
  if C_Timer and C_Timer.After then C_Timer.After(91, function() if PW.result == res then PW:Changed() end end) end
  if #builds == 0 then
    res.working, running = false, false
    PW:Changed()
    return
  end

  local function wearable(d, key) return wearableBy(d, key, className, profs) end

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
    res.gearSig = gearNow()   -- (the gear this list is for: item tooltips check it)
    local owned, waiting = ownedNow(gear, class, level, className, profs)
    res.pending = res.pending + waiting
    -- candidates by advice row (one- and two-handers share the weapons row), filtered cheaply first by slot,
    -- armour/weapon type and level
    local cands = {}
    local function addCand(c)
      local row = (c.group == "twohand" or c.group == "onehand") and "weapons" or c.group
      cands[row] = cands[row] or {}
      table.insert(cands[row], c)
    end
    local want = PW.World.Sources()
    -- each item's random-bonus versions seen in the scan: "9390" -> { "9390:12745", ... }
    local bonusKeys = {}
    if scan and scan.gear and (want.drop or want.quest) then
      for key in pairs(scan.gear) do
        step()
        local id = key:match("^(%d+):")
        if id then bonusKeys[id] = bonusKeys[id] or {}; table.insert(bonusKeys[id], key) end
      end
    end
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
    -- gear from vendors (ForeverDB, bundled: at its price) and quest rewards (QuestieDB: free, so a quest wins over the
    -- same item on the Auction House)
    -- how many got through each step, for /pw world (2026-12-04: none showed in game)
    local ws = { available = PW.World and PW.World.Available() or false, index = 0, level = 0, usable = 0, source = 0,
      notLoaded = 0, wearable = 0, offered = 0 }
    res.world = ws
    -- vendors, quest rewards and boss drops are bundled (ForeverDB): looked through with or without QuestieDB
    local vendorsToo = (want.vendor and PW.World.HasVendors()) or (want.drop and (PW.World.HasDrops() or PW.World.HasMobs()))
      or (want.quest and PW.World.HasQuests())
    if ws.available or vendorsToo then res.worldBest = {} end
    if (ws.available and (want.vendor or want.quest or want.drop)) or vendorsToo then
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
                local c = { key = key, price = src.price or 0, d = d, group = group, src = src }
                -- a random-bonus item: scored by the bonuses seen on the Auction House; none seen, not offered
                if bare(d) and bonusKeys[key] then
                  c.variants = {}
                  for _, k in ipairs(bonusKeys[key]) do
                    local v = PW.ItemDetails(k, nil, true)
                    if v and not bare(v) then c.variants[#c.variants + 1] = v end
                  end
                  if #c.variants == 0 then c.variants = nil end
                end
                -- a rare's drop out in the world (ForeverDB lists every drop seen, world drops too, 2026-12-10: Thuros
                -- Lightfingers "drops" Commoner's Sword): only its own loot, green or better with fixed stats; the white
                -- and the random-bonus ones ("of the Bear") are world drops any mob can drop
                local worldDrop = src.kind == "drop" and src.fdb and not src.dungeon and ((d.q or 0) < 2 or bare(d))
                if not worldDrop and (c.variants or not bare(d)) then addCand(c) end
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
      local B = ownedBest(owned, w, res.hasOffhand)
      local top, oh, best1, best2, twoHandSetup, total = B.top, B.oh, B.best1, B.best2, B.twoHand, B.total
      -- (a floor, so a fresh character with almost nothing owned doesn't turn every item into a huge upgrade)
      local whole = math.max(total, 20)
      -- the best gear you own for this build, slot by slot: what the Upgrades tab dresses you in (user 2026-12-05:
      -- wearing a fishing pole, the tab should show your best weapon from the bags instead). { d, where } or
      -- { empty = true } (an off hand your best two-hander leaves empty)
      local bestOwned = {}
      for _, g in ipairs(PW.ORDER) do
        local slots = GROUP_SLOTS[g]
        if g == "weapons" then
          local b = twoHandSetup and best2 or best1
          if b then bestOwned[16] = { d = b.o.d, where = b.o.where } end
          if twoHandSetup then bestOwned[17] = { empty = true } end
        elseif g == "offhand" then
          if oh and not twoHandSetup then bestOwned[17] = { d = oh.o.d, where = oh.o.where } end
        elseif #slots == 2 then
          local a, sa, b, sb = pairSlots(B, g)
          if a then bestOwned[sa] = { d = a.o.d, where = a.o.where } end
          if b then bestOwned[sb] = { d = b.o.d, where = b.o.where } end
        else
          local a = top(g, 1)
          if a then bestOwned[slots[1]] = { d = a.o.d, where = a.o.where } end
        end
      end
      local rows = {}
      -- a row's lists from its upgrades (best first): five to show now and one for later, the best from each source,
      -- and each source's list (the all-slots table)
      local function finish(p)
        local rd, ups, curItem, curWhere, curSlot, cur = p.rd, p.ups, p.curItem, p.curWhere, p.curSlot, p.cur
        -- the best five you can use now, and one for later; the best vendor or quest upgrade always gets a place
        -- (2026-12-04: a full AH scan filled every slot's five with Auction House items, hiding quest rewards)
        local keep, later, world = {}, nil, nil
        for _, u in ipairs(ups) do
          if u.now and #keep < 5 then keep[#keep + 1] = u elseif not u.now and not later then later = u end
          if u.src and not world then world = u end
        end
        if world then
          res.worldBest = res.worldBest or {}
          res.worldBest[#res.worldBest + 1] = { set = set.title, group = rd.key, name = world.d.name, gain = world.gain,
            where = PW.World.Short(world.src), req = world.d.req }
          local shown = (world == later)
          for _, k in ipairs(keep) do if k == world then shown = true end end
          if not shown then
            if world.now and #keep >= 5 then keep[5] = world elseif world.now then keep[#keep + 1] = world else later = world end
          end
        end
        if later then keep[#keep + 1] = later end
        local bySource = bestBySource(ups)
        -- and each source's list, for the table's one-slot view (user 2026-12-09: "various options for each
        -- section"): its best SOURCE_LIST you can use now (best first), then its best for later
        local sourceLists = {}
        for _, u in ipairs(ups) do
          local k = u.src and u.src.kind or "ah"
          local l = sourceLists[k] or { n = 0 }
          sourceLists[k] = l
          if u.now and l.n < SOURCE_LIST then l[#l + 1] = u; l.n = l.n + 1
          elseif not u.now and not l.later then l.later = u end
        end
        for _, l in pairs(sourceLists) do
          if l.later then l[#l + 1] = l.later end
          l.n, l.later = nil, nil
        end
        rows[#rows + 1] = { group = rd.key, worn = curItem, where = curWhere, slot = curSlot, score = cur, ups = keep,
          bySource = bySource, sourceLists = sourceLists }
      end
      local pairWait = {}
      for _, rd in ipairs(ROWS) do
        local g = rd.g
        if g ~= "offhand" or (res.hasOffhand and not twoHandSetup) then
          local cur, curItem, curSlot, curWhere = rowNow(rd, B)
          local ups, seen = {}, {}
          for _, c in ipairs(cands[g] or {}) do
            step()
            -- weapons: a one-hander goes with your best off hand, a two-hander alone, against your best setup
            local sg = g == "weapons" and c.group or g
            local mineScore, rnd
            if c.variants then mineScore, rnd = randomScore(c, w, sg, score) else mineScore = score(c.d.stats, w, sg) end
            if g == "weapons" and c.group ~= "twohand" then mineScore = mineScore + (oh and oh.score or 0) end
            local gain = mineScore - cur
            if gain > 0.5 then
              local prev = seen[c.d.name]
              if not prev or c.price < prev.price then
                local u = { key = c.key, d = c.d, price = c.price, gain = math.floor(gain * 10 + 0.5) / 10, random = rnd,
                  pct = math.floor(gain / whole * 1000 + 0.5) / 10, src = c.src,
                  -- the gain over the item it replaces alone, as other addons count it (user's friend 2026-12-07:
                  -- "why 6% and not 25%"): shown beside our share of the whole gear
                  over = cur > 0.5 and math.floor(gain / cur * 100 + 0.5) or nil,
                  -- a quest you can't pick up yet is for later too, like gear you can't wear yet (user 2026-12-06)
                  -- and so is one well above your level (QUEST_ABOVE)
                  now = c.d.req <= level and not (c.src and c.src.kind == "quest"
                    and ((c.src.req or 0) > level or (c.src.level or 0) > level + QUEST_ABOVE)) }
                if prev then for i, x in ipairs(ups) do if x == prev then ups[i] = u end end else ups[#ups + 1] = u end
                seen[c.d.name] = u
              end
            end
          end
          table.sort(ups, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.price < b.price end)
          -- rings and trinkets (user 2026-12-11): the pair's two rows are finished together, so they don't offer the same
          -- item; a single row is finished now
          local p = { rd = rd, ups = ups, curItem = curItem, curWhere = curWhere, curSlot = curSlot, cur = cur }
          if rd.slot then
            pairWait[g] = pairWait[g] or {}
            local pw = pairWait[g]
            pw[#pw + 1] = p
            if #pw == 2 then
              splitPair(pw[1], pw[2], res.money or 0)
              finish(pw[1]); finish(pw[2])
              pairWait[g] = nil
            end
          else
            finish(p)
          end
        end
      end
      res.sets[#res.sets + 1] = { key = set.key, title = set.title, rows = rows, build = set.build, total = total, w = w,
        bestOwned = bestOwned, oh = oh and oh.score or 0 }   -- (oh: a one-hander's off hand, for any item's tooltip)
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
    -- settled: nothing still loading that a retry would add (the views stop showing "working out upgrades")
    if not again and ((res.pending or 0) == 0 or ((res.retries or 0) >= 3 and not loader.running)) then
      PW.settledAt = res.priceAt
    end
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

-- after a scan, the list is worked out again and items still loading from the game come in over a few retries, so
-- rows move about for a while (user 2026-12-19: "the items were changing around"). True until the first list for these
-- prices has settled; a later change (gear swapped) shows the last list as before. A minute and a half at most.
function PW.UpgradesSettling()
  local r = PW.result
  if not (r and r.priceAt) or r.priceAt == PW.settledAt then return false end
  if GetTime and r.startedAt and GetTime() - r.startedAt > 90 then return false end
  return true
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


---------------------------------------------------------------------------
-- Pathway on every item's tooltip (user 2026-12-13: "similar to how the BiS addon does it": in the bags, the bank,
-- a vendor, loot or a link, whether the item is better for each build you've set up, without opening Upgrades).
-- Measured against the last worked-out list (PW.result): each build's weights, the best you own for that slot and
-- the whole gear's score, the same sums as the Upgrades rows. If your gear or level changed since that list (it is only
-- worked out again while Upgrades is open), what you own is scored again here, once per change (setNow).
---------------------------------------------------------------------------
-- one item against every build: { title, gain, pct, over, vs, ok, why } per build, or nil, why
-- the list to measure against: this session's, else the last one worked out or saved for this character (2026-12-13:
-- nothing showed after a restart until Upgrades was opened; the saved one is fine for a tooltip: weights and scores)
local function tipResult(class)
  local function good(r) return type(r) == "table" and type(r.sets) == "table" and #r.sets > 0 and (r.class == nil or r.class == class) end
  if good(PW.result) then return PW.result end
  if good(PW.lastDone) then return PW.lastDone end
  local cd = PW.CharData and PW:CharData()
  if cd and good(cd.upgrades) then return cd.upgrades end
end
-- a list's set with your gear as it is now: the set itself while the list is for this gear, else its weights with the
-- rows, off hand and total worked out again (user 2026-12-22). The set as it was while an item is still loading.
local function setNow(res, st, class, level)
  if type(st.w) ~= "table" or not res.key or res.gearSig == gearNow() then return st end
  local live = liveSets[st]
  if live then return live end
  local gear = PW:ClassGear(class)
  local owned, waiting = ownedNow(gear, class, level, (call(UnitClass, "player")), myProfessions())
  if waiting > 0 then return st end
  local B = ownedBest(owned, st.w, gear.shield or gear.holdable)
  live = { title = st.title, w = st.w, total = B.total, oh = B.oh and B.oh.score or 0, rows = {} }
  for _, rd in ipairs(ROWS) do
    if rd.g ~= "offhand" or ((gear.shield or gear.holdable) and not B.twoHand) then
      local cur, item, slot, where = rowNow(rd, B)
      live.rows[#live.rows + 1] = { group = rd.key, worn = item, where = where, slot = slot, score = cur }
    end
  end
  liveSets[st] = live
  return live
end
local equippedScore
-- what you're wearing in a row's slot(s), scored for a build: (score, name), or nil when an item there isn't loaded.
-- Rings and trinkets: the weaker of the two. Weapons: the main hand, with the off hand unless it's a two-hander.
local function wornScore(slot, w)
  local link = call(GetInventoryItemLink, "player", slot)
  if not link then return 0, nil, nil end
  local k = PW.keyOf and PW.keyOf(link)
  local d = k and PW.ItemDetails(k, link)
  if not d then return nil end
  return score(d.stats or {}, w, d.group), d.name, d.group
end
equippedScore = function(rowG, w)
  if rowG == "weapons" then
    local mh, name, g = wornScore(16, w)
    if not mh then return nil end
    if g ~= "twohand" then
      local oh = wornScore(17, w)
      if not oh then return nil end
      mh = mh + oh
    end
    return mh, name
  end
  local slots = GROUP_SLOTS[rowG]
  if not slots then return nil end
  local low, lowName
  for _, sl in ipairs(slots) do
    local sc, nm = wornScore(sl, w)
    if not sc then return nil end
    if low == nil or sc < low then low, lowName = sc, nm end
  end
  return low, lowName
end
function PW.TipEval(link)
  local _, class = call(UnitClass, "player")
  local res = tipResult(class)
  if not link then return nil, "no item" end
  if not res then return nil, "no list yet" end
  local key = PW.keyOf and PW.keyOf(link)
  if not key then return nil, "no item key" end
  local d = PW.ItemDetails(key, link)
  if not d then return nil, "item not loaded" end
  if not d.group then return nil, "not gear" end
  local level = call(UnitLevel, "player") or 1
  if not usable(PW:ClassGear(class), class, d.group, d.classID, d.subID, 60) then return nil, "not for your class" end
  -- what keeps you from it: a class or profession line, a reputation, a PvP rank, your level
  local why
  local className = call(UnitClass, "player")
  if d.classes and className and not d.classes:find(className, 1, true) then return nil, "not for your class" end
  if d.needs and (myProfessions()[d.needs[1]] or 0) < d.needs[2] then why = "needs " .. d.needs[1] .. " " .. d.needs[2] end
  local meets, need = PW.MeetsReqs(d, key)
  if not meets then why = "needs " .. tostring(need) end
  if not why and (d.req or 0) > level then why = "from level " .. d.req end
  local rowG = (d.group == "onehand" or d.group == "twohand") and "weapons" or d.group
  local out = {}
  for _, was in ipairs(res.sets) do
    local st = setNow(res, was, class, level)
    local w = st.w
    if type(w) == "table" then
      local mine = score(d.stats or {}, w, d.group)
      if rowG == "weapons" and d.group ~= "twohand" then mine = mine + (st.oh or 0) end
      -- the row it would go in: for rings and trinkets, the weaker of your two
      local cur, vs, vsWhere, found = nil, nil, nil, false
      local own   -- (a ring or trinket that is itself one of the pair: its own row, not the other one's; user 2026-12-18:
                  -- Ring 2 was measured against Ring 1)
      for _, row in ipairs(st.rows or {}) do
        if row.group == rowG or row.group == rowG .. "1" or row.group == rowG .. "2" then
          found = true
          local sc = row.score or 0
          if row.worn and row.worn.name == d.name then own = row end
          if cur == nil or sc < cur then cur, vs, vsWhere = sc, row.worn and row.worn.name, row.where end
        end
      end
      if own then cur, vs, vsWhere = own.score or 0, own.worn.name, own.where end
      -- an item you own that is your best for the build but isn't worn (in your bags or bank) is measured against what
      -- you're wearing, not against itself (user 2026-12-18 screenshot: a quest wand, an upgrade for AoE when it was a
      -- reward, read "Your best item for this build (in your bags)" once in the bags, with no bar or %)
      if found and vs ~= nil and vs == d.name and vsWhere ~= "worn" then
        local eq, eqName = equippedScore(rowG, w)
        if eq then cur, vs, vsWhere = eq, eqName, "worn" end
      end
      if found then
        cur = cur or 0
        local gain = mine - cur
        local whole = math.max(st.total or 0, 20)
        out[#out + 1] = { title = st.title, gain = gain, same = vs ~= nil and vs == d.name,
          pct = math.floor(gain / whole * 1000 + 0.5) / 10,
          over = cur > 0.5 and math.floor(gain / cur * 100 + 0.5) or nil, vs = vs, vsWhere = vsWhere, ok = why == nil }
      end
    end
  end
  if #out == 0 then return nil end
  return out, why
end

-- the lines for a tooltip
function PW.TipLines(link)
  local list, why = PW.TipEval(link)
  PW.lastTipWhy = list and ("shown: " .. #list .. " build(s)" .. (why and (", " .. why) or "")) or tostring(why or "nothing to compare")
  if not list and why == "no list yet" then
    -- nothing worked out for this character yet: say how to get it
    return { { "|TInterface\\AddOns\\Pathway\\Media\\Pathway:14:14|t |cffffd100Pathway|r",
      "|cff999999open Upgrades once to compare|r" } }
  end
  if not list then return nil end
  -- one heading, then a row per build, each the same: the build on the left, what it is for that build on the right
  -- (user 2026-12-17 screenshot: the build an upgrade was for sat grey on the heading's right, while the build it wasn't
  -- for had its own row, so "+1.8%" didn't read as AoE's). Upgrades first, best first, each with its bar and what it's
  -- compared with under it; then a grey row for each build it isn't.
  table.sort(list, function(a, b) return a.gain > b.gain end)
  local W = PW.W
  local lines = { { "|TInterface\\AddOns\\Pathway\\Media\\Pathway:14:14|t |cffffd100Pathway|r", "" } }
  local _, _, _, _, _, classID, subID = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, link)
  lines[#lines + 1] = PW.WeaponSkillLine(classID, subID)
  local worse = {}
  for _, e in ipairs(list) do
    if e.gain > 0.5 and not e.same then
      local u = { pct = e.pct, over = e.over, gain = e.gain }
      local col, r, g, b = "|cff40ff40", 64, 255, 64
      if not e.ok then col, r, g, b = "|cffffd100", 255, 209, 0 end
      lines[#lines + 1] = { "|cffffffff" .. e.title .. "|r", col .. W.tier(u).label .. "  +" .. (e.pct or 0) .. "% gear|r" }
      if not e.ok and why then lines[#lines + 1] = "|cffff4040" .. why:gsub("^%l", string.upper) .. "|r" end
      local what = e.vs and ((e.over and ("+" .. e.over .. "% over ") or "over ") .. e.vs
        .. ((e.vsWhere == "bank" and " (bank)") or (e.vsWhere == "bags" and " (bags)") or "")) or "fills an empty slot"
      lines[#lines + 1] = W.tooltipBar((e.pct or 0) / 10, r, g, b) .. "  |cffe6e6e6" .. what .. "|r"
    else
      worse[#worse + 1] = e
    end
  end
  for _, e in ipairs(worse) do
    -- (user 2026-12-17: "what you have" and "not an upgrade over <item>" were unclear)
    local where = (e.vsWhere == "bags" and "in your bags") or (e.vsWhere == "bank" and "in your bank") or "equipped"
    lines[#lines + 1] = { "|cff999999" .. e.title .. "|r", "|cff999999" .. (e.same
      and ("Your best item for this build (" .. where .. ")") or "Not an upgrade for this build") .. "|r" }
  end
  return lines
end

-- added to the game's item tooltips (not on Pathway's own rows: they already show their block)
local function addTo(tt, data)
  if not (tt and tt.GetItem) or (PathwayDB and PathwayDB.itemTips == false) then return end
  if not PW.UpgradesOn() then PW.lastTipWhy = "Upgrades are turned off" return end
  local owner = tt.GetOwner and tt:GetOwner()
  if owner and (owner.tierLines or owner.pwItem) then return end
  local ok, _, link = pcall(tt.GetItem, tt)
  -- (the tooltip's data when GetItem has nothing yet, as Auctionator and CraftProfit read it)
  if not link and type(data) == "table" then
    link = data.hyperlink
    if not link and data.id then ok, link = true, select(2, call(C_Item and C_Item.GetItemInfo or GetItemInfo, data.id)) end
    ok = link ~= nil
  end
  PW.tipCalls = (PW.tipCalls or 0) + 1
  if not (ok and link) then PW.lastTipWhy = "no link from the tooltip"; return end
  local lines = PW.TipLines(link)
  if not lines then return end
  -- (a short blank line first, so the block's edge clears the line above: user 2026-12-15)
  tt:AddLine(PW.W.TIP_SPACER)
  local first = (tt.NumLines and tt:NumLines() or 0) + 1
  -- (pairs as left/right; a plain string is one line: the bar line was a string and was dropped, 2026-12-17)
  for _, l in ipairs(lines) do
    if type(l) == "table" then tt:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) else tt:AddLine(l, 1, 1, 1) end
  end
  local last = (tt.NumLines and tt:NumLines() or 0)
  -- and one under them, so whatever comes next (ours or another addon's) clears the block's edge (user 2026-12-17)
  tt:AddLine(PW.W.TIP_SPACER)
  if PW.W and PW.W.tooltipBlock and last >= first then PW.W.tooltipBlock(tt, first, last, true, true) end
  tt:Show()
end
PW.TipAddTo = addTo   -- (for tests)
local hooked = false
local function hookTips()
  if hooked then return end
  hooked = true
  PW.tipHook = "OnTooltipSetItem"
  local proc = rawget(_G, "TooltipDataProcessor")
  local enum = rawget(_G, "Enum")
  if proc and proc.AddTooltipPostCall and enum and enum.TooltipDataType and enum.TooltipDataType.Item then
    PW.tipHook = "TooltipDataProcessor"
    proc.AddTooltipPostCall(enum.TooltipDataType.Item, function(tt, data)
      if tt == GameTooltip or tt == rawget(_G, "ItemRefTooltip") then
        local ok, err = pcall(addTo, tt, data)
        if not ok then PW.lastTipWhy = "error: " .. tostring(err) end
      end
    end)
  else
    for _, tt in ipairs({ GameTooltip, rawget(_G, "ItemRefTooltip") or false }) do
      if tt and tt.HookScript then pcall(tt.HookScript, tt, "OnTooltipSetItem", addTo) end
    end
  end
end
PW:On("PLAYER_LOGIN", hookTips)
if IsLoggedIn and IsLoggedIn() then hookTips() end

