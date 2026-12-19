-- Builds (spec/SPEC-pw-builds.md): what each class can wear, a spec per talent tree, and four activities (AoE farming Mage only). A build
-- is a spec plus an activity: Questing and Dungeons use the class's LEVELLING priority (Method.gg's Forever levelling
-- guides, read 2026-12-04; only Shaman's is a full list, the rest is filled in and marked as Pathway's
-- estimate), AoE farming leans on Stamina, Raiding (60) uses the spec's END-GAME priority (Method.gg's Forever class
-- guides). Hit: none for questing (mobs around your level), some for dungeons, full for raids. Talent detection
-- suggests the spec; each character's choices are saved.
--
-- Weights are points per stat, made from each guide's ranked list: rank 1 = 1.0, then 0.8, 0.65, 0.5, 0.4, 0.32,
-- 0.26, 0.2. Percent stats (hit, crit) count 10 per 1%, mp5 2, attack power half a point (2 AP = 1 Strength),
-- weapon damage per second 7 (mdps melee, rdps ranged). Below level 60 hit counts half: the guides' hit caps are
-- for raid bosses. Stats an item can't show (haste, expertise, spell penetration) are left out. Spell damage for
-- one school counts for the schools a spec casts (PW.SCHOOLS).
-- PW.BUILDS holds each spec's END-GAME (raid) priority.
--
-- 2026-12-13 (golden rule: ForeverDB first): every spec ForeverDB rates takes its weights from ForeverDB instead
-- (PW.FDB_WEIGHTS, Data_BisWeights.lua, solved from its best-in-slot scores by tools/fetch_bis.py): Dungeons and Raiding
-- use them as they are, Questing adds Pathway's own questing layer (QUEST_LAYER below). Since ForeverDB published them
-- (2026-12-13, /bis/{spec} weights: tools/fetch_bis.py --published), Dungeons and Raiding use its pve weights and
-- Questing its leveling weights; QUEST_LAYER is only for a spec without leveling weights. The Method.gg lists stay for
-- the builds ForeverDB doesn't rate (Feral cat) and as each spec's worded priority.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local R1, R2, R3, R4, R5, R6, R7 = 1.0, 0.8, 0.65, 0.5, 0.4, 0.32, 0.26
local PCT = 10

-- armour by level (1 cloth, 2 leather, 3 mail, 4 plate, 6 shield) and weapon subclasses
-- (0 axe, 1 2H axe, 2 bow, 3 gun, 4 mace, 5 2H mace, 6 polearm, 7 sword, 8 2H sword, 10 staff, 13 fist, 15 dagger,
-- 16 thrown, 18 crossbow, 19 wand)
local function set(...) local t = {} for _, v in ipairs({ ... }) do t[v] = true end return t end
PW.CLASS_GEAR = {
  WARRIOR = { armor = function(l) return l >= 40 and set(1, 2, 3, 4) or set(1, 2, 3) end, shield = true,
    weapons = set(0, 1, 4, 5, 6, 7, 8, 10, 13, 15), ranged = set(2, 3, 16, 18), rangedName = "Ranged" },
  PALADIN = { armor = function(l) return l >= 40 and set(1, 2, 3, 4) or set(1, 2, 3) end, shield = true,
    weapons = set(0, 1, 4, 5, 6, 7, 8), ranged = {}, rangedName = "Relic" },
  HUNTER = { armor = function(l) return l >= 40 and set(1, 2, 3) or set(1, 2) end,
    weapons = set(0, 1, 6, 7, 8, 10, 13, 15), ranged = set(2, 3, 18), rangedName = "Ranged" },
  ROGUE = { armor = function() return set(1, 2) end,
    weapons = set(4, 7, 13, 15), ranged = set(2, 3, 16, 18), rangedName = "Ranged" },
  PRIEST = { armor = function() return set(1) end, holdable = true,
    weapons = set(4, 10, 15), ranged = set(19), rangedName = "Wand" },
  SHAMAN = { armor = function(l) return l >= 40 and set(1, 2, 3) or set(1, 2) end, shield = true, holdable = true,
    weapons = set(0, 1, 4, 5, 10, 13, 15), ranged = {}, rangedName = "Totem" },
  MAGE = { armor = function() return set(1) end, holdable = true,
    weapons = set(7, 10, 15), ranged = set(19), rangedName = "Wand" },
  WARLOCK = { armor = function() return set(1) end, holdable = true,
    weapons = set(7, 10, 15), ranged = set(19), rangedName = "Wand" },
  DRUID = { armor = function() return set(1, 2) end, holdable = true,
    weapons = set(4, 5, 10, 13, 15), ranged = {}, rangedName = "Idol" },
}

