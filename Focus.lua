-- Gear focus (plan 2026-12-18, spec/PLAN-pw-talents-settings.md step 2): what kind of gear Pathway looks for, kept per
-- character and per talent spec (dual spec), and the question it asks when your talents move.
--   * Each activity has one or more specs (user 2026-12-18: "if I just select Arcane ... spell damage or Arcane gear,
--     whichever is better; Arcane and Fire: an upgrade in spell power, Arcane or Fire"; every class alike), with an
--     optional lean. Classes whose specs want the same gear (Hunter, Rogue, Arms/Fury): Pathway follows their talents
--     quietly.
--   * Once a tree outside your focus reaches 10 points, a banner on the Upgrades panel (compact and expanded) says so
--     and offers: use that spec, keep yours, the mix, or Settings. After an answer it asks again only if another tree
--     reaches 10 points or the tree you passed on becomes your biggest.
--   * Each activity has its own spec and focus (user 2026-12-18: Dungeons Arcane, AoE Frost). Dual spec swaps nothing:
--     the Upgrades panel moves to the activity whose spec your talents are in.
local _, NS = ...
local PW = NS.PW
local call = PW.call

PW.ASK_AT = 10   -- points in a tree outside your focus before Pathway asks (user 2026-12-18)

local function specOf(class, key)
  for _, b in ipairs(PW.BUILDS[class or ""] or {}) do if b.key == key then return b end end
end
PW.SpecOf = specOf
local function pointsByTree()
  local out, total = {}, 0
  for _, t in ipairs(PW.Talents()) do out[t.name] = t.points; total = total + t.points end
  return out, total
end

-- how a class chooses: "school" (every spec a caster: Mage, Warlock), "blend" (specs of different roles), or nil
-- (every spec wants the same gear: no question)
function PW.FocusMode(class)
  local specs = PW.BUILDS[class or ""] or {}
  local differ, allCaster = false, true
  for i = 1, #specs do
    if PW.RoleGroup(specs[i].role) ~= "caster" then allCaster = false end
    for j = i + 1, #specs do if not PW.SpecsWantSameGear(class, specs[i].key, specs[j].key) then differ = true end end
  end
  if not differ then return nil end
  return allCaster and "school" or "blend"
end

-- the focus's name, as players read it ("Arcane", "Spell power", "Holy/Retribution")
function PW.FocusName(class, specKey, mix)
  local s = specOf(class, specKey)
  if not s then return "?" end
  local names = {}
  for _, k in ipairs(PW.SpecList(specKey, mix)) do local o = specOf(class, k); if o then names[#names + 1] = o.name end end
  return table.concat(names, "/")
end

-- the ticked activities, each with its spec and focus: { act, spec, mix }
local function plays(class, cd)
  local out = {}
  for _, a in ipairs(PW.ActivitiesFor(class)) do
    if cd.activities and cd.activities[a.key] then
      local spec, mix = PW:ActSpec(a.key, cd)
      if spec then out[#out + 1] = { act = a, spec = spec, mix = mix } end
    end
  end
  return out
end
PW.Plays = plays
-- the trees some activity you play looks after (its spec's, and a blend's second spec's)
local function treesInFocus(class, cd)
  local t = {}
  for _, p in ipairs(plays(class, cd)) do
    for _, k in ipairs(PW.SpecList(p.spec, p.mix)) do local s = specOf(class, k); if s then t[s.tree] = true end end
  end
  return t
end
local function topTree()
  local top
  for _, t in ipairs(PW.Talents()) do if t.points > 0 and (not top or t.points > top.points) then top = t end end
  return top
end
-- the activity a question is about: the build tab you're on, else the first you play
local function currentPlay(class, cd)
  local list = plays(class, cd)
  local builds = PW:ActiveBuilds()
  local b = builds[PW.setIndex or 1]
  if b then for _, p in ipairs(list) do if p.act.key == b.act then return p end end end
  return list[1]
end

-- the question to ask now, or nil: { tree, points, spec (that tree's spec), focusName, mode, act, actName }. Asked only
-- when a tree with 10 points is looked after by none of the activities you play (user 2026-12-18); the answer changes
-- the activity on the tab you're on.
function PW:FocusQuestion()
  local cd = PW:CharData()
  if not cd.spec or cd.follow == false then return nil end
  local _, class = call(UnitClass, "player")
  local mode = PW.FocusMode(class)
  if not mode then return nil end
  PW:MigrateActSpec(cd)
  local list = plays(class, cd)
  local here = currentPlay(class, cd)
  if not here then return nil end
  local focus = treesInFocus(class, cd)
  local top = topTree()
  local answered = cd.answered or {}
  local trees = PW.Talents()
  table.sort(trees, function(a, b) return a.points > b.points end)
  for _, t in ipairs(trees) do
    if t.points >= PW.ASK_AT and not focus[t.name] then
      local cand
      for _, s in ipairs(PW.BUILDS[class] or {}) do
        if s.tree == t.name and not cand and not PW.SpecsWantSameGear(class, here.spec, s.key) then cand = s end
      end
      local fresh = not (answered.trees and answered.trees[t.name]) or (top and top.name == t.name and answered.top ~= t.name)
      if cand and fresh then
        return { class = class, tree = t.name, points = t.points, spec = cand.key, specName = cand.name,
          focusName = PW.FocusName(class, here.spec, here.mix), mode = mode, top = top and top.name == t.name,
          act = here.act.key, actName = here.act.short, several = #list > 1 }
      end
    end
  end
  return nil
end

-- an answer from the banner: "switch" (use that tree's spec), "keep", "mix"; for the activity it asked about
function PW:FocusAnswer(choice)
  local q = PW:FocusQuestion()
  if not q then return end
  local cd = PW:CharData()
  local _, class = call(UnitClass, "player")
  local top = topTree()
  local seen = {}
  for _, t in ipairs(PW.Talents()) do if t.points >= PW.ASK_AT then seen[t.name] = true end end
  cd.answered = { trees = seen, top = top and top.name }
  cd.actSpec = cd.actSpec or {}
  local spec, mix = PW:ActSpec(q.act, cd)
  if choice == "switch" then
    spec, mix = q.spec, nil
  elseif choice == "mix" then
    -- both: that tree's spec added to the activity's specs
    local list = PW.SpecList(spec, mix)
    local with = {}
    for i = 2, #list do with[#with + 1] = list[i] end
    with[#with + 1] = q.spec
    mix = { style = "multi", with = with, lean = mix and PW.NormMix(mix) and PW.NormMix(mix).lean or nil }
  end
  cd.actSpec[q.act] = { spec = spec, mix = PW.CopyMix(mix) }
  PW:MirrorSpec(cd)
  cd.builds = nil
  PW:Recompute()
  PW:Changed()
end

-- same-gear specs (Hunter, Rogue, Arms/Fury): each activity's spec follows your biggest tree, without asking
function PW:FollowTalents()
  local cd = PW:CharData()
  if not cd.spec or cd.follow == false then return false end
  local _, class = call(UnitClass, "player")
  local top = topTree()
  if not top then return false end
  PW:MigrateActSpec(cd)
  local changed = false
  for _, p in ipairs(plays(class, cd)) do
    local mine = specOf(class, p.spec)
    if not p.mix and mine and mine.tree ~= top.name then
      for _, s in ipairs(PW.BUILDS[class] or {}) do
        if s.tree == top.name and PW.SpecsWantSameGear(class, p.spec, s.key) then
          cd.actSpec = cd.actSpec or {}
          cd.actSpec[p.act.key] = { spec = s.key }
          changed = true
          break
        end
      end
    end
  end
  if changed then PW:MirrorSpec(cd); cd.builds = nil end
  return changed
end

-- dual spec: the talent spec that's active (1 or 2)
function PW.ActiveSpecGroup()
  local CS = rawget(_G, "C_SpecializationInfo")
  return tonumber(CS and call(CS.GetActiveSpecGroup) or call(rawget(_G, "GetActiveTalentGroup")) or call(rawget(_G, "GetActiveSpecGroup"))) or 1
end
-- the build tab for your talents (user 2026-12-18: each activity keeps its own spec, nothing is swapped; the panel
-- opens on the activity whose spec your talents are in). Index into PW:ActiveBuilds(), or nil when none matches.
function PW:TabForTalents()
  local top = topTree()
  if not top then return nil end
  local _, class = call(UnitClass, "player")
  for i, b in ipairs(PW:ActiveBuilds()) do
    for _, k in ipairs(PW.SpecList(b.spec, b.mix)) do
      local s = specOf(class, k)
      if s and s.tree == top.name then return i end
    end
  end
  return nil
end
-- on a spec swap, or when your biggest tree changes: the tab for your talents (a tab you picked stays otherwise)
local lastTop
function PW:SyncSpecGroup()
  local cd = PW:CharData()
  PW:MigrateActSpec(cd)
  local g = PW.ActiveSpecGroup()
  local top = topTree()
  local topName = top and top.name
  local moved = cd.group ~= g or lastTop ~= topName
  cd.group, lastTop = g, topName
  if not moved then return false end
  local i = PW:TabForTalents()
  if i and i ~= PW.setIndex then PW.setIndex = i return true end
  return false
end

-- talents changed (or you logged in): spec swap, quiet follow, and the banner
local lastAsk
local function onTalents()
  if not PathwayDB then return end
  local tab = PW:SyncSpecGroup()
  local changed = PW:FollowTalents()
  local q = PW:FocusQuestion()
  local ask = q and (q.tree .. ":" .. q.spec) or ""
  if changed then PW:Recompute(); PW:Changed()
  elseif tab or ask ~= lastAsk then PW:Changed() end
  lastAsk = ask
end
PW.OnTalents = onTalents   -- (tests)
local queued = false
local function queue()
  if queued then return end
  queued = true
  local function run() queued = false; local ok, err = pcall(onTalents); if not ok and rawget(_G, "STUB") then error(err, 0) end end
  if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end
for _, ev in ipairs({ "TRAIT_CONFIG_UPDATED", "TRAIT_NODE_CHANGED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
    "CHARACTER_POINTS_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_ENTERING_WORLD" }) do
  PW:On(ev, queue)
end

---------------------------------------------------------------------------
-- testing the banner (user 2026-12-18): pretends a tree outside your focus has points, so the banner shows and its
-- buttons can be tried. "on": 12 points there; "top": more than your focus tree; "off": your real talents, and the
-- focus you had before the test put back. Pretend points last this session only; a /reload ends the test too.
---------------------------------------------------------------------------
function PW.FocusTest(mode)
  local cd = PW:CharData()
  local _, class = call(UnitClass, "player")
  if mode == "off" then
    PW.fakeTalents, PW.focusTestMode = nil, nil
    if cd.focusTest then
      local t = cd.focusTest
      cd.spec, cd.mix, cd.answered, cd.follow = t.spec, t.mix, t.answered, t.follow
      if t.actSpec then cd.actSpec = t.actSpec end
      cd.focusTest = nil
      PW:Print("talent test off: your own talents and gear focus are back.")
    end
    cd.builds = nil
    PW:Recompute(); PW:Changed()
    return true
  end
  if not cd.spec then PW:Print("set Pathway up first (/pw settings), then run the talent test.") return false end
  if not PW.FocusMode(class) then
    PW:Print("your class's specs all want the same gear, so Pathway never asks: it follows your biggest talent tree.")
    return false
  end
  PW.fakeTalents = nil
  PW:MigrateActSpec(cd)
  if not cd.focusTest then
    local saved = {}
    for k, v in pairs(cd.actSpec or {}) do saved[k] = { spec = v.spec, mix = PW.CopyMix(v.mix) } end
    cd.focusTest = { spec = cd.spec, mix = PW.CopyMix(cd.mix), answered = cd.answered, follow = cd.follow, actSpec = saved }
  end
  cd.answered, cd.follow = nil, nil
  local real = PW.Talents()
  local focus = treesInFocus(class, cd)
  local here = currentPlay(class, cd)
  local mySpec = here and here.spec or cd.spec
  local mine = specOf(class, mySpec)
  local cand
  for _, t in ipairs(real) do
    if not cand and not focus[t.name] then
      for _, s in ipairs(PW.BUILDS[class] or {}) do
        if s.tree == t.name and not PW.SpecsWantSameGear(class, mySpec, s.key) then cand = t end
      end
    end
  end
  if not cand or not mine then PW:Print("no other talent tree to test with.") return false end
  local fake, focusPts = {}, 20
  for _, t in ipairs(real) do if t.name == mine.tree then focusPts = math.max(t.points, 20) end end
  for i, t in ipairs(real) do
    local p = t.points
    if t.name == mine.tree then p = focusPts elseif t.name == cand.name then p = mode == "top" and focusPts + 5 or 12 end
    fake[i] = { name = t.name, points = p, index = t.index or i }
  end
  PW.fakeTalents, PW.focusTestMode = fake, mode
  cd.builds = nil
  PW:Recompute(); PW:Changed()
  local cp = mode == "top" and focusPts + 5 or 12
  PW:Print(("talent test: pretending %d points in %s. Stop it from the Debug menu or /pw focustest off; a /reload stops it too.")
    :format(cp, cand.name))
  return true
end
-- a test still saved from before a /reload: your focus put back
PW:On("PLAYER_ENTERING_WORLD", function()
  local cd = PathwayDB and PathwayDB.chars and PW:CharData()
  if cd and cd.focusTest and not PW.fakeTalents then PW.FocusTest("off") end
end)

---------------------------------------------------------------------------
-- the question's panel (user 2026-12-18: "the collapsed and expanded view taken over by this", like first setup): a
-- heading, why it's asking, and a button per choice with what it does beside it. Wording: "Switch to Fire" /
-- "Stay Arcane" / "Both" / "Settings".
---------------------------------------------------------------------------
-- what a spec (or a set of specs) looks for, in one short line, made from its own weights so it reads right for every
-- class and spec (user 2026-12-18: "when ticking Arcane and hovering over it: Arcane and normal spell power preferred,
-- whichever is better ... this should scale for all spec tooltips and classes"; earlier, "Find gear for Fire" read as
-- only Fire gear). Casters: "Looks for Arcane or plain spell power gear, whichever gives more, then Intellect and
-- Stamina."; others: "Looks for Agility gear, then Attack Power and Stamina."
local function cap(x) return (x:gsub("^%l", string.upper)) end
local SAY = { sp = "spell power", heal = "healing", mdps = "weapon DPS", rdps = "ranged weapon DPS", mp5 = "mana per 5 sec",
  hit = "Hit", crit = "Crit", ap = "Attack Power", rap = "Ranged Attack Power" }
local SCHOOL_ORDER = { "arcane", "fire", "frost", "shadow", "nature", "holy" }
local function andList(t, word)
  if #t <= 1 then return t[1] or "" end
  return table.concat(t, ", ", 1, #t - 1) .. " " .. (word or "and") .. " " .. t[#t]
end
function PW.FocusWhat(class, specKey, actKey, mix)
  local b = specOf(class, specKey) and PW.BuildFor(class, specKey, actKey or "dungeon", mix)
  if not b then return "" end
  local typical = PW.STAT_TYPICAL or {}
  local list = {}
  for k, v in pairs(b.w) do
    if v > 0 and not k:find("^sp_") and k ~= "armor" then list[#list + 1] = { k = k, v = v * (typical[k] or 10) } end
  end
  table.sort(list, function(x, y) if x.v ~= y.v then return x.v > y.v end return x.k < y.k end)
  if #list == 0 then return "" end
  local function say(k) return SAY[k] or PW.WEIGHT_NAMES[k] or k end
  -- led by the role's main stat (Hit and Crit count per 1%, so by a typical item's worth they can come out first, which
  -- read wrong: "Looks for Crit gear" for a mage), then the next two by worth
  -- each spec's main stat (several specs of different roles: each named, "healing and Strength gear")
  local mains, physical = {}, false
  for _, k in ipairs(PW.SpecList(specKey, mix)) do
    local sp = specOf(class, k)
    local g = sp and PW.RoleGroup(sp.role)
    local own = sp and PW.BuildFor(class, k, actKey or "dungeon")
    local ow = own and own.w or b.w
    local m = (g == "caster" and "sp") or (g == "healer" and ((ow.heal or 0) > 0 and "heal" or "sp")) or (g == "tank" and "sta")
      or ((ow.agi or 0) >= (ow.str or 0) and "agi" or "str")
    if g == "physical" then physical = true end
    local dup = false
    for _, x in ipairs(mains) do if x == m then dup = true end end
    if not dup and (b.w[m] or 0) > 0 then mains[#mains + 1] = m end
  end
  for j = #mains, 1, -1 do
    for i, e in ipairs(list) do if e.k == mains[j] then table.remove(list, i); table.insert(list, 1, e) break end end
  end
  local top = list[1].k
  local lead
  local schools = {}
  if top == "sp" then
    for _, sc in ipairs(SCHOOL_ORDER) do if (b.w["sp_" .. sc] or 0) > 0 then schools[#schools + 1] = cap(sc) end end
  end
  if #schools > 0 and #mains <= 1 then
    schools[#schools + 1] = "plain spell power"
    lead = "Looks for " .. andList(schools, "or") .. " gear, whichever gives more"
  elseif #mains > 1 then
    local names = {}
    for _, m in ipairs(mains) do names[#names + 1] = say(m) end
    lead = "Looks for " .. andList(names) .. " gear"
  else
    lead = "Looks for " .. say(top) .. " gear"
  end
  local next2 = {}
  for i = math.max(2, #mains + 1), #list do
    if #next2 < 2 and list[i].v >= list[1].v * 0.1 and list[i].k ~= "mdps" and list[i].k ~= "rdps" then next2[#next2 + 1] = say(list[i].k) end
  end
  -- a weapon's damage counts only on weapons: said apart
  if physical and ((b.w.mdps or 0) > 0 or (b.w.rdps or 0) > 0) then
    return lead .. (#next2 > 0 and (", then " .. andList(next2)) or "") .. ". On weapons, its damage first."
  end
  return lead .. (#next2 > 0 and (", then " .. andList(next2)) or "") .. "."
end

-- the words for a question, shared by every view and the tests
function PW.FocusWords(q)
  local class = q.class or select(2, call(UnitClass, "player"))
  local w = {
    head = "Your talents have changed",
    body = q.several and ("You now have |cffffd100%d points in %s|r, but Pathway ranks your |cffffd100%s|r gear by |cffffd100%s|r's stat priorities. Which should it use there?")
      :format(q.points, q.tree, q.actName or "", q.focusName)
      or ("You now have |cffffd100%d points in %s|r, but Pathway ranks gear by |cffffd100%s|r's stat priorities. Which should it use?")
      :format(q.points, q.tree, q.focusName),
    switch = "Switch to " .. q.specName,
    switchWhat = PW.FocusWhat(class, q.spec, q.act),
    stay = "Stay " .. q.focusName,
    stayWhat = "No change. Pathway asks again if another tree reaches " .. PW.ASK_AT .. " points"
      .. (q.top and "." or (" or " .. q.tree .. " becomes your biggest tree.")),
    settings = "Settings",
    settingsWhat = "Choose each activity's specs, or stop Pathway watching your talents.",
    mix = "Both",
    mixWhat = q.mode == "school"
      and ("Gear for " .. q.focusName .. " and " .. q.specName .. ": plain spell power, " .. q.focusName .. " and " .. q.specName
        .. " damage all count. |cff9d9d9d(Pathway's estimate)|r")
      or ("Gear for " .. q.focusName .. " and " .. q.specName .. ": both specs' stats count. |cff9d9d9d(Pathway's estimate)|r"),
  }
  return w
end

function PW.FocusPanel(parent)
  local W = PW.W
  local f = CreateFrame("Frame", nil, parent)
  f.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.head:SetPoint("TOP", 0, -4); f.head:SetPoint("LEFT", 10, 0); f.head:SetPoint("RIGHT", -10, 0); f.head:SetJustifyH("CENTER")
  f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.body:SetPoint("TOP", f.head, "BOTTOM", 0, -8); f.body:SetPoint("LEFT", 24, 0); f.body:SetPoint("RIGHT", -24, 0)
  f.body:SetJustifyH("CENTER")
  if f.body.SetWordWrap then f.body:SetWordWrap(true) end
  local BTN_W = 140
  local function option(key, prev, onClick)
    local b = W.button(f, BTN_W, 22, "")
    if prev then b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6) else b:SetPoint("TOPLEFT", f.body, "BOTTOMLEFT", 6, -12) end
    b:SetScript("OnClick", onClick)
    b.what = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.what:SetPoint("LEFT", b, "RIGHT", 10, 0); b.what:SetPoint("RIGHT", f, "RIGHT", -24, 0); b.what:SetJustifyH("LEFT")
    if b.what.SetWordWrap then b.what:SetWordWrap(true) end
    f[key] = b
    return b
  end
  local a = option("switch", nil, function() PW:FocusAnswer("switch") end)
  local b = option("stay", a, function() PW:FocusAnswer("keep") end)
  local c = option("mix", b, function() PW:FocusAnswer("mix") end)
  option("settings", c, function() PW:Toggle(1) end)
  f:Hide()
  -- q: the question (nil hides it)
  function f:Paint(q)
    if not q then self:Hide() return false end
    local w = PW.FocusWords(q)
    self.head:SetText(w.head)
    self.body:SetText(w.body)
    for _, k in ipairs({ "switch", "stay", "mix", "settings" }) do
      local btn = self[k]
      btn:SetText(w[k]); btn.what:SetText(w[k .. "What"])
    end
    self:Show()
    return true
  end
  return f
end
