-- The settings' building blocks (plan 2026-12-18, step 4), shared by the first-setup window (UI.lua) and the settings
-- pages (Options.lua): what you play (each activity with its spec, gear focus and stat priorities), where to look and
-- the weight editor. Each is a plain group (a heading and a thin rule, user 2026-12-18) with :Paint().
--
-- They work on a "pick": { acts, plan, follow, sources }. First setup keeps one pick until Finish; the settings
-- pages make a fresh one from what's saved each time they paint and save every click at once (ctx.live).
local _, NS = ...
local PW = NS.PW
local call = PW.call
local Widgets = PW.W
local text, setFit = Widgets.text, Widgets.setFit
local WARN, GREY = Widgets.WARN, Widgets.GREY

local P = {}
PW.Parts = P
P.COL_W = 148

local function showTip(owner, lines)
  PW.TipOwner(owner)
  for i, l in ipairs(lines or {}) do
    if i == 1 then GameTooltip:SetText(l, 1, .82, 0) else GameTooltip:AddLine(l, .9, .9, .9, true) end
  end
  GameTooltip:Show()
end
local function hideTip() GameTooltip:Hide() end
P.showTip, P.hideTip = showTip, hideTip
local function tipOn(w, fn)
  w:SetScript("OnEnter", function(self) local t = fn(self); if t then showTip(self, t) end end)
  w:SetScript("OnLeave", hideTip)
end
P.tipOn = tipOn
local function classOf() local n, c = call(UnitClass, "player"); return c, n end

---------------------------------------------------------------------------
-- the pick
---------------------------------------------------------------------------
-- what's saved, as a pick: { acts = { key = true }, plan = { key = { spec, mix } } for every activity the class is
-- offered (unticked ones keep their choice), follow, sources }. A character with nothing saved: the suggested spec
-- everywhere, and questing or, at 60, raids and dungeons.
function P.NewPick()
  local class = classOf()
  local cd = PW:CharData()
  PW:MigrateActSpec(cd)
  local level = call(UnitLevel, "player") or 1
  local suggest = PW:SuggestBuild(class)
  local acts = {}
  if cd.activities then for k, v in pairs(cd.activities) do if k ~= "aoe" or PW.AOE[class or ""] then acts[k] = v end end
  elseif level >= 60 then acts.raid, acts.dungeon = true, true
  else acts.quest = true end
  local base = cd.spec or (suggest and suggest.key)
  local plan = {}
  for _, a in ipairs(PW.ActivitiesFor(class)) do
    local spec, mix = PW:ActSpec(a.key, cd)
    plan[a.key] = { spec = spec or base, mix = PW.CopyMix(mix) }
  end
  local w = PW.World.Sources()
  return { spec = base, acts = acts, plan = plan, follow = cd.follow ~= false,
    sources = { ah = w.ah or nil, vendor = w.vendor or nil, quest = w.quest or nil, drop = w.drop or nil } }
end

-- what's missing before a pick can be saved ("" when it can)
function P.Problem(p)
  local class = classOf()
  if #(PW.BUILDS[class or ""] or {}) == 0 then return "No builds for this class yet." end
  local acts = false
  for k, v in pairs(p.acts) do
    if v and (k ~= "aoe" or PW.AOE[class or ""]) then
      acts = true
      if not (p.plan[k] and p.plan[k].spec) then return WARN .. "Pick a spec for each activity you tick.|r" end
    end
  end
  if not acts then return WARN .. "Tick at least one activity.|r" end
  local src = false
  for _, v in pairs(p.sources) do if v then src = true end end
  if not src then return WARN .. "Tick at least one place to look.|r" end
  return ""
end