local METHOD = "Method.gg Forever guide"
-- each build: key, name, tree (talent tree it belongs to), role, priority (as the guide words it), weights, source
PW.BUILDS = {
  MAGE = {
    { key = "arcane", name = "Arcane", tree = "Arcane", role = "Caster damage",
      priority = "Hit > Spell Damage > Crit > Intellect > Spirit > Stamina",
      w = { hit = R1 * PCT, sp = R2, crit = R3 * PCT, int = R5, spi = R6, sta = R7 }, source = METHOD .. ", 2 Dec 2026" },
    { key = "fire", name = "Fire", tree = "Fire", role = "Caster damage",
      priority = "Hit > Spell Damage > Crit > Intellect > Spirit > Stamina",
      w = { hit = R1 * PCT, sp = R2, crit = R3 * PCT, int = R5, spi = R6, sta = R7 }, source = METHOD .. ", 2 Dec 2026" },
    { key = "frost", name = "Frost", tree = "Frost", role = "Caster damage",
      priority = "Hit > Spell Damage > Crit > Intellect > Spirit > Stamina",
      w = { hit = R1 * PCT, sp = R2, crit = R3 * PCT, int = R4, spi = R6, sta = R7 }, source = METHOD .. ", 2 Dec 2026" },
  },
  HUNTER = {
    { key = "bm", name = "Beast Mastery", tree = "Beast Mastery", role = "Ranged damage",
      priority = "Agility > Strength > Intellect (Agility = Intellect with Careful Aim); bow/gun damage counts most",
      w = { agi = R1, str = R2, int = R3, sta = R4, ap = 0.5, rap = 0.5, crit = PCT, hit = 8, rdps = 7 },
      careful = { int = R1 }, source = METHOD .. ", 29 Nov 2026 (Stamina added for survival)" },
    { key = "mm", name = "Marksmanship", tree = "Marksmanship", role = "Ranged damage",
      priority = "Agility > Strength > Intellect (Agility = Intellect with Careful Aim); bow/gun damage counts most",
      w = { agi = R1, str = R2, int = R3, sta = R4, ap = 0.5, rap = 0.5, crit = PCT, hit = 8, rdps = 7 },
      careful = { int = R1 }, source = METHOD .. ", 29 Nov 2026" },
    { key = "sv", name = "Survival", tree = "Survival", role = "Melee and ranged damage",
      priority = "Agility > Strength > Intellect (Agility = Intellect with Careful Aim)",
      w = { agi = R1, str = R2, int = R3, sta = R4, ap = 0.5, rap = 0.5, crit = PCT, hit = 8, rdps = 5, mdps = 3 },
      careful = { int = R1 }, source = METHOD .. ", 29 Nov 2026" },
  },
  WARRIOR = {
    { key = "arms", name = "Arms", tree = "Arms", role = "Melee damage", priority = "Hit (to 8%) > Crit > Strength > Agility > Stamina",
      w = { hit = R1 * PCT, crit = R2 * PCT, str = R4, agi = R5, sta = R6, ap = 0.25, mdps = 7 }, source = METHOD .. ", 30 Nov 2026" },
    { key = "fury", name = "Fury", tree = "Fury", role = "Melee damage", priority = "Hit (to 8%) > Crit > Strength > Agility > Stamina",
      w = { hit = R1 * PCT, crit = R2 * PCT, str = R4, agi = R5, sta = R7, ap = 0.25, mdps = 7 }, source = METHOD .. ", 30 Nov 2026" },
    { key = "prot", name = "Protection", tree = "Protection", role = "Tank", priority = "Stamina > Hit > Defense > Armor > Crit > Agility > Strength",
      w = { sta = R1, hit = R3 * PCT, def = R4, armor = 0.02, crit = R6 * PCT, agi = R7, str = 0.2 }, source = METHOD .. ", 30 Nov 2026" },
  },
  PALADIN = {
    { key = "holy", name = "Holy", tree = "Holy", role = "Healer", priority = "Healing > Intellect > Crit > MP5 > Spirit",
      w = { heal = R1, sp = R1, int = R2, crit = R3 * PCT, mp5 = R4 * 2, spi = R5 }, source = METHOD .. ", 30 Nov 2026" },
    { key = "prot", name = "Protection", tree = "Protection", role = "Tank", priority = "Defense > Stamina > Hit > Spell Power (an early guess, says the guide)",
      w = { def = R1, sta = R2, hit = R3 * PCT, sp = R5, armor = 0.02 }, source = METHOD .. ", 1 Dec 2026 (early assumption)" },
    { key = "ret", name = "Retribution", tree = "Retribution", role = "Melee damage", priority = "Hit > Spell Power > Strength > Intellect > Crit (work in progress)",
      w = { hit = R1 * PCT, sp = R3, str = R4, ap = 0.25, int = R5, crit = R6 * PCT, mdps = 7 }, source = METHOD .. ", 9 Nov 2026 (work in progress)" },
  },
  ROGUE = {
    { key = "assa", name = "Assassination", tree = "Assassination", role = "Melee damage", priority = "Weapon damage > Hit > Agility > Crit > Strength > Stamina",
      w = { mdps = 7, hit = R2 * PCT, agi = R3, crit = R4 * PCT, str = R5, ap = 0.25, sta = R6 }, source = METHOD .. ", 1 Dec 2026 (no ranked list; table order)" },
    { key = "combat", name = "Combat", tree = "Combat", role = "Melee damage", priority = "Weapon damage > Hit > Agility > Crit > Strength > Stamina",
      w = { mdps = 7, hit = R2 * PCT, agi = R3, crit = R4 * PCT, str = R5, ap = 0.25, sta = R6 }, source = METHOD .. ", 30 Nov 2026 (no ranked list; table order)" },
    { key = "sub", name = "Subtlety", tree = "Subtlety", role = "Melee damage", priority = "Weapon damage > Hit > Agility > Crit > Strength > Stamina",
      w = { mdps = 7, hit = R2 * PCT, agi = R3, crit = R4 * PCT, str = R5, ap = 0.25, sta = R6 }, source = METHOD .. ", 30 Nov 2026 (no ranked list; table order)" },
  },
  PRIEST = {
    { key = "holy", name = "Holy", tree = "Holy", role = "Healer", priority = "Healing >= Spirit > MP5 > Intellect > Stamina > Crit (work in progress)",
      w = { heal = R1, sp = R1, spi = 0.9, mp5 = R3 * 2, int = R4, sta = R5, crit = R6 * PCT }, source = METHOD .. ", 2 Dec 2026" },
    { key = "disc", name = "Discipline", tree = "Discipline", role = "Healer", priority = "No Forever guide yet: Holy's priority",
      w = { heal = R1, sp = R1, spi = 0.9, mp5 = R3 * 2, int = R4, sta = R5, crit = R6 * PCT }, source = "No Forever guide yet (Holy's used)", unverified = true },
    { key = "shadow", name = "Shadow", tree = "Shadow", role = "Caster damage", priority = "Hit > Spell Damage > Crit > Intellect > Spirit",
      w = { hit = R1 * PCT, sp = R2, crit = R3 * PCT, int = R4, spi = R5, sta = 0.2 }, source = METHOD .. ", 29 Nov 2026" },
  },
  SHAMAN = {
    { key = "ele", name = "Elemental", tree = "Elemental", role = "Caster damage", priority = "Hit > Spell Power > Crit > Intellect > MP5 > Spirit",
      w = { hit = R1 * PCT, sp = R2, crit = R4 * PCT, int = R5, mp5 = R6 * 2, spi = R7 }, source = METHOD .. ", 3 Dec 2026" },
    { key = "enh", name = "Enhancement", tree = "Enhancement", role = "Melee damage", priority = "Hit > Strength > Intellect > Crit = Agility > Spirit = MP5",
      w = { hit = R1 * PCT, str = R2, ap = 0.4, int = R3, crit = R4 * PCT, agi = R4, spi = R5, mp5 = R5 * 2, mdps = 7 }, source = METHOD .. ", 3 Dec 2026" },
    { key = "resto", name = "Restoration", tree = "Restoration", role = "Healer", priority = "Healing > Crit > Intellect > MP5 > Spirit",
      w = { heal = R1, sp = R1, crit = R2 * PCT, int = R3, mp5 = R4 * 2, spi = R5 }, source = METHOD .. ", 3 Dec 2026" },
  },
  WARLOCK = {
    { key = "aff", name = "Affliction", tree = "Affliction", role = "Caster damage", priority = "Hit > Spell Damage > Crit > Intellect > MP5 > Spirit",
      w = { hit = R1 * PCT, sp = R2, crit = R4 * PCT, int = R5, mp5 = R7 * 2, spi = 0.2, sta = 0.2 }, source = METHOD .. ", 29 Nov 2026" },
    { key = "demo", name = "Demonology", tree = "Demonology", role = "Caster damage", priority = "Hit > Spell Damage > Crit > Intellect > MP5 > Spirit",
      w = { hit = R1 * PCT, sp = R2, crit = R4 * PCT, int = R6, mp5 = R7 * 2, spi = 0.2, sta = 0.2 }, source = METHOD .. ", 29 Nov 2026" },
    { key = "destro", name = "Destruction", tree = "Destruction", role = "Caster damage", priority = "Hit > Spell Damage > Crit > Intellect > MP5 > Spirit",
      w = { hit = R1 * PCT, sp = R3, crit = R6 * PCT, int = R7, mp5 = 0.4, spi = 0.2, sta = 0.2 }, source = METHOD .. ", 29 Nov 2026" },
  },
  DRUID = {
    { key = "balance", name = "Balance", tree = "Balance", role = "Caster damage", priority = "Hit > Spell Damage > Crit > Intellect > MP5 > Spirit",
      w = { hit = R2 * PCT, sp = R4, crit = R5 * PCT, int = R6, mp5 = R7 * 2, spi = 0.2 }, source = METHOD .. ", 30 Nov 2026" },
    { key = "cat", name = "Feral (cat)", tree = "Feral Combat", role = "Melee damage", priority = "Agility = Strength > Crit > Hit > Stamina (estimate: the guide has no ranked list)",
      w = { agi = R1, str = R1, ap = 0.5, crit = R2 * PCT, hit = R3 * PCT, sta = R6 }, source = METHOD .. ", 2 Dec 2026 (no ranked list; Pathway's estimate)", unverified = true },
    { key = "bear", name = "Feral (bear tank)", tree = "Feral Combat", role = "Tank", priority = "Hit > Crit > Stamina > Strength > Agility, plus Armor",
      w = { hit = 7.66, crit = 4.58, sta = 1.02, str = 0.42, agi = 0.34, armor = 0.02 }, source = METHOD .. ", 1 Dec 2026 (its stat weights)" },
    { key = "resto", name = "Restoration", tree = "Restoration", role = "Healer", priority = "Healing > Intellect > Spirit > MP5 > Crit",
      w = { heal = R1, sp = R1, int = R2, spi = R3, mp5 = R4 * 2, crit = R5 * PCT }, source = METHOD .. ", 30 Nov 2026" },
  },
}

---------------------------------------------------------------------------
-- talents: points per tree, and whether a talent is learned (classic and modern functions)
---------------------------------------------------------------------------
-- points in each talent tree. Tries the tree totals first; if they come back empty (2026-12-04: Forever said "no talent
-- tree matched" for a 22/0/2 mage), adds up the ranks of each talent instead.
-- one talent's name and rank, on clients that return a table or the classic list (name, icon, tier, column, rank)
local function talentInfo(tab, i)
  local r = { call(GetTalentInfo, tab, i) }
  if type(r[1]) == "table" then return r[1].name, tonumber(r[1].rank or r[1].currentRank) or 0 end
  return r[1], tonumber(r[5]) or 0
end
-- Forever (2026-12-18, /pw talents): none of the classic talent functions exist; talents are one C_Traits tree with the
-- class's three trees side by side (a mage's Arcane talents at x 1,020-2,820, Frost at 9,680-10,280). Each node is put
-- in a column by its x: the two widest gaps between the nodes' x places split the three trees, named in the classic
-- order left to right (checked on a 31/0/2 mage: 31 Arcane + 2 Frost = the 33 the game counts as spent; other
-- classes' order is the classic one, not yet seen in game). Cached until the talents change.
PW.TREE_NAMES = {
  MAGE = { "Arcane", "Fire", "Frost" }, PRIEST = { "Discipline", "Holy", "Shadow" },
  PALADIN = { "Holy", "Protection", "Retribution" }, WARRIOR = { "Arms", "Fury", "Protection" },
  ROGUE = { "Assassination", "Combat", "Subtlety" }, HUNTER = { "Beast Mastery", "Marksmanship", "Survival" },
  SHAMAN = { "Elemental", "Enhancement", "Restoration" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
  DRUID = { "Balance", "Feral Combat", "Restoration" },
}
local traitCache
local function traitTalents()
  if traitCache then return traitCache end
  local CT, TR = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
  if not (CT and TR and CT.GetActiveConfigID and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo) then return nil end
  local cfg = call(CT.GetActiveConfigID)
  local info = cfg and call(TR.GetConfigInfo, cfg)
  if type(info) ~= "table" or type(info.treeIDs) ~= "table" then return nil end
  local nodes = {}
  for _, tree in ipairs(info.treeIDs) do
    for _, node in ipairs(call(TR.GetTreeNodes, tree) or {}) do
      local ni = call(TR.GetNodeInfo, cfg, node)
      if type(ni) == "table" and ni.posX then nodes[#nodes + 1] = { x = ni.posX, rank = tonumber(ni.activeRank) or 0, ni = ni } end
    end
  end
  if #nodes == 0 then return nil end
  -- the two widest gaps between distinct x places split the columns
  local xs, seen = {}, {}
  for _, nd in ipairs(nodes) do if not seen[nd.x] then seen[nd.x] = true; xs[#xs + 1] = nd.x end end
  table.sort(xs)
  local gaps = {}
  for i = 2, #xs do gaps[#gaps + 1] = { at = (xs[i - 1] + xs[i]) / 2, size = xs[i] - xs[i - 1] } end
  table.sort(gaps, function(a, b) return a.size > b.size end)
  local cuts = {}
  for i = 1, math.min(2, #gaps) do cuts[#cuts + 1] = gaps[i].at end
  table.sort(cuts)
  local _, class = call(UnitClass, "player")
  local names = PW.TREE_NAMES[class or ""] or {}
  local trees = {}
  for i = 1, #cuts + 1 do trees[i] = { name = names[i] or ("Tree " .. i), points = 0, index = i, traits = true } end
  local learned = {}
  for _, nd in ipairs(nodes) do
    local col = 1
    for _, c in ipairs(cuts) do if nd.x > c then col = col + 1 end end
    trees[col].points = trees[col].points + nd.rank
    if nd.rank > 0 then learned[#learned + 1] = nd.ni end
  end
  traitCache = { trees = trees, learned = learned, cfg = cfg }
  return traitCache
end
-- (talents change: read again next time)
for _, ev in ipairs({ "TRAIT_CONFIG_UPDATED", "TRAIT_NODE_CHANGED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
    "CHARACTER_POINTS_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }) do
  PW:On(ev, function() traitCache = nil end)
end
PW._ClearTalentCache = function() traitCache = nil end   -- (tests)
-- the name of a learned node's spell (HasTalent)
local function nodeSpellName(ni)
  local TR = rawget(_G, "C_Traits")
  local entry = ni.activeEntry and ni.activeEntry.entryID or (ni.entryIDs and ni.entryIDs[1])
  local ei = entry and TR and call(TR.GetEntryInfo, traitCache and traitCache.cfg, entry)
  local di = type(ei) == "table" and ei.definitionID and call(TR.GetDefinitionInfo, ei.definitionID)
  local sid = type(di) == "table" and (di.spellID or di.overriddenSpellID)
  if not sid then return nil end
  return (C_Spell and C_Spell.GetSpellName and call(C_Spell.GetSpellName, sid)) or (GetSpellInfo and (call(GetSpellInfo, sid)))
end
function PW.Talents()
  local trees = {}
  -- the banner's test (Debug menu, /pw focustest): pretend points, for this session only
  if PW.fakeTalents then
    for i, t in ipairs(PW.fakeTalents) do trees[i] = { name = t.name, points = t.points, index = t.index, traits = true } end
    return trees
  end
  -- Forever: the C_Traits tree (the classic functions don't exist there)
  if not rawget(_G, "GetNumTalentTabs") then
    local t = traitTalents()
    if t then
      for i, tr in ipairs(t.trees) do trees[i] = { name = tr.name, points = tr.points, index = tr.index, traits = true } end
      return trees
    end
  end
  local n = tonumber(call(GetNumTalentTabs)) or 0
  for i = 1, n do
    local a, b, c, d, e = call(GetTalentTabInfo, i)
    local name, points
    if type(a) == "number" then name, points = b, e      -- id, name, description, icon, pointsSpent (newer clients)
    else name, points = a, c end                         -- name, icon, pointsSpent (classic era)
    if type(name) ~= "string" then name = "Tree " .. i end
    trees[#trees + 1] = { name = name, points = tonumber(points) or 0, index = i }
  end
  -- empty totals: count the talents themselves
  local total = 0
  for _, t in ipairs(trees) do total = total + t.points end
  if #trees > 0 and total == 0 then
    for _, t in ipairs(trees) do
      local sum = 0
      for i = 1, tonumber(call(GetNumTalents, t.index)) or 0 do sum = sum + select(2, talentInfo(t.index, i)) end
      t.points, t.counted = sum, true
    end
  end
  if #trees == 0 then   -- a client with specialisations instead of talent trees
    local spec = call(GetSpecialization)
    if spec and spec > 0 then
      local _, name = call(GetSpecializationInfo, spec)
      if name then trees[1] = { name = name, points = 1, index = 1, spec = true } end
    end
  end
  return trees
end

-- /pw talents: what this client's talent functions return, saved for checking
function PW.TalentReport()
  local out = {}
  local function show(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end return table.concat(t, ", ") end
  out[#out + 1] = "GetNumTalentTabs: " .. show(pcall(GetNumTalentTabs or error))
  for i = 1, 3 do
    out[#out + 1] = "GetTalentTabInfo(" .. i .. "): " .. show(pcall(GetTalentTabInfo or error, i))
    out[#out + 1] = "GetNumTalents(" .. i .. "): " .. show(pcall(GetNumTalents or error, i))
    out[#out + 1] = "GetTalentInfo(" .. i .. ",1): " .. show(pcall(GetTalentInfo or error, i, 1))
  end
  out[#out + 1] = "GetSpecialization: " .. show(pcall(GetSpecialization or error))
  out[#out + 1] = "C_SpecializationInfo: " .. type(C_SpecializationInfo) .. ", C_ClassTalents: " .. type(C_ClassTalents)
    .. ", C_Traits: " .. type(C_Traits) .. ", C_Talent: " .. type(C_Talent)
  traitCache = nil
  for _, t in ipairs(PW.Talents()) do out[#out + 1] = ("read: %s %d points%s"):format(t.name, t.points, t.counted and " (counted)" or (t.traits and " (C_Traits)" or "")) end
  -- dual spec (plan 2026-12-18, step 0): which talent spec is active, how many there are, the other one's points
  for _, fn in ipairs({ "GetActiveTalentGroup", "GetNumTalentGroups", "GetActiveSpecGroup", "GetNumSpecGroups" }) do
    out[#out + 1] = fn .. ": " .. show(pcall(rawget(_G, fn) or error))
  end
  for g = 1, 2 do
    for i = 1, 3 do
      out[#out + 1] = ("GetTalentTabInfo(%d, false, false, %d): "):format(i, g) .. show(pcall(GetTalentTabInfo or error, i, false, false, g))
    end
  end
  -- the game's AddOns settings (step 4): sub-pages as Questie has them
  local S = rawget(_G, "Settings")
  out[#out + 1] = "Settings: " .. type(S) .. ", RegisterCanvasLayoutCategory: " .. type(S and S.RegisterCanvasLayoutCategory)
    .. ", RegisterCanvasLayoutSubcategory: " .. type(S and S.RegisterCanvasLayoutSubcategory)
    .. ", RegisterVerticalLayoutCategory: " .. type(S and S.RegisterVerticalLayoutCategory)
    .. ", RegisterAddOnCategory: " .. type(S and S.RegisterAddOnCategory) .. ", OpenToCategory: " .. type(S and S.OpenToCategory)
  out[#out + 1] = "InterfaceOptions_AddCategory: " .. type(rawget(_G, "InterfaceOptions_AddCategory"))
    .. ", InterfaceOptionsFrame_OpenToCategory: " .. type(rawget(_G, "InterfaceOptionsFrame_OpenToCategory"))
  -- 2026-12-18: Forever has none of the classic talent functions; it has C_ClassTalents / C_Traits. What they hold,
  -- read only (getters by name, never a setter): the namespaces' function names, the active config, its trees,
  -- each tree's points, and every learned node (place, rank, spell, sub-tree)
  for _, ns in ipairs({ "C_SpecializationInfo", "C_ClassTalents", "C_Traits" }) do
    local t, names = rawget(_G, ns), {}
    if type(t) == "table" then for k in pairs(t) do names[#names + 1] = k end end
    table.sort(names)
    out[#out + 1] = ns .. ": " .. table.concat(names, ",")
  end
  local globals = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and (k:find("Talent") or k:find("SpecGroup")) and (type(v) == "function" or k:find("Frame$")) then globals[#globals + 1] = k end
  end
  table.sort(globals)
  out[#out + 1] = "globals with Talent: " .. table.concat(globals, ",")
  local CT, TR = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
  local function try(f, ...) if type(f) ~= "function" then return nil end local ok, a, b = pcall(f, ...) if ok then return a, b end end
  local function dump(v, depth)
    depth = depth or 0
    if type(v) ~= "table" then return tostring(v) end
    if depth > 1 then return "{...}" end
    local parts, n = {}, 0
    for k, x in pairs(v) do n = n + 1; if n > 24 then parts[#parts + 1] = "..." break end parts[#parts + 1] = tostring(k) .. "=" .. dump(x, depth + 1) end
    return "{" .. table.concat(parts, " ") .. "}"
  end
  local SI = rawget(_G, "C_SpecializationInfo")
  for _, fn in ipairs({ "GetActiveSpecGroup", "GetNumSpecGroups", "GetSpecialization", "GetSpecializationInfo" }) do
    if SI and SI[fn] then out[#out + 1] = "C_SpecializationInfo." .. fn .. ": " .. dump({ try(SI[fn]) }) end
  end
  local cfg = CT and (try(CT.GetActiveConfigID))
  out[#out + 1] = "C_ClassTalents.GetActiveConfigID: " .. tostring(cfg)
  if CT and CT.GetLastSelectedSavedConfigID then out[#out + 1] = "GetLastSelectedSavedConfigID: " .. dump({ try(CT.GetLastSelectedSavedConfigID) }) end
  local info = cfg and TR and try(TR.GetConfigInfo, cfg)
  out[#out + 1] = "C_Traits.GetConfigInfo: " .. dump(info)
  for _, tree in ipairs(type(info) == "table" and info.treeIDs or {}) do
    out[#out + 1] = ("tree %s: info %s"):format(tostring(tree), dump(try(TR.GetTreeInfo, cfg, tree)))
    out[#out + 1] = ("tree %s: currency %s"):format(tostring(tree), dump(try(TR.GetTreeCurrencyInfo, cfg, tree, false), 0))
    local nodes = try(TR.GetTreeNodes, tree) or {}
    out[#out + 1] = ("tree %s: %d nodes"):format(tostring(tree), #nodes)
    local learned = 0
    for i, node in ipairs(nodes) do
      local ni = try(TR.GetNodeInfo, cfg, node)
      if type(ni) == "table" and ((ni.activeRank or 0) > 0 or (ni.ranksPurchased or 0) > 0 or i <= 2) then
        local spell
        local entry = ni.activeEntry and ni.activeEntry.entryID or (ni.entryIDs and ni.entryIDs[1])
        local ei = entry and try(TR.GetEntryInfo, cfg, entry)
        local di = type(ei) == "table" and ei.definitionID and try(TR.GetDefinitionInfo, ei.definitionID)
        local sid = type(di) == "table" and (di.spellID or di.overriddenSpellID)
        if sid then spell = (C_Spell and C_Spell.GetSpellName and try(C_Spell.GetSpellName, sid)) or (GetSpellInfo and try(GetSpellInfo, sid)) or sid end
        if (ni.activeRank or 0) > 0 then learned = learned + 1 end
        if learned <= 60 then
          out[#out + 1] = ("  node %s x%s y%s rank %s/%s sub %s cond %s spell %s(%s)"):format(tostring(node), tostring(ni.posX), tostring(ni.posY),
            tostring(ni.activeRank), tostring(ni.maxRanks), tostring(ni.subTreeID), tostring(ni.conditionIDs and #ni.conditionIDs), tostring(spell), tostring(sid))
        end
      end
    end
    out[#out + 1] = ("tree %s: %d learned nodes"):format(tostring(tree), learned)
  end
  return out
end
function PW.HasTalent(wanted)
  if not rawget(_G, "GetNumTalentTabs") then
    local t = traitTalents()
    for _, ni in ipairs(t and t.learned or {}) do if nodeSpellName(ni) == wanted then return true end end
    return false
  end
  for tab = 1, tonumber(call(GetNumTalentTabs)) or 0 do
    for i = 1, tonumber(call(GetNumTalents, tab)) or 0 do
      local name, rank = talentInfo(tab, i)
      if name == wanted and rank > 0 then return true end
    end
  end
  return false
end

-- the build the talents point to, and why: (build, "31 points in Beast Mastery")
function PW:SuggestBuild(class)
  local builds = PW.BUILDS[class or ""] or {}
  local trees = PW.Talents()
  table.sort(trees, function(a, b) return a.points > b.points end)
  local top = trees[1]
  if top and top.points > 0 then
    for _, b in ipairs(builds) do
      if b.tree == top.name then
        return b, top.spec and ("your specialisation is " .. top.name) or (top.points .. " points in " .. top.name)
      end
    end
  end
  return builds[1], top and top.points == 0 and "no talent points spent yet" or "no talent tree matched"
end

---------------------------------------------------------------------------
-- the builds this character picked (saved per character)
---------------------------------------------------------------------------
local function charKey()
  return (call(UnitName, "player") or "?") .. "-" .. (call(GetRealmName) or "?")
end
function PW:CharData()
  local db = PathwayDB
  db.chars = db.chars or {}
  local k = charKey()
  db.chars[k] = db.chars[k] or {}
  return db.chars[k]
end

---------------------------------------------------------------------------
-- levelling priorities per class (Method.gg's Forever levelling guides, 2026-12-04); a spec can override
---------------------------------------------------------------------------
local LG = "Method.gg Forever levelling guide"
local EST = "; the rest is Pathway's estimate"
PW.LEVELLING = {
  MAGE = { role = "Caster damage", priority = "Spell Damage > Intellect > Stamina > Spirit (weapon and wand upgrades matter most)",
    -- 2026-12-04: Int/Sta raised from 0.5/0.4 after a test showed the advisor trading 41 Int + 36 Sta for 74 spell
    -- damage, too costly in mana and health for levelling dungeons; users can set their own (Advanced: stat weights)
    -- crit and mp5 added 2026-12-09 (Pathway's estimate, after comparing with Forever Leveling BiS: two trinkets with 7
    -- Stamina tied though one also gave 3 mp5): crit at half a guide rank (5 per 1%), mp5 1 point
    w = { sp = 1.0, int = 0.8, sta = 0.6, spi = 0.3, crit = 5, mp5 = 1.0 }, source = LG .. ", 29 Nov 2026: spell power is the best stat" .. EST },
  WARLOCK = { role = "Caster damage", priority = "Spell Damage > Stamina > Intellect > Spirit (get a wand early)",
    w = { sp = 1.0, sta = 0.5, int = 0.4, spi = 0.3, crit = 5, mp5 = 0.6 }, source = LG .. ", 16 Nov 2026: prioritise +spell damage" .. EST },
  PRIEST = { role = "Caster damage", priority = "Spell Damage and Healing > Intellect > Spirit > Stamina (your wand matters most until 40)",
    w = { sp = 1.0, heal = 0.5, int = 0.5, spi = 0.45, sta = 0.4, crit = 5, mp5 = 1.0 }, source = LG .. ", 14 Nov 2026: only says to upgrade your wand" .. EST, unverified = true },
  DRUID = { role = "Melee damage", priority = "Weapon damage > Intellect > Spirit > Agility = Strength > Stamina (Feral levelling)",
    w = { mdps = 5, int = 0.8, spi = 0.7, agi = 0.5, str = 0.5, ap = 0.25, sta = 0.4 }, source = LG .. ", 29 Nov 2026: Feral wants Intellect, Spirit and weapon DPS" .. EST,
    spec = { balance = { role = "Caster damage", priority = "Spell Damage > Intellect > Spirit > Stamina", w = { sp = 1.0, int = 0.5, spi = 0.4, sta = 0.3, crit = 5, mp5 = 1.0 },
      source = LG .. ", 29 Nov 2026: Balance wants spell damage" .. EST },
      resto = { role = "Healer", priority = "Healing > Intellect > Spirit > Stamina", w = { heal = 1.0, sp = 1.0, int = 0.6, spi = 0.5, sta = 0.3 },
      source = "No levelling advice for Restoration: Pathway's estimate", unverified = true } } },
  PALADIN = { role = "Melee damage", priority = "Weapon damage > Spell Power > Strength > Healing > Stamina",
    w = { mdps = 7, sp = 0.8, str = 0.6, ap = 0.3, heal = 0.4, sta = 0.4, int = 0.3 }, source = LG .. ", 14 Nov 2026: a weapon with +Spell Power and high damage; +Healing for self-heals" .. EST },
  HUNTER = { role = "Ranged damage", priority = "Ranged weapon damage > Agility > Stamina > Intellect (other slots are stat sticks)",
    w = { rdps = 7, agi = 1.0, sta = 0.5, int = 0.3, str = 0.2, ap = 0.5, rap = 0.5 }, source = LG .. ", 28 Nov 2026: weapons first, Agility buffs DPS" .. EST },
  ROGUE = { role = "Melee damage", priority = "Weapon damage > Agility = Attack Power > Strength > Stamina",
    w = { mdps = 7, agi = 1.0, ap = 0.5, str = 0.5, sta = 0.3 }, source = LG .. ", 14 Nov 2026: Agility or Attack Power, Strength weaker, weapon DPS" .. EST },
  WARRIOR = { role = "Melee damage", priority = "Weapon damage > Strength > Stamina > Agility",
    w = { mdps = 10, str = 1.0, ap = 0.5, sta = 0.5, agi = 0.4 }, source = LG .. ", 14 Nov 2026: weapons are 95-100% of levelling damage" .. EST },
  SHAMAN = { role = "Melee damage", priority = "Agility > Strength > Stamina > Intellect (slow weapons)",
    w = { agi = 1.0, str = 0.8, ap = 0.4, sta = 0.65, int = 0.5, mdps = 5 }, source = LG .. ", 24 Nov 2026 (its own list)" },
}
-- AoE farming sets: only classes that really AoE farm in Forever get the activity (user 2026-12-06: a rogue was offered
-- AoE farming, backed by nothing but levelling weights with Stamina doubled). Add a class here only from a Forever source.
PW.AOE = {
  MAGE = { priority = "Stamina = Intellect > Spell Damage > Spirit (survive the pull, have the mana to finish it)",
    w = { sta = 1.0, int = 1.0, sp = 0.35, spi = 0.1, mp5 = 1.0 },   -- mp5: more pulls between drinks (2026-12-09)
    source = "Pathway's estimate for mage AoE farming (no Forever guide covers it)", unverified = true },
}
PW.ACTIVITIES = {
  { key = "quest", name = "Questing & levelling", short = "Questing", tipName = "Questing", hit = 0 },
  -- sta: Stamina's share for damage dealers in a group (user 2026-12-10: "spell power is the most important, int is a
  -- good to have but stam really is nice to have"; a tank and a healer take care of survival). Tanks and healers keep theirs.
  { key = "dungeon", name = "Dungeons", short = "Dungeons", tipName = "Dungeon", hit = 0.5, sta = 0.5 },
  { key = "aoe", name = "AoE farming", short = "AoE", tipName = "AoE", hit = 0 },   -- (user 2026-12-11: "AoE", not "AoE farm")
  { key = "raid", name = "Raiding (level 60)", short = "Raid 60", tipName = "Raid", hit = 1 },
}
-- the activities a class is offered: AoE farming only with its own set in PW.AOE
function PW.ActivitiesFor(class)
  local out = {}
  for _, a in ipairs(PW.ACTIVITIES) do if a.key ~= "aoe" or PW.AOE[class or ""] then out[#out + 1] = a end end
  return out
end

-- spell damage for one school (Arcane/Fire/Frost/... "Wrath" items) counts as this share of the build's Spell Damage
-- weight, for the schools the spec casts (Pathway's estimate, 2026-12-04; Paladins' Seal of Righteousness is Holy)
PW.SCHOOLS = {
  -- Arcane 0.75: an Arcane mage still casts Frostbolt (After Action's one fight with spell data, 2026-12-03: 34% of
  -- the mage's damage was Frostbolt); at 1.0 a hat with only 19 Arcane damage beat 9 Int + 9 Sta (user, 2026-12-04)
  MAGE = { arcane = { arcane = 0.75 }, fire = { fire = 1 }, frost = { frost = 1 }, aoe = { frost = 0.5, arcane = 0.5 } },
  WARLOCK = { aff = { shadow = 1 }, demo = { shadow = 1 }, destro = { shadow = 1, fire = 0.5 } },
  PRIEST = { shadow = { shadow = 1 }, holy = { holy = 0.5 }, disc = { holy = 0.5 } },
  DRUID = { balance = { nature = 0.5, arcane = 0.5 } },
  SHAMAN = { ele = { nature = 1, fire = 0.3 } },
  PALADIN = { holy = { holy = 0.5 }, prot = { holy = 1 }, ret = { holy = 1 } },
}
-- ForeverDB's own shares first (2026-12-13, PW.FDB_WEIGHTS[class][spec].schools: Destruction Fire 0.9 and no Shadow,
-- Elemental Nature 0.65, Arcane 0.8); the table above where ForeverDB gives none (AoE farming, Holy healers)
local function schoolsOf(class, specKey, actKey)
  local f = actKey ~= "aoe" and PW.FDB_WEIGHTS and PW.FDB_WEIGHTS[class or ""] and PW.FDB_WEIGHTS[class][specKey]
  if f and actKey == "quest" and f.lschools and next(f.lschools) then return f.lschools end
  if f and f.schools and next(f.schools) then return f.schools end
  local c = PW.SCHOOLS[class or ""]
  if not c then return nil end
  if actKey ~= "aoe" then return c[specKey] end
  -- AoE farming with a spec (user 2026-12-18: AoE on a Frost spec): the spec's own schools in full, the AoE spells'
  -- other schools at their AoE share (Pathway's estimate)
  local out = {}
  for k, v in pairs(c.aoe or {}) do out[k] = v end
  for k, v in pairs(c[specKey or ""] or {}) do out[k] = math.max(out[k] or 0, v) end
  return next(out) and out or nil
end

PW.SchoolsOf = schoolsOf

-- Questing on top of ForeverDB's weights (Pathway's estimate, 2026-12-13): ForeverDB rates gear for group content, with
-- Stamina at 0.1 for every damage dealer; solo you take the hits and drink between pulls, so Stamina, Intellect and
-- Spirit count at least this much (per point of the main stat), and hit half (same-level mobs: a lower hit cap)
local QUEST_LAYER = {
  caster = { sta = 0.5, int = 0.6, spi = 0.3 },   -- user 2026-12-04: 41 Int + 36 Sta for 74 spell damage cost too much mana and health
  physical = { sta = 0.4 },
  healer = { sta = 0.3 },
  tank = {},
}
local QUEST_HIT = 0.5
PW.QUEST_LAYER, PW.QUEST_HIT = QUEST_LAYER, QUEST_HIT
local FDB_SOURCE = "Data from ForeverDB.net (https://foreverdb.net): its published stat weights"

local function specOf(class, key)
  for _, b in ipairs(PW.BUILDS[class or ""] or {}) do if b.key == key then return b end end
end
local function copy(w) local t = {} for k, v in pairs(w) do t[k] = v end return t end
PW.ARMOR_PER_STA = 0.03

-- roles that want the same gear: physical damage (melee, ranged or both), caster damage, healing, tanking
local ROLE_GROUP = { ["Melee damage"] = "physical", ["Ranged damage"] = "physical", ["Melee and ranged damage"] = "physical",
  ["Caster damage"] = "caster", ["Healer"] = "healer", ["Tank"] = "tank" }
function PW.RoleGroup(role) return ROLE_GROUP[role or ""] or role end

-- one build: a spec and an activity -> { key, title, priority, source, unverified, w }
-- mix (nil: the spec alone): { style = "multi", with = { other spec keys }, lean = a spec key or nil }: one or more
-- specs for the activity (user 2026-12-18); Pathway's estimate, ForeverDB has no weights for several specs.
function PW.BuildFor(class, specKey, actKey, mix)
  local spec = specOf(class, specKey)
  local act
  for _, a in ipairs(PW.ACTIVITIES) do if a.key == actKey then act = a end end
  if not spec or not act then return nil end
  local lv = PW.LEVELLING[class] or { priority = spec.priority, w = spec.w, source = spec.source }
  if lv.spec and lv.spec[specKey] then lv = lv.spec[specKey] end
  -- a levelling list made for another role than the spec's (user 2026-12-09, the gear audit: a Restoration Shaman in
  -- dungeons got Enhancement's Agility gear, a Holy Paladin Retribution's two-hander, Elemental no spell power at
  -- all): the spec's own priority instead, its hit scaled for the activity like the rest
  if lv.role and spec.role and PW.RoleGroup(lv.role) ~= PW.RoleGroup(spec.role) then
    lv = { priority = spec.priority, w = spec.w, source = spec.source, unverified = spec.unverified, ownRole = true }
  end
  local src, w, lessSta
  local fdb = PW.FDB_WEIGHTS and PW.FDB_WEIGHTS[class] and PW.FDB_WEIGHTS[class][specKey]
  local layer
  if fdb and actKey ~= "aoe" then
    w = copy(fdb.w)
    src = { source = FDB_SOURCE }
    if actKey == "quest" and fdb.lw and next(fdb.lw) then
      -- ForeverDB's own leveling weights (published 2026-12-13: what its addon uses below the cap; Stamina 0.8)
      w = copy(fdb.lw)
      src.source = src.source .. "; its leveling weights for Questing"
    elseif actKey == "quest" then
      layer = QUEST_LAYER[PW.RoleGroup(spec.role)] or {}
      for k, v in pairs(layer) do if (w[k] or 0) < v then w[k] = v end end
      if w.hit then w.hit = w.hit * QUEST_HIT end
      src.source = src.source .. "; Questing adds Pathway's estimate (more Stamina, Intellect and Spirit solo, half hit)"
    end
  elseif actKey == "raid" then
    src, w = spec, copy(spec.w)
  elseif actKey == "aoe" then
    local aoe = PW.AOE[class]
    if not aoe then return nil end   -- (not offered to this class: PW.ActivitiesFor)
    src, w = aoe, copy(aoe.w)
  else
    src, w = lv, copy(lv.w)
    -- the end-game hit weight, scaled for dungeons (none for questing)
    w.hit = (spec.w.hit or 0) * act.hit
    if w.hit == 0 then w.hit = nil end
    local group = PW.RoleGroup(lv.role or spec.role)
    if act.sta and w.sta and (group == "caster" or group == "physical") then
      w.sta = w.sta * act.sta
      lessSta = true
    end
  end
  -- armour outside raids (user 2026-12-08: a Paladin was offered cloth caster gear, as no levelling set weighed armour):
  -- 1 armour is worth about 0.03 Stamina in survival against melee mobs (armour/(armour + 400 + 85 x level) at
  -- levels 30-50; Pathway's estimate), so it scales with the build's own Stamina weight
  local addArmor = actKey ~= "raid" and not w.armor and w.sta
  if addArmor then w.armor = w.sta * PW.ARMOR_PER_STA end
  if actKey == "raid" and spec.careful and PW.HasTalent("Careful Aim") then for k, v in pairs(spec.careful) do w[k] = v end end
  if actKey ~= "raid" and class == "HUNTER" and PW.HasTalent("Careful Aim") then w.int = math.max(w.int or 0, w.agi or 0) end
  -- where each part comes from, for the tooltip (user 2026-12-17: since ForeverDB it was hard to see what counts)
  local notes = { fdb and actKey ~= "aoe" and "Weights: ForeverDB.net" or ("Weights: " .. tostring(src.source)) }
  if layer then notes[#notes + 1] = "Questing solo: more Stamina, Intellect and Spirit, half Hit" end
  if actKey == "dungeon" and w.hit and not fdb then notes[#notes + 1] = "Dungeons: some Hit for bosses" end
  if lessSta then notes[#notes + 1] = "In a group: Stamina counts half" end
  if addArmor then notes[#notes + 1] = "Armour counts as part Stamina" end
  -- the player's own weights (Advanced: stat weights) on top of the suggested ones
  local key = specKey .. ":" .. actKey
  local schools = schoolsOf(class, specKey, actKey)
  local mixTitle
  mix = PW.NormMix(mix)
  local others = {}
  for _, k in ipairs(mix and mix.with or {}) do
    if k ~= specKey and specOf(class, k) then
      local dup = false
      for _, o in ipairs(others) do if o == k then dup = true end end
      if not dup then others[#others + 1] = k end
    end
  end
  if #others > 0 then
    -- one or more specs for an activity (user 2026-12-18: "if I select Arcane and Fire ... suggest gear that is an
    -- upgrade in spell power, Arcane or Fire", the same for every class). Each spec's suggested weights brought to the
    -- same worth first (hybrid audit 2026-12-18: averaged raw, the spec with the bigger numbers won), then averaged,
    -- a lean's spec counting twice. School damage: specs of one role (Arcane and Fire) count each spec's school in
    -- full (half for specs you don't lean to); specs of different roles average theirs like the other stats.
    local keys = { specKey }
    for _, k in ipairs(others) do keys[#keys + 1] = k end
    local lean = mix.lean
    local parts, total, oneRole = {}, 0, true
    local base
    for _, k in ipairs(keys) do
      local bd = PW.BuildFor(class, k, actKey)
      if not bd then parts = nil break end
      local size = PW.GearSize(bd.suggested)
      base = base or size
      local share = (lean and lean == k) and 2 or 1
      parts[#parts + 1] = { b = bd, f = (size > 0 and base > 0) and base / size or 1, share = share, lean = lean ~= nil and lean ~= k }
      total = total + share
      if PW.RoleGroup(bd.spec.role) ~= PW.RoleGroup(spec.role) then oneRole = false end
    end
    if parts then
      w = {}
      local abs = {}
      for _, pt in ipairs(parts) do
        for k, v in pairs(pt.b.suggested) do
          local sc = k:match("^sp_(.+)")
          if sc then
            local val = v * pt.f
            if oneRole then abs[sc] = math.max(abs[sc] or 0, val * (pt.lean and 0.5 or 1))
            else abs[sc] = (abs[sc] or 0) + val * pt.share / total end
          else
            w[k] = (w[k] or 0) + v * pt.f * pt.share / total
          end
        end
      end
      schools = nil
      if (w.sp or 0) > 0 then
        for sc, v in pairs(abs) do schools = schools or {}; schools[sc] = math.min(1, v / w.sp) end
      end
      local names = {}
      for _, k in ipairs(keys) do names[#names + 1] = specOf(class, k).name end
      local leanName = lean and specOf(class, lean) and specOf(class, lean).name
      local how = oneRole and (PW.RoleGroup(spec.role) == "caster" and "plain spell power and each spec's school damage count"
        or "each spec's stats count") or "each spec's stats count, brought to the same worth"
      notes = { table.concat(names, " and ") .. ": " .. how .. (leanName and (", leaning " .. leanName) or ", evenly")
        .. " (Pathway's estimate; ForeverDB has no weights for several specs)" }
      key = table.concat(keys, "+") .. (lean and ("^" .. lean) or "") .. ":" .. actKey
      mixTitle = table.concat(names, "/")
    end
  end
  if schools and w.sp then for school, share in pairs(schools) do w["sp_" .. school] = w.sp * share end end
  local suggested = copy(w)
  local cd = PW.CharData and PW:CharData()
  local mine = cd and cd.weights and cd.weights[key]
  local custom = false
  if mine then
    for k, v in pairs(mine) do
      if (suggested[k] or 0) ~= v then custom = true end
      w[k] = v ~= 0 and v or nil
    end
    -- a school's weight follows your Spell Damage weight unless you set it yourself
    if schools then
      for school, share in pairs(schools) do
        local k = "sp_" .. school
        if mine[k] == nil then w[k] = w.sp and w.sp * share or nil end
      end
    end
  end
  if custom then notes[#notes + 1] = "Your own weights (Adjust stat weights)" end
  if schools and w.sp then
    local fromFdb = not mixTitle and fdb and actKey ~= "aoe" and fdb.schools and next(fdb.schools)
    for school, share in pairs(schools) do
      notes[#notes + 1] = ("%s damage on its own counts %s of Spell Damage (%s)"):format(school:gsub("^%l", string.upper),
        PW.W and PW.W.shortNum and PW.W.shortNum(share) or tostring(share), fromFdb and "ForeverDB" or "Pathway's estimate")
    end
  end
  local cg = PW.CLASS_GEAR[class or ""]
  local priority, rates = PW.PriorityLine(w, spec.role, cg and cg.rangedName)
  if custom then priority = priority .. "  (your weights)" end
  return { key = key, title = (mixTitle or spec.name) .. " · " .. act.short, activity = act, spec = spec, mix = mixTitle and mix,
    priority = priority, rates = rates, notes = notes, guide = src.priority, source = src.source, unverified = src.unverified,
    w = w, suggested = suggested, custom = custom, statKeys = PW.WeightKeys(spec, suggested) }
end

-- stat weights shown to players: names, and which stats a build can weigh
PW.WEIGHT_NAMES = { sp = "Spell Damage", heal = "Healing", int = "Intellect", sta = "Stamina", spi = "Spirit",
  agi = "Agility", str = "Strength", ap = "Attack Power", rap = "Ranged Attack Power", hit = "Hit (per 1%)",
  crit = "Crit (per 1%)", mp5 = "Mana per 5 sec", def = "Defense", mdps = "Weapon DPS", rdps = "Ranged weapon DPS",
  armor = "Armor", sp_arcane = "Arcane Spell Damage", sp_fire = "Fire Spell Damage", sp_frost = "Frost Spell Damage",
  sp_shadow = "Shadow Spell Damage", sp_nature = "Nature Spell Damage", sp_holy = "Holy Spell Damage" }
local WEIGHT_ORDER = { "sp", "sp_arcane", "sp_fire", "sp_frost", "sp_shadow", "sp_nature", "sp_holy", "heal", "ap", "rap", "mdps", "rdps", "hit", "crit", "int", "agi", "str", "sta", "spi",
  "mp5", "def", "armor" }
function PW.WeightKeys(spec, w)
  local want = {}
  for k in pairs(w or {}) do want[k] = true end
  for k in pairs(spec and spec.w or {}) do want[k] = true end
  for _, k in ipairs({ "int", "sta", "spi" }) do want[k] = true end
  local out = {}
  for _, k in ipairs(WEIGHT_ORDER) do if want[k] then out[#out + 1] = k end end
  return out
end
function PW.WeightText(w)
  local list = {}
  for _, k in ipairs(WEIGHT_ORDER) do if w[k] and w[k] > 0 then list[#list + 1] = k end end
  table.sort(list, function(a, b) return w[a] > w[b] end)
  local parts = {}
  for _, k in ipairs(list) do
    parts[#parts + 1] = (PW.WEIGHT_NAMES[k] or k) .. " " .. PW.W.shortNum(w[k])
  end
  return table.concat(parts, ", ")
end
-- the stat priority as players read it (user 2026-12-17: the raw weights, "Crit (per 1%) 11.2, Hit 11, Spell Damage 1",
-- made Crit look ten times Spell Damage): ranked by what a typical item gives of each (1% Hit or Crit, 10 of a main
-- stat), a display only (scores don't change). Returns the ranked line and the exchange rates against the main stat.
local TYPICAL = { hit = 1, crit = 1, sp = 10, heal = 10, int = 10, agi = 10, str = 10, sta = 10, spi = 10, ap = 20, rap = 20,
  mp5 = 4, def = 10, armor = 100, mdps = 5, rdps = 5 }
local SHORT = { hit = "Hit", crit = "Crit", mp5 = "MP5", mdps = "Weapon DPS", rdps = "Ranged DPS", ap = "Attack Power",
  rap = "Ranged AP" }
local function unitText(k)
  local n = TYPICAL[k] or 10
  local name = SHORT[k] or PW.WEIGHT_NAMES[k] or k
  if k == "hit" or k == "crit" then return n .. "% " .. name end
  return n .. " " .. name
end
PW.STAT_TYPICAL = TYPICAL
-- what one item's stat budget is worth to a set of weights: the best stat per budget point, as an item built for the
-- spec stacks it. Budget per 10 points of a main stat (Pathway's estimate from Classic-era itemisation; healing and
-- attack power come in bigger numbers than spell damage or strength). Armour, weapon damage and school damage left out.
-- Two specs' weights are brought to the same worth to blend them (hybrid audit 2026-12-18).
local BUDGET = { hit = 0.7, crit = 0.7, sp = 8.5, heal = 22, int = 10, agi = 10, str = 10, sta = 10, spi = 10, ap = 20,
  rap = 25, mp5 = 4, def = 8 }
function PW.GearSize(w)
  local best = 0
  for k, x in pairs(w or {}) do
    local n = BUDGET[k]
    if n and x > 0 and x * n > best then best = x * n end
  end
  return best
end
function PW.PriorityLine(w, role, rangedName)
  w = w or {}
  if rangedName and rangedName ~= "Ranged" then SHORT.rdps = rangedName .. " DPS" else SHORT.rdps = "Ranged DPS" end
  local list = {}
  for k, n in pairs(TYPICAL) do if (w[k] or 0) > 0 then list[#list + 1] = { k = k, v = w[k] * n } end end
  table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.k < b.k end)
  local top = list[1] and list[1].v or 0
  local names = {}
  for _, e in ipairs(list) do
    if e.v >= top * 0.1 and e.k ~= "armor" then names[#names + 1] = SHORT[e.k] or PW.WEIGHT_NAMES[e.k] or e.k end
  end
  -- the main stat: what the role is built on
  local g = PW.RoleGroup(role)
  local main = (g == "caster" and "sp") or (g == "healer" and ((w.heal or 0) > 0 and "heal" or "sp")) or (g == "tank" and "sta")
    or ((w.agi or 0) > (w.str or 0) and "agi" or "str")
  if (w[main] or 0) <= 0 then main = list[1] and list[1].k end
  local rates = {}
  local mw = main and w[main]
  if mw and mw > 0 then
    local mname = PW.WEIGHT_NAMES[main] or main
    for _, e in ipairs(list) do
      if e.k ~= main and e.v >= top * 0.05 then
        local eq = e.v / mw
        rates[#rates + 1] = ("%s = %s %s"):format(unitText(e.k), eq >= 10 and tostring(math.floor(eq + 0.5))
          or (PW.W and PW.W.shortNum and PW.W.shortNum(math.floor(eq * 10 + 0.5) / 10) or tostring(eq)), mname)
      end
    end
  end
  return table.concat(names, " > "), rates
end
-- whether two specs want the same gear (plan 2026-12-18): their suggested dungeon weights, each stat counted by what a
-- typical item gives (school damage too), compared by direction (cosine). Same gear: Pathway follows the talents
-- quietly; different: it asks when a second tree reaches 10 points.
local function gearVector(class, specKey)
  local b = PW.BuildFor(class, specKey, "dungeon") or PW.BuildFor(class, specKey, "quest")
  local v = {}
  for k, x in pairs(b and b.suggested or {}) do
    local n = TYPICAL[k] or (k:find("^sp_") and 10) or nil
    if n and k ~= "armor" and x > 0 then v[k] = x * n end
  end
  return v
end
function PW.GearSimilarity(class, a, b)
  if a == b then return 1 end
  local va, vb = gearVector(class, a), gearVector(class, b)
  local dot, na, nb = 0, 0, 0
  for k, x in pairs(va) do na = na + x * x; dot = dot + x * (vb[k] or 0) end
  for _, x in pairs(vb) do nb = nb + x * x end
  if na == 0 or nb == 0 then return 0 end
  return dot / math.sqrt(na * nb)
end
PW.SAME_GEAR = 0.9   -- (measured 2026-12-18: Arms/Fury 0.95, Hunter specs 0.95-0.98, Mage schools 0.80-0.84)
function PW.SpecsWantSameGear(class, a, b) return PW.GearSimilarity(class, a, b) >= PW.SAME_GEAR end
-- save one weight for a build (nil: back to suggested)
function PW:SetWeight(buildKey, stat, value)
  local cd = PW:CharData()
  cd.weights = cd.weights or {}
  cd.weights[buildKey] = cd.weights[buildKey] or {}
  cd.weights[buildKey][stat] = value
  if not next(cd.weights[buildKey]) then cd.weights[buildKey] = nil end
end
function PW:ResetWeights(buildKey)
  local cd = PW:CharData()
  if cd.weights then cd.weights[buildKey] = nil end
end

-- each activity's spec and gear focus (user 2026-12-18: "on my dungeon build I'll be switching back to Arcane, my AoE
-- will be my secondary Frost spec"): cd.actSpec[actKey] = { spec, mix }, kept for unticked activities too so ticking
-- one again brings its choice back. cd.spec / cd.mix mirror the first ticked activity's (what "your spec" means in a
-- report, and the spec a newly ticked activity starts with).
-- an activity's specs past the first: { style = "multi", with = { keys }, lean }. Saves from before 0.39.120: a hybrid's
-- "blend" (with = one key) becomes multi; a caster's "Spell power" styles ("talents", "third", "plain") go (user
-- 2026-12-18: confusing; pick the specs instead)
function PW.NormMix(m)
  if type(m) ~= "table" then return nil end
  local with = {}
  if type(m.with) == "table" then for _, k in ipairs(m.with) do with[#with + 1] = k end
  elseif type(m.with) == "string" and (m.style == "blend" or m.style == "multi") then with[1] = m.with end
  if #with == 0 then return nil end
  return { style = "multi", with = with, lean = m.lean }
end
local function copyMix(m) return PW.NormMix(m) end
PW.CopyMix = copyMix
-- an activity's specs as a list, the first the main one
function PW.SpecList(spec, mix)
  local out = { spec }
  for _, k in ipairs((PW.NormMix(mix) or {}).with or {}) do if k ~= spec then out[#out + 1] = k end end
  return out
end
-- saves from before (one spec for every activity, and with dual spec one such set per talent spec, cd.groups): each
-- ticked activity keeps the spec it had; the other talent spec's activities are added with that spec's choice
function PW:MigrateActSpec(cd)
  cd = cd or PW:CharData()
  if cd.actSpec or not cd.spec then return false end
  cd.actSpec = {}
  for k, v in pairs(cd.activities or {}) do if v then cd.actSpec[k] = { spec = cd.spec, mix = copyMix(cd.mix) } end end
  for g, saved in pairs(cd.groups or {}) do
    if g ~= cd.group and type(saved) == "table" and saved.spec then
      for k, v in pairs(saved.activities or {}) do
        if v and not cd.actSpec[k] then
          cd.actSpec[k] = { spec = saved.spec, mix = copyMix(saved.mix) }
          cd.activities = cd.activities or {}
          cd.activities[k] = true
        end
      end
    end
  end
  cd.groups = nil
  return true
end
-- an activity's spec and focus (one never set: the character's spec)
function PW:ActSpec(actKey, cd)
  cd = cd or PW:CharData()
  local a = cd.actSpec and cd.actSpec[actKey]
  if a and a.spec then return a.spec, a.mix end
  return cd.spec, cd.mix
end
-- cd.spec / cd.mix from the first ticked activity, in the panel's order
function PW:MirrorSpec(cd)
  cd = cd or PW:CharData()
  for _, a in ipairs(PW.ACTIVITIES) do
    if cd.activities and cd.activities[a.key] and cd.actSpec and cd.actSpec[a.key] then
      cd.spec, cd.mix = cd.actSpec[a.key].spec, copyMix(cd.actSpec[a.key].mix)
      return
    end
  end
end

-- this character's builds (each ticked activity with its own spec and focus); empty until picked
function PW:ActiveBuilds()
  local _, class = call(UnitClass, "player")
  local cd = PW:CharData()
  local out = {}
  if not cd.spec then return out end
  PW:MigrateActSpec(cd)
  -- AoE farming ticked before it was Mage-only: dropped (Questing instead when it was the only one)
  if cd.activities and cd.activities.aoe and not PW.AOE[class or ""] then
    cd.activities.aoe = nil
    if not next(cd.activities) then cd.activities.quest = true end
    cd.builds = nil
  end
  for _, act in ipairs(PW.ActivitiesFor(class)) do
    if cd.activities and cd.activities[act.key] then
      local spec, mix = PW:ActSpec(act.key, cd)
      local b = PW.BuildFor(class, spec, act.key, mix)
      if b then out[#out + 1] = { key = b.key, title = b.title, w = b.w, build = b, act = act.key, spec = spec, mix = mix } end
    end
  end
  return out
end

-- every activity given the same spec and focus (tests, audits, and "use this spec for everything")
function PW:SetBuild(specKey, activities, mix)
  local plan = {}
  for k, v in pairs(activities or {}) do if v then plan[k] = { spec = specKey, mix = copyMix(mix) } end end
  PW:SetPlan(activities, plan)
end
-- what you play and each activity's spec: activities { key = true }, plan { key = { spec, mix } } (entries for
-- unticked activities are kept as their choice for later)
function PW:SetPlan(activities, plan)
  local cd = PW:CharData()
  cd.actSpec = cd.actSpec or {}
  for k, v in pairs(plan or {}) do if v.spec then cd.actSpec[k] = { spec = v.spec, mix = copyMix(v.mix) } end end
  cd.activities, cd.builds, cd.groups = activities, nil, nil
  PW:MirrorSpec(cd)
  PW.setIndex = 1
  PW:Recompute()
  PW:Changed()
end

function PW:ClassGear(class) return PW.CLASS_GEAR[class or ""] or PW.CLASS_GEAR.WARRIOR end