-- save a pick: what you play with each activity's spec and focus, sources, talent watching; upgrades worked out again
function P.Commit(p)
  if P.Problem(p) ~= "" then return false end
  local acts = {}
  for k, v in pairs(p.acts) do if v then acts[k] = true end end
  -- (false: don't watch; nil: the default, watching. Not "and false or nil", which is always nil)
  if p.follow == false then PW:CharData().follow = false else PW:CharData().follow = nil end
  PW.World.SetSources(p.sources)
  PW:SetPlan(acts, p.plan)
  return true
end

-- a plain group: heading and rule (no banner, no inset box), b.note at the top right
local GT = Widgets.GROUP_TOP
local function box(parent, label)
  local b = Widgets.group(parent, label)
  b.note = text(b, "GameFontDisableSmall"); b.note:SetPoint("TOPRIGHT", b, "TOPRIGHT", -2, -4)
  return b
end
P.box = box

-- the words for an activity's lean (with two or more specs)
local function focusText(class, specKey, mix)
  local m = PW.NormMix(mix)
  local l = m and m.lean and PW.SpecOf(class, m.lean)
  return l and ("More " .. l.name) or "Evenly"
end
P.FocusText = focusText

---------------------------------------------------------------------------
-- what you play (user 2026-12-18: "the first question should be What do you play, then under each option what spec
-- and gear focus they want for each build"): a row per activity the class is offered, each with its tick, a Spec
-- drop-down where one or more specs can be ticked (user 2026-12-18: the gear focus menu was confusing; picking Arcane
-- finds spell power or Arcane gear, whichever is better; Arcane and Fire, either; every class alike), a Lean drop-down
-- once two or more are ticked, and its stat priorities under it; then Watch my talents.
---------------------------------------------------------------------------
P.ACT_TIP = { quest = "Ignores hit: mobs around your level rarely resist.", dungeon = "Counts some hit, for dungeon bosses.",
  aoe = "Stamina and Intellect first, for big pulls.", raid = "Full value on hit. For when you reach 60." }
P.ROW_H = 46
P.SPEC_X, P.FOCUS_X = 150, 380
P.SPEC_W, P.FOCUS_W = 220, 160
function P.Plan(parent, ctx)
  local b = box(parent, "What do you play?")
  local specHead = text(b, "GameFontDisableSmall"); specHead:SetPoint("TOPLEFT", P.SPEC_X + 2, GT); specHead:SetText("Spec")
  local focusHead = text(b, "GameFontDisableSmall"); focusHead:SetPoint("TOPLEFT", P.FOCUS_X + 2, GT); focusHead:SetText("Lean")
  b.focusHead = focusHead
  local rows = {}
  for i, act in ipairs(PW.ACTIVITIES) do
    local r = CreateFrame("Frame", nil, b)
    r:SetHeight(P.ROW_H)
    r.act = act
    local c = Widgets.check(r, act.short, Widgets.ACT_ICON[act.key])
    c:SetPoint("TOPLEFT", 0, 0)
    c.key, c.act = act.key, act
    c:SetScript("OnClick", function(self) ctx.pick().acts[self.key] = self:GetChecked() and true or nil; ctx.changed() end)
    tipOn(c, function(self) return { self.act.name, P.ACT_TIP[self.key], "Each one you tick becomes a tab on the Upgrades panel, with its own specs." } end)
    r.check = c
    -- the specs: tick one or more (the first ticked is the main one; the menu stays open)
    r.spec = Widgets.dropdown(r, P.SPEC_W, function()
      local class = classOf()
      local cur = ctx.pick().plan[act.key] or {}
      local list = cur.spec and PW.SpecList(cur.spec, cur.mix) or {}
      local on = {}
      for _, k in ipairs(list) do on[k] = true end
      local items = {}
      for _, sp in ipairs(PW.BUILDS[class or ""] or {}) do
        items[#items + 1] = { text = Widgets.iconText(Widgets.specIcon(class, sp.key), 14) .. " " .. sp.name, box = true, keepOpen = true,
          checked = on[sp.key] == true,
          tip = PW.FocusWhat(class, sp.key, act.key),
          onClick = function()
            local pl = ctx.pick().plan
            local c = pl[act.key] or {}
            local keys = c.spec and PW.SpecList(c.spec, c.mix) or {}
            local lean = PW.NormMix(c.mix) and PW.NormMix(c.mix).lean
            local out, had = {}, false
            for _, k in ipairs(keys) do if k == sp.key then had = true else out[#out + 1] = k end end
            if not had then out[#out + 1] = sp.key end
            if #out == 0 then return end   -- (at least one spec)
            local with = {}
            for i = 2, #out do with[#with + 1] = out[i] end
            local keep = false
            for _, k in ipairs(out) do if k == lean then keep = true end end
            pl[act.key] = { spec = out[1], mix = #with > 0 and { style = "multi", with = with, lean = keep and lean or nil } or nil }
            ctx.changed()
          end }
      end
      return items
    end)
    r.spec:SetPoint("TOPLEFT", P.SPEC_X, 0)
    -- what the specs picked look for, in one line (user 2026-12-18)
    tipOn(r.spec, function()
      local class = classOf()
      local cur = ctx.pick().plan[act.key] or {}
      if not cur.spec then return nil end
      return { PW.FocusName(class, cur.spec, cur.mix) .. " · " .. act.short, PW.FocusWhat(class, cur.spec, act.key, cur.mix) }
    end)
    -- the lean, with two or more specs: evenly, or one of them counting more
    r.focus = Widgets.dropdown(r, P.FOCUS_W, function()
      local class = classOf()
      local pl = ctx.pick().plan
      local cur = pl[act.key] or {}
      local m = PW.NormMix(cur.mix)
      local items = {}
      local function set(lean) return function()
        local mm = PW.NormMix(pl[act.key].mix)
        if mm then mm.lean = lean; pl[act.key] = { spec = cur.spec, mix = mm } end
        ctx.changed()
      end end
      items[1] = { text = "Evenly", radio = true, checked = not (m and m.lean), onClick = set(nil) }
      for _, k in ipairs(PW.SpecList(cur.spec, cur.mix)) do
        local o = PW.SpecOf(class, k)
        if o then
          items[#items + 1] = { text = "More " .. o.name, radio = true, checked = m ~= nil and m.lean == k,
            tip = o.name .. " counts double", onClick = set(k) }
        end
      end
      return items
    end)
    r.focus:SetPoint("TOPLEFT", P.FOCUS_X, 0)
    -- the stat priorities, under the row; the tooltip says what each stat is worth and where it comes from
    r.prioHit = CreateFrame("Frame", nil, r)
    r.prioHit:SetHeight(16)
    r.prioHit:SetPoint("TOPLEFT", 30, -25); r.prioHit:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.prioHit:EnableMouse(true)
    r.prio = text(r.prioHit, "GameFontHighlightSmall"); r.prio:SetPoint("LEFT", 0, 0); r.prio:SetPoint("RIGHT", 0, 0)
    r.prio:SetJustifyH("LEFT")
    tipOn(r.prioHit, function(self) return self.tip end)
    rows[i] = r
  end
  local follow = Widgets.check(b, "Watch my talents")
  follow:SetScript("OnClick", function(self) ctx.pick().follow = self:GetChecked() and true or false; ctx.changed() end)
  tipOn(follow, function()
    local class = classOf()
    local tip = { "Watch my talents" }
    if PW.FocusMode(class) then
      tip[#tip + 1] = "Asks when " .. PW.ASK_AT .. " points go into a tree none of your activities uses."
    else
      tip[#tip + 1] = "Follows your biggest talent tree."
    end
    tip[#tip + 1] = "Opens the tab whose spec your talents are in."
    return tip
  end)
  b.rows, b.follow = rows, follow
  b.height = -GT + 4 * P.ROW_H + 30

  function b:Paint()
    local p = ctx.pick()
    local class = classOf()
    local level = call(UnitLevel, "player") or 1
    local mode = PW.FocusMode(class)
    local nSpecs = #(PW.BUILDS[class or ""] or {})
    local anyMulti = false
    for _, pl in pairs(p.plan or {}) do if pl.spec and #PW.SpecList(pl.spec, pl.mix) > 1 then anyMulti = true end end
    focusHead:SetShown(anyMulti)
    local y = GT - 16
    for _, r in ipairs(rows) do
      local key = r.act.key
      if key ~= "aoe" or PW.AOE[class or ""] then
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, y); r:SetPoint("RIGHT", self, "RIGHT", 0, 0)
        r.pwY = y
        y = y - P.ROW_H
        local on = p.acts[key] and true or false
        local pl = p.plan[key] or {}
        r.check:SetChecked(on)
        local s = PW.SpecOf(class, pl.spec)
        local list = s and PW.SpecList(pl.spec, pl.mix) or {}
        local label
        if #list == 1 then label = Widgets.iconText(Widgets.specIcon(class, s.key), 14) .. " " .. s.name
        elseif #list > 1 then
          local icons, names = {}, {}
          for _, k in ipairs(list) do icons[#icons + 1] = Widgets.iconText(Widgets.specIcon(class, k), 14); names[#names + 1] = (PW.SpecOf(class, k) or {}).name or k end
          label = table.concat(icons, "") .. " " .. table.concat(names, " + ")
        end
        r.spec:SetText(label or "Pick a spec")
        r.spec:SetShown(nSpecs > 1); r.spec:SetEnabled(on)
        r.focus:SetText(focusText(class, pl.spec, pl.mix))
        r.focus:SetShown(#list > 1); r.focus:SetEnabled(on)
        local bd = on and s and PW.BuildFor(class, pl.spec, key, pl.mix)
        if bd then
          setFit(r.prio, bd.priority .. ((key == "raid" and level < 60) and ("  " .. GREY .. "(for level 60)|r") or ""))
          r.prio:SetTextColor(0.85, 0.85, 0.85)
          local tip = { r.act.name .. ": " .. PW.FocusName(class, pl.spec, pl.mix), PW.FocusWhat(class, pl.spec, key, pl.mix), bd.priority }
          if bd.rates and #bd.rates > 0 then tip[#tip + 1] = "A typical item, in your main stat:"
            for _, rt in ipairs(bd.rates) do tip[#tip + 1] = "  " .. rt end end
          -- the notes that change what's picked; where the weights come from and school shares are left out: the
          -- description above says it plainly, the page credits ForeverDB (user 2026-12-18: less jargon)
          for _, n in ipairs(bd.notes or {}) do
            if not (n:find("^Weights:") or n:find("of Spell Damage", 1, true) or n:find("estimate", 1, true)) then tip[#tip + 1] = GREY .. n .. "|r" end
          end
          if bd.unverified then tip[#tip + 1] = WARN .. "Not checked for Forever yet|r" end
          r.prioHit.tip = tip
        else
          setFit(r.prio, on and "" or (GREY .. "Not played: tick it to add a " .. r.act.short .. " tab.|r"))
          r.prioHit.tip = nil
        end
        r:Show()
      else
        p.acts[key] = nil
        r:Hide()
      end
    end
    follow:ClearAllPoints(); follow:SetPoint("TOPLEFT", 0, y - 4)
    follow:SetShown(nSpecs > 1)
    follow:SetChecked(p.follow ~= false)
    self.height = -(y - 4) + 28
  end
  return b
end

---------------------------------------------------------------------------
-- where to look: the Auction House, vendors, quest rewards and drops (all bundled from ForeverDB since 2026-12-10;
-- QuestieDB only adds named mobs out in the world)
---------------------------------------------------------------------------
P.SOURCES = {
  { key = "ah", label = "Auction House", icon = "INV_Misc_Coin_01", tip = "Gear on the AH at your last scan" },
  -- ForeverDB's vendors, bundled: no QuestieDB needed (user 2026-12-05)
  { key = "vendor", label = "Vendors", icon = "INV_Misc_Bag_10",
    tip = "Gear vendors sell to you",
    off = function() return not PW.World.HasVendors() end, offTip = "Pathway's vendor data is missing." },
  -- ForeverDB's quest rewards, bundled (2026-12-10): no QuestieDB needed
  { key = "quest", label = "Quests", icon = "INV_Misc_Book_08",
    tip = "Gear from quests you can still do",
    off = function() return not (PW.World.HasQuests() or PW.World.Available()) end, offTip = "Pathway's quest data is missing." },
  -- boss drops: ForeverDB's dungeon loot, bundled (0.36.0); QuestieDB adds named mobs out in the world
  { key = "drop", label = "Drops", icon = "INV_Misc_Bone_HumanSkull_01",
    tip = "Gear from dungeon bosses and rare mobs",
    off = function() return not (PW.World.HasDrops() or PW.World.Available()) end, offTip = "Pathway's drop data is missing." },
}
function P.Sources(parent, ctx)
  local b = box(parent, "Where to look")
  b.height = -GT + 30
  local btns = {}
  for i, so in ipairs(P.SOURCES) do
    local c = Widgets.check(b, so.label, Widgets.ICON_PATH .. so.icon)
    c:SetPoint("TOPLEFT", (i - 1) * P.COL_W, GT - 4)
    c.so = so
    c:SetScript("OnClick", function(self) ctx.pick().sources[self.so.key] = self:GetChecked() and true or nil; ctx.changed() end)
    tipOn(c, function(self)
      local tip = { self.so.label, self.so.tip }
      if self.so.off and self.so.off() then tip[#tip + 1] = WARN .. self.so.offTip .. "|r" end
      return tip
    end)
    btns[i] = c
  end
  b.btns = btns
  function b:Paint()
    local p = ctx.pick()
    -- greyed out only when Pathway's own data is missing (vendors, quests and drops are all bundled)
    for _, c in ipairs(btns) do
      local can = not (c.so.off and c.so.off())
      c:SetChecked(can and p.sources[c.so.key] and true or false)
      c:SetEnabled(can)
      if c.label and c.label.SetTextColor then
        if can then c.label:SetTextColor(1, 0.82, 0) else c.label:SetTextColor(0.5, 0.5, 0.5) end
      end
      if c.icon and c.icon.SetDesaturated then c.icon:SetDesaturated(not can) end
    end
  end
  return b
end

---------------------------------------------------------------------------
-- the ticked activities, in the panel's order
---------------------------------------------------------------------------
function P.TickedActs(p)
  local out = {}
  local class = classOf()
  for _, a in ipairs(PW.ActivitiesFor(class)) do if p and p.acts[a.key] then out[#out + 1] = a end end
  return out
end
-- one activity's build from a pick (its own spec and focus)
function P.BuildOf(p, actKey)
  local pl = p and p.plan and p.plan[actKey]
  if not (pl and pl.spec) then return nil end
  return PW.BuildFor(classOf(), pl.spec, actKey, pl.mix)
end

---------------------------------------------------------------------------
-- the weight editor: points per 1 of each stat (per 1% for hit and crit) for one build; higher = more important. Saved
-- per character; Reset puts the suggested weights back. A button per ticked activity. ctx.onWeight() after a change.
---------------------------------------------------------------------------
function P.Weights(parent, ctx)
  local b = box(parent, "Stat weights")
  local tabs = {}
  for i = 1, 4 do
    local t = Widgets.button(b, 120, 22, "")
    t:SetPoint("TOPLEFT", (i - 1) * 126, GT - 4)
    t:SetScript("OnClick", function(self) b.act = self.key; b:Paint() end)
    tabs[i] = t
  end
  local help = text(b, "GameFontHighlightSmall"); help:SetPoint("TOPLEFT", 2, GT - 36); help:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  help:SetWordWrap(true)
  help:SetText("Points an item scores for each 1 of a stat (each 1% for hit and crit). Higher means it matters more. "
    .. "Example: Spell Damage 1 and Intellect 0.8 means 10 Intellect is worth 8 Spell Damage.")
  local rows = {}
  for i = 1, 16 do
    local r = CreateFrame("Frame", nil, b)
    r:SetSize(280, 26)
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    r:SetPoint("TOPLEFT", 2 + col * 300, GT - 70 - row * 28)
    r.name = text(r, "GameFontNormal"); r.name:SetPoint("LEFT", 0, 0); r.name:SetWidth(112)
    r.minus = Widgets.button(r, 24, 22, "-"); r.minus:SetPoint("LEFT", 114, 0)
    r.value = text(r, "GameFontHighlight", "CENTER"); r.value:SetPoint("LEFT", r.minus, "RIGHT", 2, 0); r.value:SetWidth(40)
    r.plus = Widgets.button(r, 24, 22, "+"); r.plus:SetPoint("LEFT", r.value, "RIGHT", 2, 0)
    r.sugg = text(r, "GameFontDisableSmall"); r.sugg:SetPoint("LEFT", r.plus, "RIGHT", 6, 0)
    local function bump(dir)
      local bd = r.build
      if not bd then return end
      local v = (bd.w[r.stat] or 0) + dir * r.step
      v = math.max(0, math.floor(v / r.step + 0.5) * r.step)
      -- (back to the suggested value: nothing saved for it)
      if math.abs(v - (bd.suggested[r.stat] or 0)) < 1e-6 then v = nil end
      PW:SetWeight(bd.key, r.stat, v)
      if ctx.onWeight then ctx.onWeight() end
      b:Paint()
    end
    r.minus:SetScript("OnClick", function() bump(-1) end)
    r.plus:SetScript("OnClick", function() bump(1) end)
    rows[i] = r
  end
  b.reset = Widgets.button(b, 150, 22, "Reset to suggested")
  b.reset:SetPoint("BOTTOMRIGHT", 0, 0)
  b.reset:SetScript("OnClick", function()
    if b.build then PW:ResetWeights(b.build.key) end
    if ctx.onWeight then ctx.onWeight() end
    b:Paint()
  end)
  b.empty = text(b, "GameFontDisable", "CENTER"); b.empty:SetPoint("CENTER", 0, 0)
  b.empty:SetText("Tick what you play (Upgrades page) to adjust its weights.")
  b.tabs, b.rows = tabs, rows
  function b:Paint()
    local p = ctx.pick()
    local class = classOf()
    local ticked = P.TickedActs(p)
    local ok = false
    for _, a in ipairs(ticked) do if a.key == self.act then ok = true end end
    if not ok then self.act = ticked[1] and ticked[1].key end
    local bd = self.act and P.BuildOf(p, self.act)
    self.build = bd
    self:SetTitle("Stat weights" .. ((bd and bd.custom) and ("   " .. WARN .. "(your own)|r") or ""))
    for i, t in ipairs(tabs) do
      local a = ticked[i]
      local ab = a and P.BuildOf(p, a.key)
      if a and bd then t.key = a.key; t:SetText(ab and ab.title or a.short); t:SetEnabled(a.key ~= self.act); t:Show() else t:Hide() end
    end
    help:SetShown(bd ~= nil); self.reset:SetShown(bd ~= nil); self.empty:SetShown(bd == nil)
    for i, r in ipairs(rows) do
      local k = bd and bd.statKeys[i]
      if k then
        local sv = bd.suggested[k] or 0
        r.build, r.stat = bd, k
        r.step = sv >= 3 and 1 or 0.1
        setFit(r.name, PW.WEIGHT_NAMES[k] or k)
        local v = bd.w[k] or 0
        local fmt = Widgets.shortNum
        local mine = math.abs(v - sv) > 1e-6
        r.value:SetText((mine and WARN or "") .. fmt(v) .. (mine and "|r" or ""))
        r.sugg:SetText("suggested " .. fmt(sv))
        r:Show()
      else
        r:Hide()
      end
    end
  end
  return b
end
